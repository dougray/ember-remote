package org.embertv.link;

import org.embertv.adb.AdbClient;
import org.embertv.adb.AdbKey;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import android.widget.Toast;

/**
 * "Switch to profile N", sent by Ember Home after its own PIN check on a kids
 * screen. Guarded by a signature permission, so only Ember Home can send it.
 */
public class SwitchReceiver extends BroadcastReceiver {
    static final String ACTION = "org.embertv.link.SWITCH_PROFILE", EXTRA_USER = "user";
    static final int ADB_PORT = 5555;

    @Override public void onReceive(Context c, Intent i) {
        if (!ACTION.equals(i.getAction())) return;
        String cmd = SwitchCommand.forUser(i.getIntExtra(EXTRA_USER, -1));
        if (cmd == null) return;
        Context app = c.getApplicationContext();
        PendingResult pending = goAsync();
        new Thread(() -> {
            try (AdbClient adb = new AdbClient("127.0.0.1", ADB_PORT, AdbKey.loadOrCreate(app.getFilesDir()), 3_000, "ember-link")) {
                AdbClient.State state = adb.connect(2_000);
                android.util.Log.i("EmberLink", "switch: adb state " + state);
                if (state == AdbClient.State.CONNECTED) {
                    String out = adb.shell(cmd);
                    android.util.Log.i("EmberLink", "switch: '" + cmd + "' said: " + out.trim());
                } else {
                    toast(app, "Open Ember Link once and choose Allow, then try again.");
                }
            } catch (Exception e) {
                android.util.Log.w("EmberLink", "switch failed", e);
                toast(app, "This TV doesn't let apps on it use ADB.");
            } finally {
                pending.finish();
            }
        }, "SwitchProfile").start();
    }

    static void toast(Context c, String text) {
        new Handler(Looper.getMainLooper()).post(() -> Toast.makeText(c, text, Toast.LENGTH_LONG).show());
    }
}
