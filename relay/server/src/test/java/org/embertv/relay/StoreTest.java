package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.Test;

public class StoreTest {
    private static Path tempFile() throws Exception {
        return Files.createTempDirectory("relay-store").resolve("relay.json");
    }

    @Test public void storeSurvivesReload() throws Exception {
        Path file = tempFile();
        Store a = Store.open(file);
        Tv tv = a.addTv("Living room", "192.0.2.10", "red");
        String token = Tokens.newToken();
        Watch w = a.addWatch("Owner watch", Tokens.hash(token), List.of(tv.id()));
        a.setAdminTokenHash(Tokens.hash("admin"));

        Store b = Store.open(file);
        assertEquals(List.of(tv), b.tvs());
        assertEquals(w, b.watchForToken(token).orElseThrow());
        assertEquals(Tokens.hash("admin"), b.adminTokenHash());
    }

    @Test public void watchForTokenMatchesOnlyItsToken() throws Exception {
        Store s = Store.open(tempFile());
        Tv tv = s.addTv("Living room", "192.0.2.10", "red");
        String mine = Tokens.newToken(), other = Tokens.newToken();
        s.addWatch("A", Tokens.hash(mine), List.of(tv.id()));
        assertTrue(s.watchForToken(mine).isPresent());
        assertFalse(s.watchForToken(other).isPresent());
        assertFalse(s.watchForToken("").isPresent());
    }

    @Test public void removeTvDropsItFromWatches() throws Exception {
        Store s = Store.open(tempFile());
        Tv living = s.addTv("Living room", "192.0.2.10", "red");
        Tv bedroom = s.addTv("Bedroom", "192.0.2.11", "red");
        String token = Tokens.newToken();
        s.addWatch("A", Tokens.hash(token), List.of(living.id(), bedroom.id()));
        s.removeTv(bedroom.id());
        assertEquals(List.of(living), s.tvs());
        assertEquals(List.of(living.id()), s.watchForToken(token).orElseThrow().tvIds());
    }

    @Test public void removedWatchTokenNoLongerMatches() throws Exception {
        Store s = Store.open(tempFile());
        String token = Tokens.newToken();
        Watch w = s.addWatch("A", Tokens.hash(token), List.of());
        s.removeWatch(w.id());
        assertFalse(s.watchForToken(token).isPresent());
        assertFalse(Store.open(s.file()).watchForToken(token).isPresent());
    }

    @Test public void tokensAreLongAndUrlSafe() {
        String t = Tokens.newToken();
        assertEquals(43, t.length());   // 32 bytes, base64url, no padding
        assertTrue(t.matches("[A-Za-z0-9_-]+"));
        assertTrue(Tokens.matches(t, Tokens.hash(t)));
        assertFalse(Tokens.matches(t + "x", Tokens.hash(t)));
    }
}
