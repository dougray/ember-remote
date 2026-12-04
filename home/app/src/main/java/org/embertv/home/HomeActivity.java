package org.embertv.home;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.os.UserManager;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextClock;
import android.widget.TextView;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

/**
 * The home screen: Ember logo and clock, then TV apps, Games, Inputs, Profiles. The
 * first TV app has focus, so one press of OK opens it. Rows are rebuilt on
 * every resume, so a config sent from the Mac shows the next time Home opens.
 */
public class HomeActivity extends Activity {
    private LinearLayout rowsBox;
    private View firstTile;
    private boolean kids;
    private TextClock clock;
    private final Freshness freshness = new Freshness();
    private final android.content.BroadcastReceiver packages = new android.content.BroadcastReceiver() {
        @Override public void onReceive(android.content.Context c, Intent i) {
            freshness.packagesChanged();
            if (resumed) refresh();   // an app installed or removed while Home is showing
        }
    };
    private boolean resumed;
    private ConfigWatch watch;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        TakeoverRepair.restoreIfNeeded(this);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.BLACK);
        root.setPadding(dp(48), dp(20), dp(48), dp(12));

        LinearLayout top = new LinearLayout(this);
        top.setGravity(Gravity.CENTER_VERTICAL);
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.ember_logo);
        logo.setAdjustViewBounds(true);
        top.addView(logo, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(68)));
        View spacer = new View(this);
        top.addView(spacer, new LinearLayout.LayoutParams(0, 1, 1));
        TextClock clock = new TextClock(this);
        clock.setTextColor(TileView.palette.text);
        this.clock = clock;
        clock.setTextSize(22);
        top.addView(clock);
        root.addView(top);

        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        rowsBox = new LinearLayout(this);
        rowsBox.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(rowsBox);
        root.addView(scroll, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        setContentView(root);

        android.content.IntentFilter f = new android.content.IntentFilter();
        f.addAction(Intent.ACTION_PACKAGE_ADDED);
        f.addAction(Intent.ACTION_PACKAGE_REMOVED);
        f.addAction(Intent.ACTION_PACKAGE_CHANGED);
        f.addAction(Intent.ACTION_PACKAGE_REPLACED);
        f.addDataScheme("package");
        registerReceiver(packages, f);
    }

    @Override protected void onDestroy() {
        unregisterReceiver(packages);
        super.onDestroy();
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        refresh();
        if (firstTile != null) firstTile.requestFocus();
        watch = new ConfigWatch(configFile().getParent(), () -> runOnUiThread(() -> { if (resumed) refresh(); }));
        watch.startWatching();
    }

    @Override protected void onPause() {
        resumed = false;
        if (watch != null) { watch.stopWatching(); watch = null; }
        super.onPause();
    }

    /** Rebuilds the rows if the Mac sent new ones or apps changed. */
    private void refresh() {
        if (freshness.needsRebuild(configFile().lastModified())) {
            Config config = readConfig();
            kids = KidsRule.isKids(config == null ? null : config.kids,
                    ((UserManager) getSystemService(USER_SERVICE)).isSystemUser());
            TileView.palette = Palette.of(config == null ? null : config.accent);
            clock.setTextColor(TileView.palette.text);
            List<RowBuilder.Row> rows = RowBuilder.build(config, Installed.apps(this),
                    kids ? java.util.Collections.emptyMap() : Installed.inputs(this, config != null && config.hdmiOnly), kids);
            render(rows, config == null ? Config.DEFAULT_TILE_HEIGHT : config.tileHeight);
            if (firstTile != null) firstTile.requestFocus();
        }
    }

    private File configFile() { return new File(getExternalFilesDir(null), "home.json"); }

    @Override public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_BACK) return true;  // this is home: Back goes nowhere
        return super.onKeyDown(keyCode, event);
    }

    private Config readConfig() {
        try {
            return Config.parse(new String(Files.readAllBytes(configFile().toPath()), StandardCharsets.UTF_8));
        } catch (Exception e) {
            return null;
        }
    }

    private void render(List<RowBuilder.Row> rows, double tileHeight) {
        rowsBox.removeAllViews();
        firstTile = null;
        // Sized from the screen (12% of its height by default, set from the
        // Mac), so all three rows fit with room to spare.
        int screenH = getResources().getDisplayMetrics().heightPixels;
        int h = (int) Math.round(screenH * tileHeight), w = h * 16 / 9;
        for (RowBuilder.Row row : rows) {
            TextView title = new TextView(this);
            title.setText(row.title);
            title.setTextColor(TileView.palette.dim);
            title.setTextSize(15);
            title.setPadding(dp(4), dp(12), 0, dp(2));
            rowsBox.addView(title);

            HorizontalScrollView hs = new HorizontalScrollView(this);
            hs.setHorizontalScrollBarEnabled(false);
            hs.setClipChildren(false);
            hs.setClipToPadding(false);
            // Room for the focused tile to grow without clipping at the edges.
            hs.setPadding(dp(10), dp(8), dp(10), dp(8));
            LinearLayout line = new LinearLayout(this);
            line.setClipChildren(false);
            for (Tile t : row.tiles) {
                TileView v = new TileView(this, t, t.wide ? w * 2 + dp(12) : w, h);
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(v.getLayoutParams().width, h);
                lp.rightMargin = dp(12);
                line.addView(v, lp);
                v.setOnClickListener(x -> open(t));
                if (firstTile == null) firstTile = v;
            }
            hs.addView(line);
            rowsBox.addView(hs);
        }
    }

    private void open(Tile t) {
        switch (t.kind) {
            case APP: Launch.app(this, t.pkg); break;
            case GET_APP: Launch.appstore(this, t.pkg); break;
            case INPUT: Launch.input(this, t.inputId); break;
            case SETTINGS: Launch.settings(this); break;
            case ALL_APPS: startActivity(new Intent(this, AllAppsActivity.class)); break;
            case PROFILE: switchProfile(); break;
            case MISSING_GAME: break;
        }
    }

    /** From a kids screen, only with the PIN the owner set from the Mac. */
    private void switchProfile() {
        if (!kids) { handOverToAmazon(); return; }
        PinStore pins = PinReceiver.pins(this);
        if (!pins.isSet()) { toast("Ask a grown-up: switching profiles needs a PIN set in Ember on the Mac."); return; }
        android.widget.EditText field = new android.widget.EditText(this);
        field.setInputType(android.text.InputType.TYPE_CLASS_NUMBER | android.text.InputType.TYPE_NUMBER_VARIATION_PASSWORD);
        new android.app.AlertDialog.Builder(this)
                .setTitle("Enter the PIN to switch profiles")
                .setView(field)
                .setPositiveButton("OK", (d, w) -> {
                    switch (pins.check(field.getText().toString(), System.currentTimeMillis())) {
                        case OK: handOverToAmazon(); break;
                        case LOCKED: toast("Too many tries. Try again in a minute."); break;
                        default: toast("That's not the PIN."); break;
                    }
                })
                .setNegativeButton("Cancel", null)
                .show();
    }

    /** Fire OS lets no app switch profiles, so open Amazon's home (where the
     *  profile picture opens its picker) and hold the takeover off meanwhile. */
    private void handOverToAmazon() {
        HomeGuard.pause(HANDOFF_MS, android.os.SystemClock.elapsedRealtime());
        if (Launch.amazonHome(this)) toast("Choose the profile picture in Amazon's menu bar.");
        else { HomeGuard.pause(0, 0); toast("Couldn't open Amazon's home screen."); }
    }

    static final long HANDOFF_MS = 30_000;

    private void toast(String text) {
        android.widget.Toast.makeText(this, text, android.widget.Toast.LENGTH_LONG).show();
    }

    int dp(int v) {
        return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }
}
