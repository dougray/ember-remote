package org.embertv.link;

import org.embertv.adb.AdbClient;
import org.embertv.adb.AdbKey;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.TextView;

/**
 * One-time setup: connects to the TV's own ADB so the TV asks to Allow
 * Ember Link's key. Opened by the Mac right after install.
 */
public class SetupActivity extends Activity {
    static final int RED = 0xFFE00000;
    private TextView status;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        status = new TextView(this);
        status.setTextColor(RED);
        status.setTextSize(26);
        status.setGravity(Gravity.CENTER);
        status.setBackgroundColor(Color.BLACK);
        status.setPadding(96, 96, 96, 96);
        setContentView(status);
        show("Ember Link\n\nIf the TV asks \"Allow USB debugging?\", tick Always allow and choose OK.");
        new Thread(this::check, "LinkSetup").start();
    }

    private void check() {
        try (AdbClient adb = new AdbClient("127.0.0.1", SwitchReceiver.ADB_PORT, AdbKey.loadOrCreate(getFilesDir()), 3_000, "ember-link")) {
            AdbClient.State s = adb.connect(60_000);
            android.util.Log.i("EmberLink", "setup: adb state " + s);
            show(s == AdbClient.State.CONNECTED
                    ? "Ember Link is ready.\n\nPress Back."
                    : "Ember Link isn't allowed yet.\n\nOpen it again and choose Allow on the TV's prompt.");
        } catch (Exception e) {
            android.util.Log.w("EmberLink", "setup failed", e);
            // Fire OS refuses ADB connections from apps on the TV itself (seen on
            // Fire OS 7.7, 2026-11-04), even with ADB debugging on.
            show("This TV doesn't let apps on it use ADB, so Ember Link can't work here.");
        }
    }

    private void show(String text) { runOnUiThread(() -> status.setText(text)); }
}
