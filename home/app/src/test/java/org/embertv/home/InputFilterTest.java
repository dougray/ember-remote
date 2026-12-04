package org.embertv.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.Test;

public class InputFilterTest {
    @Test public void hdmiPortsAreKept() {
        assertTrue(InputFilter.keep(InputFilter.TYPE_HDMI, null, true, true, false));
        assertTrue(InputFilter.keep(InputFilter.TYPE_COMPOSITE, null, true, true, false));
    }

    @Test public void theTVsOwnTunerIsKept() {
        assertTrue(InputFilter.keep(InputFilter.TYPE_TUNER, null, false, true, false));
    }

    /** Streaming apps (Tubi, "News by Fire TV") register guide channels as tuners. */
    @Test public void appTunersAreDropped() {
        assertFalse(InputFilter.keep(InputFilter.TYPE_TUNER, null, false, false, false));
    }

    @Test public void otherAppInputsAreDropped() {
        assertFalse(InputFilter.keep(InputFilter.TYPE_OTHER, null, false, false, false));
    }

    /** HDMI-CEC devices appear as children of their port: one tile per port. */
    @Test public void cecChildrenAreDropped() {
        assertFalse(InputFilter.keep(InputFilter.TYPE_HDMI, "hdmi-port-1", true, true, false));
    }

    @Test public void hdmiOnlyDropsTunerAndOtherPorts() {
        assertTrue(InputFilter.keep(InputFilter.TYPE_HDMI, null, true, true, true));
        assertFalse(InputFilter.keep(InputFilter.TYPE_TUNER, null, false, true, true));
        assertFalse(InputFilter.keep(InputFilter.TYPE_COMPOSITE, null, true, true, true));
    }

    @Test public void portsSortNaturallyThenTuner() {
        Map<String, String> in = new LinkedHashMap<>();
        in.put("a", "HDMI 3"); in.put("b", "Antenna"); in.put("c", "HDMI 1"); in.put("d", "HDMI 10"); in.put("e", "HDMI 2");
        Map<String, Integer> types = Map.of("a", 1007, "b", 0, "c", 1007, "d", 1007, "e", 1007);
        List<String> order = InputFilter.order(in, types::get);
        assertEquals(List.of("c", "e", "a", "d", "b"), order);
    }
}
