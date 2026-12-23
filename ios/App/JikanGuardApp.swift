import SwiftUI
import FamilyControls

@main
struct JikanGuardApp: App {
    var body: some Scene { WindowGroup { GuardView() } }
}

struct GuardView: View {
    @StateObject private var model = GuardModel()
    @State private var showPicker = false
    @State private var confirmStop = false
    @Environment(\.scenePhase) private var scenePhase

    private var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "ドパガキガード"
    }

    private var privacyPolicyURL: URL {
        GuardL10n.privacyPolicyURL(language: Bundle.main.preferredLocalizations.first)
    }

    private var minutes: Binding<Int> {
        Binding(get: { model.configuration.minutes }, set: { model.setMinutes($0) })
    }

    private var limitText: String {
        GuardL10n.numbers("limit.minutes", model.configuration.minutes)
    }

    private var selection: Binding<FamilyActivitySelection> {
        Binding(get: { model.configuration.selection }, set: { model.setSelection($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("app.tagline")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !model.authorized {
                        Text("onboarding.heading")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text("onboarding.instructions")
                        if model.authorization == .denied {
                            Text("permission.denied.guidance")
                        } else if model.configuration.enabled {
                            Text("permission.previous.guidance")
                        }
                        Button(model.isRequestingAuthorization ? GuardL10n.text("permission.requesting") : GuardL10n.text("permission.request")) {
                            Task { await model.authorize() }
                        }
                        .disabled(model.isRequestingAuthorization || model.needsRecovery)
                    } else {
                        Text("permission.approved")
                        Text("permission.approved.guidance")
                    }
                }
                // These links remain accessible without Screen Time permission or shared settings.
                Section {
                    Link("privacy.policy", destination: privacyPolicyURL)
                    Link("support.contact", destination: GuardL10n.supportURL(language: Bundle.main.preferredLocalizations.first))
                }
                Section("limit.section") {
                    Stepper(limitText, value: minutes, in: 1...1440)
                        .accessibilityLabel(GuardL10n.text("limit.accessibility.label"))
                        .accessibilityValue(limitText)
                        .disabled(!model.canEditMinutes)
                    Button("selection.choose") { showPicker = true }
                        .disabled(!model.canChoose)
                    if model.configuration.requiresReselection == true && !model.configuration.hasSelection {
                        Text("selection.required").font(.footnote)
                    }
                    if model.authorized {
                        Text(GuardL10n.numbers("selection.counts",
                                                  model.configuration.selection.applicationTokens.count,
                                                  model.configuration.selection.categoryTokens.count,
                                                  model.configuration.selection.webDomainTokens.count))
                            .font(.footnote)
                    }
                }
                Section {
                    if model.isRegistered {
                        Text("monitor.registered")
                    }
                    if model.needsRecovery {
                        Button("recovery.retry") { model.retryRecovery() }
                    } else if model.canStop {
                        Button("monitor.stop", role: .destructive) { confirmStop = true }
                    } else {
                        Button("monitor.start") { model.start() }
                            .disabled(!model.canStart)
                    }
                    Text("monitor.schedule")
                        .font(.footnote)
                }
                if !model.message.isEmpty { Section("status.section") { Text(model.message) } }
                Section("limitations.section") {
                    Text("limitations.body")
                }
            }
            .tint(Color(red: 0.365, green: 0.263, blue: 0.741))
            .navigationTitle(displayName)
            .navigationBarTitleDisplayMode(.inline)
            .familyActivityPicker(isPresented: $showPicker, selection: selection)
            .confirmationDialog("monitor.stop.confirmation", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("monitor.stop.confirm", role: .destructive) { model.stop() }
            }
            .onChange(of: scenePhase) { phase in if phase == .active { model.refreshAuthorization() } }
            .onChange(of: model.canChoose) { allowed in if !allowed { showPicker = false } }
        }
    }
}
