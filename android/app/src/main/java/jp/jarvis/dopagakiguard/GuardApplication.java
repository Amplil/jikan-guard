package jp.jarvis.dopagakiguard;

import android.app.Application;
import android.content.Context;

/** Installs conservative request flags before ContentProvider.onCreate(). */
public final class GuardApplication extends Application {
    @Override protected void attachBaseContext(Context base) {
        super.attachBaseContext(base);
        // No-op in SDK-free builds. This is not an SDK/network shutdown switch.
        HomeBanner.configureBeforeProviders();
    }
}
