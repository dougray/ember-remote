package org.embertv.home;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class FreshnessTest {
    @Test public void firstTimeBuilds() {
        assertTrue(new Freshness().needsRebuild(1000));
    }

    @Test public void unchangedSkips() {
        Freshness f = new Freshness();
        f.needsRebuild(1000);
        assertFalse(f.needsRebuild(1000));
    }

    @Test public void newConfigFromTheMacRebuilds() {
        Freshness f = new Freshness();
        f.needsRebuild(1000);
        assertTrue(f.needsRebuild(2000));
    }

    @Test public void appInstalledOrRemovedRebuilds() {
        Freshness f = new Freshness();
        f.needsRebuild(1000);
        f.packagesChanged();
        assertTrue(f.needsRebuild(1000));
        assertFalse(f.needsRebuild(1000));
    }
}
