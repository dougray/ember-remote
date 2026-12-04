package org.embertv.adb;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.io.OutputStream;
import org.junit.Test;

public class AdbClientTest {
    static final AdbKey KEY = AdbKey.generate();

    @Test public void knownKeyConnectsAndRunsShell() throws Exception {
        try (FakeAdbd d = new FakeAdbd()) {
            d.trusted = KEY.publicKey();
            d.shell.put("shell:echo hi there", "hi there\n");
            try (AdbClient adb = new AdbClient("127.0.0.1", d.port(), KEY, 2_000, "ember-test")) {
                assertEquals(AdbClient.State.CONNECTED, adb.connect(1_000));
                assertEquals("hi there\n", adb.shell("echo hi there"));
            }
        }
    }

    /** First run: the TV shows "Allow USB debugging?"; connecting waits for the tap. */
    @Test public void newKeyWaitsForAllow() throws Exception {
        try (FakeAdbd d = new FakeAdbd()) {
            d.userAllows = true;
            d.allowDelayMs = 300;
            try (AdbClient adb = new AdbClient("127.0.0.1", d.port(), KEY, 2_000, "ember-test")) {
                assertEquals(AdbClient.State.CONNECTED, adb.connect(5_000));
            }
            assertNotNull(d.publicKeyOffered);
            assertTrue(d.publicKeyOffered.endsWith(" ember-test\0"));
        }
    }

    /** Nobody taps Allow: say so instead of hanging. */
    @Test public void noAllowMeansNeedsAllow() throws Exception {
        try (FakeAdbd d = new FakeAdbd()) {
            try (AdbClient adb = new AdbClient("127.0.0.1", d.port(), KEY, 2_000, "ember-test")) {
                long t = System.currentTimeMillis();
                assertEquals(AdbClient.State.NEEDS_ALLOW, adb.connect(400));
                assertTrue(System.currentTimeMillis() - t < 3_000);
            }
        }
    }

    @Test public void severalCommandsOnOneConnection() throws Exception {
        try (FakeAdbd d = new FakeAdbd()) {
            d.trusted = KEY.publicKey();
            d.shell.put("shell:a", "one");
            d.shell.put("shell:b", "");
            try (AdbClient adb = new AdbClient("127.0.0.1", d.port(), KEY, 2_000, "ember-test")) {
                adb.connect(1_000);
                assertEquals("one", adb.shell("a"));
                assertEquals("", adb.shell("b"));
            }
        }
    }

    @Test(expected = java.io.IOException.class) public void nothingListeningThrows() throws Exception {
        int port;
        try (java.net.ServerSocket s = new java.net.ServerSocket(0)) { port = s.getLocalPort(); }
        new AdbClient("127.0.0.1", port, KEY, 500, "ember-test").connect(500);
    }

    /** The fast key path: one open stream, each write is one WRTE the TV acknowledges. */
    @Test public void writeStreamSendsWrtePerWriteAndWaitsForOkay() throws Exception {
        try (FakeAdbd d = new FakeAdbd()) {
            d.trusted = KEY.publicKey();
            try (AdbClient adb = new AdbClient("127.0.0.1", d.port(), KEY, 2_000, "ember-test")) {
                assertEquals(AdbClient.State.CONNECTED, adb.connect(1_000));
                OutputStream s = adb.openWriteStream("exec:cat > /dev/input/event4");
                s.write(new byte[] {1, 2, 3});
                s.write(new byte[] {4, 5});
                s.close();
                long until = System.currentTimeMillis() + 2_000;
                while (!d.streamClosed && System.currentTimeMillis() < until) Thread.sleep(10);
            }
            assertEquals("exec:cat > /dev/input/event4", d.lastShell);
            assertEquals(2, d.streamWrites.size());
            assertArrayEquals(new byte[] {1, 2, 3}, d.streamWrites.get(0));
            assertArrayEquals(new byte[] {4, 5}, d.streamWrites.get(1));
            assertTrue(d.streamClosed);
        }
    }
}
