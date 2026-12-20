# Android 広告実装・公開前確認

確認日: 2026年12月20日（日本時間）。この文書は実装方針と未完了の公開条件を記録するもので、Googleによる本実装の適合認証ではありません。

## 1. 確認できた前提

- 比較元の `main` は `f2d6735`。この時点の `app/build.gradle` と `app/src/main/AndroidManifest.xml` には広告SDKの依存・App ID設定がありませんでした。
- 12月20日08:31 JSTのAdMob通知は、アプリの広告配信に関する審査上の制限解除を知らせるものです。Androidコードの広告実装、Families対応、Google Playの審査、Data safety申告や同意メッセージの設定まで完了したことを意味しません。
- 通知から本番用の完全なAdMob App IDとバナー広告ユニットIDは確認できていません。publisher ID、番号の末尾、app-ads.txtの記述から推測していません。
- 以前のローカル広告草案そのものは今回取得できていません。単一バナー、Legacy＋UMP、同意確認、利用履歴との分離、テストIDでの検証という設計方針を参照して実装を作成しました。旧草案との行単位の差分ではありません。
- アプリの対象は5歳以下を含む全年齢のままです。今回の実装では、広告の表示対象を「今回の利用者が18歳以上で、端末を単独使用すると回答した場合」に限定します。18歳は本アプリの保守的な広告表示基準であり、Googleが全世界に一律指定する法的年齢ではありません。

## 2. ビルドごとの内容

| ビルド | 明示するGradleプロパティ | 広告SDK・UMP | IDと動作 |
| --- | --- | --- | --- |
| 既定debug / release | なし | パッケージしない | 広告なし。広告UI、SDK Provider、広告用権限・App IDも追加しない設計 |
| テストdebug | `enableTestAds=true` | Legacy 25.5.0 / UMP 4.0.0 | Google公式の固定バナーID。App IDは既定で公式サンプル、UMP設定検証時だけ確認済みApp IDを指定可 |
| 本番release | `enableProductionAds=true`、`adsReleaseReady=true`、完全な `admobAppId` と `admobBannerId` | Legacy 25.5.0 / UMP 4.0.0 | 指定した本番ID。公開前確認の完了が必要 |

`enableTestAds` はdebugにだけ、`enableProductionAds` はreleaseにだけ作用します。`src/noAds/java` と `src/ads/java` をビルド種類ごとに選択します。既定releaseにテスト広告が入る設定ではありません。

本番フラグがある場合、ID形式、同一publisher、Googleサンプルpublisherでないこと、`adsReleaseReady=true` を構成時に検査します。この検査はIDが実際に対象Androidアプリ・バナーに属することや管理画面の設定完了を保証しません。`adsReleaseReady` もチェックを自動実行するフラグではなく、担当者が確認記録を残してから指定するものです。

### 固定したSDK

```groovy
com.google.android.gms:play-services-ads:25.5.0
com.google.android.ump:user-messaging-platform:4.0.0
```

Legacyを採用し、Next Gen、追加のメディエーションアダプター、Firebase Analyticsは追加しません。

公式のFamilies自己認証一覧には `play-services-ads` 19.0.0以降が掲載されています。25.5.0はこの範囲内です。公開直前に一覧とSDK Indexの個別バージョン状態を再確認してください。[1][2]

2026年12月20日の公式リリースノートでは最新Legacyは25.6.0です。25.6.0はKotlin/Kotlin Gradle Plugin 2.3.0以上を要求し、25.5.0以降はminSdk24以上です。今回の既存構成はJava 17、minSdk30、compileSdk/targetSdk35で、まず25.5.0に固定しました。25.6.0を検証済みとはしていません。採用版の実物を使う依存解決・コンパイルは別途必要です。[3][4]

## 3. 実装した制御

### 利用者の確認

生年月日の年・月・日は空欄で開始し、特定の年齢を初期値にしません。端末の単独使用／共有・不明にも既定の選択を置きません。回答しなくても本来の利用時間の確認・設定・通知機能は使えます。

入力値からその場で区分だけを計算し、生の生年月日は入力欄から消去します。SharedPreferences、ファイル、ログ、広告要求、同意要求に生年月日を保存・送信するコードはありません。Viewの状態保存、親からの状態保存、Autofill、Content Captureを無効化し、IMEへ学習しない設定を要求しています。これらの設定でOS、キーボード、アクセシビリティ等あらゆる外部ソフトウェアの動作を制御できると保証するものではありません。

利用者区分はメモリ内だけに保持します。バックグラウンドへ移動すると区分と広告許可を破棄し、戻るたびに `UNKNOWN` から確認し直します。端末再起動、プロセス終了、Activity再作成で前の成人判定を復元しません。端末の時計変更や虚偽申告を防ぐ年齢認証システムではありません。

### 表示対象とSDK設定

| 利用者の状態 | アプリからのUMP要求 | 明示的な `MobileAds.initialize()` / 広告ロード | バナー |
| --- | --- | --- | --- |
| 未回答・あとで・不明 | 開始しない | 開始しない | なし |
| 18歳未満 | 開始しない | 開始しない | なし |
| 共有端末・単独使用が不明 | 開始しない | 開始しない | なし |
| 18歳以上・単独使用 | UMPを更新し必要なフォームを表示 | 更新・フォームが成功し、現在の `canRequestAds()` がtrueの場合のみ | ホームに最大1つ |

実際に出す広告は、成人の場合も次の制限を維持します。

- `AgeRestrictedTreatment.CHILD`
- `MAX_AD_CONTENT_RATING_G`
- `PublisherPrivacyPersonalizationState.DISABLED`
- 広告要求の `npa=1`
- 明示初期化前に `putPublisherFirstPartyIdEnabled(false)`

成人だけを通すUMP経路では `setTagForUnderAgeOfConsent(false)` を指定します。UMPの年齢タグと広告SDKの年齢設定は独立しています。UMPを子どもに呼び出す実装ではないため、UMP TFUA=falseを子どもに設定する経路は設けていません。将来、子どもにも広告を表示する場合は、UMP側のTFUA、各地域の同意要件、SDK送信内容を含めて再設計・再検証が必要です。[5][6]

### 同意・ライフサイクル

成人の現在セッションで `requestConsentInfoUpdate()` を行い、同意がREQUIREDならフォームの利用可否を確認して `loadConsentForm()` で読み込みます。読み込み後に利用者・世代・foreground・画面フォーカスを確認し、まだ同じ成人セッションなら `form.show()` を呼びます。その結果と `canRequestAds()` で広告可否を判断します。読み込み途中で利用者が変わった後にフォームを自動表示しないため、初回フォームの読み込みと表示を分けています。公式例ではエラー時に前回同意を使える場合もありますが、この実装では更新またはフォームのエラー時に広告を止め、明示的な再確認を待ちます。パーソナライズをしない設定だけで同意要件を満たしたとは扱いません。[6][7]

「広告のプライバシー設定」は再起動後や利用者変更後も見つけられる管理入口として残します。未回答なら現在の利用者を確認し、成人・単独使用であることを確認した後にだけUMPを更新します。実際の変更フォームはprivacy optionsがREQUIREDの場合に `showPrivacyOptionsForm()` で開き、提供されていないときはその旨を案内します。Googleのフォーム専用入口についての案内に加え、今回の実装では一般の設定確認入口を常設している点に注意してください。[6]

変更フォームを開く前に既存バナーを破棄し、フォーム完了後に再評価します。フォーム表示中およびprivacy optionsの要求中は利用者変更ボタンを無効にします。キャンセル・閉じる操作は「同意撤回」と同義とは限らず、UMPの結果と現在の可否を確認します。フォームエラー、許可不可、利用者変更、画面の一時停止では広告を復活させません。公開UMP APIで既に表示されたフォームを任意に閉じる処理は実装していないため、表示中の背景移動・復帰・利用者交代に対するフォーム自身の挙動は実機の公開条件に残します。

`AdSession` の世代番号により、以前の利用者・以前の同意設定・バックグラウンド移動前の非同期コールバックを無効化します。SDK初期化自体はプロセスで共有されます。一度初期化済みのSDKを年齢変更や同意撤回によって終了するAPIは使用していません。アプリの制御が止めるものと、SDK内部処理を分けて検証する必要があります。

UMPの更新・初回フォーム・変更フォームはプロセス全体で直列化します。古い操作が終わる前に利用者が変わっても、新しい操作を重ねず、再確認の案内を出します。世代チェックだけでなく、UMP自身の共有された同意状態が古い応答で更新される間の重複操作も避ける設計です。古い処理のコールバックが来なければ広告を停止したままにし、本来の機能は利用できます。

明示的な `MobileAds.initialize()` は、成人・同意・現在の世代を確認した同じUIイベント内で呼び出します。別スレッドへ遅延した呼び出しが利用者変更後に始まる経路を作りません。ただし開始済みのSDK内部の非同期処理は取り消せません。初期化時のUI応答性も実機確認します。

バナーは `AdSize.BANNER`（320×50dp）の1つのみです。ホームの操作部分から分離した「広告」表示付き領域に置きます。利用可能幅が320dp未満なら表示しません。画面フォーカスを失う、背景へ移る、同意設定を開く、利用者が変わる場合は、Viewを外すだけでなく `pause()` と `destroy()` を行います。読み込み失敗時は自動の再試行ループを作らず、広告領域を隠して再確認を待ちます。SDK／AdMob側の自動更新設定と実際の動作は実機確認の対象です。

### アプリの利用情報との分離

広告クラスへUsageStats、対象アプリの一覧・パッケージ名、利用時間、設定した目安、生年月日を渡しません。広告のカスタムターゲティング、PPID、位置情報の指定も追加しません。これはSDK自体の自動収集がゼロという意味ではありません。広告SDKのIP、広告操作、診断、識別情報等についてはAndroid用プライバシー草案と実物の挙動を合わせて確認します。[10]

## 4. ProviderとManifestの限界

広告SDKを含むビルドでは、SDKの `ContentProvider` が画面より前に起動する場合があります。`GuardApplication.attachBaseContext()` でCHILD・G・パーソナライズ無効の要求設定を先に適用しますが、これはネットワーク通信を停止する仕組みではありません。`MobileAds.setRequestConfiguration()` 自体もSDKへの呼び出しです。

Legacy SDKのProviderは削除していません。根拠なくProviderを除去してSDKの内部前提を変更せず、採用版のAAR・マージ結果・実機で起動時処理を確認します。`DELAY_APP_MEASUREMENT_INIT` を通信停止フラグとして採用していません。Google SDK担当は現行GMAがapp measurementを呼ばないと説明しており、旧フラグでSDK全体を止められるとはいえません。[13]

広告用Manifestでは `INTERNET`、`ACCESS_NETWORK_STATE`、App IDを追加し、次をマージ時に除去する指定をしています。

- `com.google.android.gms.permission.AD_ID`
- `android.permission.ACCESS_ADSERVICES_AD_ID`
- `android.permission.ACCESS_ADSERVICES_ATTRIBUTION`
- `android.permission.ACCESS_ADSERVICES_TOPICS`

**除去指定をソースに書いたことと、最終成果物から除去されたことは別です。** AD_ID除去だけで他の識別子、IP、SDK通信がすべてなくなることもありません。採用する正確な依存関係・AAR・最終APK/AABのManifestを確認します。[8][10]

背景ジョブだけでプロセスが起動した場合、年齢未回答の場合、成人の使用後に子どもへ交代した場合も観測対象です。未成年等に対する「UMPを明示要求しない／広告をロードしない」を、SDKのProviderや既に初期化済みSDKも含めた「通信しない」に読み替えないでください。

## 5. ビルドと検証手順

作業ディレクトリは `android`。既存構成に合わせてJDK17、Gradle8.9、AGP8.7.3、SDK Platform35を用います。Gradle Wrapperのjarは同梱されていません。SDK規約への同意や未承諾のライセンス受諾をこの手順が代行するものではありません。

純Javaの回帰検証:

```sh
./test.sh
```

`JAVA_CMD` または `JAVA_HOME` でJDKを指定できます。これは `Budget` と `AdSession` のJava動作テストです。Androidフレームワーク、Gradle、実際のGMA/UMP、Provider、バナー表示、実通信はテストしません。

既定の広告なしビルド:

```sh
gradle :app:assembleDebug :app:lintDebug :app:assembleRelease :app:lintRelease
gradle :app:dependencies --configuration debugRuntimeClasspath
gradle :app:dependencies --configuration releaseRuntimeClasspath
```

テスト広告を含むdebug:

```sh
gradle -PenableTestAds=true :app:assembleDebug :app:lintDebug
gradle -PenableTestAds=true :app:dependencies --configuration debugRuntimeClasspath
gradle -PenableTestAds=true :app:processDebugMainManifest
```

公式テストApp IDは `ca-app-pub-3940256099942544~3347511713`、固定バナーIDは `ca-app-pub-3940256099942544/6300978111` です。テストIDは開発用で、本番公開用ではありません。[11]

自分のAdMobアプリに設定したUMPメッセージは、GoogleサンプルApp IDだけでは確認できません。完全なApp IDを管理画面から確認した後は、次のdebugビルドでその設定を検証できます。バナー広告ユニットは常にGoogleのテストIDのままで、本番の広告ユニットIDはdebugに使いません。

```sh
gradle -PenableTestAds=true \
  -PadmobConsentTestAppId='<管理画面で確認したAndroid App ID>' \
  :app:assembleDebug :app:lintDebug
```

テスト用App IDのoverrideは `enableTestAds=true` の場合だけ指定でき、releaseには適用しません。Manifest監査には `--mode test --expected-app-id '<同じApp ID>'` を指定します。地域別フォームを確かめるためのUMP debug geography／test device設定は今回追加しておらず、EEA・米国州等の各条件の再現・検証は公開前に必要です。サンプルApp IDに同意メッセージが設定されておらずエラーになる場合も、広告を許可するために `canRequestAds()` を迂回しません。

本番release（公開条件を完了した後だけ実行）:

```sh
gradle -PenableProductionAds=true -PadsReleaseReady=true \
  -PadmobAppId='<AdMob管理画面で確認した完全なApp ID>' \
  -PadmobBannerId='<同じAndroidアプリの完全なバナー広告ユニットID>' \
  :app:bundleRelease :app:lintRelease
```

このコマンド例の山括弧内は実際のIDに置き換えます。署名の設定は別途必要です。現在の `versionCode` は1のままなので、既にPlayへ登録した版の更新時は使用済み値より大きい値に変更し、必要に応じて `versionName` を更新します。`adsReleaseReady` を指定してもバージョン、署名、ストア申告は変更されません。

現時点でこの作業環境には、広告依存の実物を使うAndroid SDK／Gradle統合ビルドの実行条件が揃っていません。APK/AAB生成、Lint、マージ後・最終Manifest検証、SDK実機通信の結果は未確認です。純Javaテストや独自スタブによる構文確認をこれらの代替結果として扱わないでください。

`scripts/check_ad_manifest.py` は、マージ後ManifestまたはAPK/AABから公式ツールでデコードしたXMLを監査する補助ツールです。実際のパスを指定し、`--mode noads` / `test` / `production` を選びます。詳細は `python3 ../scripts/check_ad_manifest.py --help` を参照してください。元のManifest overlayだけを入力して最終Manifestの検証済みとしないでください。通信検証やDEX内のSDK不存在の証明は行いません。

## 6. 実機QA表

各試験はOS、端末、ビルドモード、採用SDK版、アプリ版、操作、期待結果、実測結果を残します。まずGoogleテスト広告で行い、本番IDの確認時はAdMobのテスト端末／アプリ設定を使って無効トラフィックを避けます。[11]

| 試験 | 期待するアプリ動作 | 実機で追加確認すること |
| --- | --- | --- |
| 広告なしdebug/release | 広告UIもSDKもなし | 依存グラフ、AAR、最終Manifestに広告SDK・Provider・広告用権限が入らない |
| クリーン起動・年齢未回答・「あとで」 | UMP要求・明示初期化・広告ロードなし | UI前のProvider処理と通信、保存値、ログ |
| 5歳以下・18歳直前・未来日・無効日 | 保護対象／入力エラー、広告なし | 生DOBの状態保存・ログ・Autofill・バックアップ混入がない |
| 18歳の誕生日・うるう日・高齢者 | アプリの年齢基準どおり分類 | 端末日付変更時の挙動。法的年齢認証ではないこと |
| 共有・不明端末 | DOBを消去し広告なし | 過去の成人UMP保存値で広告が復活しない |
| 成人・単独・必要な同意完了 | CHILD＋G、非パーソナライズの単一バナー | 実要求の設定、AdMob側の広告内容、SDK自動収集 |
| UMP更新失敗・オフライン・フォームエラー | 既存広告を破棄し新規要求しない | 前回同意があってもエラー経路で広告を復活させない |
| フォームの拒否・閉じる・キャンセル | 現在のUMP結果に従う。エラー時は広告なし | 「拒否」と「閉じる」の区別、利用時間機能は継続 |
| privacy options・同意撤回 | 開く前に広告破棄、結果を再評価 | 自動更新が継続しない、可否変更が反映される |
| Home・画面OFF・電話・権限画面・ブラウザへ移動 | pauseで広告を破棄し判定をリセット | UMPフォームとActivityのpause/resumeの相互作用 |
| foreground復帰・利用者交代 | UNKNOWNに戻り確認し直す | 以前の成人広告・同意を自動復元しない |
| Activity再作成・強制終了・プロセス死・端末再起動 | UNKNOWNから開始 | 復元データにDOB・成人判定がない。背景ジョブ起動も確認 |
| 利用アクセス・通知権限の許可／拒否／撤回 | 本来の許可案内と集計を維持 | 広告操作が権限取得や利用時間機能を妨げない |
| 古いUMP・初期化・広告ロード完了が遅れて到着 | 世代が違えば表示しない | pause、利用者変更、同意変更との競合を再現 |
| 画面幅・分割画面・文字拡大 | 利用可能幅320dp未満なら非表示 | 320dp幅端末では余白分も考慮。操作領域との重なり・誤タップなし |
| 広告ロード失敗・通信復帰・再確認 | 広告を隠す、再試行ループなし | 広告SDK側自動更新とアプリ再確認による重複なし |
| メディエーションなし | 追加アダプターを同梱しない | 推移依存、AdMobの入札・第三者広告配信・メディエーション設定 |

## 7. 本番配信前に残っている作業

1. **正確な本番ID**をAdMob管理画面で確認する。Androidのpackage名、ストア紐付け、App ID、単一バナー広告ユニット、publisherの一致を記録する。通知の審査解除と現在のアプリ状態も照合する。
2. **同意メッセージ**を対象アプリに設定する。EEA・英国・スイスの欧州規制メッセージ、必要な米国州規制メッセージ、privacy options入口、採用広告パートナー、プライバシーポリシーURLを確認する。コード追加だけでは管理画面の設定は完了しない。[6][7][12]
3. **AdMobの広告ブロック設定**で最大コンテンツ評価G、子どもに不適切なカテゴリ、入札・第三者広告・メディエーション等の供給設定を確認する。CHILD＋GやSDKの自己認証だけで全広告内容の適切性を保証しない。追加アダプターは今回の範囲に含まない。[1][5][9]
4. **採用版のAAR・依存グラフ・マージ後Manifest・最終APK/AAB Manifest**を調べる。AD_ID等の除去、追加Provider・Service・Activity・権限、Next Gen／意図しないSDK混入を確認し、ビルド別に記録する。
5. **起動時と利用者変更時の実通信**を観測する。クリーン起動、年齢未回答、未成年、共有、成人同意前、同意後、同意撤回後、背景ジョブだけでの起動を含める。SDKのProvider、UMP、既に初期化済みSDKを含む。記録にはDOBや利用履歴等の個人情報を載せない。
6. **Google Playの申告**を配信するバイナリに合わせる。「広告を含む」、全年齢の対象、Families、Data safety、広告ID等を確認する。Android用プライバシーポリシーを実装・採用版・実測に合わせて確定し、公開URLを更新する。`android/PRIVACY.md` は草案であり、Web公開済みではない。[9][10]
7. **app-ads.txt**の開発者サイトURLとの対応、対象publisher行、HTTP応答、AdMobの確認状態を再確認する。以前のサイト変更や審査メールだけで現在の検証完了とは扱わない。
8. **バージョン・署名・実機QA**を完了し、リリース確認記録を残す。記録には採用SDK版と依存一覧、Manifest確認、実通信観測、同意／共有端末試験、未解決点を含める。その後にだけ `adsReleaseReady=true` を指定する。ビルド・ブランチ作成はPlay公開や実広告配信の承認ではない。

## 8. 公式資料

公式要件の要約と、本実装で保守的に追加した制限を混同しないための参照先です。公開時は現行版を再確認してください。

1. Families自己認証SDK一覧: https://support.google.com/googleplay/android-developer/answer/12955712
2. Google Play SDK Index: https://play.google.com/sdks/details/com-google-android-gms-play-services-ads
3. Legacyリリースノート: https://developers.google.com/admob/android/rel-notes
4. Legacy導入・初期化順: https://developers.google.com/admob/android/quick-start
5. AdMobでのFamilies対応: https://support.google.com/admob/answer/6223431 / 年齢制限: https://developers.google.com/admob/android/targeting / https://support.google.com/admob/answer/6219315
6. UMP導入・更新・広告可否・privacy options: https://developers.google.com/admob/android/privacy
7. UMPの子ども設定と欧州規制: https://developers.google.com/admob/android/privacy/gdpr / 広告配信モード: https://developers.google.com/admob/android/privacy/ad-serving-modes
8. AD_ID除去: https://developers.google.com/android/reference/com/google/android/gms/ads/identifier/AdvertisingIdClient.Info
9. Families本文: https://support.google.com/googleplay/android-developer/answer/9893335 / 中立年齢確認: https://support.google.com/googleplay/android-developer/answer/9867159
10. SDKのデータ開示: https://developers.google.com/admob/android/privacy/play-data-disclosure / Publisher first-party ID: https://developers.google.com/admob/android/privacy/strategies
11. テスト広告: https://developers.google.com/admob/android/test-ads / バナー: https://developers.google.com/admob/android/banner
12. UMP米国州規制メッセージ: https://developers.google.com/admob/android/privacy/us-iab-support
13. Google Mobile Ads SDK担当回答（旧measurementフラグの位置づけ）: https://groups.google.com/g/google-admob-ads-sdk/c/RfakfgkephI
