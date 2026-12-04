import Foundation

public struct NALUnit: Sendable {
    /// nal_unit_type: 7 SPS, 8 PPS, 5 IDR slice, 1 non-IDR slice.
    public let type: UInt8
    /// The unit without its start code.
    public let data: Data
}

/// Splits an Annex-B H.264 byte stream into NAL units. Bytes can arrive in
/// any chunk sizes; a unit is emitted once the next start code shows where
/// it ends, and `flush()` emits the last one.
public struct H264Parser {
    private var buffer = Data()

    public init() {}

    public mutating func feed(_ d: Data) -> [NALUnit] {
        buffer.append(d)
        var units: [NALUnit] = []
        let bytes = [UInt8](buffer)
        var starts: [(code: Int, payload: Int)] = []
        var i = 0
        while i + 2 < bytes.count {
            if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
                let code = (i > 0 && bytes[i - 1] == 0) ? i - 1 : i
                starts.append((code, i + 3))
                i += 3
            } else {
                i += 1
            }
        }
        guard starts.count >= 2 else { return [] }
        for (a, b) in zip(starts, starts.dropFirst()) {
            if let unit = Self.unit(bytes[a.payload..<b.code]) { units.append(unit) }
        }
        buffer = Data(bytes[starts.last!.code...])
        return units
    }

    public mutating func flush() -> [NALUnit] {
        defer { buffer = Data() }
        let bytes = [UInt8](buffer)
        var i = 0
        while i + 2 < bytes.count, !(bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1) { i += 1 }
        guard i + 3 <= bytes.count, let unit = Self.unit(bytes[(i + 3)...]) else { return [] }
        return [unit]
    }

    private static func unit(_ slice: ArraySlice<UInt8>) -> NALUnit? {
        guard let first = slice.first else { return nil }
        return NALUnit(type: first & 0x1F, data: Data(slice))
    }
}
