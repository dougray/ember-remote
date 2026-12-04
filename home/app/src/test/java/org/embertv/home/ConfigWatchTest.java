package org.embertv.home;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.os.FileObserver;
import org.junit.Test;

public class ConfigWatchTest {
    /** The Mac writes home.json.tmp, then moves it over home.json. */
    @Test public void moveIntoPlaceIsNewRows() {
        assertTrue(ConfigWatch.isNewRows(FileObserver.MOVED_TO, "home.json"));
        assertTrue(ConfigWatch.isNewRows(FileObserver.CLOSE_WRITE, "home.json"));
    }

    /** Half-written temp files and other files never trigger a rebuild. */
    @Test public void tempAndOtherFilesAreIgnored() {
        assertFalse(ConfigWatch.isNewRows(FileObserver.CLOSE_WRITE, "home.json.tmp"));
        assertFalse(ConfigWatch.isNewRows(FileObserver.MOVED_TO, "other.json"));
        assertFalse(ConfigWatch.isNewRows(FileObserver.MOVED_TO, null));
        assertFalse(ConfigWatch.isNewRows(FileObserver.OPEN, "home.json"));
    }
}
