import Foundation

/// Messages between the Mac and the Ember Receiver app on the TV.
/// Each is a 13-byte header (type, presentation time in µs, payload length;
/// big-endian) followed by the payload. The receiver's Wire.java must
/// produce the same bytes; both test suites check Fixtures/wire-vectors.txt.
public enum WireType: UInt8, Sendable {
    case hello = 0x01
    case videoConfig = 0x10, videoFrame = 0x11
    case audioConfig = 0x20, audioFrame = 0x21
    case ping = 0x30, pong = 0x31, keyframeRequest = 0x32, frameAck = 0x33
    case bye = 0x3F
}

public struct WireMessage: Equatable, Sendable {
    public let type: WireType
    public let ptsMicros: UInt64
    public let payload: Data

    public init(type: WireType, ptsMicros: UInt64 = 0, payload: Data = Data()) {
        self.type = type
        self.ptsMicros = ptsMicros
        self.payload = payload
    }
}

public enum WireError: Error, Equatable, Sendable {
    case unknownType(UInt8)
    case tooLarge(Int)
}

public enum Wire {
    public static let version: UInt8 = 1
    public static let headerSize = 13
    public static let maxPayload = 8 << 20

    public static func encode(_ m: WireMessage) -> Data {
        var d = Data(capacity: headerSize + m.payload.count)
        d.append(m.type.rawValue)
        d.append(be64: m.ptsMicros)
        d.append(be32: UInt32(m.payload.count))
        d.append(m.payload)
        return d
    }
}

/// Turns a byte stream back into messages, whatever the chunk sizes.
public struct WireDecoder: Sendable {
    private var buffer = Data()

    public init() {}

    public mutating func feed(_ d: Data) throws -> [WireMessage] {
        buffer.append(d)
        var out: [WireMessage] = []
        var offset = buffer.startIndex
        while buffer.endIndex - offset >= Wire.headerSize {
            let rawType = buffer[offset]
            guard let type = WireType(rawValue: rawType) else { throw WireError.unknownType(rawType) }
            let rel = offset - buffer.startIndex
            let pts = buffer.be64(at: rel + 1)
            let length = Int(buffer.be32(at: rel + 9))
            guard length <= Wire.maxPayload else { throw WireError.tooLarge(length) }
            let start = offset + Wire.headerSize
            guard buffer.endIndex - start >= length else { break }
            out.append(WireMessage(type: type, ptsMicros: pts, payload: Data(buffer[start..<(start + length)])))
            offset = start + length
        }
        buffer = Data(buffer[offset...])
        return out
    }
}

/// The receiver's first message: who it is and what it can decode.
public struct Hello: Codable, Equatable, Sendable {
    public var version: Int
    public var name: String
    public var maxWidth: Int
    public var maxHeight: Int
    public var hevc: Bool

    public init(version: Int, name: String, maxWidth: Int, maxHeight: Int, hevc: Bool) {
        self.version = version
        self.name = name
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.hevc = hevc
    }

    /// Sorted keys, no spaces, so Swift and Java agree byte for byte.
    public static func encode(_ h: Hello) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(h)
    }

    public static func decode(_ d: Data) throws -> Hello {
        try JSONDecoder().decode(Hello.self, from: d)
    }
}

extension Data {
    mutating func append(be32 v: UInt32) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
    mutating func append(be64 v: UInt64) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }
    mutating func append(be16 v: UInt16) { Swift.withUnsafeBytes(of: v.bigEndian) { append(contentsOf: $0) } }

    func be32(at i: Int) -> UInt32 {
        (startIndex + i..<startIndex + i + 4).reduce(UInt32(0)) { $0 << 8 | UInt32(self[$1]) }
    }

    func be64(at i: Int) -> UInt64 {
        (startIndex + i..<startIndex + i + 8).reduce(UInt64(0)) { $0 << 8 | UInt64(self[$1]) }
    }
}
