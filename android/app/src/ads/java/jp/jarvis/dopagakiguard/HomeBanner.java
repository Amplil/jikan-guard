package jp.jarvis.dopagakiguard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputFilter;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.view.inputmethod.EditorInfo;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.TextView;

import com.google.ads.mediation.admob.AdMobAdapter;
import com.google.android.gms.ads.AdListener;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.AdSize;
import com.google.android.gms.ads.AdView;
import com.google.android.gms.ads.AgeRestrictedTreatment;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.RequestConfiguration;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

/**
 * One home banner. No UsageStats, selected packages, limits, or usage preferences
 * enter this class. This implementation is compiled only in opted-in ad builds.
 */
public final class HomeBanner {
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final List<Runnable> INIT_WAITERS = new ArrayList<>();
    // Accessed on the main thread. The SDK itself remains process-wide once started.
    private static boolean sdkStarting;
    private static boolean sdkReady;
    // UMP stores consent process-wide. Serialize operations so an old request
    // cannot overwrite the SDK's state while a new user's request is running.
    private static long nextConsentOperation;
    private static long activeConsentOperation;

    private final Activity activity;
    private final AdSession session = new AdSession();
    private final LinearLayout controls;
    private final LinearLayout ageFields;
    private final LinearLayout footer;
    private final FrameLayout slot;
    private final TextView message;
    private final RadioGroup deviceUse;
    private final int singleUserId;
    private final int sharedUserId;
    private final EditText year;
    private final EditText month;
    private final EditText day;
    private final Button retry;
    private final Button privacy;
    private final Button changeUserButton;
    private ConsentInformation consent;
    private AdView banner;
    private boolean destroyed;
    private boolean consentBusy;
    private boolean privacyRequested;
    private boolean bannerFailed;
    private long pendingBannerToken = -1;

    private final ViewTreeObserver.OnGlobalLayoutListener layoutListener = this::updateBanner;
    private final ViewTreeObserver.OnWindowFocusChangeListener focusListener =
            hasFocus -> updateBanner();

    /**
     * Called from Application.attachBaseContext(), before provider onCreate().
     * These request flags are deliberately restrictive for every age.
     * This is NOT proof that the Legacy provider performs no early network work.
     */
    public static void configureBeforeProviders() {
        MobileAds.setRequestConfiguration(new RequestConfiguration.Builder()
                .setAgeRestrictedTreatment(AgeRestrictedTreatment.CHILD)
                .setMaxAdContentRating(RequestConfiguration.MAX_AD_CONTENT_RATING_G)
                .setPublisherPrivacyPersonalizationState(
                        RequestConfiguration.PublisherPrivacyPersonalizationState.DISABLED)
                .build());
    }

    public HomeBanner(Activity activity, LinearLayout content, LinearLayout bannerFooter) {
        this.activity = activity;
        footer = bannerFooter;
        footer.setGravity(Gravity.CENTER_HORIZONTAL);
        footer.setPadding(dp(8), dp(16), dp(8), dp(8));
        footer.setBackgroundColor(Color.WHITE);
        footer.setVisibility(View.GONE);
        footer.addView(text(BuildConfig.ADS_TEST_MODE ? "テスト広告" : "広告", 12));
        slot = new FrameLayout(activity);
        footer.addView(slot, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(50)));

        controls = new LinearLayout(activity);
        controls.setOrientation(LinearLayout.VERTICAL);
        controls.setPadding(0, dp(12), 0, dp(20));
        disableCapture(controls);
        content.addView(controls);
        controls.addView(text("利用者の確認", 18));
        message = text("", 14);
        controls.addView(message);

        ageFields = new LinearLayout(activity);
        ageFields.setOrientation(LinearLayout.VERTICAL);
        controls.addView(ageFields);
        ageFields.addView(text("この端末を今使う方について回答してください。生年月日は保存・送信せず、今回の表示に必要な区分だけを使います。回答しなくてもアプリの機能は使えます。", 14));
        deviceUse = new RadioGroup(activity);
        disableCapture(deviceUse);
        singleUserId = View.generateViewId();
        sharedUserId = View.generateViewId();
        addDeviceChoice(singleUserId, "この端末は自分だけが使う");
        addDeviceChoice(sharedUserId, "複数の人が使う・わからない");
        ageFields.addView(deviceUse);
        ageFields.addView(text("生年月日（西暦）", 14));
        LinearLayout dateRow = new LinearLayout(activity);
        dateRow.setOrientation(LinearLayout.HORIZONTAL);
        year = dateInput("年", 4);
        month = dateInput("月", 2);
        day = dateInput("日", 2);
        dateRow.addView(year, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 2));
        dateRow.addView(month, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        dateRow.addView(day, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        ageFields.addView(dateRow);
        deviceUse.setOnCheckedChangeListener((group, id) -> {
            boolean single = id == singleUserId;
            year.setEnabled(single);
            month.setEnabled(single);
            day.setEnabled(single);
            if (!single) clearBirthDate();
        });
        year.setEnabled(false);
        month.setEnabled(false);
        day.setEnabled(false);
        addButton(ageFields, "確認", this::confirmAudience);
        addButton(ageFields, "あとで", () -> selectAudience(AdSession.Audience.UNKNOWN));

        changeUserButton = addButton(controls, "利用者を確認し直す", this::changeUser);
        retry = addButton(controls, "広告の設定を再確認", this::refreshConsent);
        retry.setVisibility(View.GONE);
        privacy = addButton(controls, "広告のプライバシー設定", this::showPrivacyOptions);
        addButton(controls, "広告とデータの取り扱い", this::showDataInformation);
        controls.getViewTreeObserver().addOnGlobalLayoutListener(layoutListener);
        controls.getViewTreeObserver().addOnWindowFocusChangeListener(focusListener);
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }

    private TextView text(String value, int size) {
        TextView view = new TextView(activity);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(Color.rgb(32, 33, 57));
        view.setPadding(0, dp(4), 0, dp(4));
        return view;
    }

    private Button addButton(LinearLayout parent, String title, Runnable action) {
        Button button = new Button(activity);
        button.setText(title);
        parent.addView(button);
        button.setOnClickListener(v -> action.run());
        return button;
    }

    private void addDeviceChoice(int id, String label) {
        RadioButton button = new RadioButton(activity);
        button.setId(id);
        button.setText(label);
        disableCapture(button);
        deviceUse.addView(button);
    }

    private EditText dateInput(String label, int digits) {
        EditText input = new EditText(activity);
        input.setHint(label);
        input.setContentDescription("生年月日の" + label);
        input.setInputType(InputType.TYPE_CLASS_NUMBER);
        input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(digits)});
        input.setImeOptions(EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        disableCapture(input);
        return input;
    }

    private static void disableCapture(View view) {
        view.setSaveEnabled(false);
        view.setSaveFromParentEnabled(false);
        view.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        view.setImportantForContentCapture(View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS);
    }

    private void clearBirthDate() {
        year.setText("");
        month.setText("");
        day.setText("");
    }

    private void confirmAudience() {
        if (destroyed || !session.isForeground()) return;
        int choice = deviceUse.getCheckedRadioButtonId();
        if (choice == sharedUserId) {
            clearBirthDate();
            selectAudience(AdSession.Audience.SHARED);
            return;
        }
        if (choice != singleUserId) {
            message.setText("端末の使い方を選んでください。");
            return;
        }
        AdSession.Audience audience;
        try {
            LocalDate birth = LocalDate.of(Integer.parseInt(year.getText().toString()),
                    Integer.parseInt(month.getText().toString()),
                    Integer.parseInt(day.getText().toString()));
            audience = AdSession.classify(birth, LocalDate.now());
        } catch (DateTimeException | IllegalArgumentException error) {
            // No exception text or input is logged or retained.
            message.setText("生年月日を確認してください。");
            return;
        } finally {
            clearBirthDate();
        }
        selectAudience(audience);
    }

    private void selectAudience(AdSession.Audience audience) {
        clearBirthDate();
        session.select(audience);
        consentBusy = false;
        bannerFailed = false;
        pendingBannerToken = -1;
        destroyBanner();
        footer.setVisibility(View.GONE);
        ageFields.setVisibility(View.GONE);
        privacy.setEnabled(true);
        retry.setVisibility(View.GONE);
        message.setText("確認しました。引き続きアプリを使えます。");
        // No UMP request, explicit SDK initialize(), or ad request for these groups.
        if (audience == AdSession.Audience.ADULT) {
            refreshConsent();
        } else if (privacyRequested) {
            privacyRequested = false;
            message.setText("広告は表示していません。保存済みの同意は、回答した方が「広告のプライバシー設定」から見直せます。");
        }
    }

    private void changeUser() {
        if (destroyed || !session.isForeground()) return;
        selectAudience(AdSession.Audience.UNKNOWN);
        clearBirthDate();
        deviceUse.clearCheck();
        ageFields.setVisibility(View.VISIBLE);
        message.setText("今使う方について確認してください。");
    }

    private boolean current(long token) {
        return !destroyed && !activity.isFinishing() && !activity.isDestroyed()
                && session.isCurrent(token) && session.audience() == AdSession.Audience.ADULT;
    }

    private void refreshConsent() {
        if (destroyed || !session.isForeground()
                || session.audience() != AdSession.Audience.ADULT || consentBusy) return;
        long token = session.invalidateConsent();
        boolean manageOnly = privacyRequested;
        privacyRequested = false;
        consentBusy = true;
        bannerFailed = false;
        pendingBannerToken = -1;
        destroyBanner();
        footer.setVisibility(View.GONE);
        retry.setVisibility(View.GONE);
        privacy.setEnabled(false);
        message.setText("プライバシー設定を確認しています…");
        if (activeConsentOperation != 0) {
            consentBusy = false;
            privacyRequested = manageOnly;
            privacy.setEnabled(true);
            retry.setVisibility(View.VISIBLE);
            message.setText("前のプライバシー確認が完了するまで広告は表示しません。少し待ってから再確認してください。");
            return;
        }
        long operation = ++nextConsentOperation;
        activeConsentOperation = operation;
        consent = UserMessagingPlatform.getConsentInformation(activity);
        // This path is only for a verified adult. UMP's tag is separate from GMA.
        ConsentRequestParameters parameters = new ConsentRequestParameters.Builder()
                .setTagForUnderAgeOfConsent(false)
                .build();
        consent.requestConsentInfoUpdate(activity, parameters, () -> {
            if (!current(token)) {
                endConsentOperation(operation);
                return;
            }
            if (manageOnly) {
                endConsentOperation(operation);
                consentBusy = false;
                privacy.setEnabled(true);
                if (consent.getPrivacyOptionsRequirementStatus()
                        == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
                    showPrivacyOptions();
                } else {
                    message.setText("現在、Googleから変更用の同意画面は提供されていません。");
                    retry.setVisibility(View.VISIBLE);
                }
                return;
            }
            if (consent.getConsentStatus() != ConsentInformation.ConsentStatus.REQUIRED) {
                completeConsent(token, true, operation);
            } else if (!consent.isConsentFormAvailable()) {
                completeConsent(token, false, operation);
            } else {
                // Loading and showing must be separate: the user may change or
                // leave while the network is loading a form for this session.
                UserMessagingPlatform.loadConsentForm(activity, form -> {
                    if (!current(token)) {
                        endConsentOperation(operation);
                        return;
                    }
                    if (!activity.hasWindowFocus()) {
                        completeConsent(token, false, operation);
                        return;
                    }
                    changeUserButton.setEnabled(false);
                    form.show(activity, error -> completeConsent(token, error == null, operation));
                }, error -> completeConsent(token, false, operation));
            }
        }, error -> {
            if (current(token)) privacyRequested = manageOnly;
            completeConsent(token, false, operation);
        });
    }

    private static void endConsentOperation(long operation) {
        if (activeConsentOperation == operation) activeConsentOperation = 0;
    }

    private void completeConsent(long token, boolean succeeded, long operation) {
        endConsentOperation(operation);
        if (!current(token)) return;
        consentBusy = false;
        changeUserButton.setEnabled(true);
        privacy.setEnabled(true);
        updatePrivacyEntry();
        // Fail closed on update/form errors; do not fall back to a cached result.
        boolean permitted = succeeded && consent != null && consent.canRequestAds();
        session.resolveConsent(token, permitted);
        if (!permitted) {
            message.setText("広告は表示していません。アプリはそのまま使えます。");
            retry.setVisibility(View.VISIBLE);
            return;
        }
        message.setText("プライバシー設定を確認しました。");
        pendingBannerToken = token;
        initializeOnce(token);
    }

    private void updatePrivacyEntry() {
        // Keep the management entry available after restart/user changes. Its
        // form still needs a current-user check; it is not permission to load ads.
        privacy.setVisibility(View.VISIBLE);
        privacy.setEnabled(!consentBusy);
    }

    private void showPrivacyOptions() {
        if (destroyed || consentBusy || !session.isForeground()) return;
        if (session.audience() != AdSession.Audience.ADULT) {
            changeUser();
            privacyRequested = true;
            message.setText("保存済みの同意を見直す前に、今使う方について確認してください。確認中は広告を表示しません。");
            return;
        }
        if (consent == null || consent.getPrivacyOptionsRequirementStatus()
                == ConsentInformation.PrivacyOptionsRequirementStatus.UNKNOWN) {
            privacyRequested = true;
            refreshConsent();
            return;
        }
        if (consent.getPrivacyOptionsRequirementStatus()
                != ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) {
            message.setText("現在、Googleから変更用の同意画面は提供されていません。");
            retry.setVisibility(View.VISIBLE);
            return;
        }
        if (activeConsentOperation != 0) {
            message.setText("前のプライバシー確認が完了するまでお待ちください。");
            return;
        }
        long operation = ++nextConsentOperation;
        activeConsentOperation = operation;
        long token = session.invalidateConsent();
        consentBusy = true;
        bannerFailed = false;
        pendingBannerToken = -1;
        destroyBanner(); // Removing only the View leaves a previously loaded ad alive.
        footer.setVisibility(View.GONE);
        privacy.setEnabled(false);
        changeUserButton.setEnabled(false);
        retry.setVisibility(View.GONE);
        UserMessagingPlatform.showPrivacyOptionsForm(activity,
                error -> completeConsent(token, error == null, operation));
    }

    private void initializeOnce(long token) {
        if (!current(token) || !session.canLoad(token) || !consent.canRequestAds()) return;
        Runnable ready = () -> {
            if (!current(token) || !session.canLoad(token) || !consent.canRequestAds()) return;
            if (!sdkReady) {
                session.resolveConsent(token, false);
                message.setText("広告を準備できませんでした。アプリはそのまま使えます。");
                retry.setVisibility(View.VISIBLE);
                return;
            }
            updateBanner();
        };
        if (sdkReady) {
            ready.run();
            return;
        }
        INIT_WAITERS.add(ready);
        if (sdkStarting) return;
        sdkStarting = true;
        configureBeforeProviders();
        MobileAds.putPublisherFirstPartyIdEnabled(false);
        Context app = activity.getApplicationContext();
        // Keep the eligibility check and initialize() invocation in the same UI
        // event. A queued worker could start after a pause or user change.
        // The SDK's asynchronous work cannot be cancelled once it has started.
        try {
            MobileAds.initialize(app, status -> MAIN.post(() -> finishInitialization(true)));
        } catch (RuntimeException error) {
            finishInitialization(false);
        }
    }

    private static void finishInitialization(boolean successful) {
        sdkReady = successful;
        sdkStarting = false;
        List<Runnable> callbacks = new ArrayList<>(INIT_WAITERS);
        INIT_WAITERS.clear();
        for (Runnable callback : callbacks) callback.run();
    }

    private void updateBanner() {
        long token = pendingBannerToken;
        if (!current(token) || !session.canLoad(token) || consentBusy || bannerFailed
                || !sdkReady || consent == null || !consent.canRequestAds()
                || !activity.hasWindowFocus()) {
            destroyBanner();
            footer.setVisibility(View.GONE);
            return;
        }
        View root = (View) footer.getParent();
        int available = root.getWidth() - root.getPaddingLeft() - root.getPaddingRight()
                - footer.getPaddingLeft() - footer.getPaddingRight();
        if (available < dp(320)) {
            destroyBanner();
            footer.setVisibility(View.GONE);
            return;
        }
        footer.setVisibility(View.VISIBLE);
        if (banner != null) return;
        AdView next = new AdView(activity);
        banner = next;
        next.setAdSize(AdSize.BANNER);
        next.setAdUnitId(BuildConfig.ADMOB_BANNER_ID);
        next.setVisibility(View.INVISIBLE);
        slot.addView(next, new FrameLayout.LayoutParams(dp(320), dp(50), Gravity.CENTER));
        next.setAdListener(new AdListener() {
            @Override public void onAdLoaded() {
                if (banner != next || !current(token) || !session.canLoad(token)
                        || consentBusy || !consent.canRequestAds() || !activity.hasWindowFocus()) {
                    if (banner == next) {
                        destroyBanner();
                        footer.setVisibility(View.GONE);
                    }
                    return;
                }
                next.setVisibility(View.VISIBLE);
            }

            @Override public void onAdFailedToLoad(LoadAdError error) {
                if (banner != next || !current(token)) return;
                bannerFailed = true; // No app-controlled polling/retry storm.
                destroyBanner();
                footer.setVisibility(View.GONE);
                retry.setVisibility(View.VISIBLE);
            }
        });
        Bundle extras = new Bundle();
        extras.putString("npa", "1");
        // No custom targeting, package list, usage data, DOB, PPID, or location.
        next.loadAd(new AdRequest.Builder()
                .addNetworkExtrasBundle(AdMobAdapter.class, extras).build());
    }

    private void destroyBanner() {
        if (banner == null) return;
        AdView old = banner;
        banner = null;
        old.setAdListener(null);
        old.pause();
        slot.removeView(old);
        old.destroy();
    }

    public void onResume() {
        if (destroyed) return;
        session.beginForeground();
        consentBusy = false;
        privacyRequested = false;
        bannerFailed = false;
        pendingBannerToken = -1;
        destroyBanner();
        footer.setVisibility(View.GONE);
        clearBirthDate();
        deviceUse.clearCheck();
        ageFields.setVisibility(View.VISIBLE);
        privacy.setEnabled(true);
        changeUserButton.setEnabled(true);
        retry.setVisibility(View.GONE);
        message.setText("利用者を確認すると、表示を調整できます。");
    }

    public void onPause() {
        session.pause();
        consentBusy = false;
        pendingBannerToken = -1;
        clearBirthDate();
        destroyBanner();
        footer.setVisibility(View.GONE);
        privacy.setEnabled(true);
    }

    public void onDestroy() {
        onPause();
        destroyed = true;
        ViewTreeObserver observer = controls.getViewTreeObserver();
        if (observer.isAlive()) {
            observer.removeOnGlobalLayoutListener(layoutListener);
            observer.removeOnWindowFocusChangeListener(focusListener);
        }
    }

    private void showDataInformation() {
        new AlertDialog.Builder(activity).setTitle("広告とデータの取り扱い")
                .setMessage("利用時間、対象アプリ、設定した目安、生年月日は広告サービスに渡しません。\n\n"
                        + "広告配信と同意の確認にはGoogleのサービスを使い、IPアドレス、広告の操作、診断情報などが取り扱われます。"
                        + "このアプリは広告IDを取得する権限を要求せず、パーソナライズ広告を無効にする設定を使います。\n\n"
                        + "同意の選択はGoogleの仕組みで端末に保存される場合があります。"
                        + "必要な場合は「広告のプライバシー設定」から見直せます。")
                .setNegativeButton("閉じる", null)
                .setPositiveButton("Googleのプライバシーポリシー", (dialog, which) -> {
                    try {
                        activity.startActivity(new Intent(Intent.ACTION_VIEW,
                                Uri.parse("https://policies.google.com/privacy?hl=ja")));
                    } catch (ActivityNotFoundException ignored) {
                        message.setText("ブラウザから policies.google.com/privacy を確認できます。");
                    }
                }).show();
    }
}
