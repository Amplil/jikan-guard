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

    private var minutes: Binding<Int> {
        Binding(get: { model.configuration.minutes }, set: { model.setMinutes($0) })
    }

    private var selection: Binding<FamilyActivitySelection> {
        Binding(get: { model.configuration.selection }, set: { model.setSelection($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("ドパガキに待ったを")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !model.authorized {
                        Text("ドパガキガードをはじめる").font(.headline)
                        Text("スクリーンタイムを許可し、制限したいアプリと1日の上限を選びます。「この設定で開始」を押したあと、対象の合計利用時間が上限に達すると制限がかかります。選択と設定は端末内に保存します。")
                        if model.authorization == .denied {
                            Text("スクリーンタイムが許可されていません。必要ならiOSの設定で「スクリーンタイム」を開いて確認してください。")
                        } else if model.configuration.enabled {
                            Text("前の監視状態を確認するには、スクリーンタイムへのアクセスを確認してください。")
                        }
                        Button(model.isRequestingAuthorization ? "許可を確認中…" : "スクリーンタイムを許可する") {
                            Task { await model.authorize() }
                        }
                        .disabled(model.isRequestingAuthorization || model.needsRecovery)
                    } else {
                        Text("スクリーンタイム：許可済み")
                        Text("選んだアプリ・カテゴリ・Webサイトに、1日共通の利用上限を設定します。動画の再生時間だけを計測する機能ではありません。")
                    }
                }
                Section("共通の1日上限") {
                    Stepper("\(model.configuration.minutes) 分", value: minutes, in: 1...1440)
                        .disabled(!model.canEditMinutes)
                    Button("対象を選ぶ") { showPicker = true }
                        .disabled(!model.canChoose)
                    if model.configuration.requiresReselection == true && !model.configuration.hasSelection {
                        Text("前の選択は使えません。対象を選び直してください。").font(.footnote)
                    }
                    if model.authorized {
                        Text("アプリ \(model.configuration.selection.applicationTokens.count)・カテゴリ \(model.configuration.selection.categoryTokens.count)・Webサイト \(model.configuration.selection.webDomainTokens.count)")
                            .font(.footnote)
                    }
                }
                Section {
                    if model.isRegistered {
                        Text("監視登録済み（実際の制限はOSが適用）")
                    }
                    if model.needsRecovery {
                        Button("設定の復旧を再試行") { model.retryRecovery() }
                    } else if model.canStop {
                        Button("停止して制限を解除", role: .destructive) { confirmStop = true }
                    } else {
                        Button("この設定で開始") { model.start() }
                            .disabled(!model.canStart)
                    }
                    Text("端末の現地時刻の0時を起点とする毎日の枠を登録します。切り替えの実行時刻はOSに依存します。初回開始や再設定前の利用時間は含みません。停止・再開すると当日の計測も再開始します。")
                        .font(.footnote)
                }
                if !model.message.isEmpty { Section("状態") { Text(model.message) } }
                Section("試作版の制約") {
                    Text("本人の許可を使うため、停止や許可の取り消しを防ぐものではありません。残り時間のリアルタイム表示、Chromeとの同期、動画再生判定は未対応です。")
                }
            }
            .tint(Color(red: 0.365, green: 0.263, blue: 0.741))
            .navigationTitle(displayName)
            .navigationBarTitleDisplayMode(.inline)
            .familyActivityPicker(isPresented: $showPicker, selection: selection)
            .confirmationDialog("監視と制限を解除しますか？ 再開時は計測がやり直しになります。", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("停止して解除", role: .destructive) { model.stop() }
            }
            .onChange(of: scenePhase) { phase in if phase == .active { model.refreshAuthorization() } }
            .onChange(of: model.canChoose) { allowed in if !allowed { showPicker = false } }
        }
    }
}
