package org.embertv.home;

import java.util.ArrayDeque;
import java.util.Set;

/**
 * Decides when to bring Ember Home forward. Only Amazon's main home screen
 * is replaced; every other screen, including the launcher's own menus and
 * the profile picker, is left alone. To never fight Amazon's launcher in a
 * loop: at most one switch a second, and after five within ten seconds it
 * stands down until the user presses Home again.
 */
final class HomeGuard {
    static final String LAUNCHER = "com.amazon.tv.launcher";
    static final String OURS = "org.embertv.home";
    /** Amazon's main home screen; confirmed on the TV in Task 1/5. */
    static final Set<String> HOME_CLASSES = Set.of("com.amazon.tv.launcher.ui.HomeActivity_vNext");

    static final long MIN_GAP_MS = 1_000, WINDOW_MS = 10_000;
    /** A stand-down lifts by itself after this long, even without a Home press. */
    static final long STAND_DOWN_MS = 60_000;
    /** "Just booted": the service connecting this soon after boot means
     *  Amazon's home is already up and should be replaced. */
    static final long BOOT_WINDOW_MS = 180_000;
    static final int MAX_IN_WINDOW = 5;

    enum Action { SHOW_HOME, NONE }

    /** While a profile switch hands over to Amazon's home, nothing takes over.
     *  Static: the screen and the service share it (one process). */
    private static volatile long pausedUntil = Long.MIN_VALUE;

    static void pause(long forMillis, long nowMillis) { pausedUntil = nowMillis + forMillis; }

    private final ArrayDeque<Long> recent = new ArrayDeque<>();
    private long lastShown = Long.MIN_VALUE / 2;
    private boolean stoodDown;
    private long stoodDownAt;

    synchronized Action onWindow(String pkg, String cls, long nowMillis) {
        if (pkg == null || cls == null || !LAUNCHER.equals(pkg) || !HOME_CLASSES.contains(cls)) return Action.NONE;
        return tryShow(nowMillis);
    }

    synchronized Action onHomeKey(long nowMillis) {
        userPressedHome();
        return tryShow(nowMillis);
    }

    /** Called when the service connects; `sinceBootMillis` is time since boot. */
    synchronized Action onServiceStarted(long sinceBootMillis) {
        return sinceBootMillis < BOOT_WINDOW_MS ? tryShow(sinceBootMillis) : Action.NONE;
    }

    synchronized void userPressedHome() {
        // Lifts the stand-down; the one-second gap still applies.
        stoodDown = false;
        recent.clear();
    }

    private Action tryShow(long now) {
        if (now < pausedUntil) return Action.NONE;
        if (stoodDown && now - stoodDownAt >= STAND_DOWN_MS) {
            stoodDown = false;
            recent.clear();
        }
        if (stoodDown) return Action.NONE;
        if (now - lastShown < MIN_GAP_MS) return Action.NONE;
        while (!recent.isEmpty() && now - recent.peekFirst() > WINDOW_MS) recent.removeFirst();
        if (recent.size() >= MAX_IN_WINDOW) {
            stoodDown = true;
            stoodDownAt = now;
            return Action.NONE;
        }
        recent.addLast(now);
        lastShown = now;
        return Action.SHOW_HOME;
    }
}
