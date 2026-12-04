package org.embertv.home;

/**
 * Ember Home's colours for one profile: red (the default) or blue, from
 * home.json's "accent". Each palette sticks to its own channels, so TVs
 * can't tint it: red has no green or blue (the owner's TV showed softer reds
 * as pink), blue has no red.
 */
final class Palette {
    // Luminance (0.30 R + 0.59 G + 0.11 B), scaled into the palette's channels.
    static final Palette RED = new Palette(
            rgb(0xE0, 0x00, 0x00), rgb(0xFF, 0x00, 0x00), rgb(0x90, 0x00, 0x00),
            rgb(0x14, 0x00, 0x00), rgb(0x5C, 0x00, 0x00),
            new float[] {
                    0.264f, 0.519f, 0.097f, 0, 0,
                    0, 0, 0, 0, 0,
                    0, 0, 0, 0, 0,
                    0, 0, 0, 1, 0,
            });
    static final Palette BLUE = new Palette(
            rgb(0x00, 0x7A, 0xFF), rgb(0x00, 0x99, 0xFF), rgb(0x00, 0x40, 0x99),
            rgb(0x00, 0x06, 0x1A), rgb(0x00, 0x22, 0x5C),
            new float[] {
                    0, 0, 0, 0, 0,
                    0.144f, 0.283f, 0.053f, 0, 0,
                    0.300f, 0.590f, 0.110f, 0, 0,
                    0, 0, 0, 1, 0,
            });

    final int text, focus, dim, raised, stroke;
    final float[] artMatrix;

    private Palette(int text, int focus, int dim, int raised, int stroke, float[] artMatrix) {
        this.text = text;
        this.focus = focus;
        this.dim = dim;
        this.raised = raised;
        this.stroke = stroke;
        this.artMatrix = artMatrix;
    }

    /** Opaque ARGB, without android.graphics.Color so it's testable on the JVM. */
    private static int rgb(int r, int g, int b) {
        return 0xff000000 | (r << 16) | (g << 8) | b;
    }

    static Palette of(String accent) {
        return "blue".equals(accent) ? BLUE : RED;
    }
}
