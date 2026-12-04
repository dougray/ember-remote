import Foundation
import Security

/// Just enough big-number arithmetic for Android's RSA public-key format,
/// which stores the modulus with two Montgomery helpers: n0inv and R² mod n.
enum RSAMath {
    /// The modulus as little-endian 32-bit words, from the key's PKCS#1 form
    /// (SEQUENCE { INTEGER n, INTEGER e }).
    static func modulusWords(of publicKey: SecKey, words: Int = 64) throws -> [UInt32] {
        guard let der = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else {
            throw ADBError.failed("ADB key: no public key")
        }
        var i = der.startIndex
        func byte() throws -> UInt8 {
            guard i < der.endIndex else { throw ADBError.failed("ADB key: bad public key") }
            defer { i += 1 }
            return der[i]
        }
        func length() throws -> Int {
            let first = try byte()
            if first < 0x80 { return Int(first) }
            var n = 0
            for _ in 0..<(first & 0x7f) { n = n << 8 | Int(try byte()) }
            return n
        }
        guard try byte() == 0x30 else { throw ADBError.failed("ADB key: bad public key") }
        _ = try length()
        guard try byte() == 0x02 else { throw ADBError.failed("ADB key: bad public key") }
        let len = try length()
        guard i + len <= der.endIndex else { throw ADBError.failed("ADB key: bad public key") }
        let big = Array(der[i..<(i + len)].drop { $0 == 0 })
        guard big.count <= words * 4 else { throw ADBError.failed("ADB key: modulus too large") }
        var out = [UInt32](repeating: 0, count: words)
        for (k, b) in big.reversed().enumerated() { out[k / 4] |= UInt32(b) << (8 * (k % 4)) }
        return out
    }

    /// −1 / n0 mod 2³² for odd n0, by Newton's iteration (each step doubles the correct bits).
    static func n0inv(_ n0: UInt32) -> UInt32 {
        var inv: UInt32 = n0                 // right to 3 bits for any odd n0
        for _ in 0..<5 { inv = inv &* (2 &- n0 &* inv) }
        return 0 &- inv
    }

    /// R² mod n with R = 2^(32·words), by doubling and reducing 2·32·words times.
    static func rr(_ n: [UInt32]) -> [UInt32] {
        var r = [UInt32](repeating: 0, count: n.count + 1)
        r[0] = 1
        let m = n + [0]
        for _ in 0..<(64 * n.count) {
            var carry: UInt32 = 0
            for k in 0..<r.count {
                let next = r[k] >> 31
                r[k] = r[k] << 1 | carry
                carry = next
            }
            if !less(r, m) { subtract(&r, m) }
        }
        return Array(r.prefix(n.count))
    }

    private static func less(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        for k in stride(from: a.count - 1, through: 0, by: -1) where a[k] != b[k] { return a[k] < b[k] }
        return false
    }

    private static func subtract(_ a: inout [UInt32], _ b: [UInt32]) {
        var borrow: UInt64 = 0
        for k in 0..<a.count {
            let d = UInt64(a[k]) &- UInt64(b[k]) &- borrow
            a[k] = UInt32(truncatingIfNeeded: d)
            borrow = (d >> 63) & 1
        }
    }
}
