package org.embertv.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import org.junit.Test;

public class ConfigTest {
    static String fixture() throws Exception {
        return new String(Files.readAllBytes(Paths.get(System.getProperty("homeConfig"))), StandardCharsets.UTF_8);
    }

    @Test public void parsesSharedFixture() throws Exception {
        Config c = Config.parse(fixture());
        assertEquals(3, c.apps.size());
        assertEquals("org.example.plex", c.apps.get(0).pkg);
        assertEquals("Gone App", c.apps.get(2).label);
        assertEquals(1, c.games.size());
        assertEquals("A Game", c.games.get(0).label);
        assertEquals(1, c.profiles.size());
        assertEquals(0, c.profiles.get(0).id);
        assertEquals("Owner", c.profiles.get(0).name);
        assertEquals(Boolean.FALSE, c.kids);
    }

    @Test public void profilesDefaultToNoneAndSkipBadEntries() {
        assertEquals(0, Config.parse("{\"version\":1}").profiles.size());
        Config c = Config.parse("{\"version\":1,\"profiles\":[\"Kid\",{\"name\":\"No id\"},{\"id\":-1,\"name\":\"Bad\"},{\"id\":10,\"name\":\"\"},{\"id\":10,\"name\":\"Kid\"}]}");
        assertEquals(1, c.profiles.size());
        assertEquals(10, c.profiles.get(0).id);
        assertEquals("Kid", c.profiles.get(0).name);
    }

    @Test public void corruptFallsBackToDefault() {
        assertNull(Config.parse("{\"apps\":["));
        assertNull(Config.parse(""));
        assertNull(Config.parse(null));
    }

    @Test public void unknownVersionIsNull() {
        assertNull(Config.parse("{\"version\":2,\"apps\":[],\"games\":[]}"));
    }

    @Test public void badEntryIsSkippedNotWholeFile() {
        Config c = Config.parse("{\"version\":1,\"apps\":[{\"label\":\"No package\"},{\"package\":\"org.example.plex\",\"label\":\"Plex\"}],\"games\":[]}");
        assertEquals(1, c.apps.size());
        assertEquals("org.example.plex", c.apps.get(0).pkg);
    }

    @Test public void tileSizeDefaultsAndIsClamped() {
        assertEquals(Config.DEFAULT_TILE_HEIGHT, Config.parse("{\"version\":1}").tileHeight, 0.0001);
        assertEquals(0.10, Config.parse("{\"version\":1,\"tileHeight\":0.10}").tileHeight, 0.0001);
        assertEquals(0.08, Config.parse("{\"version\":1,\"tileHeight\":0.01}").tileHeight, 0.0001);
        assertEquals(0.20, Config.parse("{\"version\":1,\"tileHeight\":0.9}").tileHeight, 0.0001);
    }

    @Test public void inputOptionsDefaultToEverything() {
        Config c = Config.parse("{\"version\":1}");
        assertEquals(false, c.hdmiOnly);
        assertEquals(true, c.extras);
        Config d = Config.parse("{\"version\":1,\"inputs\":\"hdmi\",\"extras\":false}");
        assertEquals(true, d.hdmiOnly);
        assertEquals(false, d.extras);
    }

    @Test public void missingRowsAreEmpty() {
        Config c = Config.parse("{\"version\":1}");
        assertEquals(0, c.apps.size());
        assertEquals(0, c.games.size());
    }

    @Test public void accentDefaultsToRed() {
        assertEquals("red", Config.parse("{\"version\":1}").accent);
        assertEquals("blue", Config.parse("{\"version\":1,\"accent\":\"blue\"}").accent);
    }

    @Test public void kidsAbsentIsNull() {
        assertNull(Config.parse("{\"version\":1,\"apps\":[],\"games\":[]}").kids);
    }
}
