package org.embertv.home;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class KidsRuleTest {
    /** Configs written before the kids switch existed keep the old rule: every non-main profile is kids. */
    @Test public void missingKidsKeepsOldRule() {
        assertTrue(KidsRule.isKids(null, false));
        assertFalse(KidsRule.isKids(null, true));
    }

    @Test public void kidsFalseOnOtherProfileIsNormal() {
        assertFalse(KidsRule.isKids(false, false));
    }

    @Test public void kidsTrueOnMainIsKids() {
        assertTrue(KidsRule.isKids(true, true));
    }
}
