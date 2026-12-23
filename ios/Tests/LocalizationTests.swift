import Foundation

@main
struct LocalizationTests {
    static func main() {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        for lang in ["ja", "en"] {
            let path = root.appendingPathComponent("\(lang).lproj").path
            let bundle = Bundle(path: path)!
            let expected = lang == "ja" ? "ドパガキガードをはじめる" : "Get started with Dopagaki Guard"
            precondition(bundle.localizedString(forKey: "onboarding.heading", value: nil, table: nil) == expected)
            precondition(bundle.localizedString(forKey: "privacy.policy", value: nil, table: nil) == (lang == "ja" ? "プライバシーポリシー" : "Privacy policy"))
            precondition(bundle.localizedString(forKey: "support.contact", value: nil, table: nil) == (lang == "ja" ? "お問い合わせ" : "Contact support"))
            precondition(GuardL10n.privacyPolicyURL(language: lang).absoluteString == "https://github.com/Amplil/jikan-guard/blob/main/ios/" + (lang == "ja" ? "PRIVACY.md" : "PRIVACY.en.md"))
            precondition(GuardL10n.supportURL(language: lang).absoluteString == "https://www.autosystems.tech" + (lang == "ja" ? "/contact" : "/en/contact"))
            let minutes = bundle.localizedString(forKey: "limit.minutes", value: nil, table: nil)
            let counts = bundle.localizedString(forKey: "selection.counts", value: nil, table: nil)
            for count in [1, 30, 1440] {
                precondition(GuardL10n.format(minutes, [count]).contains(count.formatted()))
            }
            let summary = GuardL10n.format(counts, [2, 5, 8])
            let expectedSummary = lang == "ja" ? "アプリ 2・カテゴリ 5・Webサイト 8" : "Apps: 2; Categories: 5; Websites: 8"
            precondition(summary == expectedSummary)
        }
        print("2 localization bundles; 18 text/format/link checks passed")
    }
}
