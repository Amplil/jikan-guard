// Pure decision rules shared by the app and the standalone Swift tests.
// These values describe observations; they do not grant or emulate OS access.
enum UsageAuthorization: Equatable {
    case undetermined, denied, approved, unknown
}

enum PermissionRecovery {
    static func invalidatesSelection(
        previous: UsageAuthorization,
        current: UsageAuthorization,
        hasSavedSelectionOrMonitor: Bool,
        reauthorizedFromUnverifiedState: Bool = false
    ) -> Bool {
        guard hasSavedSelectionOrMonitor else { return false }
        switch current {
        case .denied: return true
        case .undetermined: return previous == .approved
        case .approved: return reauthorizedFromUnverifiedState
        case .unknown: return false
        }
    }

    static func canStart(
        authorization: UsageAuthorization,
        hasSelection: Bool,
        minutes: Int,
        isRegistered: Bool,
        hasUnresolvedRecovery: Bool
    ) -> Bool {
        authorization == .approved && hasSelection && (1...1440).contains(minutes)
            && !isRegistered && !hasUnresolvedRecovery
    }
}
