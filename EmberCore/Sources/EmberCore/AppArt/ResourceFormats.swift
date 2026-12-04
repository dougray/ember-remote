import Foundation

/// Android's compiled resource formats, read only as far as app art needs:
/// the binary manifest (AXML) and the resource table (resources.arsc).
/// Every read is bounds-checked; a malformed file throws, never crashes.
enum ResourceFormatError: Error, Equatable { case malformed(String) }

/// Little-endian reads at absolute offsets in a byte buffer.
struct ByteView {
    let bytes: [UInt8]
    init(_ d: Data) { bytes = [UInt8](d) }

    func u8(_ at: Int) throws -> UInt8 {
        guard at >= 0, at < bytes.count else { throw ResourceFormatError.malformed("read past end") }
        return bytes[at]
    }
    func u16(_ at: Int) throws -> UInt16 { UInt16(try u8(at)) | UInt16(try u8(at + 1)) << 8 }
    func u32(_ at: Int) throws -> UInt32 { UInt32(try u16(at)) | UInt32(try u16(at + 2)) << 16 }
    func slice(_ at: Int, _ n: Int) throws -> ArraySlice<UInt8> {
        guard at >= 0, n >= 0, at + n <= bytes.count else { throw ResourceFormatError.malformed("read past end") }
        return bytes[at..<(at + n)]
    }
}

/// A chunk header: type, header size, total size, at `start`.
struct Chunk {
    let start: Int, type: UInt16, headerSize: Int, size: Int
    var end: Int { start + size }
    var body: Int { start + headerSize }

    init(_ v: ByteView, at start: Int, limit: Int) throws {
        self.start = start
        type = try v.u16(start)
        headerSize = Int(try v.u16(start + 2))
        size = Int(try v.u32(start + 4))
        guard headerSize >= 8, size >= headerSize, start + size <= limit else { throw ResourceFormatError.malformed("bad chunk") }
    }

    /// The chunks directly inside this one.
    func children(_ v: ByteView) throws -> [Chunk] {
        var out: [Chunk] = []
        var at = body
        while at + 8 <= end {
            let c = try Chunk(v, at: at, limit: end)
            out.append(c)
            at = c.end
        }
        return out
    }
}

/// A ResStringPool (UTF-8 or UTF-16).
struct StringPool {
    let strings: [String]

    init(_ v: ByteView, _ c: Chunk) throws {
        guard c.type == 0x0001 else { throw ResourceFormatError.malformed("expected a string pool") }
        let count = Int(try v.u32(c.start + 8))
        let utf8 = try v.u32(c.start + 16) & 0x100 != 0
        let stringsStart = c.start + Int(try v.u32(c.start + 20))
        guard count < 1_000_000 else { throw ResourceFormatError.malformed("string pool too large") }
        var out: [String] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            var at = stringsStart + Int(try v.u32(c.body + 4 * i))
            if utf8 {
                func len() throws -> Int {
                    let b = Int(try v.u8(at)); at += 1
                    if b & 0x80 == 0 { return b }
                    let b2 = Int(try v.u8(at)); at += 1
                    return (b & 0x7f) << 8 | b2
                }
                _ = try len()                 // UTF-16 length, unused
                let n = try len()
                out.append(String(decoding: try v.slice(at, n), as: UTF8.self))
            } else {
                var n = Int(try v.u16(at)); at += 2
                if n & 0x8000 != 0 { n = (n & 0x7fff) << 16 | Int(try v.u16(at)); at += 2 }
                var units: [UInt16] = []
                units.reserveCapacity(n)
                for k in 0..<n { units.append(try v.u16(at + 2 * k)) }
                out.append(String(decoding: units, as: UTF16.self))
            }
        }
        strings = out
    }

    subscript(_ i: UInt32) -> String? { Int(i) < strings.count ? strings[Int(i)] : nil }
}

/// A Res_value, as far as Ember cares.
enum ResValue: Equatable {
    case string(String)
    case reference(UInt32)
    case other

    static func read(_ v: ByteView, at: Int, pool: StringPool) throws -> ResValue {
        let type = try v.u8(at + 3), data = try v.u32(at + 4)
        switch type {
        case 0x03: return pool[data].map(ResValue.string) ?? .other
        case 0x01: return .reference(data)
        default: return .other
        }
    }
}

/// The binary AndroidManifest.xml: the <application> element's attributes.
struct AXML {
    static let labelAttr: UInt32 = 0x0101_0001, iconAttr: UInt32 = 0x0101_0002, bannerAttr: UInt32 = 0x0101_03f2

    private var application: [UInt32: ResValue] = [:]
    private var applicationByName: [String: ResValue] = [:]

    init(_ data: Data) throws {
        let v = ByteView(data)
        let root = try Chunk(v, at: 0, limit: data.count)
        guard root.type == 0x0003 else { throw ResourceFormatError.malformed("not a binary manifest") }
        var pool: StringPool?
        var resourceIDs: [UInt32] = []
        for c in try root.children(v) {
            switch c.type {
            case 0x0001:
                pool = try StringPool(v, c)
            case 0x0180:
                resourceIDs = try (0..<((c.size - c.headerSize) / 4)).map { try v.u32(c.body + 4 * $0) }
            case 0x0102:
                guard let pool else { throw ResourceFormatError.malformed("element before strings") }
                guard pool[try v.u32(c.body + 4)] == "application" else { continue }
                let attrStart = Int(try v.u16(c.body + 8)), attrSize = Int(try v.u16(c.body + 10))
                let attrCount = Int(try v.u16(c.body + 12))
                for k in 0..<attrCount {
                    let a = c.body + attrStart + k * attrSize
                    let name = try v.u32(a + 4)
                    let value = try ResValue.read(v, at: a + 12, pool: pool)
                    if Int(name) < resourceIDs.count { application[resourceIDs[Int(name)]] = value }
                    if let n = pool[name] { applicationByName[n] = value }
                }
                return
            default:
                continue
            }
        }
        throw ResourceFormatError.malformed("no <application> in the manifest")
    }

    func applicationAttribute(_ id: UInt32) -> ResValue? {
        if let v = application[id] { return v }
        let names: [UInt32: String] = [Self.labelAttr: "label", Self.iconAttr: "icon", Self.bannerAttr: "banner"]
        return names[id].flatMap { applicationByName[$0] }
    }
}

/// resources.arsc: every configuration's value for a resource id.
struct ARSC {
    struct Entry { let density: Int; let language: String; let value: ResValue }
    private var entries: [UInt32: [Entry]] = [:]

    init(_ data: Data) throws {
        let v = ByteView(data)
        let root = try Chunk(v, at: 0, limit: data.count)
        guard root.type == 0x0002 else { throw ResourceFormatError.malformed("not a resource table") }
        var pool: StringPool?
        for c in try root.children(v) {
            if c.type == 0x0001 { pool = try StringPool(v, c) }
            guard c.type == 0x0200, let pool else { continue }
            let packageID = try v.u32(c.start + 8)
            for t in try c.children(v) where t.type == 0x0201 {
                try readType(v, t, packageID: packageID, pool: pool)
            }
        }
    }

    private mutating func readType(_ v: ByteView, _ t: Chunk, packageID: UInt32, pool: StringPool) throws {
        let typeID = UInt32(try v.u8(t.start + 8)), flags = try v.u8(t.start + 9)
        let count = Int(try v.u32(t.start + 12)), entriesStart = t.start + Int(try v.u32(t.start + 16))
        let config = t.start + 20
        let lang = String(decoding: try v.slice(config + 8, 2).filter { $0 != 0 }, as: UTF8.self)
        let density = Int(try v.u16(config + 14))
        guard count < 1_000_000 else { throw ResourceFormatError.malformed("type too large") }
        var offsets: [(index: Int, offset: Int)] = []
        if flags & 0x01 != 0 {                                    // sparse: (index, offset/4) pairs
            for k in 0..<count {
                offsets.append((Int(try v.u16(t.body + 4 * k)), Int(try v.u16(t.body + 4 * k + 2)) * 4))
            }
        } else if flags & 0x02 != 0 {                             // 16-bit offsets, ×4
            for k in 0..<count {
                let o = try v.u16(t.body + 2 * k)
                if o != 0xffff { offsets.append((k, Int(o) * 4)) }
            }
        } else {
            for k in 0..<count {
                let o = try v.u32(t.body + 4 * k)
                if o != 0xffff_ffff { offsets.append((k, Int(o))) }
            }
        }
        for (index, offset) in offsets {
            let e = entriesStart + offset
            let entryFlags = try v.u16(e + 2)
            let value: ResValue
            if entryFlags & 0x0008 != 0 {                         // compact: type in the flags' high byte
                let type = UInt8(entryFlags >> 8), data = try v.u32(e + 4)
                value = type == 0x03 ? (pool[data].map(ResValue.string) ?? .other) : type == 0x01 ? .reference(data) : .other
            } else if entryFlags & 0x0001 != 0 {                  // a map (style, array): not needed
                continue
            } else {
                value = try ResValue.read(v, at: e + Int(try v.u16(e)), pool: pool)
            }
            let id = packageID << 24 | typeID << 16 | UInt32(index)
            entries[id, default: []].append(Entry(density: density, language: lang, value: value))
        }
    }

    func values(for id: UInt32) -> [Entry] { entries[id] ?? [] }
}
