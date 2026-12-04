package org.embertv.home;

import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
import android.graphics.drawable.Drawable;

/** Recolours a banner or icon into the profile's palette: dark → black, bright → the accent. */
final class Tint {
    private Tint() {}

    static Drawable into(Palette p, Drawable d) {
        if (d == null) return null;
        Drawable copy = d.mutate();
        copy.setColorFilter(new ColorMatrixColorFilter(new ColorMatrix(p.artMatrix)));
        return copy;
    }
}
