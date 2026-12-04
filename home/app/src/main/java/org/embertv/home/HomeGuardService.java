package org.embertv.home;

import android.accessibilityservice.AccessibilityService;
import android.content.Intent;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityEvent;

/**
 * Brings Ember Home forward in place of Amazon's home screen. It only checks
 * which screen is in front; it never reads screen contents or key presses.
 * (Fire OS doesn't hand the Home key to accessibility services, so there's
 * nothing to gain from filtering keys; a stand-down lifts after a quiet
 * minute instead. See HomeGuard.)
 */
public class HomeGuardService extends AccessibilityService {
    private final HomeGuard guard = new HomeGuard();

    @Override public void onAccessibilityEvent(AccessibilityEvent e) {
        if (e.getEventType() != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return;
        String pkg = e.getPackageName() == null ? null : e.getPackageName().toString();
        String cls = e.getClassName() == null ? null : e.getClassName().toString();
        if (guard.onWindow(pkg, cls, SystemClock.elapsedRealtime()) == HomeGuard.Action.SHOW_HOME) showHome();
    }

    @Override public void onInterrupt() {}

    /** A normal unbind means the takeover was turned off on purpose; a force stop never gets here. */
    @Override public boolean onUnbind(Intent intent) {
        TakeoverRepair.setWanted(this, false);
        return super.onUnbind(intent);
    }

    /** At boot the service connects after Amazon's home is already showing. */
    @Override protected void onServiceConnected() {
        // Creates this profile's files folder, so the Mac can push home.json
        // into a profile where Ember Home's screen has never been opened.
        getExternalFilesDir(null);
        TakeoverRepair.setWanted(this, true);
        if (guard.onServiceStarted(SystemClock.elapsedRealtime()) == HomeGuard.Action.SHOW_HOME) showHome();
    }

    private void showHome() {
        Intent i = new Intent(this, HomeActivity.class);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT | Intent.FLAG_ACTIVITY_NO_ANIMATION);
        startActivity(i);
    }
}
