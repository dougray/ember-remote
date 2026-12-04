package org.embertv.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertSame;

import org.junit.Test;

public class PaletteTest {
    @Test public void picksByName() {
        assertSame(Palette.BLUE, Palette.of("blue"));
        assertSame(Palette.RED, Palette.of("red"));
        assertSame(Palette.RED, Palette.of(null));
        assertSame(Palette.RED, Palette.of("purple"));
    }

    /** Red stays pure (no green or blue), or the owner's TV shows it pink. */
    @Test public void redHasNoGreenOrBlue() {
        for (int c : new int[] {Palette.RED.text, Palette.RED.focus, Palette.RED.dim}) {
            assertEquals(0, (c >> 8) & 0xff);
            assertEquals(0, c & 0xff);
        }
    }

    /** Blue has no red, so it can't drift toward purple. */
    @Test public void blueHasNoRed() {
        for (int c : new int[] {Palette.BLUE.text, Palette.BLUE.focus, Palette.BLUE.dim}) {
            assertEquals(0, (c >> 16) & 0xff);
        }
    }

    /** Banners are recoloured into the palette's channels only. */
    @Test public void blueArtUsesNoRedChannel() {
        float[] m = Palette.BLUE.artMatrix;
        for (int i = 0; i < 5; i++) assertEquals(0f, m[i], 0f);         // red row empty
        float[] r = Palette.RED.artMatrix;
        for (int i = 5; i < 15; i++) assertEquals(0f, r[i], 0f);       // green and blue rows empty
    }
}
