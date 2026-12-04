package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.nio.file.Files;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import org.junit.Before;
import org.junit.Test;

public class PairingTest {
    static final String NONCE = "00112233445566778899aabbccddeeff";
    static final String FP = "ab".repeat(32);

    /** A clock tests can move forward. */
    static final class TestClock extends Clock {
        Instant now = Instant.parse("2026-12-02T12:00:00Z");
        @Override public ZoneOffset getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(java.time.ZoneId z) { return this; }
        @Override public Instant instant() { return now; }
    }

    Store store;
    TestClock clock;
    Pairing pairing;
    Tv tv;

    @Before public void setUp() throws Exception {
        store = Store.open(Files.createTempDirectory("pairing").resolve("relay.json"));
        tv = store.addTv("Living room", "192.0.2.10", "red");
        clock = new TestClock();
        pairing = new Pairing(store, clock, FP);
    }

    /** The wire contract's test vector; RelayKit's tests check the same numbers. */
    @Test public void macMatchesContractVector() {
        assertEquals("8bf858d2951064e32042e4ac2defb9ad1cfd6f553a345617307dc2563aac4953",
                Pairing.mac("123456", NONCE, FP, "tok"));
    }

    @Test public void proofMatchesContractVector() {
        assertEquals("1c1c0de7b8c04b56f25b9a3003907f2e8bc783a01314fb742c02d5ebd752cb68",
                Pairing.proof("123456", "tok"));
    }

    @Test public void requestMatchesContractVector() {
        assertEquals("ec668f2935048f8aa0017566ce644a185299f8ae3883049de8289a94d4dc4929",
                Pairing.request("123456", NONCE, FP));
    }

    /** Anyone on the LAN can call /pair; without the code they get nothing to guess from. */
    @Test public void noOfferWithoutKnowingTheCode() {
        pairing.open("Owner watch", List.of(tv.id()));
        assertFalse(pairing.offer(NONCE, "00".repeat(32)).isPresent());
    }

    /** Guessing online is capped: five wrong requests and the code is dead. */
    @Test public void fiveWrongRequestsKillTheCode() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        for (int i = 0; i < 5; i++) assertFalse(pairing.offer(NONCE, "00".repeat(32)).isPresent());
        assertFalse(pairing.offer(NONCE, req(code)).isPresent());
    }

    /** A request made for another certificate (a man in the middle's) is a wrong guess. */
    @Test public void requestBoundToAnotherCertificateIsRefused() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        assertFalse(pairing.offer(NONCE, Pairing.request(code, NONCE, "ee".repeat(32))).isPresent());
    }

    @Test public void pendingTvIdsKnownUntilConfirmed() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        assertEquals(List.of(tv.id()), pairing.pendingTvIds(o.pairingId()));
        pairing.confirm(o.pairingId(), Pairing.proof(code, o.token()));
        assertEquals(List.of(), pairing.pendingTvIds(o.pairingId()));
    }

    static String req(String code) { return Pairing.request(code, NONCE, FP); }

    @Test public void codeIsSixDigits() {
        assertTrue(pairing.open("Owner watch", List.of(tv.id())).matches("[0-9]{6}"));
    }

    @Test public void offerCarriesAMacTheCodeHolderCanCheck() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        assertEquals(FP, o.fingerprint());
        assertEquals(Pairing.mac(code, NONCE, FP, o.token()), o.mac());
    }

    @Test public void confirmWithRightProofStoresWatch() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        assertEquals(Pairing.ConfirmResult.OK, pairing.confirm(o.pairingId(), Pairing.proof(code, o.token())));
        Watch w = store.watchForToken(o.token()).orElseThrow();
        assertEquals("Owner watch", w.name());
        assertEquals(List.of(tv.id()), w.tvIds());
        assertFalse(w.tokenHash().contains(o.token()));
    }

    @Test public void tokenInactiveUntilConfirmed() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        assertFalse(store.watchForToken(o.token()).isPresent());
    }

    @Test public void fiveWrongProofsKillPairing() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        for (int i = 0; i < 4; i++) {
            assertEquals(Pairing.ConfirmResult.WRONG, pairing.confirm(o.pairingId(), "00".repeat(32)));
        }
        assertEquals(Pairing.ConfirmResult.DEAD, pairing.confirm(o.pairingId(), "00".repeat(32)));
        assertEquals(Pairing.ConfirmResult.DEAD, pairing.confirm(o.pairingId(), Pairing.proof(code, o.token())));
        assertFalse(store.watchForToken(o.token()).isPresent());
    }

    @Test public void codeExpiresAfterTenMinutes() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        clock.now = clock.now.plus(Duration.ofMinutes(10).plusSeconds(1));
        assertFalse(pairing.offer(NONCE, req(code)).isPresent());
    }

    @Test public void confirmAfterExpiryIsDead() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        clock.now = clock.now.plus(Duration.ofMinutes(11));
        assertEquals(Pairing.ConfirmResult.DEAD, pairing.confirm(o.pairingId(), Pairing.proof(code, o.token())));
    }

    @Test public void codeIsSingleUse() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        pairing.confirm(o.pairingId(), Pairing.proof(code, o.token()));
        assertFalse(pairing.offer(NONCE, req(code)).isPresent());
    }

    @Test public void newCodeReplacesOld() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        Pairing.Offer o = pairing.offer(NONCE, req(code)).orElseThrow();
        pairing.open("Other watch", List.of(tv.id()));
        assertEquals(Pairing.ConfirmResult.DEAD, pairing.confirm(o.pairingId(), Pairing.proof(code, o.token())));
    }

    @Test public void badNonceGetsNoOffer() {
        String code = pairing.open("Owner watch", List.of(tv.id()));
        assertFalse(pairing.offer("not-hex", Pairing.request(code, "not-hex", FP)).isPresent());
        String upper = "ABCDEF0123456789ABCDEF0123456789";
        assertFalse(pairing.offer(upper, Pairing.request(code, upper, FP)).isPresent());
        assertFalse(pairing.offer(null, null).isPresent());
    }

    @Test public void noOpenCodeGetsNoOffer() {
        assertFalse(pairing.offer(NONCE, req("123456")).isPresent());
    }
}
