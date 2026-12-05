package org.embertv.home;

import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.media.tv.TvContract;
import android.net.Uri;

/** Opening things the normal way, so PINs and the Appstore behave as usual. */
final class Launch {
    private Launch() {}

    static boolean app(Context c, String pkg) {
        Intent i = c.getPackageManager().getLeanbackLaunchIntentForPackage(pkg);
        if (i == null) i = c.getPackageManager().getLaunchIntentForPackage(pkg);
        if (i == null) return false;
        return start(c, i);
    }

    static boolean appstore(Context c, String pkg) {
        Uri uri = new Uri.Builder().scheme("amzn").authority("apps").path("android").appendQueryParameter("p", pkg).build();
        return start(c, new Intent(Intent.ACTION_VIEW, uri));
    }

    /** Amazon's Live TV app, which owns the antenna/cable tuner. */
    static final String LIVE_TV = "com.amazon.tv.livetv";

    static boolean input(Context c, String inputId) {
        if (Installed.isTuner(c, inputId)) return app(c, LIVE_TV);
        return start(c, new Intent(Intent.ACTION_VIEW, TvContract.buildChannelUriForPassthroughInput(inputId)));
    }

    /** Fire TV's main Settings screen, opened directly: the generic settings
     *  request goes through Amazon's home screen, which Ember Home would take
     *  over again. Other devices get the generic request. */
    static boolean settings(Context c) {
        Intent direct = new Intent(Intent.ACTION_MAIN).setClassName("com.amazon.tv.launcher",
                "com.amazon.tv.launcher.ui.MainSettingsActivity");
        return start(c, direct) || start(c, new Intent(android.provider.Settings.ACTION_SETTINGS));
    }

    /** Amazon's own home screen, where the profile picture opens "Who's watching?". */
    static boolean amazonHome(Context c) {
        return start(c, new Intent(Intent.ACTION_MAIN).setClassName("com.amazon.tv.launcher",
                "com.amazon.tv.launcher.ui.HomeActivity_vNext"));
    }

    private static boolean start(Context c, Intent i) {
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            c.startActivity(i);
            return true;
        } catch (ActivityNotFoundException | SecurityException e) {
            return false;
        }
    }
}
