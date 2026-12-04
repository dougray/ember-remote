import Testing
@testable import RelayKit

/// The wire contract's test vector; the relay's PairingTest checks the same numbers.
struct PairingCryptoTests {
    let nonce = "00112233445566778899aabbccddeeff"
    let fp = String(repeating: "ab", count: 32)

    @Test func macMatchesContractVector() {
        #expect(PairingCrypto.mac(code: "123456", nonce: nonce, fingerprint: fp, token: "tok")
                == "8bf858d2951064e32042e4ac2defb9ad1cfd6f553a345617307dc2563aac4953")
    }

    @Test func proofMatchesContractVector() {
        #expect(PairingCrypto.proof(code: "123456", token: "tok")
                == "1c1c0de7b8c04b56f25b9a3003907f2e8bc783a01314fb742c02d5ebd752cb68")
    }

    @Test func requestMatchesContractVector() {
        #expect(PairingCrypto.request(code: "123456", nonce: nonce, fingerprint: fp)
                == "ec668f2935048f8aa0017566ce644a185299f8ae3883049de8289a94d4dc4929")
    }

    @Test func nonceIs32LowercaseHex() {
        let n = PairingCrypto.newNonce()
        #expect(n.count == 32)
        #expect(n.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(n != PairingCrypto.newNonce())
    }
}
