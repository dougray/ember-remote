import Foundation

/// Linux `struct input_event`, as written to /dev/input/eventN: a timeval
/// (zero; the kernel stamps its own), then type, code and value. 16 bytes
/// from a 32-bit process, 24 from a 64-bit one.
enum InputEvent {
    static func encode(type: UInt16, code: UInt16, value: Int32, size: Int) -> Data {
        var d = Data(count: size - 8)
        d.append(le16: type)
        d.append(le16: code)
        d.append(le32: UInt32(bitPattern: value))
        return d
    }

    /// Key down, sync, key up, sync.
    static func press(code: Int, size: Int) -> Data {
        let c = UInt16(code)
        return encode(type: 1, code: c, value: 1, size: size) + encode(type: 0, code: 0, value: 0, size: size)
            + encode(type: 1, code: c, value: 0, size: size) + encode(type: 0, code: 0, value: 0, size: size)
    }

    /// Event size for the TV's userspace, from ro.product.cpu.abi.
    static func size(forABI abi: String) -> Int {
        abi.contains("64") ? 24 : 16
    }
}
