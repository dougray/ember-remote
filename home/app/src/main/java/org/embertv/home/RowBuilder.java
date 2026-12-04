package org.embertv.home;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Turns the config and what's installed into the rows on screen: TV apps,
 * Games, Inputs, Profiles. The first TV app is wide (it gets focus). Empty rows are
 * left out. In a kids profile only installed, owner-picked apps appear:
 * never Inputs, Settings, All apps or "Get" tiles, whatever the config says.
 */
final class RowBuilder {
    static final String APPS = "TV apps", GAMES = "Games", INPUTS = "Inputs", PROFILES = "Profiles";
    static final String SWITCH_PROFILE = "Switch profile";

    static final class Row {
        final String title;
        final List<Tile> tiles;

        Row(String title, List<Tile> tiles) {
            this.title = title;
            this.tiles = Collections.unmodifiableList(tiles);
        }
    }

    private RowBuilder() {}

    static List<Row> build(Config config, Map<String, String> installed, Map<String, String> inputs, boolean kids) {
        // A kids profile shows only what the owner picked. Until it's set up
        // (or if its file is unreadable) that's nothing: the default "every
        // installed app" would include the browser and the Appstore.
        if (kids && config == null) return new ArrayList<>();
        List<Tile> apps = new ArrayList<>(), games = new ArrayList<>();
        if (config == null) {
            apps.addAll(defaultApps(installed));
        } else {
            for (Config.Entry e : config.apps) {
                if (installed.containsKey(e.pkg)) apps.add(Tile.app(e.pkg, e.label));
                else if (!kids) apps.add(new Tile(Tile.Kind.GET_APP, e.pkg, "Get " + e.label, false, null));
            }
            for (Config.Entry e : config.games) {
                if (installed.containsKey(e.pkg)) games.add(Tile.app(e.pkg, e.label));
                else if (!kids) games.add(new Tile(Tile.Kind.MISSING_GAME, e.pkg, e.label + " isn't installed", false, null));
            }
        }
        if (!apps.isEmpty() && (config == null || config.wideFirst)) apps.set(0, apps.get(0).asWide());

        List<Row> rows = new ArrayList<>();
        if (!apps.isEmpty()) rows.add(new Row(APPS, apps));
        if (!games.isEmpty()) rows.add(new Row(GAMES, games));
        if (!kids) {
            List<Tile> tv = new ArrayList<>();
            for (Map.Entry<String, String> in : inputs.entrySet()) {
                tv.add(new Tile(Tile.Kind.INPUT, null, in.getValue(), false, in.getKey()));
            }
            if (config == null || config.extras) {
                tv.add(new Tile(Tile.Kind.SETTINGS, null, "Settings", false, null));
                tv.add(new Tile(Tile.Kind.ALL_APPS, null, "All apps", false, null));
            }
            if (!tv.isEmpty()) rows.add(new Row(INPUTS, tv));
        }
        // One tile that hands over to Amazon's own profile picker: Fire OS lets
        // no app switch profiles itself. Kids too, PIN-gated in HomeActivity.
        if (config != null && !config.profiles.isEmpty()) {
            List<Tile> one = new ArrayList<>();
            one.add(new Tile(Tile.Kind.PROFILE, null, SWITCH_PROFILE, false, null));
            rows.add(new Row(PROFILES, one));
        }
        return rows;
    }

    /** Plex first if installed, then everything else by name. */
    private static List<Tile> defaultApps(Map<String, String> installed) {
        List<Map.Entry<String, String>> all = new ArrayList<>(installed.entrySet());
        all.sort((a, b) -> {
            boolean pa = "Plex".equals(a.getValue()), pb = "Plex".equals(b.getValue());
            if (pa != pb) return pa ? -1 : 1;
            return a.getValue().compareToIgnoreCase(b.getValue());
        });
        List<Tile> out = new ArrayList<>();
        for (Map.Entry<String, String> e : all) out.add(Tile.app(e.getKey(), e.getValue()));
        return out;
    }
}
