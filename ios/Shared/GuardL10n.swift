import Foundation

enum GuardL10n {
    static func text(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    // Fixed public pages only; SwiftUI Link opens them after an explicit user tap.
    static func privacyPolicyURL(language: String?) -> URL {
        let filename = language?.hasPrefix("en") == true ? "PRIVACY.en.md" : "PRIVACY.md"
        return URL(string: "https://github.com/Amplil/jikan-guard/blob/main/ios/" + filename)!
    }

    static func supportURL(language: String?) -> URL {
        let path = language?.hasPrefix("en") == true ? "/en/contact" : "/contact"
        return URL(string: "https://www.autosystems.tech" + path)!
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
