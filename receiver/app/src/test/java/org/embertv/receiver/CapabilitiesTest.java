package org.embertv.receiver;

import static org.junit.Assert.assertEquals;

import java.nio.charset.StandardCharsets;
import org.junit.Test;

public class CapabilitiesTest {
    @Test public void helloMatchesSharedVector() throws Exception {
        WireTest.Vector hello = null;
        for (WireTest.Vector v : WireTest.vectors()) if (v.name.equals("hello")) hello = v;
        assertEquals(new String(hello.payload, StandardCharsets.UTF_8),
                new String(Capabilities.helloJson("tv.example", false, false), StandardCharsets.UTF_8));
    }

    @Test public void fourKRaisesMaxSize() {
        String json = new String(Capabilities.helloJson("tv.example", true, true), StandardCharsets.UTF_8);
        assertEquals("{\"hevc\":true,\"maxHeight\":2160,\"maxWidth\":3840,\"name\":\"tv.example\",\"version\":1}", json);
    }

    @Test public void nameIsEscaped() {
        String json = new String(Capabilities.helloJson("Bob's \"TV\"\\", false, false), StandardCharsets.UTF_8);
        assertEquals("{\"hevc\":false,\"maxHeight\":1080,\"maxWidth\":1920,\"name\":\"Bob's \\\"TV\\\"\\\\\",\"version\":1}", json);
    }
}
