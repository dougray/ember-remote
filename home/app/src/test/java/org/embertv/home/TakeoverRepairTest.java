package org.embertv.home;

import static org.junit.Assert.assertEquals;

import java.util.Arrays;
import java.util.Collections;
import org.junit.Test;

public class TakeoverRepairTest {
    static final String OURS = "org.embertv.home/org.embertv.home.HomeGuardService";

    /** A force stop empties the list: add, remove, add, so Android forgets the crash and binds again. */
    @Test public void forceStoppedFromEmptyList() {
        assertEquals(Arrays.asList(OURS, "", OURS), TakeoverRepair.steps(null, OURS, true));
        assertEquals(Arrays.asList(OURS, "", OURS), TakeoverRepair.steps("null", OURS, true));
        assertEquals(Arrays.asList(OURS, "", OURS), TakeoverRepair.steps("", OURS, true));
    }

    /** Other services on the list stay, in their order. */
    @Test public void keepsOtherServices() {
        assertEquals(Arrays.asList("com.other/.A:" + OURS, "com.other/.A", "com.other/.A:" + OURS),
                TakeoverRepair.steps("com.other/.A", OURS, true));
    }

    @Test public void nothingToDoWhenListed() {
        assertEquals(Collections.emptyList(), TakeoverRepair.steps("com.other/.A:" + OURS, OURS, true));
    }

    /** Turned off on purpose (from the Mac or Settings): leave it off. */
    @Test public void nothingToDoWhenNotWanted() {
        assertEquals(Collections.emptyList(), TakeoverRepair.steps("", OURS, false));
    }

    /** The short form Android also writes counts as listed. */
    @Test public void shortFormCountsAsListed() {
        assertEquals(Collections.emptyList(), TakeoverRepair.steps("org.embertv.home/.HomeGuardService", OURS, true));
    }
}
