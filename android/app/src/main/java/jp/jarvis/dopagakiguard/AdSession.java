package jp.jarvis.dopagakiguard;

import java.time.LocalDate;
import java.time.Period;

/**
 * An in-memory eligibility gate for one foreground user session.
 *
 * All methods must run on the UI thread. Tokens invalidate asynchronous consent,
 * SDK initialization and ad-load callbacks when the session changes. No birthday,
 * consent string, account, selected app or usage history is retained here.
 */
public final class AdSession {
    public enum Audience { UNKNOWN, PROTECTED, ADULT, SHARED }

    private long generation;
    private boolean foreground;
    private Audience audience = Audience.UNKNOWN;
    private boolean consentReady;

    /** Every return to the foreground needs a new current-user determination. */
    public long beginForeground() {
        foreground = true;
        audience = Audience.UNKNOWN;
        consentReady = false;
        return ++generation;
    }

    /** Invalidates every pending callback, including already loaded ad callbacks. */
    public void pause() {
        foreground = false;
        audience = Audience.UNKNOWN;
        consentReady = false;
        ++generation;
    }

    public long select(Audience selected) {
        if (selected == null) {
            throw new IllegalArgumentException("Audience is required");
        }
        audience = selected;
        consentReady = false;
        return ++generation;
    }

    /** Used before opening privacy options or otherwise re-evaluating consent. */
    public long invalidateConsent() {
        consentReady = false;
        return ++generation;
    }

    /** An old response must never authorize or revoke a different user's session. */
    public boolean resolveConsent(long token, boolean allowed) {
        if (isCurrent(token) && audience == Audience.ADULT) {
            consentReady = allowed;
        }
        return canLoad(token);
    }

    public boolean isCurrent(long token) {
        return foreground && generation == token;
    }

    public boolean canLoad(long token) {
        return isCurrent(token) && audience == Audience.ADULT && consentReady;
    }

    public Audience audience() {
        return audience;
    }

    public long generation() {
        return generation;
    }

    public boolean isForeground() {
        return foreground;
    }

    /**
     * Eighteen is this app's conservative ad-eligibility policy, not a universal
     * Google requirement or legal age. Full calendar years are used; for a
     * February 29 birthday, March 1 is the boundary in a non-leap year.
     * The caller must discard the raw birthday immediately after this call.
     */
    public static Audience classify(LocalDate birth, LocalDate today) {
        if (birth == null || today == null || birth.isAfter(today)) {
            throw new IllegalArgumentException("A valid past or current date is required");
        }
        return Period.between(birth, today).getYears() >= 18
                ? Audience.ADULT : Audience.PROTECTED;
    }
}
