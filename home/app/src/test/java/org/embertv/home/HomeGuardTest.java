package org.embertv.home;

import static org.junit.Assert.assertEquals;

import org.junit.Test;

public class HomeGuardTest {
    static final String HOME = "com.amazon.tv.launcher.ui.HomeActivity_vNext";

    @Test public void launcherHomeShowsEmberHome() {
        assertEquals(HomeGuard.Action.SHOW_HOME, new HomeGuard().onWindow(HomeGuard.LAUNCHER, HOME, 10_000));
    }

    @Test public void otherLauncherScreensLeftAlone() {
        HomeGuard g = new HomeGuard();
        assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, "com.amazon.tv.launcher.ui.QuickMenuActivity", 10_000));
        assertEquals(HomeGuard.Action.NONE, g.onWindow("com.amazon.ftv.profilepicker", "com.amazon.ftv.profilepicker.ProfilePickerActivity", 11_000));
    }

    @Test public void otherAppsLeftAlone() {
        assertEquals(HomeGuard.Action.NONE, new HomeGuard().onWindow("org.example.plex", "org.example.plex.Main", 10_000));
    }

    @Test public void ourOwnWindowIgnored() {
        assertEquals(HomeGuard.Action.NONE, new HomeGuard().onWindow("org.embertv.home", "org.embertv.home.HomeActivity", 10_000));
    }

    @Test public void nullsAreIgnored() {
        assertEquals(HomeGuard.Action.NONE, new HomeGuard().onWindow(null, null, 10_000));
    }

    @Test public void ratelimitsAndStandsDown() {
        HomeGuard g = new HomeGuard();
        assertEquals(HomeGuard.Action.SHOW_HOME, g.onWindow(HomeGuard.LAUNCHER, HOME, 10_000));
        assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, HOME, 10_200));  // < 1 s
        long t = 11_000;
        for (int i = 0; i < 4; i++, t += 1_500) assertEquals(HomeGuard.Action.SHOW_HOME, g.onWindow(HomeGuard.LAUNCHER, HOME, t));
        // 5 accepted within 10 s: stand down, even 2 s later
        assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, HOME, t + 2_000));
        g.userPressedHome();
        assertEquals(HomeGuard.Action.SHOW_HOME, g.onWindow(HomeGuard.LAUNCHER, HOME, t + 3_000));
    }

    /** If Home never reaches the service, a stand-down mustn't last forever. */
    @Test public void standDownLiftsAfterAQuietMinute() {
        HomeGuard g = new HomeGuard();
        long t = 10_000;
        for (int i = 0; i < 5; i++, t += 1_500) g.onWindow(HomeGuard.LAUNCHER, HOME, t);
        assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, HOME, t));       // stood down
        assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, HOME, t + 30_000));
        assertEquals(HomeGuard.Action.SHOW_HOME, g.onWindow(HomeGuard.LAUNCHER, HOME, t + 61_000));
    }

    /** The service binds after Amazon's home is already showing at boot. */
    @Test public void showsHomeWhenStartedSoonAfterBoot() {
        assertEquals(HomeGuard.Action.SHOW_HOME, new HomeGuard().onServiceStarted(90_000));
    }

    /** Turned on by hand later: don't pull the user out of what they're doing. */
    @Test public void doesNothingWhenStartedLongAfterBoot() {
        assertEquals(HomeGuard.Action.NONE, new HomeGuard().onServiceStarted(20 * 60_000));
    }

    @Test public void homeKeyShowsUnlessRateLimited() {
        HomeGuard g = new HomeGuard();
        assertEquals(HomeGuard.Action.SHOW_HOME, g.onHomeKey(5_000));
        assertEquals(HomeGuard.Action.NONE, g.onHomeKey(5_300));
    }

    /** The Switch profile tile hands over to Amazon's home: no takeover for a while. */
    @Test public void pausedDoesNotTakeOver() {
        HomeGuard g = new HomeGuard();
        HomeGuard.pause(30_000, 10_000);
        try {
            assertEquals(HomeGuard.Action.NONE, g.onWindow(HomeGuard.LAUNCHER, HOME, 20_000));
            assertEquals(HomeGuard.Action.NONE, g.onServiceStarted(20_000));
            assertEquals(HomeGuard.Action.SHOW_HOME, g.onWindow(HomeGuard.LAUNCHER, HOME, 41_000));
        } finally {
            HomeGuard.pause(0, 0);
        }
    }
}
