package org.embertv.home;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The rows the Mac's Ember app sends: home.json in the app's external files
 * directory, one per profile. Anything unreadable means "no config", and
 * the default rows are shown instead.
 */
final class Config {
    static final int VERSION = 1;

    static final class Entry {
        final String pkg;
        final String label;

        Entry(String pkg, String label) {
            this.pkg = pkg;
            this.label = label;
        }
    }

    static final class Profile {
        final int id;
        final String name;

        Profile(int id, String name) {
            this.id = id;
            this.name = name;
        }
    }

    /** Tile height as a fraction of the screen height, kept within 8–20%. */
    static final double DEFAULT_TILE_HEIGHT = 0.12, MIN_TILE_HEIGHT = 0.08, MAX_TILE_HEIGHT = 0.20;

    final List<Entry> apps;
    final List<Entry> games;
    final double tileHeight;
    /** "inputs": "hdmi" — only HDMI ports in the Inputs row. */
    final boolean hdmiOnly;
    /** "extras": false — no Settings or All apps tiles. */
    final boolean extras;
    /** "wideFirst": false — the first TV app is the same size as the rest. */
    final boolean wideFirst;
    /** "accent": "red" (default) or "blue", the profile's colours (Palette). */
    final String accent;
    /** "profiles": the other profiles, for the Profiles row. */
    final List<Profile> profiles;
    /** "kids": this profile is a kids profile; null when the config predates the switch (see KidsRule). */
    final Boolean kids;

    private Config(List<Entry> apps, List<Entry> games, double tileHeight, boolean hdmiOnly, boolean extras,
                   boolean wideFirst, List<Profile> profiles, String accent, Boolean kids) {
        this.kids = kids;
        this.wideFirst = wideFirst;
        this.accent = accent;
        this.profiles = Collections.unmodifiableList(profiles);
        this.hdmiOnly = hdmiOnly;
        this.extras = extras;
        this.apps = Collections.unmodifiableList(apps);
        this.games = Collections.unmodifiableList(games);
        this.tileHeight = Math.max(MIN_TILE_HEIGHT, Math.min(MAX_TILE_HEIGHT, tileHeight));
    }

    /** Null on any error, including an unknown version. */
    static Config parse(String json) {
        if (json == null || json.isEmpty()) return null;
        try {
            JSONObject o = new JSONObject(json);
            if (o.optInt("version", -1) != VERSION) return null;
            return new Config(entries(o.optJSONArray("apps")), entries(o.optJSONArray("games")),
                    o.optDouble("tileHeight", DEFAULT_TILE_HEIGHT),
                    "hdmi".equals(o.optString("inputs", "all")), o.optBoolean("extras", true),
                    o.optBoolean("wideFirst", true), profiles(o.optJSONArray("profiles")), o.optString("accent", "red"),
                    o.has("kids") ? Boolean.valueOf(o.optBoolean("kids", false)) : null);
        } catch (JSONException e) {
            return null;
        }
    }

    private static List<Profile> profiles(JSONArray a) {
        List<Profile> out = new ArrayList<>();
        if (a == null) return out;
        for (int i = 0; i < a.length(); i++) {
            JSONObject p = a.optJSONObject(i);
            if (p == null) continue;
            int id = p.optInt("id", -1);
            String name = p.optString("name", "");
            if (id >= 0 && !name.isEmpty()) out.add(new Profile(id, name));
        }
        return out;
    }

    private static List<Entry> entries(JSONArray a) throws JSONException {
        List<Entry> out = new ArrayList<>();
        if (a == null) return out;
        for (int i = 0; i < a.length(); i++) {
            JSONObject e = a.optJSONObject(i);
            String pkg = e == null ? "" : e.optString("package", "");
            if (pkg.isEmpty()) continue;  // one bad entry doesn't lose the rest
            out.add(new Entry(pkg, e.optString("label", pkg)));
        }
        return out;
    }
}
