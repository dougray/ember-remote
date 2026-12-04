package org.embertv.home;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

/**
 * Which TV inputs get a tile: the physical ports (HDMI, composite …) and the
 * TV's own antenna tuner. Streaming apps also register "inputs" for the live
 * guide, often as tuners (Tubi, "News by Fire TV"); they're dropped because
 * they don't come from a system app. HDMI-CEC devices appear as children of
 * their port and are dropped too. Values match TvInputInfo.TYPE_*.
 */
final class InputFilter {
    static final int TYPE_TUNER = 0, TYPE_OTHER = 1000, TYPE_COMPOSITE = 1001, TYPE_SVIDEO = 1002,
            TYPE_SCART = 1003, TYPE_COMPONENT = 1004, TYPE_VGA = 1005, TYPE_DVI = 1006,
            TYPE_HDMI = 1007, TYPE_DISPLAY_PORT = 1008;

    private InputFilter() {}

    /** hdmiOnly: just the HDMI ports (an owner preference set from the Mac). */
    static boolean keep(int type, String parentId, boolean passthrough, boolean fromSystemApp, boolean hdmiOnly) {
        if (parentId != null) return false;
        if (hdmiOnly) return passthrough && type == TYPE_HDMI;
        if (passthrough) return type >= TYPE_COMPOSITE && type <= TYPE_DISPLAY_PORT;
        return type == TYPE_TUNER && fromSystemApp;
    }

    /** Ports in natural order (HDMI 1, 2, 3 … 10), then the tuner. */
    static List<String> order(Map<String, String> labels, Function<String, Integer> typeOf) {
        List<String> ids = new ArrayList<>(labels.keySet());
        ids.sort((a, b) -> {
            boolean ta = typeOf.apply(a) == TYPE_TUNER, tb = typeOf.apply(b) == TYPE_TUNER;
            if (ta != tb) return ta ? 1 : -1;
            return natural(labels.get(a), labels.get(b));
        });
        return ids;
    }

    private static int natural(String a, String b) {
        String pa = a.replaceAll("\\d+$", ""), pb = b.replaceAll("\\d+$", "");
        int c = pa.compareToIgnoreCase(pb);
        if (c != 0) return c;
        return Long.compare(number(a), number(b));
    }

    private static long number(String s) {
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("(\\d+)$").matcher(s);
        return m.find() ? Long.parseLong(m.group(1)) : -1;
    }
}
