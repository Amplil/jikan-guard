"""Static tests for checked-in localization resources and user-facing keys."""
from pathlib import Path
import json
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
ENTRY = re.compile(r'^("(?:[^"\\]|\\.)+") = ("(?:[^"\\]|\\.)*");$')
SOURCES = ("App/JikanGuardApp.swift", "App/GuardModel.swift", "Shared/GuardConfiguration.swift")


def read_strings(name):
    entries = {}
    for line in (ROOT / name).read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("/*"):
            continue
        match = ENTRY.fullmatch(line)
        if match is None:
            raise AssertionError(f"{name}: {line!r}")
        key, value = map(json.loads, match.groups())
        assert key not in entries, (name, key)
        assert value.strip(), (name, key)
        entries[key] = value
    return entries


class LocalizationChecks(unittest.TestCase):
    def setUp(self):
        self.tables = {
            lang: read_strings(f"Shared/{lang}.lproj/Localizable.strings")
            for lang in ("ja", "en")
        }

    def test_key_coverage(self):
        source = "\n".join((ROOT / path).read_text() for path in SOURCES)
        used = set(re.findall(r'"([a-z]+(?:\.[a-z]+)+)"', source))
        for lang, table in self.tables.items():
            self.assertEqual(set(table), used, lang)
        self.assertEqual(len(used), 45)

    def test_no_unlocalized_japanese_copy_except_fallback_brand(self):
        for path in SOURCES:
            source = (ROOT / path).read_text().replace('"ドパガキガード"', '""')
            self.assertNotRegex(source, "[ぁ-んァ-ヶ一-龯]", path)

    def test_format_arguments(self):
        for lang, table in self.tables.items():
            self.assertEqual(table["limit.minutes"].count("%@"), 1, lang)
            self.assertEqual(sorted(re.findall(r'%[1-3]\$@', table["selection.counts"])),
                             ["%1$@", "%2$@", "%3$@"], lang)
            self.assertEqual(table["selection.counts"].count("%"), 3, lang)

    def test_build_resources_and_names(self):
        project = (ROOT / "project.yml").read_text()
        self.assertIn("developmentLanguage: ja", project)
        self.assertIn("sources: [App, Shared]", project)
        self.assertIn("sources: [Monitor, Shared]", project)
        self.assertEqual(read_strings("App/ja.lproj/InfoPlist.strings"),
                         {"CFBundleDisplayName": "ドパガキガード"})
        self.assertEqual(read_strings("App/en.lproj/InfoPlist.strings"),
                         {"CFBundleDisplayName": "Dopagaki Guard"})

    def test_japanese_copy_and_kept_critical_labels(self):
        self.assertEqual(self.tables["ja"]["onboarding.heading"], "ドパガキガードをはじめる")
        for table in self.tables.values():
            self.assertIn(table["monitor.start"], table["onboarding.instructions"])
            self.assertIn(table["recovery.retry"], table["recovery.cleanup.pending"])


if __name__ == "__main__":
    unittest.main()
