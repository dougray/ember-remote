package org.embertv.adb;

import java.io.File;
import java.io.IOException;
import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPrivateKey;
import java.security.interfaces.RSAPublicKey;
import java.security.spec.PKCS8EncodedKeySpec;
import java.security.spec.RSAKeyGenParameterSpec;
import java.security.spec.X509EncodedKeySpec;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.Cipher;

/**
 * An ADB RSA key. The TV asks once ("Allow USB debugging?") and remembers
 * it. Kept in the owner's private files (Ember Link's app files, or the
 * relay's data volume) and never sent anywhere but the TV.
 */
public final class AdbKey {
    /** ASN.1 DigestInfo prefix for SHA-1: adbd verifies with RSA_verify(NID_sha1, token). */
    static final byte[] SHA1_DIGEST_INFO = {
            0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14};
    private static final int WORDS = 64;  // 2048-bit modulus in 32-bit words

    private final RSAPrivateKey priv;
    private final RSAPublicKey pub;

    private AdbKey(RSAPrivateKey priv, RSAPublicKey pub) {
        this.priv = priv;
        this.pub = pub;
    }

    public static AdbKey generate() {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(new RSAKeyGenParameterSpec(2048, RSAKeyGenParameterSpec.F4));
            KeyPair kp = g.generateKeyPair();
            return new AdbKey((RSAPrivateKey) kp.getPrivate(), (RSAPublicKey) kp.getPublic());
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    public static AdbKey loadOrCreate(File dir) throws IOException {
        File privFile = new File(dir, "adbkey"), pubFile = new File(dir, "adbkey.pub.der");
        try {
            if (privFile.exists() && pubFile.exists()) {
                KeyFactory f = KeyFactory.getInstance("RSA");
                return new AdbKey(
                        (RSAPrivateKey) f.generatePrivate(new PKCS8EncodedKeySpec(Files.readAllBytes(privFile.toPath()))),
                        (RSAPublicKey) f.generatePublic(new X509EncodedKeySpec(Files.readAllBytes(pubFile.toPath()))));
            }
        } catch (IOException e) {
            throw e;
        } catch (Exception e) {
            // Unreadable key: make a new one. The TV will ask to Allow again.
        }
        AdbKey k = generate();
        // Owner-only before the key bytes go in.
        Files.deleteIfExists(privFile.toPath());
        if (!privFile.createNewFile()) throw new IOException("couldn't create " + privFile);
        privFile.setReadable(false, false);
        privFile.setWritable(false, false);
        privFile.setReadable(true, true);
        privFile.setWritable(true, true);
        Files.write(privFile.toPath(), k.priv.getEncoded());
        Files.write(pubFile.toPath(), k.pub.getEncoded());
        return k;
    }

    RSAPublicKey publicKey() { return pub; }

    /** PKCS#1 v1.5 signature over the raw 20-byte token (adbd treats it as a SHA-1 digest). */
    byte[] sign(byte[] token) {
        try {
            byte[] block = Arrays.copyOf(SHA1_DIGEST_INFO, SHA1_DIGEST_INFO.length + token.length);
            System.arraycopy(token, 0, block, SHA1_DIGEST_INFO.length, token.length);
            Cipher c = Cipher.getInstance("RSA/ECB/PKCS1Padding");
            c.init(Cipher.ENCRYPT_MODE, priv);
            return c.doFinal(block);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    /** Android's RSAPublicKey struct, base64, then " name" and a NUL: the AUTH RSAPUBLICKEY payload. */
    byte[] androidPublicKey(String name) {
        BigInteger n = pub.getModulus(), r32 = BigInteger.ONE.shiftLeft(32);
        BigInteger n0inv = n.mod(r32).modInverse(r32).negate().mod(r32);
        BigInteger rr = BigInteger.ONE.shiftLeft(WORDS * 32 * 2).mod(n);
        ByteBuffer b = ByteBuffer.allocate(4 + 4 + WORDS * 4 * 2 + 4).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(WORDS).putInt(n0inv.intValue());
        putWords(b, n);
        putWords(b, rr);
        b.putInt(pub.getPublicExponent().intValue());
        String text = Base64.getEncoder().encodeToString(b.array()) + " " + name + "\0";
        return text.getBytes(StandardCharsets.US_ASCII);
    }

    private static void putWords(ByteBuffer b, BigInteger v) {
        BigInteger mask = BigInteger.ONE.shiftLeft(32).subtract(BigInteger.ONE);
        for (int i = 0; i < WORDS; i++) b.putInt(v.shiftRight(32 * i).and(mask).intValue());
    }
}
