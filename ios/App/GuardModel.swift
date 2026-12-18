import Foundation
import Combine
import FamilyControls
import DeviceActivity
import ManagedSettings

@MainActor
final class GuardModel: ObservableObject {
    @Published private(set) var configuration = GuardConfiguration()
    @Published private(set) var authorization: UsageAuthorization = .undetermined
    @Published private(set) var isRequestingAuthorization = false
    @Published private(set) var message = ""
    @Published private(set) var storageUnavailable = false
    @Published private(set) var pendingCleanup: Cleanup?

    private let center = DeviceActivityCenter()
    private let store = ManagedSettingsStore(named: GuardConstants.storeName)

    enum CleanupReason { case stopped, revoked, missingRegistration, registrationFailed, resumed }
    struct Cleanup {
        let configuration: GuardConfiguration
        let activityName: String?
        let reason: CleanupReason
    }

    var authorized: Bool { authorization == .approved }
    var isRegistered: Bool { authorized && configuration.enabled && !needsRecovery && !isRequestingAuthorization }
    var needsRecovery: Bool { storageUnavailable || pendingCleanup != nil }
    var canEditMinutes: Bool { !configuration.enabled && !needsRecovery }
    var canChoose: Bool { canEditMinutes && authorized && !isRequestingAuthorization }
    var canStop: Bool { configuration.enabled && !needsRecovery }
    var canStart: Bool {
        PermissionRecovery.canStart(
            authorization: authorization, hasSelection: configuration.hasSelection,
            minutes: configuration.minutes, isRegistered: configuration.enabled,
            hasUnresolvedRecovery: needsRecovery || isRequestingAuthorization)
    }

    init() {
        loadConfiguration()
        let hadPendingCleanup = pendingCleanup != nil
        refreshAuthorization()
        // If authorization reconciliation didn't already handle it, finish the journal now.
        if hadPendingCleanup, let cleanup = pendingCleanup, cleanup.reason == .resumed {
            applyCleanup(cleanup)
        }
    }

    private func loadConfiguration() {
        do {
            configuration = try ConfigurationStore.load()
            storageUnavailable = false
            if let journal = configuration.monitorCleanup {
                pendingCleanup = Cleanup(configuration: configuration, activityName: journal.activityName, reason: .resumed)
                message = GuardL10n.text("recovery.cleanup.pending")
            } else {
                pendingCleanup = nil
                message = ""
            }
        } catch {
            storageUnavailable = true
            message = GuardL10n.text("configuration.load.failed")
        }
    }

    private func currentAuthorization() -> UsageAuthorization {
        let status = AuthorizationCenter.shared.authorizationStatus
        if status == .notDetermined { return .undetermined }
        if status == .denied { return .denied }
        if status == .approved { return .approved }
        return .unknown
    }

    func refreshAuthorization() {
        // An OS sheet can trigger scenePhase.active before its async result settles.
        guard !isRequestingAuthorization else { return }
        reconcileAuthorization()
    }

    private func reconcileAuthorization(reauthorizedFromUnverifiedState: Bool = false) {
        let previous = authorization
        authorization = currentAuthorization()
        let invalidatesSelection = PermissionRecovery.invalidatesSelection(
            previous: previous, current: authorization,
            hasSavedSelectionOrMonitor: configuration.enabled || configuration.hasSelection,
            reauthorizedFromUnverifiedState: reauthorizedFromUnverifiedState)
        // If a local write failed, don't allow a later retry to restore now-invalid tokens.
        if invalidatesSelection, let cleanup = pendingCleanup {
            var next = cleanup.configuration
            next.selection = FamilyActivitySelection()
            next.requiresReselection = true
            applyCleanup(Cleanup(configuration: next, activityName: cleanup.activityName, reason: .revoked))
            return
        }
        guard !needsRecovery else { return }

        if invalidatesSelection {
            var next = configuration
            next.selection = FamilyActivitySelection()
            next.requiresReselection = true
            finishRegistration(next: next, activityName: configuration.activityName, reason: .revoked)
        } else if configuration.enabled {
            recheckMonitorRegistration()
        } else if authorized, previous != .approved {
            message = ""
        }
    }

    private func recheckMonitorRegistration() {
        let name = configuration.activityName
        do {
            let permitIsCurrent = try name.map {
                try MonitorTransaction.permitsActivity(lock: ConfigurationStore.monitorLockURL(), activity: $0)
            } ?? false
            // Missing permit includes an interrupted stop or a registration from
            // a pre-permit build. Retire it; don't silently authorize it anew.
            if !permitIsCurrent || (authorized && !center.activities.contains(where: { $0.rawValue == name })) {
                finishRegistration(next: configuration, activityName: name, reason: .missingRegistration)
            }
        } catch {
            storageUnavailable = true
            message = GuardL10n.text("configuration.load.failed")
        }
    }

    func authorize() async {
        guard !isRequestingAuthorization, !authorized, !needsRecovery else { return }
        let needsFreshSelection = configuration.enabled || configuration.hasSelection
        isRequestingAuthorization = true
        defer { isRequestingAuthorization = false }
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            reconcileAuthorization(reauthorizedFromUnverifiedState: needsFreshSelection)
            if !authorized && !needsRecovery {
                message = GuardL10n.text("permission.not.confirmed")
            }
        } catch {
            reconcileAuthorization()
            guard !needsRecovery else { return }
            message = Self.authorizationMessage(error)
        }
    }

    private static func authorizationMessage(_ error: Error) -> String {
        guard let error = error as? FamilyControlsError else {
            return GuardL10n.text("permission.retry.guidance")
        }
        switch error {
        case .authorizationCanceled:
            return GuardL10n.text("permission.canceled")
        case .authenticationMethodUnavailable:
            return GuardL10n.text("permission.passcode.needed")
        case .invalidAccountType:
            return GuardL10n.text("permission.account.check")
        case .restricted, .authorizationConflict:
            return GuardL10n.text("permission.restricted")
        case .networkError:
            return GuardL10n.text("permission.network.error")
        default:
            return GuardL10n.text("permission.generic.error")
        }
    }

    func setMinutes(_ minutes: Int) {
        guard canEditMinutes, (1...1440).contains(minutes) else { return }
        var next = configuration
        next.minutes = minutes
        do {
            try ConfigurationStore.save(next)
            configuration = next
            message = ""
        } catch {
            message = GuardL10n.text("configuration.limit.save.failed")
        }
    }

    func setSelection(_ selection: FamilyActivitySelection) {
        guard canChoose else { return }
        configuration.selection = selection
    }

    func start() {
        refreshAuthorization()
        guard canStart else {
            if message.isEmpty { message = GuardL10n.text("monitor.start.requirements") }
            return
        }
        let previous = configuration
        var next = previous
        let activity = DeviceActivityName("daily-guard-\(UUID().uuidString)")
        next.activityName = activity.rawValue
        next.enabled = true
        next.requiresReselection = nil
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
            repeats: true)
        let event = DeviceActivityEvent(applications: next.selection.applicationTokens,
                                        categories: next.selection.categoryTokens,
                                        webDomains: next.selection.webDomainTokens,
                                        threshold: DateComponents(minute: next.minutes))
        do {
            // Persist both the configuration and permit before iOS can invoke the extension.
            try MonitorTransaction.prepareStart(
                lock: ConfigurationStore.monitorLockURL(), configuration: next,
                activity: activity.rawValue, save: ConfigurationStore.saveWhileLocked)
        } catch {
            finishRegistration(next: previous, activityName: activity.rawValue, reason: .registrationFailed)
            if !needsRecovery { message = GuardL10n.text("monitor.save.failed") }
            return
        }
        do {
            try center.startMonitoring(activity, during: schedule,
                                       events: [DeviceActivityEvent.Name(GuardConstants.eventName): event])
            configuration = next
            message = GuardL10n.text("monitor.registration.succeeded")
        } catch {
            finishRegistration(next: previous, activityName: activity.rawValue, reason: .registrationFailed)
        }
    }

    func stop() {
        guard canStop else { return }
        finishRegistration(next: configuration, activityName: configuration.activityName, reason: .stopped)
        if !needsRecovery { refreshAuthorization() }
    }

    func retryRecovery() {
        if let cleanup = pendingCleanup {
            applyCleanup(cleanup)
        } else if storageUnavailable {
            loadConfiguration()
            // Recheck authorization before resuming a cleanup recovered from disk.
            refreshAuthorization()
            if let cleanup = pendingCleanup, cleanup.reason == .resumed { applyCleanup(cleanup) }
        }
        if !needsRecovery { refreshAuthorization() }
    }

    private func finishRegistration(next: GuardConfiguration, activityName: String?, reason: CleanupReason) {
        let disabled = next.stagingCleanup(for: activityName)
        applyCleanup(Cleanup(configuration: disabled, activityName: activityName, reason: reason))
    }

    private func applyCleanup(_ cleanup: Cleanup) {
        configuration = cleanup.configuration.stagingCleanup(for: cleanup.activityName)
        pendingCleanup = cleanup // Block new starts until both phases succeed.
        var stopAttempted = false
        do {
            configuration = try MonitorTransaction.cleanup(
                lock: ConfigurationStore.monitorLockURL(),
                configuration: configuration, activity: cleanup.activityName,
                save: ConfigurationStore.saveWhileLocked,
                clearShield: { self.store.clearAllSettings() },
                stopAndCheck: { name in
                    stopAttempted = true
                    return self.stopRegistration(named: name)
                })
        } catch {
            // The container lookup can fail before the transaction begins.
            if !stopAttempted, let name = cleanup.activityName { _ = stopRegistration(named: name) }
            message = GuardL10n.text("recovery.cleanup.pending")
            return
        }
        pendingCleanup = nil
        switch cleanup.reason {
        case .revoked: message = GuardL10n.text("permission.revoked.result")
        case .stopped: message = GuardL10n.text("monitor.stopped")
        case .missingRegistration: message = GuardL10n.text("monitor.registration.missing")
        case .registrationFailed: message = GuardL10n.text("monitor.registration.failed")
        case .resumed: message = GuardL10n.text("recovery.cleanup.finished")
        }
    }

    private func stopRegistration(named name: String) -> Bool {
        let activity = DeviceActivityName(name)
        center.stopMonitoring([activity])
        return !center.activities.contains(activity)
    }
}
