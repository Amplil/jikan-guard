# ドパガキガード Android 試作版

日本語のネイティブAndroidアプリ。Android 11以上。
**このフォルダーは試作用のソースです。APKは別配布。今回の広告変更を含むGradle統合ビルド・広告SDK実体・実機動作は未検証です。**

## 広告導入（2026-12-20）

通常のdebug / releaseは広告SDKを含めない構成です。明示的に有効化したビルドに、Google Mobile Ads Legacy 25.5.0 + UMP 4.0.0、年齢・共有端末確認、ホームの単一バナーを組み込みます。全年齢対象のまま、未回答・18歳未満・共有端末には広告要求を出しません。

実装方針、Google公式根拠、本番ID・管理画面設定・Provider等の未確認事項と検証手順は [ADVERTISING.md](ADVERTISING.md)、Androidプライバシーポリシー案は [PRIVACY.md](PRIVACY.md) を参照してください。

## できるように実装したこと
- ホーム画面から起動できるアプリを選び、全選択アプリ共通の1日30分（初期値）の目安を設定。
- 利用アクセスを本人がOS設定で許可してからUsageEventsを参照。未許可は「0分」と扱わない。
- 現在の端末タイムゾーンの0時からの時間を推定し、合計・残り・到達表示。選択変更は今日の履歴に遡って再計算。
- 複数アクティビティ／分割画面の同時利用は時間の和集合として集計し、重複加算しない。
- 画面表示中は10秒ごとに更新。任意の通知をONにするとJobSchedulerで15分以上の間隔で確認。1日1回まで。
- 設定とアプリ選択だけを端末内保存。利用履歴そのものは保存しない。バックアップ無効。通常の広告なしビルドはインターネット権限・広告・アカウント・外部送信なし。広告有効ビルドにはGoogleへの広告・同意関連の通信があるが、アプリが集計した利用時間・対象アプリ・目安設定を広告APIへ渡す処理はない。

## 制限（重要）
利用制限を開始すると上限に達した対象アプリを不透明な画面で覆い、タッチを遮断します。アプリ自体の強制終了ではなく、動画再生時間のみを計測する機能でもありません。
公開SDKで取得できるパッケージ名とアクティビティのクラス名で対応付けます。同一クラスの複数インスタンスは区別できません。OSのイベント欠落、記録の遅延、アクティビティや端末固有の動作によって過大／過小推定になり得ます。過去24時間の前日イベントで日付を跨ぐセッションを補いますが、記録がないケースは復元できません。
端末の時計・タイムゾーン変更で日付と計測範囲も変わります。改ざん防止機能ではありません。
定期確認は省電力・Doze・強制停止などで遅れたり停止します。即時の到達検知は保証しません。再起動後はアプリを開いて再登録してください。通知を拒否／無効にすると通知できません。
Accessibility、Device Admin、全パッケージ参照、正確なアラームは利用しません。利用制限に限り本人が許可したオーバーレイと明示的に開始・停止する前景サービスを使用します。

## ビルド
Googleの公式Android Studio / SDKと公式Gradleを用いること。以前の広告なしソースではSDK 35の公式公開APIスタブに対するJavaコンパイルの記録がありますが、今回追加したソースのAndroid API・広告SDKに対するコンパイル成功を示すものではありません。今回の変更に対するGradle/SDK全体を使ったAPK生成は未実施です。
構成は互換性を固定した AGP 8.10.1 / Gradle 8.11.1 / JDK 17 / compileSdk・targetSdk 36。最新であるという主張ではありません。
1. Android Studioでこのフォルダーを開く。SDK Platform 36、Build Tools 35.0.0、Gradle 8.11.1を公式配布元から準備。
2. ローカルSDKの場所をAndroid Studioで指定（`local.properties` は共有しない）。
3. Gradle 8.9がある環境で `gradle :app:assembleDebug :app:lintDebug` を実行。
4. 出力予定: `app/build/outputs/apk/debug/app-debug.apk`。
Gradle Wrapperのjarは同梱していません。必要なら公式Gradle 8.9で `gradle wrapper --gradle-version 8.11.1` を生成してください。
ストア公開、端末へのインストール、権限付与はこの成果物では実施していません。

## 実行済み検証
`./test.sh`（JDKのcompilerモジュール必要）: 純Javaの時間計算21条件と広告セッション74条件、PASS（2026-12-20）。
共有枠、同時利用の和集合、重複resume、関係ないpause、非選択アプリ、画面OFF、日跨ぎ、進行中セッション、未来イベント、残りゼロ、通知の日別重複抑止、東京0時、夏時間の日付境界を含む。
広告セッションの検証には18歳境界、閏日、未回答・共有・保護対象、同意失敗・撤回、背景復帰、古い応答の無効化を含みます。純JavaテストはGradle統合ビルド、UMPフォーム、広告SDK・Provider、通知動作、画面・通信検証の代わりにはなりません。

## 次の必須検証
- SDKビルドとLint、Android 11 / 13 / 15以降の許可・拒否画面、edge-to-edge。
- 実際のアプリ切替・分割画面・画面OFF・再起動・日付跨ぎ・利用権限撤回。
- 通知拒否、チャネルOFF、15分以上待機、省電力、同日のUIとジョブの同時チェック。
- 観測値とOSの実際の利用状況の比較。個人の履歴や画面を公開しない。

## 公式資料（2026-11-15参照）
- https://developer.android.com/reference/android/app/usage/UsageStatsManager
- https://developer.android.com/training/package-visibility/declaring
- https://developer.android.com/develop/ui/views/notifications/notification-permission
- https://developer.android.com/reference/android/app/job/JobInfo.Builder
- https://developer.android.com/guide/topics/large-screens/multi-window-mode-and-multi-resume
- https://developer.android.com/build/releases/agp-8-7-0-release-notes


## 使用状況データの初回設定・アクセス拒否の確認
1. Google Play経由のクリーンインストールで初回起動する。許可するまでは「利用時間の計測をはじめる」と手順が出て、目安や対象は保存できることを確認する。
2. 「Androidの使用状況設定を開く」で本アプリを選び、許可して戻る。案内が消え、選択状態に応じて集計されることを確認する。
3. 許可を撤回して戻ると再び設定手順が出る。Androidが拒否画面を表示する端末では、ダイアログを閉じてアプリへ戻り、「アクセスを拒否されました」と出るときからアプリ情報・公式ヘルプを開けることを確認する。
4. 未確認の配布元、管理対象端末、設定項目がない端末では保護を強制解除しない。同じAPKのサイドロードで起きる警告とPlay版の挙動は別に記録する。

OSの制限をアプリが変更する処理はありません。Google公式案内: https://support.google.com/android/answer/12623953?hl=ja

## 画面遮断の検証（2026-12-26）
- Android設定で使用状況アクセスと他アプリの上に表示を許可し、対象を選択して「利用制限を開始」を押す。
- 利用中の対象アプリが上限に達したときに、アプリ本体を開き直さなくても画面を覆う。750ms間隔を目標に確認するが、OSのイベント遅延により即時性と正確性は保証できない。
- ホーム、Android設定、ロック画面及び対象外のアプリには表示しない。ホームに戻る、制限を停止、権限解除、日付が変わる、対象から除外する場合も確認する。
- Android 14以降では specialUse の前景サービスを使用。Play Console の前景サービス用途申告、プライバシーポリシーと掲載内容の更新、実機の動画・画面遮断確認が公開前に必要。
- https://developer.android.com/develop/background-work/services/fgs/service-types
## Android 0.2.0 — audio/video limit behavior

The explicit foreground usage-limiting service associates audio focus with the actual visible opaque limit overlay. It requests Android `AUDIOFOCUS_GAIN` only on active media while a selected, over-budget app is in the foreground, releases it on home/lock/unblock/stop/revocation, and rate-limits renewals after permanent loss. No global volume mutation, recording, microphone permission, media-notification access, Accessibility service, or new data collection. Android 12+ enforces fading for qualifying focus holders; cooperative players pause on permanent loss on earlier versions as well. Apps not participating in Android audio focus, speech-content exceptions, and playback outside the visible-overlay context may not stop; this is not a guaranteed kill switch for arbitrary applications. See https://developer.android.com/media/optimize/audio-focus.

### Verification (2026-12-27 JST)

- Official Android SDK 35, AGP 8.7.3 and Gradle 8.9: audio-gate Java tests (plus 29 budget and 74 ad-session assertions), debug build and lint completed.
- Separate offline Android 15 fixture (H.264 video + generated AAC 523 Hz tone) with a standard `AUDIOFOCUS_GAIN` player. The user-enabled foreground service was started through the app; cap 4 minutes preserving earlier local fixture usage. At 00:11:27.816 the fixture opened, its video and sound played continuously; at 00:12:08.417 it received permanent focus loss without reopening. At 00:12:09.158 playback was false, music-active false, and position fixed at 2159 ms. The overlay belonged to `jp.jarvis.dopagakiguard` with SYSTEM_ALERT_WINDOW. Returning Home released the guard's audio focus at 00:12:50.061. No notification permission, real external video or phone was involved.
- Deliberate noncompliant player test: after its permanent focus loss the platform applied a fade-to-zero (VolumeShaper) but subsequently faded it back in while playback continued. This establishes a real limitation, not proof of unconditional audio muting. The app does not globally change media volume or gain new notification/Accessibility privileges. Physical YouTube/PiP and iOS remain separately unverified.


Release policy: existing Play production version 0.1.0 (1) targets API 36, and Google Play requires mobile app updates to target API 36. The 0.2.0 upload candidate therefore keeps API 36, built with the matching official AGP 8.10.1 / Gradle 8.11.1. The earlier API 35 signed artifact was never uploaded. See https://support.google.com/googleplay/android-developer/answer/11926878.

Final API 36 build: official AGP 8.10.1 / Gradle 8.11.1, both debug and release lint 0 errors / 14 warnings, merged package jp.jarvis.dopagakiguard, version 0.2.0 (2), min 30, target 36, no new permissions. Upload-signed AAB SHA-256 9f25ad49f890e1f4ce691ec14b912209fe42ebe5eb2583a91931bf812bd3bcf5 (177643 bytes). Existing upload certificate verified. Release submission is a separate Play Console action.
