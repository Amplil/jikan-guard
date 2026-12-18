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
            let minutes = bundle.localizedString(forKey: "limit.minutes", value: nil, table: nil)
            let counts = bundle.localizedString(forKey: "selection.counts", value: nil, table: nil)
            for count in [1, 30, 1440] {
                precondition(GuardL10n.format(minutes, [count]).contains(count.formatted()))
            }
            let summary = GuardL10n.format(counts, [2, 5, 8])
            let expectedSummary = lang == "ja" ? "アプリ 2・カテゴリ 5・Webサイト 8" : "Apps: 2; Categories: 5; Websites: 8"
            precondition(summary == expectedSummary)
        }
        print("2 localization bundles; 10 text/format checks passed")
    }
}
