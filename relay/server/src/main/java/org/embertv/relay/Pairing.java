package org.embertv.relay;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * Pairing a watch with a 6-digit code the owner reads off the Mac.
 *
 * The code never crosses the network. The watch speaks first: a random
 * nonce plus an HMAC (keyed with the code) over the nonce and the
 * certificate fingerprint it saw. Wrong guesses count against the code, so
 * a device on the LAN without the code gets five online tries and nothing
 * to guess from offline. A right request gets a new token and the relay's
 * fingerprint, bound by an HMAC the watch checks; the watch then proves the
 * code again to activate the token.
 *
 * Known limit: someone actively intercepting the watch's Wi-Fi traffic
 * during the 10-minute window could capture the watch's request and guess
 * the 6-digit code offline from it. Accepted for a home network; a PAKE
 * would close it.
 */
public final class Pairing {
    static final Duration LIFETIME = Duration.ofMinutes(10);
    static final int MAX_WRONG = 5;
    private static final SecureRandom RANDOM = new SecureRandom();

    public record Offer(String pairingId, String token, String fingerprint, String mac, List<String> tvIds) {}

    public enum ConfirmResult { OK, WRONG, DEAD }

    private final Store store;
    private final Clock clock;
    private final String fingerprint;

    // The one open code, and the latest offer made under it.
    private String code, watchName;
    private List<String> tvIds;
    private Instant expires;
    private Offer offer;
    private int wrong;

    public Pairing(Store store, Clock clock, String fingerprint) {
        this.store = store;
        this.clock = clock;
        this.fingerprint = fingerprint;
    }

    /** Opens a new code, replacing any open one. */
    public synchronized String open(String watchName, List<String> tvIds) {
        this.code = String.format("%06d", RANDOM.nextInt(1_000_000));
        this.watchName = watchName;
        this.tvIds = List.copyOf(tvIds);
        this.expires = clock.instant().plus(LIFETIME);
        this.offer = null;
        this.wrong = 0;
        return code;
    }

    public synchronized Instant expiresAt() { return expires; }

    /**
     * Answers a watch that proved it knows the code. Empty when no code is open,
     * it expired, the nonce is malformed, or the request is wrong (which counts
     * toward the five wrong tries).
     */
    public synchronized Optional<Offer> offer(String nonce, String request) {
        if (nonce == null || !nonce.matches("[0-9a-f]{32}") || !isOpen()) return Optional.empty();
        if (!equal(request, request(code, nonce, fingerprint))) {
            if (++wrong >= MAX_WRONG) close();
            return Optional.empty();
        }
        String token = Tokens.newToken();
        offer = new Offer(randomHex(8), token, fingerprint, mac(code, nonce, fingerprint, token), tvIds);
        return Optional.of(offer);
    }

    public synchronized ConfirmResult confirm(String pairingId, String proof) {
        if (!isOpen() || offer == null || !offer.pairingId().equals(pairingId)) return ConfirmResult.DEAD;
        if (!equal(proof, proof(code, offer.token()))) {
            if (++wrong >= MAX_WRONG) {
                close();
                return ConfirmResult.DEAD;
            }
            return ConfirmResult.WRONG;
        }
        store.addWatch(watchName, Tokens.hash(offer.token()), tvIds);
        close();
        return ConfirmResult.OK;
    }

    /** The TVs a still-open offer is for (empty once confirmed or gone). */
    public synchronized List<String> pendingTvIds(String pairingId) {
        return offer != null && offer.pairingId().equals(pairingId) && isOpen() ? offer.tvIds() : List.of();
    }

    private static boolean equal(String presented, String expected) {
        return presented != null && MessageDigest.isEqual(
                presented.getBytes(StandardCharsets.US_ASCII), expected.getBytes(StandardCharsets.US_ASCII));
    }

    private boolean isOpen() {
        if (code == null) return false;
        if (clock.instant().isAfter(expires)) {
            close();
            return false;
        }
        return true;
    }

    private void close() {
        code = null;
        offer = null;
        wrong = 0;
    }

    public static String request(String code, String nonce, String fingerprint) {
        return hmac(code, "ember-pair-req-v1\n" + nonce + "\n" + fingerprint);
    }

    public static String mac(String code, String nonce, String fingerprint, String token) {
        return hmac(code, "ember-pair-v1\n" + nonce + "\n" + fingerprint + "\n" + token);
    }

    public static String proof(String code, String token) {
        return hmac(code, "ember-confirm-v1\n" + token);
    }

    private static String hmac(String key, String message) {
        try {
            Mac m = Mac.getInstance("HmacSHA256");
            m.init(new SecretKeySpec(key.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
            return HexFormat.of().formatHex(m.doFinal(message.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String randomHex(int bytes) {
        byte[] b = new byte[bytes];
        RANDOM.nextBytes(b);
        return HexFormat.of().formatHex(b);
    }
}
