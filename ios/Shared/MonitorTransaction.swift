import Foundation
import Dispatch
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// A sidecar file has a stable inode even when settings are atomically replaced.
enum MonitorLock {
    enum Failure: Error {
        case openFailed(Int32)
        case lockFailed(Int32)
        case timedOut
    }

    static func withLock<T>(at url: URL, _ body: () throws -> T) throws -> T {
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw Failure.openFailed(errno) }
        defer { _ = close(fd) }

        let deadline = DispatchTime.now().uptimeNanoseconds + 250_000_000
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard code == EWOULDBLOCK || code == EAGAIN || code == EINTR else {
                throw Failure.lockFailed(code)
            }
            guard DispatchTime.now().uptimeNanoseconds < deadline else { throw Failure.timedOut }
            if code != EINTR { Thread.sleep(forTimeInterval: 0.005) }
        }
        // Closing the only descriptor releases the lock, including on process exit.
        return try body()
    }
}

struct MonitorCleanupJournal: Codable, Equatable {
    let activityName: String?
}

protocol MonitorState {
    var activityName: String? { get set }
    var enabled: Bool { get set }
    var monitorCleanup: MonitorCleanupJournal? { get set }
}

extension MonitorState {
    func allowsCallback(for name: String) -> Bool {
        monitorCleanup == nil && enabled && activityName == name
    }

    func stagingCleanup(for name: String?) -> Self {
        var next = self
        next.enabled = false
        next.activityName = nil
        next.monitorCleanup = MonitorCleanupJournal(activityName: name)
        return next
    }
}

enum MonitorTransaction {
    enum Failure: Error { case invalidStart, oldRegistrationStillPresent }

    // Independent of the settings JSON. Removing an existing permit does not
    // require writing a new copy of the settings, and missing means inactive.
    // This is our generation check, not Apple's Family Controls authorization.
    private static func permitURL(for lock: URL) -> URL {
        lock.deletingLastPathComponent().appendingPathComponent("guard-monitor.permit")
    }

    // Access the permit only using the existing cross-process lock.
    private static func hasPermit(lock: URL, activity: String) throws -> Bool {
        do {
            return try Data(contentsOf: permitURL(for: lock)) == Data(activity.utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return false
        }
    }

    private static func removePermit(lock: URL) throws {
        let path = permitURL(for: lock).path
        guard unlink(path) == 0 else {
            let code = errno
            if code == ENOENT { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    static func prepareStart<State: MonitorState>(
        lock: URL, configuration: State, activity: String, save: (State) throws -> Void
    ) throws {
        guard configuration.allowsCallback(for: activity) else { throw Failure.invalidStart }
        try MonitorLock.withLock(at: lock) {
            try save(configuration)
            try Data(activity.utf8).write(to: permitURL(for: lock), options: .atomic)
        }
    }

    static func permitsActivity(lock: URL, activity: String) throws -> Bool {
        try MonitorLock.withLock(at: lock) { try hasPermit(lock: lock, activity: activity) }
    }

    // Use the same lock for callbacks, staged invalidation and shield mutations.
    static func callback<State: MonitorState>(
        lock: URL, activity: String, load: () throws -> State, apply: (State) -> Void
    ) throws {
        try MonitorLock.withLock(at: lock) {
            let current = try load()
            guard current.allowsCallback(for: activity),
                  try hasPermit(lock: lock, activity: activity) else { return }
            apply(current)
        }
    }

    // Invalidate callbacks before clearing the shield. If the JSON write fails
    // after permit removal, the old JSON cannot authorize a deferred callback.
    // If removal fails instead, a successfully staged journal still blocks it.
    static func cleanup<State: MonitorState>(
        lock: URL,
        configuration: State,
        activity: String?,
        save: (State) throws -> Void,
        clearShield: () -> Void,
        stopAndCheck: (String) -> Bool
    ) throws -> State {
        let staged = configuration.stagingCleanup(for: activity)
        do {
            try MonitorLock.withLock(at: lock) {
                let permitRemoved: Bool
                do {
                    try removePermit(lock: lock)
                    permitRemoved = true
                } catch {
                    permitRemoved = false
                }

                do {
                    try save(staged)
                } catch {
                    // Never clear and then admit old callbacks if neither guard changed.
                    if permitRemoved { clearShield() }
                    throw error
                }
                clearShield()
            }
        } catch {
            // Never wait on DeviceActivity while holding the callback's lock.
            if let activity { _ = stopAndCheck(activity) }
            throw error
        }

        if let activity, !stopAndCheck(activity) { throw Failure.oldRegistrationStillPresent }

        var finished = staged
        finished.monitorCleanup = nil
        try MonitorLock.withLock(at: lock) { try save(finished) }
        return finished
    }
}
