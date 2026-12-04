package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import org.junit.Test;

public class MainTest {
    /** Restarting (or recreating the container) keeps the certificate, admin token and pairings. */
    @Test public void keystoreReusedOnRestart() throws Exception {
        Path data = Files.createTempDirectory("relay-data");
        String fp1, admin1, setup1;
        try (Main.Relay r = Main.start(data, 0)) {
            fp1 = r.fingerprint();
            admin1 = Store.open(data.resolve("relay.json")).adminTokenHash();
            setup1 = Files.readString(data.resolve("setup.txt"));
        }
        try (Main.Relay r = Main.start(data, 0)) {
            assertEquals(fp1, r.fingerprint());
            assertEquals(admin1, Store.open(data.resolve("relay.json")).adminTokenHash());
            assertEquals(setup1, Files.readString(data.resolve("setup.txt")));
        }
        assertTrue(fp1.matches("[0-9a-f]{64}"));
        assertNotNull(admin1);
    }

    @Test public void setupFileHasAdminTokenAndFingerprintAndIsPrivate() throws Exception {
        Path data = Files.createTempDirectory("relay-data");
        try (Main.Relay r = Main.start(data, 0)) {
            String setup = Files.readString(data.resolve("setup.txt"));
            String token = setup.lines().filter(l -> l.startsWith("admin-token=")).findFirst().orElseThrow().substring(12);
            assertTrue(Tokens.matches(token, Store.open(data.resolve("relay.json")).adminTokenHash()));
            assertTrue(setup.contains("fingerprint=" + r.fingerprint()));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(data.resolve("setup.txt"))));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(data.resolve(".kspass"))));
            assertTrue(r.port() > 0);
            // The ADB private key and the store (token hashes, TV addresses) are owner-only too.
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(data.resolve("adbkey"))));
            assertEquals("rw-------", PosixFilePermissions.toString(Files.getPosixFilePermissions(data.resolve("relay.json"))));
        }
    }
}
