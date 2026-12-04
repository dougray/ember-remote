package org.embertv.home;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Sets the profile-switch PIN, sent by the Mac over ADB:
 *   am broadcast --user N -a org.embertv.home.SET_PIN -n org.embertv.home/.PinReceiver --es pin 1234
 * The manifest guards it with DUMP, which ADB's shell holds and ordinary apps
 * can't get, so no other app on the TV can set or change the PIN.
 */
public class PinReceiver extends BroadcastReceiver {
    static final String ACTION = "org.embertv.home.SET_PIN";

    @Override public void onReceive(Context c, Intent i) {
        if (!ACTION.equals(i.getAction())) return;
        boolean ok = pins(c).set(i.getStringExtra("pin"));
        setResultData(ok ? "pin set" : "pin refused: use 4 to 8 digits");
    }

    static PinStore pins(Context c) {
        android.content.SharedPreferences p = c.getSharedPreferences("profile_pin", Context.MODE_PRIVATE);
        return new PinStore(new PinStore.Storage() {
            @Override public String get(String k) { return p.getString(k, null); }
            @Override public void put(String k, String v) { p.edit().putString(k, v).commit(); }
        });
    }
}
