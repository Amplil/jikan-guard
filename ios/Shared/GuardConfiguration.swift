import Foundation
import FamilyControls
import ManagedSettings

// Replace in BOTH Info.plists and entitlements using project.yml before signing.
enum GuardConstants {
    static let storeName = ManagedSettingsStore.Name("daily-guard")
    static let eventName = "shared-budget"
    static var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey: "GuardAppGroup") as? String ?? ""
    }
}

struct GuardConfiguration: Codable, MonitorState {
    var selection = FamilyActivitySelection()
    var minutes = 30
    var activityName: String? = nil
    var enabled = false
    // Older configuration files omit this key; nil is the backward-compatible default.
    var requiresReselection: Bool? = nil
    var monitorCleanup: MonitorCleanupJournal? = nil
    var hasSelection: Bool {
        !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty || !selection.webDomainTokens.isEmpty
    }
}

enum ConfigurationError: LocalizedError {
    case sharedStorageUnavailable
    var errorDescription: String? { GuardL10n.text("configuration.storage.unavailable") }
}

enum ConfigurationStore {
    private static let fileName = "guard-configuration.json"
    private static func containerURL() throws -> URL {
        guard !GuardConstants.appGroup.isEmpty,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: GuardConstants.appGroup) else {
            throw ConfigurationError.sharedStorageUnavailable
        }
        return container
    }
    static func load() throws -> GuardConfiguration {
        let path = try containerURL().appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: path.path) else { return GuardConfiguration() }
        return try JSONDecoder().decode(GuardConfiguration.self, from: Data(contentsOf: path))
    }
    static func monitorLockURL() throws -> URL {
        try containerURL().appendingPathComponent("guard-monitor.lock")
    }

    static func save(_ configuration: GuardConfiguration) throws {
        try MonitorLock.withLock(at: monitorLockURL()) { try saveWhileLocked(configuration) }
    }

    // Use only within MonitorLock or MonitorTransaction. Do not lock recursively.
    static func saveWhileLocked(_ configuration: GuardConfiguration) throws {
        let path = try containerURL().appendingPathComponent(fileName)
        try JSONEncoder().encode(configuration).write(to: path, options: .atomic)
    }
}
