"""Source-layout checks only. This does not compile or execute Swift."""
from pathlib import Path
import unittest
ROOT = Path(__file__).resolve().parents[1]

class SourceChecks(unittest.TestCase):
    def test_files(self):
        for name in ['project.yml', 'README.md', 'App/JikanGuardApp.swift',
                     'App/GuardModel.swift', 'Shared/GuardConfiguration.swift',
                     'Monitor/ActivityMonitor.swift']:
            self.assertTrue((ROOT/name).is_file(), name)
    def test_scoped_store(self):
        for name in ['App/GuardModel.swift', 'Monitor/ActivityMonitor.swift']:
            text = (ROOT/name).read_text()
            self.assertIn('ManagedSettingsStore(named: GuardConstants.storeName)', text)
            self.assertNotIn('ManagedSettingsStore()', text)
    def test_no_empty_monitoring(self):
        text = (ROOT/'App/GuardModel.swift').read_text()
        self.assertLess(text.index('configuration.hasSelection'), text.index('center.startMonitoring'))
        self.assertLess(text.index('ConfigurationStore.save(next)'), text.index('center.startMonitoring'))
    def test_threshold_directly_applies_system_shield(self):
        model = (ROOT/'App/GuardModel.swift').read_text(encoding='utf-8')
        monitor = (ROOT/'Monitor/ActivityMonitor.swift').read_text(encoding='utf-8')
        self.assertIn('threshold: DateComponents(minute: next.minutes)', model)
        body = monitor.split('override func eventDidReachThreshold', 1)[1].split('override func intervalDidEnd', 1)[0]
        for property in ['applications', 'webDomains', 'applicationCategories', 'webDomainCategories']:
            self.assertIn('store.shield.' + property + ' =', body)
        self.assertNotIn('UNUserNotificationCenter', body)
        self.assertIn('withCurrentActivity(activity)', body)
    def test_old_callback_guard(self):
        text = (ROOT/'Monitor/ActivityMonitor.swift').read_text()
        self.assertIn('MonitorTransaction.callback(', text)
        self.assertIn('activity: activity.rawValue', text)
        gate = (ROOT/'Shared/MonitorTransaction.swift').read_text()
        self.assertIn('monitorCleanup == nil && enabled && activityName == name', gate)
        self.assertLess(gate.index('guard current.allowsCallback'), gate.index('apply(current)'))
    def test_matching_capabilities(self):
        text = (ROOT/'project.yml').read_text()
        self.assertEqual(text.count('com.apple.developer.family-controls: true'), 2)
        self.assertEqual(text.count("com.apple.security.application-groups: ['$(GUARD_APP_GROUP)']"), 2)
        self.assertIn('com.apple.deviceactivity.monitor-extension', text)
        self.assertIn("iOS: '16.0'", text)
    def test_accessible_privacy_and_support(self):
        view = (ROOT/'App/JikanGuardApp.swift').read_text(encoding='utf-8')
        localization = (ROOT/'Shared/GuardL10n.swift').read_text(encoding='utf-8')
        self.assertIn('Link("privacy.policy", destination: privacyPolicyURL)', view)
        self.assertIn('Link("support.contact", destination: GuardL10n.supportURL', view)
        links = view.split("These links remain accessible", 1)[1].split('Section("limit.section")', 1)[0]
        self.assertNotIn('.disabled(', links)
        self.assertNotIn('if model', links)
        self.assertIn('https://github.com/Amplil/jikan-guard/blob/main/ios/', localization)
        self.assertIn('https://www.autosystems.tech', localization)

    def test_default(self):
        self.assertIn('var minutes = 30', (ROOT/'Shared/GuardConfiguration.swift').read_text())

# Display branding must not rename internal targets or bundle identifiers.
    def test_confirmed_display_brand(self):
        project = (ROOT/'project.yml').read_text()
        view = (ROOT/'App/JikanGuardApp.swift').read_text()
        self.assertIn('GUARD_DISPLAY_NAME: ドパガキガード', project)
        self.assertIn('as? String ?? "ドパガキガード"', view)
        self.assertIn('name: JikanGuard', project)

    def test_registered_ios_identifiers_and_unsigned_default_team(self):
        project = (ROOT/'project.yml').read_text()
        self.assertEqual(project.count('GUARD_APP_GROUP: group.jp.jarvis.dopagakiguard\n'), 1)
        self.assertEqual(project.count('GuardAppGroup: $(GUARD_APP_GROUP)'), 2)
        app = project.split('  JikanGuard:\n', 1)[1].split('  GuardMonitor:\n', 1)[0]
        extension = project.split('  GuardMonitor:\n', 1)[1].split('schemes:', 1)[0]
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER: jp.jarvis.dopagakiguard\n', app)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER: jp.jarvis.dopagakiguard.monitor\n', extension)
        self.assertIn('- target: GuardMonitor\n        embed: true', app)
        for target in (app, extension):
            self.assertIn("com.apple.security.application-groups: ['$(GUARD_APP_GROUP)']", target)
            self.assertIn('com.apple.developer.family-controls: true', target)
        self.assertIn("DEVELOPMENT_TEAM: ''", project)
        self.assertNotIn('com.example.jikanguard', project)

if __name__ == '__main__':
    unittest.main()
