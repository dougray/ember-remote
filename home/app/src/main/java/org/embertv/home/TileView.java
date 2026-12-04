package org.embertv.home;

import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.TextView;

/** A tile: the app's banner (recoloured) or its name, with Ember's focus glow. */
final class TileView extends FrameLayout {
    /** This profile's colours; set from home.json before tiles are made. */
    static Palette palette = Palette.RED;

    final Tile tile;
    private final GradientDrawable frame = new GradientDrawable();

    TileView(Context c, Tile tile, int width, int height) {
        super(c);
        this.tile = tile;
        setFocusable(true);
        setLayoutParams(new FrameLayout.LayoutParams(width, height));
        frame.setCornerRadius(height * 0.12f);
        frame.setColor(palette.raised);
        setBackground(frame);
        setClipToOutline(true);

        Drawable art = tile.kind == Tile.Kind.APP ? art(c, tile.pkg) : null;
        if (art != null) {
            ImageView img = new ImageView(c);
            img.setScaleType(ImageView.ScaleType.FIT_CENTER);
            img.setImageDrawable(art);
            int pad = height / 14;
            img.setPadding(pad, pad, pad, pad);
            addView(img, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        } else {
            TextView t = new TextView(c);
            t.setText(tile.label);
            t.setTextColor(tile.kind == Tile.Kind.APP || tile.kind == Tile.Kind.INPUT
                    || tile.kind == Tile.Kind.SETTINGS || tile.kind == Tile.Kind.ALL_APPS || tile.kind == Tile.Kind.PROFILE ? palette.text : palette.dim);
            t.setTextSize(tile.wide ? 22 : 14);
            t.setGravity(Gravity.CENTER);
            t.setPadding(12, 0, 12, 0);
            addView(t, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        }
        if (tile.kind == Tile.Kind.GET_APP || tile.kind == Tile.Kind.MISSING_GAME) {
            frame.setStroke(2, palette.dim, 8, 6);  // dashed: not installed
        } else {
            frame.setStroke(2, palette.stroke);
        }
        setOnFocusChangeListener((v, has) -> {
            frame.setStroke(has ? 4 : 2, has ? palette.focus : palette.stroke);
            v.animate().scaleX(has ? 1.05f : 1f).scaleY(has ? 1.05f : 1f).setDuration(90).start();
            v.setElevation(has ? 12 : 0);
        });
    }

    /** Recoloured art, kept per package and version so Home doesn't redo it. */
    private static final android.util.LruCache<String, Drawable.ConstantState> ART = new android.util.LruCache<>(64);

    private static Drawable art(Context c, String pkg) {
        PackageManager pm = c.getPackageManager();
        try {
            String key = pkg + "@" + pm.getPackageInfo(pkg, 0).lastUpdateTime + "@" + palette.text;
            Drawable.ConstantState cached = ART.get(key);
            if (cached != null) return cached.newDrawable(c.getResources());
            Drawable banner = pm.getApplicationBanner(pkg);
            Drawable tinted = Tint.into(palette, banner != null ? banner : pm.getApplicationIcon(pkg));
            if (tinted != null && tinted.getConstantState() != null) ART.put(key, tinted.getConstantState());
            return tinted;
        } catch (PackageManager.NameNotFoundException e) {
            return null;
        }
    }
}
