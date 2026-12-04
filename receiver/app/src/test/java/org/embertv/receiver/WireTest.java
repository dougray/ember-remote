package org.embertv.receiver;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayInputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import org.junit.Test;

public class WireTest {
    static final class Vector {
        String name; int type; long pts; byte[] payload; byte[] bytes;
    }

    static List<Vector> vectors() throws IOException {
        List<Vector> out = new ArrayList<>();
        for (String line : Files.readAllLines(Paths.get(System.getProperty("vectors")), StandardCharsets.UTF_8)) {
            if (line.startsWith("#") || line.isBlank()) continue;
            String[] f = line.split(" ");
            Vector v = new Vector();
            v.name = f[0];
            v.type = Integer.parseInt(f[1], 16);
            v.pts = Long.parseLong(f[2]);
            v.payload = f[3].equals("-") ? new byte[0] : hex(f[3]);
            v.bytes = hex(f[4]);
            out.add(v);
        }
        return out;
    }

    static byte[] hex(String s) {
        byte[] b = new byte[s.length() / 2];
        for (int i = 0; i < b.length; i++) b[i] = (byte) Integer.parseInt(s.substring(2 * i, 2 * i + 2), 16);
        return b;
    }

    @Test public void encodeMatchesVectors() throws IOException {
        List<Vector> all = vectors();
        assertEquals(5, all.size());
        for (Vector v : all) assertArrayEquals(v.name, v.bytes, Wire.encode(v.type, v.pts, v.payload));
    }

    @Test public void readRoundTrips() throws IOException {
        for (Vector v : vectors()) {
            Wire.Message m = Wire.read(new DataInputStream(new ByteArrayInputStream(v.bytes)));
            assertEquals(v.type, m.type);
            assertEquals(v.pts, m.ptsMicros);
            assertArrayEquals(v.payload, m.payload);
        }
    }

    @Test public void unknownTypeThrows() {
        byte[] bad = new byte[13];
        bad[0] = 0x7E;
        boolean threw = false;
        try { Wire.read(new DataInputStream(new ByteArrayInputStream(bad))); } catch (IOException e) { threw = true; }
        assertTrue(threw);
    }

    @Test public void oversizeThrows() {
        byte[] bad = new byte[13];
        bad[0] = 0x11; bad[10] = (byte) 0x90;  // 9 MB
        boolean threw = false;
        try { Wire.read(new DataInputStream(new ByteArrayInputStream(bad))); } catch (IOException e) { threw = true; }
        assertTrue(threw);
    }
}
