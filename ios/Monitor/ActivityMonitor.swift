import DeviceActivity
import ManagedSettings

final class ActivityMonitor: DeviceActivityMonitor {
    private let store = ManagedSettingsStore(named: GuardConstants.storeName)

    private func withCurrentActivity(_ activity: DeviceActivityName, apply: (GuardConfiguration) -> Void) {
        // A callback can be delivered late. Validate and mutate under the same
        // App Group lock as invalidation; a pre-stop snapshot is not sufficient.
        try? MonitorTransaction.callback(
            lock: ConfigurationStore.monitorLockURL(),
            activity: activity.rawValue, load: ConfigurationStore.load, apply: apply)
    }

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        withCurrentActivity(activity) { _ in store.clearAllSettings() }
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard event.rawValue == GuardConstants.eventName else { return }
        withCurrentActivity(activity) { configuration in
            let selection = configuration.selection
            store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
            store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
            store.shield.applicationCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens, except: [])
            store.shield.webDomainCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens, except: [])
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        withCurrentActivity(activity) { _ in store.clearAllSettings() }
    }
}
