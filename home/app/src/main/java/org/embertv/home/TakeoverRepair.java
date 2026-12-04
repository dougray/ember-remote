package org.embertv.home;

import android.Manifest;
import android.content.ContentResolver;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.provider.Settings;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Objects;

/**
 * Puts the takeover back after a force stop. Android drops an app's
 * accessibility services from the enabled list when the app is force-stopped
 * (Settings > Apps, a cleaner app), and the takeover then stays off until it's
 * turned on again from the Mac. The service records that it's wanted while
 * it's bound and clears that when Android unbinds it normally (turned off on
 * purpose); a force stop kills the process first, so the record survives and
 * Ember Home's next start restores the service. Only our own service is ever
 * touched, and only with WRITE_SECURE_SETTINGS granted by the Mac installer.
 *
 * Idea from CleanYourTV's ServiceRepair (MIT, github.com/Gathin23/cleanyourtv):
 * a killed service is also marked crashed and never bound again until Android
 * sees it leave the list, hence add, remove, add.
 */
final class TakeoverRepair {
    private static final String PREFS = "takeover", WANTED = "wanted";
    private static final long PAUSE_MS = 1_000;

    private TakeoverRepair() {}

    /** The enabled-services values to write in order; empty when nothing needs doing. */
    static List<String> steps(String current, String ours, boolean wanted) {
        if (!wanted) return Collections.emptyList();
        List<String> others = new ArrayList<>();
        if (current != null && !current.equals("null")) {
            for (String entry : current.split(":")) {
                if (entry.isEmpty()) continue;
                if (sameService(entry, ours)) return Collections.emptyList();
                others.add(entry);
            }
        }
        String without = String.join(":", others);
        String with = without.isEmpty() ? ours : without + ":" + ours;
        return Arrays.asList(with, without, with);
    }

    /** "pkg/pkg.Cls" and "pkg/.Cls" name the same service. */
    private static boolean sameService(String a, String b) {
        return expand(a).equals(expand(b));
    }

    private static String expand(String name) {
        int slash = name.indexOf('/');
        if (slash < 0 || slash + 1 >= name.length() || name.charAt(slash + 1) != '.') return name;
        return name.substring(0, slash + 1) + name.substring(0, slash) + name.substring(slash + 1);
    }

    static void setWanted(Context c, boolean wanted) {
        prefs(c).edit().putBoolean(WANTED, wanted).apply();
    }

    /** Off the main thread, so Home never waits on the pauses. */
    static void restoreIfNeeded(Context c) {
        if (c.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) != PackageManager.PERMISSION_GRANTED) return;
        ContentResolver cr = c.getContentResolver();
        String ours = c.getPackageName() + "/" + HomeGuardService.class.getName();
        String current = Settings.Secure.getString(cr, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
        List<String> steps = steps(current, ours, prefs(c).getBoolean(WANTED, false));
        if (steps.isEmpty()) return;
        new Thread(() -> {
            try {
                String expected = current;
                for (int i = 0; i < steps.size(); i++) {
                    // Stop if anything else changed the list meanwhile, rather than overwrite it.
                    if (!replace(cr, expected, steps.get(i))) return;
                    expected = steps.get(i);
                    if (i < steps.size() - 1) Thread.sleep(PAUSE_MS);
                }
                Settings.Secure.putInt(cr, Settings.Secure.ACCESSIBILITY_ENABLED, 1);
            } catch (RuntimeException | InterruptedException ignored) {
                // The setting is the system's; a refusal leaves the takeover off, as before.
            }
        }, "TakeoverRepair").start();
    }

    private static boolean replace(ContentResolver cr, String expected, String value) {
        String now = Settings.Secure.getString(cr, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
        return Objects.equals(blank(now), blank(expected))
                && Settings.Secure.putString(cr, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES, value);
    }

    private static String blank(String s) { return s == null || s.equals("null") ? "" : s; }

    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }
}
