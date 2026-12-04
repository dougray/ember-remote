#if os(macOS)
import CGVirtualDisplayPrivate
import CoreGraphics
import Foundation

public enum VirtualDisplayError: Error, Equatable, Sendable {
    case creationFailed
}

/// A monitor that exists only in software. macOS treats it like a plugged-in
/// display: it shows in System Settings → Displays and windows can move to
/// it. It disappears on `invalidate()`, when this object goes away, or when
/// the process exits, so windows are never stranded on it.
///
/// macOS 27 asks the user what to show on a new display (Entire Screen,
/// Window or App, Extended Display) and keeps it offline until they answer.
/// The identity is fixed per Mac (`serial`) so "Set as Default" in that
/// prompt is remembered and later sessions extend without asking.
public final class VirtualDisplay: @unchecked Sendable {
    private var display: CGVirtualDisplay?
    public let displayID: CGDirectDisplayID

    /// Sized like a 55-inch 16:9 panel so macOS picks sensible scaling.
    static let sizeInMillimeters = CGSize(width: 1218, height: 685)

    /// Ember's display identity. Must stay the same between sessions.
    public static let vendorID: UInt32 = 0xE3BE
    public static let productID: UInt32 = 0x0001

    public init(name: String, width: Int, height: Int, refreshRate: Double = 60, serial: UInt32 = 1) throws {
        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.queue = DispatchQueue(label: "org.embertv.virtual-display")
        descriptor.name = name
        descriptor.maxPixelsWide = UInt32(width)
        descriptor.maxPixelsHigh = UInt32(height)
        descriptor.sizeInMillimeters = Self.sizeInMillimeters
        descriptor.vendorID = Self.vendorID
        descriptor.productID = Self.productID
        descriptor.serialNum = serial
        guard let display = CGVirtualDisplay(descriptor: descriptor) else {
            throw VirtualDisplayError.creationFailed
        }
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 0
        settings.modes = [CGVirtualDisplayMode(width: UInt(width), height: UInt(height), refreshRate: refreshRate)]
        guard display.apply(settings) else { throw VirtualDisplayError.creationFailed }
        self.display = display
        displayID = display.displayID
    }

    public enum Arrangement: Equatable, Sendable {
        /// macOS is still waiting for the user to answer its prompt.
        case waitingForChoice
        case extended
        /// The user chose to mirror; this display shows another one.
        case mirroring(CGDirectDisplayID)
    }

    public var arrangement: Arrangement {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(32, &ids, &count)
        guard ids.prefix(Int(count)).contains(displayID) else { return .waitingForChoice }
        let source = CGDisplayMirrorsDisplay(displayID)
        return source == kCGNullDirectDisplay ? .extended : .mirroring(source)
    }

    /// Polls until the user has answered macOS's prompt, or `timeout` passes.
    public func waitForArrangement(timeout: Double, poll: Double = 0.25) async -> Arrangement {
        let deadline = Date().addingTimeInterval(timeout)
        var a = arrangement
        while a == .waitingForChoice, Date() < deadline, !Task.isCancelled, !invalidated {
            try? await Task.sleep(for: .seconds(poll))
            a = arrangement
        }
        return a
    }

    public func invalidate() {
        display = nil
        invalidated = true
    }

    private var invalidated = false

    deinit { display = nil }
}
#endif
