package org.embertv.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;

public class PinStoreTest {
    static final class MapStorage implements PinStore.Storage {
        final Map<String, String> m = new HashMap<>();
        @Override public String get(String k) { return m.get(k); }
        @Override public void put(String k, String v) { m.put(k, v); }
    }

    @Test public void notSetUntilSet() {
        PinStore s = new PinStore(new MapStorage());
        assertFalse(s.isSet());
        assertEquals(PinStore.Result.NOT_SET, s.check("1234", 0));
        assertTrue(s.set("1234"));
        assertTrue(s.isSet());
    }

    @Test public void rightAndWrong() {
        PinStore s = new PinStore(new MapStorage());
        s.set("2468");
        assertEquals(PinStore.Result.OK, s.check("2468", 0));
        assertEquals(PinStore.Result.WRONG, s.check("1357", 0));
    }

    /** The PIN itself is never stored, only a salted hash. */
    @Test public void storesNoPlainPin() {
        MapStorage m = new MapStorage();
        new PinStore(m).set("2468");
        for (String v : m.m.values()) assertFalse(v.contains("2468"));
    }

    /** Same PIN, different salt: the stored values differ. */
    @Test public void saltIsRandom() {
        MapStorage a = new MapStorage(), b = new MapStorage();
        new PinStore(a).set("2468");
        new PinStore(b).set("2468");
        assertFalse(a.m.equals(b.m));
    }

    @Test public void onlyFourToEightDigits() {
        PinStore s = new PinStore(new MapStorage());
        assertFalse(s.set("123"));
        assertFalse(s.set("123456789"));
        assertFalse(s.set("12a4"));
        assertFalse(s.set(null));
        assertFalse(s.isSet());
        assertTrue(s.set("12345678"));
    }

    /** Five wrong tries lock it for a minute, even against the right PIN. */
    @Test public void locksOutAfterFiveWrong() {
        PinStore s = new PinStore(new MapStorage());
        s.set("2468");
        for (int i = 0; i < 5; i++) assertEquals(PinStore.Result.WRONG, s.check("0000", 1_000));
        assertEquals(PinStore.Result.LOCKED, s.check("2468", 2_000));
        assertEquals(PinStore.Result.LOCKED, s.check("2468", 60_999));
        assertEquals(PinStore.Result.OK, s.check("2468", 61_001));
    }

    /** The count survives Ember Home restarting (it lives in storage). */
    @Test public void lockoutSurvivesRestart() {
        MapStorage m = new MapStorage();
        PinStore s = new PinStore(m);
        s.set("2468");
        for (int i = 0; i < 5; i++) s.check("0000", 1_000);
        assertEquals(PinStore.Result.LOCKED, new PinStore(m).check("2468", 2_000));
    }

    @Test public void rightPinResetsTheCount() {
        PinStore s = new PinStore(new MapStorage());
        s.set("2468");
        for (int i = 0; i < 4; i++) s.check("0000", 1_000);
        assertEquals(PinStore.Result.OK, s.check("2468", 1_000));
        for (int i = 0; i < 4; i++) assertEquals(PinStore.Result.WRONG, s.check("0000", 1_000));
        assertEquals(PinStore.Result.OK, s.check("2468", 1_000));
    }
}
