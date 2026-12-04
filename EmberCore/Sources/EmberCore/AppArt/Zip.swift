import Compression
import Foundation

/// Reads byte ranges of a file that lives somewhere else (on the TV).
public protocol RemoteFileReader: Sendable {
    func size(of path: String) async throws -> Int
    func read(_ path: String, offset: Int, length: Int) async throws -> Data
}

/// Reads files on the TV with `dd`, in 4 KB blocks.
public struct ADBFileReader: RemoteFileReader {
    static let block = 4096
    let client: ADBClient
    let address: DeviceAddress

    public init(client: ADBClient, address: DeviceAddress) {
        self.client = client
        self.address = address
    }

    public func size(of path: String) async throws -> Int {
        let out = try await client.shell(address, "stat -c %s '\(path)'")
        guard let n = Int(out.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ZipError.unreadable(path)
        }
        return n
    }

    public func read(_ path: String, offset: Int, length: Int) async throws -> Data {
        let skip = offset / Self.block
        let within = offset - skip * Self.block
        let count = (within + length + Self.block - 1) / Self.block
        let data = try await client.execOut(address, "dd if='\(path)' bs=\(Self.block) skip=\(skip) count=\(count) 2>/dev/null")
        guard data.count >= within else { return Data() }
        return Data(data[within..<min(data.count, within + length)])
    }
}

public enum ZipError: Error, Equatable, Sendable {
    case notAZip
    case unsupported(String)
    case unreadable(String)
}

public struct ZipEntry: Sendable, Hashable {
    public let name: String
    let method: UInt16
    let compressedSize: Int
    let size: Int
    let localHeaderOffset: Int
}

/// Just enough ZIP to pull a few small files out of a large APK without
/// downloading the whole thing.
public struct ZipReader: Sendable {
    let reader: RemoteFileReader
    let path: String

    public init(reader: RemoteFileReader, path: String) {
        self.reader = reader
        self.path = path
    }

    public func entries() async throws -> [ZipEntry] {
        let size = try await reader.size(of: path)
        let tailLength = min(size, 22 + 65_535)
        let tail = try await reader.read(path, offset: size - tailLength, length: tailLength)
        guard tail.count >= 22, let eocd = Self.lastIndex(of: [0x50, 0x4B, 0x05, 0x06], in: tail) else {
            throw ZipError.notAZip
        }
        let count = Int(tail.u16(eocd + 10))
        let cdSize = Int(tail.u32(eocd + 12))
        let cdOffset = Int(tail.u32(eocd + 16))
        guard cdOffset != 0xFFFF_FFFF else { throw ZipError.unsupported("ZIP64") }
        let cd = try await reader.read(path, offset: cdOffset, length: cdSize)
        var entries: [ZipEntry] = []
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= cd.count, cd.u32(p) == 0x0201_4B50 else { throw ZipError.notAZip }
            let nameLen = Int(cd.u16(p + 28)), extraLen = Int(cd.u16(p + 30)), commentLen = Int(cd.u16(p + 32))
            guard p + 46 + nameLen <= cd.count else { throw ZipError.notAZip }
            entries.append(ZipEntry(
                name: String(decoding: cd[(cd.startIndex + p + 46)..<(cd.startIndex + p + 46 + nameLen)], as: UTF8.self),
                method: cd.u16(p + 10),
                compressedSize: Int(cd.u32(p + 20)),
                size: Int(cd.u32(p + 24)),
                localHeaderOffset: Int(cd.u32(p + 42))))
            p += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    public func extract(_ e: ZipEntry) async throws -> Data {
        // One read covers the header, the name and a typical extra field.
        let guess = 30 + e.name.utf8.count + 64
        var chunk = try await reader.read(path, offset: e.localHeaderOffset, length: guess + e.compressedSize)
        guard chunk.count >= 30, chunk.u32(0) == 0x0403_4B50 else { throw ZipError.notAZip }
        let start = 30 + Int(chunk.u16(26)) + Int(chunk.u16(28))
        if start + e.compressedSize > chunk.count {
            chunk = try await reader.read(path, offset: e.localHeaderOffset, length: start + e.compressedSize)
        }
        guard start + e.compressedSize <= chunk.count else { throw ZipError.unreadable(e.name) }
        let body = Data(chunk[(chunk.startIndex + start)..<(chunk.startIndex + start + e.compressedSize)])
        switch e.method {
        case 0: return body
        case 8: return try Self.inflate(body, size: e.size)
        default: throw ZipError.unsupported("compression method \(e.method)")
        }
    }

    static func inflate(_ data: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var out = Data(count: size)
        let written = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ZipError.unreadable("deflate") }
        return out
    }

    static func lastIndex(of sig: [UInt8], in d: Data) -> Int? {
        let bytes = [UInt8](d)
        var i = bytes.count - 22
        while i >= 0 {
            if bytes[i] == sig[0], bytes[i + 1] == sig[1], bytes[i + 2] == sig[2], bytes[i + 3] == sig[3] { return i }
            i -= 1
        }
        return nil
    }
}

/// Writes an uncompressed ZIP. Used to hand aapt a two-file stand-in APK.
public enum ZipWriter {
    public static func writeStored(_ files: [String: Data], to url: URL) throws {
        var out = Data(), central = Data()
        for (name, data) in files.sorted(by: { $0.key < $1.key }) {
            let nameBytes = Data(name.utf8)
            let crc = CRC32.checksum(data)
            let offset = UInt32(out.count)
            out.append(le32: 0x0403_4B50); out.append(le16: 20); out.append(le16: 0); out.append(le16: 0)
            out.append(le16: 0); out.append(le16: 0)
            out.append(le32: crc); out.append(le32: UInt32(data.count)); out.append(le32: UInt32(data.count))
            out.append(le16: UInt16(nameBytes.count)); out.append(le16: 0)
            out.append(nameBytes); out.append(data)

            central.append(le32: 0x0201_4B50); central.append(le16: 20); central.append(le16: 20)
            central.append(le16: 0); central.append(le16: 0); central.append(le16: 0); central.append(le16: 0)
            central.append(le32: crc); central.append(le32: UInt32(data.count)); central.append(le32: UInt32(data.count))
            central.append(le16: UInt16(nameBytes.count)); central.append(le16: 0); central.append(le16: 0)
            central.append(le16: 0); central.append(le16: 0); central.append(le32: 0); central.append(le32: offset)
            central.append(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        out.append(le32: 0x0605_4B50); out.append(le16: 0); out.append(le16: 0)
        out.append(le16: UInt16(files.count)); out.append(le16: UInt16(files.count))
        out.append(le32: UInt32(central.count)); out.append(le32: cdOffset); out.append(le16: 0)
        try out.write(to: url)
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

extension Data {
    func u16(_ i: Int) -> UInt16 {
        UInt16(self[startIndex + i]) | UInt16(self[startIndex + i + 1]) << 8
    }

    func u32(_ i: Int) -> UInt32 {
        UInt32(u16(i)) | UInt32(u16(i + 2)) << 16
    }

    mutating func append(le16 v: UInt16) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
    mutating func append(le32 v: UInt32) { Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) } }
}
