package org.embertv.home;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.spec.KeySpec;
import java.util.Base64;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/**
 * The PIN that guards switching profiles from a kids screen. Set from the
 * Mac (PinReceiver), never on the TV, so a child can't pick it. Only a
 * salted PBKDF2 hash is kept, in this profile's private storage. Five wrong
 * tries lock it for a minute; the count is stored, so restarting Ember Home
 * doesn't reset it.
 */
final class PinStore {
    interface Storage {
        String get(String key);
        void put(String key, String value);
    }

    enum Result { OK, WRONG, LOCKED, NOT_SET }

    static final int MAX_WRONG = 5;
    static final long LOCK_MS = 60_000;
    private static final int ITERATIONS = 20_000, KEY_BITS = 256;
    private static final String SALT = "salt", HASH = "hash", WRONG_COUNT = "wrong", LOCKED_UNTIL = "lockedUntil";

    private final Storage storage;

    PinStore(Storage storage) { this.storage = storage; }

    boolean isSet() { return storage.get(HASH) != null; }

    /** 4 to 8 digits; false (and nothing changes) otherwise. */
    boolean set(String pin) {
        if (pin == null || !pin.matches("[0-9]{4,8}")) return false;
        byte[] salt = new byte[16];
        new SecureRandom().nextBytes(salt);
        storage.put(SALT, Base64.getEncoder().encodeToString(salt));
        storage.put(HASH, Base64.getEncoder().encodeToString(hash(pin, salt)));
        storage.put(WRONG_COUNT, "0");
        storage.put(LOCKED_UNTIL, "0");
        return true;
    }

    Result check(String pin, long nowMillis) {
        String salt = storage.get(SALT), hash = storage.get(HASH);
        if (salt == null || hash == null) return Result.NOT_SET;
        if (nowMillis < number(LOCKED_UNTIL)) return Result.LOCKED;
        boolean right = pin != null && MessageDigest.isEqual(
                hash(pin, Base64.getDecoder().decode(salt)), Base64.getDecoder().decode(hash));
        if (right) {
            storage.put(WRONG_COUNT, "0");
            return Result.OK;
        }
        long wrong = number(WRONG_COUNT) + 1;
        if (wrong >= MAX_WRONG) {
            storage.put(LOCKED_UNTIL, Long.toString(nowMillis + LOCK_MS));
            wrong = 0;
        }
        storage.put(WRONG_COUNT, Long.toString(wrong));
        return Result.WRONG;
    }

    private long number(String key) {
        try {
            String v = storage.get(key);
            return v == null ? 0 : Long.parseLong(v);
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    private static byte[] hash(String pin, byte[] salt) {
        try {
            KeySpec spec = new PBEKeySpec(pin.toCharArray(), salt, ITERATIONS, KEY_BITS);
            return SecretKeyFactory.getInstance("PBKDF2WithHmacSHA1").generateSecret(spec).getEncoded();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
