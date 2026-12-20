package jp.jarvis.dopagakiguard;

import android.app.Activity;
import android.view.View;
import android.widget.LinearLayout;

/** Ad-free build implementation. Does not reference any advertising SDK. */
public final class HomeBanner {
    public HomeBanner(Activity activity, LinearLayout controls, LinearLayout bannerFooter) {
        bannerFooter.setVisibility(View.GONE);
    }
    public static void configureBeforeProviders() { }
    public void onResume() { }
    public void onPause() { }
    public void onDestroy() { }
}
