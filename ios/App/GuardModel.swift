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

    enum CleanupReason { case stopped, revoked, missingRegistration, registrationFailed }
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
        refreshAuthorization()
    }

    private func loadConfiguration() {
        do {
            configuration = try ConfigurationStore.load()
            storageUnavailable = false
            message = ""
        } catch {
            storageUnavailable = true
            message = "共有設定を読み込めません。端末のロックを解除し、「設定の復旧を再試行」を押してください。"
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
        } else if authorized, configuration.enabled,
                  !center.activities.contains(where: { $0.rawValue == configuration.activityName }) {
            finishRegistration(next: configuration, activityName: configuration.activityName,
                               reason: .missingRegistration)
        } else if authorized, previous != .approved {
            message = ""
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
                message = "許可を確認できませんでした。スクリーンタイムの設定を確認してください。"
            }
        } catch {
            reconcileAuthorization()
            guard !needsRecovery else { return }
            message = Self.authorizationMessage(error)
        }
    }

    private static func authorizationMessage(_ error: Error) -> String {
        guard let error = error as? FamilyControlsError else {
            return "許可を確認できませんでした。スクリーンタイムの設定を確認して、もう一度お試しください。"
        }
        switch error {
        case .authorizationCanceled:
            return "設定を中断しました。使い始めるときに、もう一度許可できます。"
        case .authenticationMethodUnavailable:
            return "この端末にパスコードを設定してから、もう一度許可してください。"
        case .invalidAccountType:
            return "設定アプリでApple Accountへのサインイン状態を確認してください。"
        case .restricted, .authorizationConflict:
            return "端末の制限や、ほかのスクリーンタイム管理により許可できません。端末の設定を確認してください。"
        case .networkError:
            return "通信を確認してから、もう一度許可してください。"
        default:
            return "スクリーンタイムの許可を確認できませんでした。設定を確認して、もう一度お試しください。"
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
            message = "上限を保存できませんでした。変更前の設定を使います。"
        }
    }

    func setSelection(_ selection: FamilyActivitySelection) {
        guard canChoose else { return }
        configuration.selection = selection
    }

    func start() {
        refreshAuthorization()
        guard canStart else {
            if message.isEmpty { message = "利用許可、対象、1〜1440分の上限を確認してください。" }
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
            // The extension needs the current generation before registration can call it.
            try ConfigurationStore.save(next)
        } catch {
            message = "設定を保存できなかったため、監視を開始していません。もう一度お試しください。"
            return
        }
        do {
            try center.startMonitoring(activity, during: schedule,
                                       events: [DeviceActivityEvent.Name(GuardConstants.eventName): event])
            configuration = next
            message = "OSに監視を登録しました。選んだ対象の合計利用時間を制限します。"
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
        }
        if !needsRecovery { refreshAuthorization() }
    }

    private func finishRegistration(next: GuardConfiguration, activityName: String?, reason: CleanupReason) {
        var disabled = next
        disabled.enabled = false
        disabled.activityName = nil
        applyCleanup(Cleanup(configuration: disabled, activityName: activityName, reason: reason))
    }

    private func applyCleanup(_ cleanup: Cleanup) {
        configuration = cleanup.configuration // Never present a failed cleanup as monitoring.
        let saved: Bool
        do {
            // Invalidate this generation on disk before allowing the extension to see the stop.
            try ConfigurationStore.save(cleanup.configuration)
            saved = true
        } catch {
            saved = false
        }
        // Best effort even if saving failed. Never call stopMonitoring with an empty list.
        if let name = cleanup.activityName { center.stopMonitoring([DeviceActivityName(name)]) }
        store.clearAllSettings() // Only this app's named store.
        guard saved else {
            pendingCleanup = cleanup
            message = "停止または復旧の設定を保存できませんでした。制限解除を確認できていません。「設定の復旧を再試行」を押してください。"
            return
        }
        pendingCleanup = nil
        switch cleanup.reason {
        case .revoked: message = "前の監視を停止しました。許可したあと、対象を選び直してください。"
        case .stopped: message = "監視とこのアプリの制限を解除しました。"
        case .missingRegistration: message = "前の監視が見つかりません。設定を確認し、必要なら開始し直してください。"
        case .registrationFailed: message = "監視を開始できませんでした。設定を確認して、もう一度お試しください。"
        }
    }
}
