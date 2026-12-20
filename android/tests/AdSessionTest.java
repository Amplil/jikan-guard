import jp.jarvis.dopagakiguard.AdSession;
import jp.jarvis.dopagakiguard.AdSession.Audience;
import java.time.LocalDate;

/** Behavioral tests for the app's ad gate; these do not load any Android SDK. */
public final class AdSessionTest {
    private static int assertions;

    private static void check(boolean condition, String description) {
        assertions++;
        if (!condition) throw new AssertionError(description);
    }

    private static void rejects(Runnable action, String description) {
        assertions++;
        try {
            action.run();
        } catch (IllegalArgumentException expected) {
            return;
        }
        throw new AssertionError(description);
    }

    private static void ageBoundaries() {
        LocalDate today = LocalDate.of(2026, 12, 20);
        check(AdSession.classify(LocalDate.of(2008, 12, 20), today) == Audience.ADULT,
                "The eighteenth birthday is eligible under this app's policy");
        check(AdSession.classify(LocalDate.of(2008, 12, 21), today) == Audience.PROTECTED,
                "One day before the eighteenth birthday is protected");
        check(AdSession.classify(LocalDate.of(2008, 12, 19), today) == Audience.ADULT,
                "The day after the eighteenth birthday remains eligible");
        check(AdSession.classify(today, today) == Audience.PROTECTED,
                "A current-day birth cannot authorize an ad");
        check(AdSession.classify(LocalDate.of(1900, 1, 1), today) == Audience.ADULT,
                "Older adults are not inadvertently excluded");
        LocalDate leapBirthday = LocalDate.of(2008, 2, 29);
        check(AdSession.classify(leapBirthday, LocalDate.of(2026, 2, 28)) == Audience.PROTECTED,
                "A leap birthday uses the conservative March 1 boundary");
        check(AdSession.classify(leapBirthday, LocalDate.of(2026, 3, 1)) == Audience.ADULT,
                "A leap birthday is eligible on March 1 after eighteen full years");
        check(AdSession.classify(LocalDate.of(2006, 3, 1), LocalDate.of(2024, 2, 29))
                        == Audience.PROTECTED,
                "Leap day does not advance a March birthday");
        check(AdSession.classify(LocalDate.of(2006, 3, 1), LocalDate.of(2024, 3, 1))
                        == Audience.ADULT,
                "March birthday becomes eligible on the calendar date");
        rejects(() -> AdSession.classify(null, today), "Missing birth date is rejected");
        rejects(() -> AdSession.classify(today, null), "Missing comparison date is rejected");
        rejects(() -> AdSession.classify(today.plusDays(1), today), "Future date is rejected");
    }

    private static void protectedAudiences() {
        for (Audience audience : new Audience[] {
                Audience.UNKNOWN, Audience.PROTECTED, Audience.SHARED }) {
            AdSession session = new AdSession();
            long foreground = session.beginForeground();
            check(session.isCurrent(foreground), "Foreground begins with a current token");
            long selected = session.select(audience);
            check(!session.isCurrent(foreground), "Selection invalidates the prior generation");
            check(!session.resolveConsent(selected, true),
                    "An allowed UMP result cannot authorize " + audience);
            check(!session.canLoad(selected), "No ad may load for " + audience);
        }
    }

    private static void freshAdultAndFailure() {
        AdSession session = new AdSession();
        check(!session.isForeground(), "A fresh process begins outside a foreground session");
        check(session.audience() == Audience.UNKNOWN, "A fresh process has no remembered audience");
        check(!session.canLoad(session.generation()), "A fresh process cannot load an ad");
        session.beginForeground();
        long adult = session.select(Audience.ADULT);
        check(session.isCurrent(adult), "Adult selection has a valid current token");
        check(!session.canLoad(adult), "Adult selection alone is insufficient");
        check(!session.resolveConsent(adult, false), "Consent failure closes the gate");
        check(!session.canLoad(adult), "Consent failure cannot be bypassed by a later init callback");
        check(session.resolveConsent(adult, true), "A current allowed consent result opens the gate");
        check(session.canLoad(adult), "SDK initialization may proceed only in the allowed session");
        check(!session.resolveConsent(adult, false), "A current denied result removes authorization");
        check(!session.canLoad(adult), "A prior allow does not survive a current denial");
        Audience before = session.audience();
        long tokenBefore = session.generation();
        rejects(() -> session.select(null), "Null audience is rejected");
        check(session.audience() == before && session.generation() == tokenBefore,
                "An invalid selection leaves the prior state intact");
    }

    private static void backgroundAndRestart() {
        AdSession session = new AdSession();
        session.beginForeground();
        long old = session.select(Audience.ADULT);
        session.resolveConsent(old, true);
        session.pause();
        check(!session.isForeground(), "Pause marks the session as backgrounded");
        check(session.audience() == Audience.UNKNOWN, "Pause removes the current user's age category");
        check(!session.canLoad(old), "A loaded banner token is invalid after pause");
        check(!session.resolveConsent(old, true), "A delayed UMP callback after pause is ignored");
        long foreground = session.beginForeground();
        check(foreground != old, "A resumed session has a distinct generation");
        check(session.audience() == Audience.UNKNOWN, "Resume requires current-user determination");
        check(!session.canLoad(foreground), "Resume does not restore adult authorization");
        check(!session.resolveConsent(old, true), "An old init or UMP callback cannot revive an ad");
        long nextAdult = session.select(Audience.ADULT);
        check(!session.canLoad(nextAdult), "A returning adult still needs current UMP evaluation");
        session.resolveConsent(nextAdult, true);
        check(!session.resolveConsent(old, false), "A stale denied callback does not belong to the new session");
        check(session.canLoad(nextAdult), "A stale denial does not overwrite current allowed consent");
        long repeatedForeground = session.beginForeground();
        check(session.audience() == Audience.UNKNOWN && !session.canLoad(repeatedForeground),
                "Even an unexpected repeated foreground event resets eligibility");
        AdSession recreated = new AdSession();
        recreated.beginForeground();
        check(recreated.audience() == Audience.UNKNOWN && !recreated.canLoad(recreated.generation()),
                "Activity or process recreation has no persisted adult authorization");
    }

    private static void switchUsers() {
        for (Audience replacement : new Audience[] {
                Audience.PROTECTED, Audience.SHARED, Audience.UNKNOWN, Audience.ADULT }) {
            AdSession session = new AdSession();
            session.beginForeground();
            long oldAdult = session.select(Audience.ADULT);
            session.resolveConsent(oldAdult, true);
            long current = session.select(replacement);
            check(current != oldAdult, "User selection must always make a new generation");
            check(!session.canLoad(oldAdult), "The old adult's banner cannot survive a user switch");
            check(!session.resolveConsent(oldAdult, true), "An old adult's UMP result cannot authorize a new user");
            check(!session.canLoad(current), "User switching clears consent even for another adult");
        }
    }

    private static void privacyChanges() {
        AdSession session = new AdSession();
        session.beginForeground();
        long initial = session.select(Audience.ADULT);
        session.resolveConsent(initial, true);
        long privacy = session.invalidateConsent();
        check(session.isForeground() && session.audience() == Audience.ADULT,
                "Opening privacy options retains the current user without retaining permission");
        check(!session.canLoad(initial) && !session.canLoad(privacy),
                "The loaded banner and pending init token are invalid before opening the form");
        check(!session.resolveConsent(initial, true), "An old load callback cannot undo a privacy change");
        check(!session.resolveConsent(privacy, false), "A denied privacy result keeps the gate closed");
        long nextPrivacy = session.invalidateConsent();
        check(!session.resolveConsent(privacy, true), "A prior privacy form cannot authorize a later revision");
        check(session.resolveConsent(nextPrivacy, true), "Only the current privacy revision can reopen the gate");
        session.pause();
        long pausedPrivacy = session.invalidateConsent();
        check(!session.resolveConsent(pausedPrivacy, true), "Privacy invalidation cannot create a foreground session");
        check(!session.canLoad(nextPrivacy), "A late SDK initialization after privacy and pause is ignored");
    }

    public static void main(String[] args) {
        ageBoundaries();
        protectedAudiences();
        freshAdultAndFailure();
        backgroundAndRestart();
        switchUsers();
        privacyChanges();
        System.out.println("PASS " + assertions
                + " ad-session assertions (pure Java only, not Android/UMP/SDK device tests)");
    }
}
