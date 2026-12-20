// Standalone tests: this file is not listed in either production target.
@main
struct PermissionRecoveryTests {
    static var assertions = 0

    static func check(_ actual: Bool, _ expected: Bool, _ label: String) {
        assertions += 1
        precondition(actual == expected, label)
    }

    static func main() {
        func invalidates(_ previous: UsageAuthorization, _ current: UsageAuthorization,
                         _ saved: Bool = true, _ explicitReauthorization: Bool = false) -> Bool {
            PermissionRecovery.invalidatesSelection(
                previous: previous, current: current, hasSavedSelectionOrMonitor: saved,
                reauthorizedFromUnverifiedState: explicitReauthorization)
        }
        check(invalidates(.undetermined, .undetermined), false, "cold start keeps selection")
        check(invalidates(.undetermined, .approved), false, "passively confirmed permission keeps selection")
        check(invalidates(.undetermined, .denied, false), false, "first refusal has nothing to clear")
        check(invalidates(.undetermined, .denied), true, "refusal with a prior selection invalidates it")
        check(invalidates(.approved, .denied), true, "revoked while active")
        check(invalidates(.approved, .undetermined), true, "losing known permission")
        check(invalidates(.approved, .approved), false, "normal foreground and stop retain selection")
        check(invalidates(.undetermined, .unknown), false, "new status is not proof of revocation")
        check(invalidates(.undetermined, .approved, true, true), true, "explicit recovery needs fresh selection")
        check(invalidates(.undetermined, .approved, false, true), false, "first approval keeps the chosen limit")

        func starts(_ auth: UsageAuthorization = .approved, _ selected: Bool = true,
                    _ minutes: Int = 30, _ registered: Bool = false,
                    _ recovery: Bool = false) -> Bool {
            PermissionRecovery.canStart(authorization: auth, hasSelection: selected, minutes: minutes,
                                        isRegistered: registered, hasUnresolvedRecovery: recovery)
        }
        check(starts(), true, "valid configuration")
        check(starts(.undetermined), false, "unverified access")
        check(starts(.unknown), false, "unknown OS status")
        check(starts(.denied), false, "denial")
        check(starts(.approved, false), false, "requires a fresh selection after removal")
        check(starts(.approved, true, 0), false, "zero limit")
        check(starts(.approved, true, 1), true, "minimum")
        check(starts(.approved, true, 1440), true, "maximum")
        check(starts(.approved, true, 1441), false, "too large")
        check(starts(.approved, true, 30, true), false, "no duplicate registration")
        check(starts(.approved, true, 30, false, true), false, "save/cleanup unresolved")
        print("PASS: \(assertions) permission/recovery assertions")
    }
}
