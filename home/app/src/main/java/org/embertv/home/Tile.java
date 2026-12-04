package org.embertv.home;

/** One thing on the home screen. */
final class Tile {
    enum Kind { APP, GET_APP, MISSING_GAME, INPUT, SETTINGS, ALL_APPS, PROFILE }

    final Kind kind;
    final String pkg;
    final String label;
    final boolean wide;
    final String inputId;

    Tile(Kind kind, String pkg, String label, boolean wide, String inputId) {
        this.kind = kind;
        this.pkg = pkg;
        this.label = label;
        this.wide = wide;
        this.inputId = inputId;
    }

    static Tile app(String pkg, String label) { return new Tile(Kind.APP, pkg, label, false, null); }

    Tile asWide() { return new Tile(kind, pkg, label, true, inputId); }
}
