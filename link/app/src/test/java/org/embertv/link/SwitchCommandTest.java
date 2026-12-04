package org.embertv.link;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.junit.Test;

public class SwitchCommandTest {
    @Test public void buildsSwitchUser() {
        assertEquals("am switch-user 10", SwitchCommand.forUser(10));
        assertEquals("am switch-user 0", SwitchCommand.forUser(0));
    }

    /** Only a plain profile number ever reaches the shell. */
    @Test public void refusesBadIds() {
        assertNull(SwitchCommand.forUser(-1));
        assertNull(SwitchCommand.forUser(100_001));
    }

    @Test public void readsTheExtra() {
        assertEquals(Integer.valueOf(10), SwitchCommand.parse("10"));
        assertNull(SwitchCommand.parse("10; reboot"));
        assertNull(SwitchCommand.parse(""));
        assertNull(SwitchCommand.parse(null));
    }
}
