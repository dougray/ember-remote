package org.embertv.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.Test;

public class RowBuilderTest {
    Map<String, String> installed() {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("org.example.tube", "Tube");
        m.put("org.example.plex", "Plex");
        m.put("org.example.game", "A Game");
        m.put("org.example.other", "Other");
        return m;
    }

    Map<String, String> inputs() {
        Map<String, String> m = new LinkedHashMap<>();
        m.put("hdmi1", "HDMI 1");
        return m;
    }

    static List<String> labels(RowBuilder.Row r) {
        List<String> out = new ArrayList<>();
        for (Tile t : r.tiles) out.add(t.label);
        return out;
    }

    static List<String> titles(List<RowBuilder.Row> rows) {
        List<String> out = new ArrayList<>();
        for (RowBuilder.Row r : rows) out.add(r.title);
        return out;
    }

    Config config() throws Exception { return Config.parse(ConfigTest.fixture()); }

    @Test public void configuredRowsInOrder() throws Exception {
        List<RowBuilder.Row> rows = RowBuilder.build(config(), installed(), inputs(), false);
        assertEquals(List.of("TV apps", "Games", "Inputs", "Profiles"), titles(rows));
        assertEquals(List.of("Plex", "Tube", "Get Gone App"), labels(rows.get(0)));
        assertEquals(List.of("A Game"), labels(rows.get(1)));
        assertEquals(List.of("HDMI 1", "Settings", "All apps"), labels(rows.get(2)));
        assertEquals(List.of(RowBuilder.SWITCH_PROFILE), labels(rows.get(3)));
    }

    @Test public void firstTileIsWide() throws Exception {
        RowBuilder.Row apps = RowBuilder.build(config(), installed(), inputs(), false).get(0);
        assertTrue(apps.tiles.get(0).wide);
        for (int i = 1; i < apps.tiles.size(); i++) assertFalse(apps.tiles.get(i).wide);
    }

    @Test public void uninstalledAppBecomesGetTile() throws Exception {
        Map<String, String> noGame = installed();
        noGame.remove("org.example.game");
        List<RowBuilder.Row> rows = RowBuilder.build(config(), noGame, inputs(), false);
        Tile gone = rows.get(0).tiles.get(2);
        assertEquals(Tile.Kind.GET_APP, gone.kind);
        assertEquals("org.example.gone", gone.pkg);
        Tile game = rows.get(1).tiles.get(0);
        assertEquals(Tile.Kind.MISSING_GAME, game.kind);
        assertEquals("A Game isn't installed", game.label);
    }

    @Test public void noConfigDefault() {
        List<RowBuilder.Row> rows = RowBuilder.build(null, installed(), inputs(), false);
        assertEquals(List.of("TV apps", "Inputs"), titles(rows));
        assertEquals(List.of("Plex", "A Game", "Other", "Tube"), labels(rows.get(0)));
        assertTrue(rows.get(0).tiles.get(0).wide);
    }

    @Test public void kidsHidesMissing() throws Exception {
        Map<String, String> noGame = installed();
        noGame.remove("org.example.game");
        List<RowBuilder.Row> rows = RowBuilder.build(config(), noGame, inputs(), true);
        for (RowBuilder.Row r : rows) for (Tile t : r.tiles) {
            assertTrue(t.kind != Tile.Kind.GET_APP && t.kind != Tile.Kind.MISSING_GAME);
        }
        assertEquals(List.of("TV apps", "Profiles"), titles(rows));
    }

    @Test public void kidsNeverShowsInputsSettingsOrAllApps() throws Exception {
        List<RowBuilder.Row> rows = RowBuilder.build(config(), installed(), inputs(), true);
        for (RowBuilder.Row r : rows) {
            assertFalse(r.title.equals("Inputs"));
            // Profile tiles are allowed: switching from a kids screen asks the PIN.
            for (Tile t : r.tiles) assertTrue(t.kind == Tile.Kind.APP || t.kind == Tile.Kind.PROFILE);
        }
    }

    /** A kids profile that hasn't been set up (or whose file is unreadable) shows nothing at all. */
    @Test public void kidsWithoutConfigShowsNoApps() {
        assertTrue(RowBuilder.build(null, installed(), inputs(), true).isEmpty());
    }

    @Test public void noExtrasMeansInputsOnly() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"extras\":false}");
        List<RowBuilder.Row> rows = RowBuilder.build(c, installed(), inputs(), false);
        assertEquals(List.of("HDMI 1"), labels(rows.get(rows.size() - 1)));
    }

    @Test public void inputsRowHiddenWhenNothingInIt() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"extras\":false}");
        assertEquals(List.of("TV apps"), titles(RowBuilder.build(c, installed(), new LinkedHashMap<>(), false)));
    }

    @Test public void firstTileCanBeNormalSize() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"},{\"package\":\"org.example.tube\",\"label\":\"Tube\"}],\"wideFirst\":false}");
        RowBuilder.Row apps = RowBuilder.build(c, installed(), inputs(), false).get(0);
        for (Tile t : apps.tiles) assertFalse(t.wide);
        assertEquals("Plex", apps.tiles.get(0).label);  // still first, so it still gets focus
    }

    @Test public void emptyRowsHidden() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"games\":[]}");
        assertEquals(List.of("TV apps", "Inputs"), titles(RowBuilder.build(c, installed(), inputs(), false)));
    }

    /** A last row of the other profiles, one tile each (Ember Link switches straight to it),
     *  on the main screen and the kids' screen alike. */
    @Test public void profilesRowComesLast() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"profiles\":[{\"id\":10,\"name\":\"Kid\"}]}");
        List<RowBuilder.Row> main = RowBuilder.build(c, installed(), inputs(), false);
        assertEquals(RowBuilder.PROFILES, titles(main).get(titles(main).size() - 1));
        RowBuilder.Row last = main.get(main.size() - 1);
        // One tile: it hands over to Amazon's own profile picker (Fire OS
        // lets no app switch profiles itself; checked on the TV 2026-11-04).
        assertEquals(java.util.Arrays.asList(RowBuilder.SWITCH_PROFILE), labels(last));
        assertEquals(Tile.Kind.PROFILE, last.tiles.get(0).kind);
        Config k = Config.parse("{\"version\":1,\"apps\":[{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"profiles\":[{\"id\":0,\"name\":\"Owner\"}]}");
        List<RowBuilder.Row> kid = RowBuilder.build(k, installed(), inputs(), true);
        assertEquals(java.util.Arrays.asList(RowBuilder.APPS, RowBuilder.PROFILES), titles(kid));
    }

    @Test public void noProfilesRowWithoutNames() {
        assertFalse(titles(RowBuilder.build(Config.parse("{\"version\":1}"), installed(), inputs(), false)).contains(RowBuilder.PROFILES));
        assertFalse(titles(RowBuilder.build(null, installed(), inputs(), false)).contains(RowBuilder.PROFILES));
    }
}
