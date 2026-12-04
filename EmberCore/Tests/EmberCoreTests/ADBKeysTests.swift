import Foundation
import Security
import Testing
@testable import EmberCore

/// A throwaway RSA-2048 key, made fresh per run: no private key is ever committed.
func makeTestKey() -> SecKey {
    let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
    return SecKeyCreateRandomKey(attrs as CFDictionary, nil)!
}

@Suite struct ADBKeysTests {
    nonisolated(unsafe) static let key = makeTestKey()   // SecKey is immutable

    /// Android's RSAPublicKey struct: len, n0inv, n[64], rr[64], exponent, little-endian words.
    @Test func publicKeyIsAndroidsFormat() throws {
        let keys = ADBKeys(privateKey: Self.key)
        let text = String(decoding: keys.androidPublicKey(name: "test"), as: UTF8.self)
        #expect(text.hasSuffix(" test\0"))
        let raw = try #require(Data(base64Encoded: String(text.prefix { $0 != " " })))
        #expect(raw.count == 524)
        func word(_ i: Int) -> UInt32 { raw.subdata(in: i..<(i + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian }
        #expect(word(0) == 64)
        let n = try RSAMath.modulusWords(of: SecKeyCopyPublicKey(Self.key)!)
        #expect((0..<64).map { word(8 + 4 * $0) } == n)
        #expect(n[0] &* word(4) == 0xFFFF_FFFF)                  // n0inv = -1 / n[0] mod 2^32
        #expect((0..<64).map { word(264 + 4 * $0) } == RSAMath.rr(n))
        #expect(word(520) == 65537)
    }

    @Test func signatureVerifies() throws {
        let keys = ADBKeys(privateKey: Self.key)
        let token = Data((0..<20).map { UInt8($0 * 7 & 0xff) })
        let sig = try keys.sign(token: token)
        #expect(sig.count == 256)
        var err: Unmanaged<CFError>?
        let ok = SecKeyVerifySignature(SecKeyCopyPublicKey(Self.key)!, .rsaSignatureDigestPKCS1v15SHA1,
                                       token as CFData, sig as CFData, &err)
        #expect(ok)
    }

    /// The bignum helpers against plain 64-bit arithmetic on 2-word moduli.
    @Test func rrMatchesSmallArithmetic() {
        for n64: UInt64 in [0x7FFF_FFFF_FFFF_FFE7, 0x4000_0000_0000_0039, 0x5A5A_5A5A_1234_5679] {
            let n = [UInt32(truncatingIfNeeded: n64), UInt32(n64 >> 32)]
            var r: UInt64 = 1
            for _ in 0..<128 { r = (r << 1) % n64 }              // 2^128 mod n, n < 2^63 so no overflow
            #expect(RSAMath.rr(n) == [UInt32(truncatingIfNeeded: r), UInt32(r >> 32)])
        }
    }

    @Test func n0invForOddWords() {
        for n0: UInt32 in [1, 3, 0xFFFF_FFFF, 0x1234_5679, 0x8000_0001] {
            #expect(n0 &* RSAMath.n0inv(n0) == 0xFFFF_FFFF)
        }
    }
}
