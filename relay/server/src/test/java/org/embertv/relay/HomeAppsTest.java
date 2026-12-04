package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import java.util.List;
import org.junit.Test;

public class HomeAppsTest {
    @Test public void parsesAppsThenGames() {
        String json = "{\"apps\":[{\"label\":\"Plex\",\"package\":\"com.plexapp.android\"},"
                + "{\"label\":\"Tubi\",\"package\":\"com.tubitv.ott\"}],"
                + "\"games\":[{\"label\":\"A Game\",\"package\":\"com.example.game\"}],\"extras\":false}";
        assertEquals(List.of(
                new App("Plex", "com.plexapp.android"),
                new App("Tubi", "com.tubitv.ott"),
                new App("A Game", "com.example.game")), HomeApps.parse(json).orElseThrow());
    }

    @Test public void badHomeJsonGivesNoApps() {
        assertFalse(HomeApps.parse("{").isPresent());
        assertFalse(HomeApps.parse("").isPresent());
        assertFalse(HomeApps.parse("cat: home.json: No such file or directory").isPresent());
    }

    @Test public void skipsEntriesWithoutAPackage() {
        assertEquals(List.of(new App("Plex", "com.plexapp.android")),
                HomeApps.parse("{\"apps\":[{\"label\":\"Plex\",\"package\":\"com.plexapp.android\"},{\"label\":\"x\"}]}").orElseThrow());
    }
}
