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
    func arm(_ state: Fixture = Fixture()) throws {
        try MonitorTransaction.prepareStart(lock: lock, configuration: state,
                                            activity: state.activityName!, save: save)
    }
    func hasPermit(_ activity: String) throws -> Bool {
        try MonitorTransaction.permitsActivity(lock: lock, activity: activity)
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
        case "dies-after-permit-removal":
            _ = try d.clean(d.load(), "A", save: { _ in
                _exit(41) // Old settings remain readable after the independent permit is gone.
            })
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

        try d.arm(); try d.write("shield", "off")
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
        try d.arm(restarted)
        try d.callback("B", value: "B")
        try d.callback("A", value: "off")
        try expect(d.read("shield") == "B", "old interval-end cannot clear new generation's shield")

        for (mode, status) in [("dies-after-journal", 42), ("dies-after-stop", 43)] {
            try d.arm(); try d.write("shield", "A")
            let p = try launch(mode, disk: d); p.waitUntilExit()
            let recovered = try d.load()
            expect(p.terminationStatus == status && recovered.monitorCleanup?.activityName == "A" && !recovered.enabled,
                   "journal survives process exit: \(mode)")
            let result = try d.clean(recovered, recovered.monitorCleanup?.activityName)
            try expect(result.monitorCleanup == nil && d.read("stopped") == "A" && d.read("shield") == "off",
                       "relaunch finishes the same stop: \(mode)")
        }

        try d.arm()
        do {
            _ = try d.clean(d.load(), "A", stop: { _ in false })
            preconditionFailure("should not report success")
        } catch MonitorTransaction.Failure.oldRegistrationStillPresent {
            try expect(d.load().monitorCleanup?.activityName == "A", "still-registered activity leaves journal for retry")
        }

        for failOnStage in [true, false] {
            try d.arm()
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

        try d.arm()
        try d.write("shield", "A")
        do {
            _ = try d.clean(d.load(), "A", save: { _ in throw FixtureError.write }, stop: { name in
                // This was the reported bug: old JSON remains active as the late callback runs.
                try! d.callback(name, value: "A")
                return true
            })
            preconditionFailure("first write failure returned success")
        } catch FixtureError.write {
            let old = try d.load()
            try expect(old.allowsCallback(for: "A") && !d.hasPermit("A") && d.read("shield") == "off",
                       "failed initial write leaves old JSON but late callback cannot re-shield")
            try d.callback("A", value: "A")
            try expect(d.read("shield") == "off", "a late callback after the failed stop also has no permit")
            let recovered = try d.clean(old, old.activityName)
            try expect(!recovered.enabled && recovered.monitorCleanup == nil && d.read("stopped") == "A",
                       "explicit retry retires the old registration and resolves cleanup")
        }

        try d.arm()
        try d.write("shield", "A")
        let crash = try launch("dies-after-permit-removal", disk: d)
        crash.waitUntilExit()
        let stale = try d.load()
        try expect(crash.terminationStatus == 41 && stale.allowsCallback(for: "A") && !d.hasPermit("A"),
                   "permit revocation survives process exit before any settings update")
        try d.callback("A", value: "late")
        try expect(d.read("shield") == "A", "a callback may not change the shield while stop is incomplete")
        let resumed = try d.clean(stale, stale.activityName)
        try expect(!resumed.enabled && d.read("shield") == "off", "relaunch can use the old JSON name to finish the stop")

        let brokenPermit = d.file("guard-monitor.permit")
        try FileManager.default.createDirectory(at: brokenPermit, withIntermediateDirectories: false)
        try d.save(Fixture())
        try d.write("shield", "unchanged")
        do {
            _ = try d.clean(d.load(), "A", save: { _ in throw FixtureError.write })
            preconditionFailure("both durable guards failed")
        } catch FixtureError.write {
            try expect(d.read("stopped") == "A" && d.load().enabled && d.read("shield") == "unchanged",
                       "dual failure attempts only a named stop and does not clear while unconfirmed")
        }
        let fallback = try d.clean(d.load(), "A")
        expect(!fallback.enabled, "when permit removal fails, a persisted journal still allows safe cleanup")
        do {
            try d.arm(restarted)
            preconditionFailure("could not write permit, but start returned success")
        } catch {
            try expect(d.load().activityName == "B", "failed permit issuance rejects start even after the new settings were written")
        }
        do {
            try d.callback("B", value: "unexpected")
        } catch {
            // A missing or unreadable permit must never authorize application of a shield.
        }
        try expect(d.read("shield") == "off", "unreadable permit does not allow a new shield")
        try FileManager.default.removeItem(at: brokenPermit)

        try d.arm(restarted)
        try d.callback("B", value: "B")
        try d.callback("A", value: "old")
        try expect(d.hasPermit("B") && !d.hasPermit("A") && d.read("shield") == "B",
                   "manual restart creates only the new generation's permit")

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
        try d.save(legacy)
        try d.callback("A", value: "legacy")
        try expect(d.read("shield") == "off", "active settings without a matching permit fail closed")
    }
}
