package org.embertv.home;

import android.os.FileObserver;

/**
 * Watches this profile's files folder while Home is on screen, so rows the
 * Mac sends show at once instead of the next time Home opens.
 */
final class ConfigWatch extends FileObserver {
    private final Runnable onNewRows;

    @SuppressWarnings("deprecation")  // FileObserver(File, int) needs API 29; Fire OS 7 is 28
    ConfigWatch(String folder, Runnable onNewRows) {
        super(folder, CLOSE_WRITE | MOVED_TO);
        this.onNewRows = onNewRows;
    }

    /** The Mac writes home.json.tmp, then moves it over home.json. */
    static boolean isNewRows(int event, String path) {
        return (event & (CLOSE_WRITE | MOVED_TO)) != 0 && "home.json".equals(path);
    }

    @Override public void onEvent(int event, String path) {
        if (isNewRows(event, path)) onNewRows.run();
    }
}
