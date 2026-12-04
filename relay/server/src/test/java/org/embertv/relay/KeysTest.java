package org.embertv.relay;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

import java.util.Map;
import org.junit.Test;

public class KeysTest {
    /** Same codes as EmberCore's RemoteKey (linuxCode from Fire OS amzkeyboard.kl, keycode from Android). */
    @Test public void linuxAndAndroidCodesMatchEmberCore() {
        Map<Command, int[]> expected = Map.of(
                Command.UP, new int[] {103, 19},
                Command.DOWN, new int[] {108, 20},
                Command.LEFT, new int[] {105, 21},
                Command.RIGHT, new int[] {106, 22},
                Command.OK, new int[] {353, 23},
                Command.BACK, new int[] {158, 4},
                Command.HOME, new int[] {172, 3},
                Command.PLAY_PAUSE, new int[] {164, 85},
                Command.VOLUME_UP, new int[] {115, 24},
                Command.VOLUME_DOWN, new int[] {114, 25});
        expected.forEach((c, codes) -> {
            assertEquals(c.name(), codes[0], Keys.linux(c));
            assertEquals(c.name(), codes[1], Keys.android(c));
        });
    }

    @Test public void parseRejectsUnknownCommand() {
        assertFalse(Command.parse("reboot").isPresent());
        assertFalse(Command.parse(null).isPresent());
        assertEquals(Command.PLAY_PAUSE, Command.parse("play_pause").orElseThrow());
        assertEquals(Command.OPEN_APP, Command.parse("open_app").orElseThrow());
    }

    /** Key down, sync, key up, sync; 16 bytes each from a 32-bit userspace. */
    @Test public void pressIsFourEvents() {
        byte[] b = Keys.press(103, 16);
        assertEquals(64, b.length);
        // first event: zero timeval, type 1, code 103, value 1 (little-endian)
        assertArrayEquals(new byte[] {0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 103, 0, 1, 0, 0, 0},
                java.util.Arrays.copyOfRange(b, 0, 16));
        assertEquals(96, Keys.press(103, 24).length);
    }
}
