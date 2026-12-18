import Foundation

enum GuardL10n {
    static func text(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    // Format integers for the user's region; let translations reorder the values.
    static func numbers(_ key: String, _ values: Int...) -> String {
        format(text(key), values)
    }

    static func format(_ format: String, _ values: [Int]) -> String {
        let arguments: [CVarArg] = values.map { $0.formatted() }
        return String(format: format, locale: .current, arguments: arguments)
    }
}
