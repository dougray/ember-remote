package org.embertv.home;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.media.tv.TvInputInfo;
import android.media.tv.TvInputManager;
import java.util.LinkedHashMap;
import java.util.Map;

/** What this profile can launch, and the TV's inputs. */
final class Installed {
    private Installed() {}

    static Map<String, String> apps(Context c) {
        PackageManager pm = c.getPackageManager();
        Map<String, String> out = new LinkedHashMap<>();
        for (String cat : new String[] {Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER}) {
            Intent i = new Intent(Intent.ACTION_MAIN).addCategory(cat);
            for (ResolveInfo r : pm.queryIntentActivities(i, 0)) {
                String pkg = r.activityInfo.packageName;
                if (pkg.equals(c.getPackageName()) || out.containsKey(pkg)) continue;
                out.put(pkg, String.valueOf(r.loadLabel(pm)));
            }
        }
        return out;
    }

    static Map<String, String> inputs(Context c, boolean hdmiOnly) {
        Map<String, String> found = new LinkedHashMap<>();
        Map<String, Integer> types = new java.util.HashMap<>();
        TvInputManager tv = (TvInputManager) c.getSystemService(Context.TV_INPUT_SERVICE);
        if (tv == null) return found;
        for (TvInputInfo in : tv.getTvInputList()) {
            boolean system = (in.getServiceInfo().applicationInfo.flags & android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0;
            if (in.isHidden(c) || !InputFilter.keep(in.getType(), in.getParentId(), in.isPassthroughInput(), system, hdmiOnly)) continue;
            CharSequence label = in.loadCustomLabel(c);
            if (label == null || label.length() == 0) label = in.loadLabel(c);
            found.put(in.getId(), String.valueOf(label));
            types.put(in.getId(), in.getType());
        }
        Map<String, String> out = new LinkedHashMap<>();
        for (String id : InputFilter.order(found, types::get)) out.put(id, found.get(id));
        return out;
    }

    /** True for an antenna/cable tuner, which opens in Amazon's Live TV app. */
    static boolean isTuner(Context c, String inputId) {
        TvInputManager tv = (TvInputManager) c.getSystemService(Context.TV_INPUT_SERVICE);
        if (tv == null) return false;
        TvInputInfo in = tv.getTvInputInfo(inputId);
        return in != null && in.getType() == TvInputInfo.TYPE_TUNER;
    }
}
