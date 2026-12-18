import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct Fixture: Codable, MonitorState {
    var enabled = true
    var activityName: String? = "A"
    var monitorCleanup: MonitorCleanupJournal?
    var selection = ["retained"]
    var limit = 30
}

enum FixtureError: Error { case write }

struct Disk {
    let root: URL
    var lock: URL { file("monitor.lock") }
    func file(_ name: String) -> URL { root.appendingPathComponent(name) }
    func write(_ name: String, _ value: String) throws {
        try Data(value.utf8).write(to: file(name), options: .atomic)
    }
    func read(_ name: String) throws -> String {
        try String(contentsOf: file(name), encoding: .utf8)
    }
    func save(_ state: Fixture) throws {
        try JSONEncoder().encode(state).write(to: file("config"), options: .atomic)
    }
    func load() throws -> Fixture {
        try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file("config")))
    }
    func callback(_ name: String, value: String) throws {
        try MonitorTransaction.callback(lock: lock, activity: name, load: load) { _ in
            try! write("shield", value)
        }
    }
    func clean(_ state: Fixture, _ name: String?, save: ((Fixture) throws -> Void)? = nil,
               stop: ((String) -> Bool)? = nil) throws -> Fixture {
        try MonitorTransaction.cleanup(lock: lock, configuration: state, activity: name,
                                       save: save ?? self.save, clearShield: { try! write("shield", "off") },
                                       stopAndCheck: stop ?? { try! write("stopped", $0); return true })
    }
}

@main
struct Tests {
    static func emulateChild(_ mode: String, disk d: Disk) throws {
        switch mode {
        case "holds":
            try MonitorTransaction.callback(lock: d.lock, activity: "A", load: d.load) { _ in
                try! d.write("ready", "yes")
                while !FileManager.default.fileExists(atPath: d.file("release").path) {
                    Thread.sleep(forTimeInterval: 0.002)
                }
                // Keep the old callback in flight briefly while the parent stops.
                Thread.sleep(forTimeInterval: 0.035)
                try! d.write("shield", "A")
            }
        case "dies-after-journal":
            _ = try d.clean(d.load(), "A", save: { value in
                try d.save(value)
                _exit(42) // End exactly after writing the journal, before shield clear.
            })
        case "dies-after-stop":
            _ = try d.clean(d.load(), "A", stop: { name in
                try! d.write("stopped", name)
                _exit(43) // End before clearing the durable journal.
            })
        default:
            fatalError("invalid test mode")
        }
    }

    static func launch(_ mode: String, disk: Disk) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = [mode, disk.root.path]
        try p.run()
        return p
    }

    static func main() throws {
        if CommandLine.arguments.count == 3 {
            try emulateChild(CommandLine.arguments[1], disk: Disk(root: URL(fileURLWithPath: CommandLine.arguments[2])))
            return
        }
        let d = Disk(root: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        func expect(_ ok: Bool, _ label: String) { precondition(ok, label); print("PASS: \(label)") }
        try d.save(Fixture()); try d.write("shield", "off")
        // Exact original ordering: read A, clear on stop, then apply using stale A.
        let oldSnapshot = try d.load()
        try d.save(oldSnapshot.stagingCleanup(for: "A")); try d.write("shield", "off")
        if oldSnapshot.enabled && oldSnapshot.activityName == "A" { try d.write("shield", "A") }
        try expect(d.read("shield") == "A", "original ordering reproduces re-shield after stop")

        try d.save(Fixture()); try d.write("shield", "off")
        let child = try launch("holds", disk: d)
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        let deadline = Date().addingTimeInterval(8)
        while !FileManager.default.fileExists(atPath: d.file("ready").path), Date() < deadline, child.isRunning {
            Thread.sleep(forTimeInterval: 0.002)
        }
        expect(FileManager.default.fileExists(atPath: d.file("ready").path), "child callback holds cross-process lock")
        do {
            try d.callback("A", value: "unexpected")
            preconditionFailure("lock should time out")
        } catch MonitorLock.Failure.timedOut {
            try expect(d.read("shield") == "off", "lock contention made no shield mutation")
        }

        try d.write("release", "yes")
        let stopped = try d.clean(d.load(), "A", stop: { name in
            // This only succeeds if no DeviceActivity call would hold the lock.
            try! d.callback(name, value: "old-in-stop")
            try! d.write("stopped", name)
            return true
        })
        child.waitUntilExit()
        expect(child.terminationStatus == 0, "callback exits normally")
        try expect(d.read("shield") == "off", "in-flight callback completes before stop; stale callback is rejected")
        expect(stopped.selection == ["retained"] && stopped.limit == 30 && !stopped.enabled, "normal stop preserves selection and limit")

        var restarted = Fixture()
        restarted.activityName = "B"
        try d.save(restarted)
        try d.callback("B", value: "B")
        try d.callback("A", value: "off")
        try expect(d.read("shield") == "B", "old interval-end cannot clear new generation's shield")

        for (mode, status) in [("dies-after-journal", 42), ("dies-after-stop", 43)] {
            try d.save(Fixture()); try d.write("shield", "A")
            let p = try launch(mode, disk: d); p.waitUntilExit()
            let recovered = try d.load()
            expect(p.terminationStatus == status && recovered.monitorCleanup?.activityName == "A" && !recovered.enabled,
                   "journal survives process exit: \(mode)")
            let result = try d.clean(recovered, recovered.monitorCleanup?.activityName)
            try expect(result.monitorCleanup == nil && d.read("stopped") == "A" && d.read("shield") == "off",
                       "relaunch finishes the same stop: \(mode)")
        }

        try d.save(Fixture())
        do {
            _ = try d.clean(d.load(), "A", stop: { _ in false })
            preconditionFailure("should not report success")
        } catch MonitorTransaction.Failure.oldRegistrationStillPresent {
            try expect(d.load().monitorCleanup?.activityName == "A", "still-registered activity leaves journal for retry")
        }

        for failOnStage in [true, false] {
            try d.save(Fixture())
            var attempts = 0
            do {
                _ = try d.clean(d.load(), "A", save: { value in
                    attempts += 1
                    if attempts == (failOnStage ? 1 : 2) { throw FixtureError.write }
                    try d.save(value)
                })
                preconditionFailure("failing save returned success")
            } catch FixtureError.write {
                let loaded = try d.load()
                expect((loaded.monitorCleanup != nil) == !failOnStage,
                       failOnStage ? "initial write failure must not claim durable recovery intent" : "final write failure retains pending cleanup")
            }
        }

        var locallyRevoked = Fixture()
        locallyRevoked.selection = []
        let revoked = try d.clean(locallyRevoked, "A")
        expect(revoked.selection.isEmpty && revoked.limit == 30, "revocation can discard selection without discarding the limit")
        var missingName = Fixture()
        missingName.activityName = nil
        let unnamed = try d.clean(missingName, nil, stop: { _ in preconditionFailure("stop called without a registration") })
        expect(!unnamed.enabled && unnamed.monitorCleanup == nil, "missing registration name does not issue an unscoped stop")

        let oldJSON = Data(#"{"enabled":true,"activityName":"A","selection":["retained"],"limit":30}"#.utf8)
        let legacy = try JSONDecoder().decode(Fixture.self, from: oldJSON)
        expect(legacy.monitorCleanup == nil && legacy.allowsCallback(for: "A"), "pre-journal settings still decode")
    }
}
