package org.embertv.adb;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.io.File;
import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.interfaces.RSAPublicKey;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.Cipher;
import org.junit.Test;

public class AdbKeyTest {
    static final AdbKey KEY = AdbKey.generate();

    /** Android's RSAPublicKey struct: len, n0inv, n[64], rr[64], exponent, little-endian words. */
    @Test public void publicKeyIsAndroidsFormat() {
        String text = new String(KEY.androidPublicKey("ember-link"), StandardCharsets.US_ASCII);
        assertTrue(text.endsWith(" ember-link\0"));
        byte[] raw = Base64.getDecoder().decode(text.substring(0, text.indexOf(' ')));
        assertEquals(524, raw.length);
        ByteBuffer b = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
        assertEquals(64, b.getInt(0));
        BigInteger n = KEY.publicKey().getModulus();
        long n0 = n.longValue() & 0xffffffffL;
        long n0inv = b.getInt(4) & 0xffffffffL;
        assertEquals(0xffffffffL, (n0 * n0inv) & 0xffffffffL);   // n0inv = -1 / n[0] mod 2^32
        assertEquals(n, words(raw, 8));
        assertEquals(BigInteger.ONE.shiftLeft(4096).mod(n), words(raw, 8 + 256));  // rr = R^2 mod n
        assertEquals(65537, b.getInt(8 + 512));
    }

    /** adbd checks RSA_verify(NID_sha1, token): PKCS#1 v1.5 over SHA-1's DigestInfo and the raw token. */
    @Test public void signatureIsPkcs1OverTheRawToken() throws Exception {
        byte[] token = new byte[20];
        Arrays.fill(token, (byte) 7);
        byte[] sig = KEY.sign(token);
        Cipher c = Cipher.getInstance("RSA/ECB/PKCS1Padding");
        c.init(Cipher.DECRYPT_MODE, KEY.publicKey());
        byte[] plain = c.doFinal(sig);
        assertArrayEquals(concat(AdbKey.SHA1_DIGEST_INFO, token), plain);
    }

    @Test public void savesAndLoads() throws Exception {
        File dir = Files.createTempDirectory("adbkey").toFile();
        AdbKey a = AdbKey.loadOrCreate(dir);
        AdbKey b = AdbKey.loadOrCreate(dir);
        assertEquals(a.publicKey(), b.publicKey());
    }

    static BigInteger words(byte[] raw, int offset) {
        byte[] be = new byte[256];
        for (int i = 0; i < 256; i++) be[255 - i] = raw[offset + i];
        return new BigInteger(1, be);
    }

    static byte[] concat(byte[] a, byte[] b) {
        byte[] out = Arrays.copyOf(a, a.length + b.length);
        System.arraycopy(b, 0, out, a.length, b.length);
        return out;
    }

}
