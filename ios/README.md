# ドパガキガード iOS source prototype

Native SwiftUI source for iOS 16+. The internal target is JikanGuard. The user-confirmed display name is ドパガキガード (all katakana), configured with `GUARD_DISPLAY_NAME` in `project.yml`. The internal target names are independent of the registered iOS bundle identifiers.

## Implemented source

- Individual Family Controls authorization and the system activity picker.
- One combined daily budget across selected apps, categories and web domains, default 30 minutes.
- Daily Device Activity registration and an embedded monitor extension that applies the system shield at the threshold.
- A private named Managed Settings store; stopping only clears this app's named store.
- App Group configuration written atomically before registration. Each registration has a fresh generation name so callbacks from older registrations are ignored.
- Empty selection cannot register an event (Apple otherwise interprets an empty event as all activity).
- Explicit stop confirmation, Japanese UI, and selection/limit edits disabled while registered.

This is NOT the Chrome extension ported verbatim: Screen Time activity is not per-video playback measurement. No Chrome sync, real-time remaining-time report, background audio/video guarantees, or anti-tampering claims. The person can stop the guard or revoke individual authorization.

## Build on a Mac

1. The required iOS deployment target is 16.0 or newer. The registered identifiers in `project.yml` are `jp.jarvis.dopagakiguard` (app), `jp.jarvis.dopagakiguard.monitor` (extension), and `group.jp.jarvis.dopagakiguard` (shared group).
2. Run `sh ios/Tests/build_unsigned_simulator.sh` from the repository root on a Mac with Xcode and XcodeGen. The script regenerates the project in an isolated temporary directory, builds for Simulator with signing disabled, and checks the generated entitlement declarations, the app and embedded extension identifiers, and the shared group in the built Info.plists. This does NOT check distribution signing or change any Apple Developer settings.
3. To open the project in Xcode, run `xcodegen generate` in `ios/`, open `JikanGuard.xcodeproj`, and select the `JikanGuard` scheme. Simulator builds with the registered Bundle ID have different app storage from the earlier placeholder-ID build.
4. For a separately authorized signed build, select the AutoSystems team on both targets. The checked-in Team ID stays empty. Compare the App Group and Family Controls entitlement in each signed target and corresponding provisioning profile. A team-level approval label or unsigned Simulator build is not evidence that both distribution profiles include the capability.
5. On a provisioned iPhone, allow Screen Time access, select an app, choose one minute, start, and exercise the threshold and stop/revocation cases below. No key generation, certificate management, portal changes, or App Store/TestFlight upload are part of the unsigned build check.

Manual alternative: create an iOS SwiftUI app target `JikanGuard` and a Device Activity Monitor extension target `GuardMonitor`. Include `App/*.swift` only in the app, `Monitor/*.swift` only in the extension and `Shared/*.swift` in both. Copy the Info.plist keys, identifiers and capabilities from `project.yml`, including the extension principal class. Embed the extension in the app. Keep generated Swift template files out if they duplicate `@main` or the monitor class.

## Timing semantics and outstanding risks

The repeating interval is local 00:00:00 through 23:59:59. This is a daily schedule, NOT a guarantee of an immediate callback at midnight: OS/device use and scheduling control delivery. At interval start/end, the extension clears this app's shield. At threshold it applies the current matching configuration. Initial mid-day registration counts activity after registration, not prior usage. An explicit stop/restart resets the current monitoring event; this prototype cannot preserve today's remaining budget across reconfiguration.

The app and monitor extension serialize the generation check and shield writes with a stable App Group file lock, separate from the atomically replaced settings file. An extension callback needs both matching settings and an independent permit file for that generation. Stop removes this permit before attempting to write the cleanup journal and before clearing this app's named store. If permit removal alone fails, a successfully saved journal still blocks stale callbacks. It then stops only the named registration outside the lock and removes the journal after the old registration no longer appears. A relaunch retries a saved cleanup or retires the registration named by still-active settings without a matching permit. This also safely retires an older build’s active registration without silently re-enabling it. Selections and the limit are retained on ordinary stop; a fresh explicit start creates a new permit.

Storage/authorization failures must not be mistaken for active enforcement. UI says registration succeeded, not that enforcement was observed. A busy or unavailable lock or settings read causes the extension to skip rather than apply unverified changes; an existing shield may persist until cleanup succeeds or authorization is revoked. If both durable guards fail (for example the App Group is read-only), cleanup can only attempt the named OS stop, and reports recovery is required rather than clearing the shield and assuming completion. A busy lock may cause the app to skip a callback. Apple's public documentation describes delivery when the threshold is reached but does not promise a retry for skipped callbacks; redelivery and the resulting enforcement/day-boundary behavior are unverified. Existing shields can remain until cleanup is resumed, including after process exit before a successful clear. Sudden device power loss, filesystem durability, actual OS callback and daemon behavior while locked, and already-orphaned registrations from older builds are not validated. No live usage telemetry or token logging is included.

## Required device acceptance tests (all currently NOT RUN)

- Build, sign, install, launch, authorize, deny, cancel and revoke authorization.
- App-only, category-only, domain-only, mixed selection; empty selection rejected.
- Combined threshold across two selected apps, not a separate cap per app; default system shield appears and unselected apps remain unaffected.
- Repeat over the next daily interval; verify release and reapplication while idle/locked and on next use.
- Start mid-day, stop after shield, restart, kill/relaunch app, reboot, rapid configuration changes; confirm old callbacks cannot reapply an obsolete configuration.
- App Group unavailable/corrupt data and startMonitoring failure: visible error, no false registered status.
- Timezone/DST changes, Screen Time changes, picker/category behavior, website coverage and OS callback timing.
- Individual authorization revoked while active; reauthorization and recovery without stale shields.

## Static check (not a compiler)

`python3 Tests/validate_source.py` checks the expected file layout and selected configuration/safety invariants. Passing does not validate Swift types, APIs, signing, entitlements, schedules, or device behavior.

## Primary Apple references

- [Family Controls](https://developer.apple.com/documentation/familycontrols)
- [Individual authorization](https://developer.apple.com/documentation/familycontrols/authorizationcenter/requestauthorization(for:))
- [FamilyActivitySelection](https://developer.apple.com/documentation/familycontrols/familyactivityselection)
- [DeviceActivityEvent initializer and combined threshold](https://developer.apple.com/documentation/deviceactivity/deviceactivityevent/init(applications:categories:webdomains:threshold:))
- [DeviceActivityCenter](https://developer.apple.com/documentation/deviceactivity/deviceactivitycenter)
- [DeviceActivityMonitor](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor)
- [Shield category policy](https://developer.apple.com/documentation/managedsettings/shieldsettings/activitycategorypolicy)
- [Family Controls entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls)

## Permission setup and recovery checks

The first launch guides the person through Screen Time consent, target selection, and explicit start. The daily limit can be saved without authorization (unless a previous registration is unresolved). A cold launch reporting "not determined" does not erase persisted selections. Once lost permission is observed, or the person reauthorizes previously saved selections from an unverified state, the app retires the previous registration before asking for a fresh selection. Normal stop retains selections and the daily limit.

- Run \`sh Tests/test_monitor_transaction.sh\` to reproduce the old interleaving and verify file-lock, generation and crash-recovery behavior (including a late callback after the first settings save fails) using two processes and a simulated shield. This does not exercise Apple's Device Activity or Managed Settings services.
- Run \`sh Tests/test_permission_recovery.sh\` for the standalone Swift policy assertions and \`python3 Tests/validate_source.py\` for source/configuration checks. No fake authorization or permission-bypass path is included in the application or extension.
- In XcodeGen/Xcode, select \`JikanGuard\` and an iPhone Simulator. Check the first-run guide, editable limit, checked/disabled controls, absence of a generic launch error, and initial layout/icon. If the system presents an authorization error on Simulator, check that the app remains usable and shows a next step; do not count it as a device authorization result.
- On a provisioned iPhone, test **deny/cancel → return to setup → approve → select → 1-minute shield → stop → enable again → revoke in Settings while registered → return → reapprove → reselect → start**. Check that an unrelated app is unaffected, the original registration never reappears, and the duration survives. Include a fresh process launch with saved settings, ordinary stop retaining selections, day-boundary release, and stop close to a threshold callback. Scope: this app's named store only, not other Screen Time controls. Specifically test stop just before/after threshold, old interval-end near stop/restart, then a fresh process launch with a persisted pending cleanup. Verify both the registered activities and the visible shield; include device lock/reboot and time-zone/day boundaries.
- Exercise failed App Group load/save and failed monitoring registration on controlled device builds. The UI must not say registered or claim cleanup succeeded when the safe state could not be saved; retry restores a known state before allowing a new start. Simulator cannot verify real authorization, the extension's callbacks, enforcement, or distribution signing.

## App languages and regional testing

The app UI, permission/recovery messages, and home-screen display name have Japanese (development/fallback language) and English resources. English “Dopagaki Guard” is the in-app display-name translation, not a reserved App Store name. The shared strings live in `Shared/{ja,en}.lproj/Localizable.strings`; display names are in `App/{ja,en}.lproj/InfoPlist.strings`. For a new language, add both resources and extend the tests. Use the stable keys rather than copying UI text into Swift.

The app requests Screen Time access for the individual using the device. Nothing in this change adds or requires family membership, changes eligibility for the OS authorization flow, or changes monitoring. Apple controls the language of system-owned authorization, picker and shield interfaces. Number formatting follows the current locale; timing remains the existing local-time Device Activity schedule.

- Run `python3 Tests/validate_localization.py` for coverage, named/reorderable format arguments and build inputs. `sh Tests/test_localization.sh` exercises both languages' resources and the rendering path using Swift/Foundation.
- On Mac: regenerate with `xcodegen generate` before running the branch. In Xcode, use Scheme → Run → Options → App Language/Region. Use Japanese/Japan and English/United States, change region independently (e.g. English/United Kingdom), and use an unsupported device language with no other supported preferred language to verify Japanese fallback. Confirm `ja.lproj` and `en.lproj` in the built app and check the Home screen name with actual Simulator language preferences.
- On Simulator verify onboarding, cancel/deny, retry, disabled controls, and limit text (including 1 and 1,440 minutes). With the narrowest supported phone view and largest Dynamic Type size, check scrolling, line wrapping and action discoverability; with VoiceOver verify the heading, daily limit/value and adjustment, and action order. On a signed iPhone verify successful authorization, real picker, threshold shield, ordinary stop and revoke/reapprove/reselect.
- Other translations, RTL and pseudo-localizations, regional/date-boundary behavior, physical-device accessibility, App Store metadata/screenshots/privacy localizations, and storefront availability remain unverified or out of scope. Locale support is not worldwide availability.
