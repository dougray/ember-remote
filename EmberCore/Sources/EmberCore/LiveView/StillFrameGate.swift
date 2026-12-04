/// Decides when the live view shows a screenshot instead of video.
///
/// Every screenrecord run opens with SPS, PPS and a black picture, and on a
/// still screen sends nothing after it. So the screenshot stays up until a
/// run's second picture proves the video is showing real content.
public struct StillFrameGate: Sendable {
    public enum Change: Equatable, Sendable {
        /// A new run began: take a fresh screenshot and show it.
        case newRun
        case keepStill
        case showVideo
        case ignore
    }

    private var picturesThisRun = 0

    public init() {}

    public var showStill: Bool { picturesThisRun < 2 }

    @discardableResult
    public mutating func saw(nalType: UInt8) -> Change {
        switch nalType {
        case 7:
            picturesThisRun = 0
            return .newRun
        case 1, 5:
            picturesThisRun += 1
            return showStill ? .keepStill : .showVideo
        default:
            return .ignore
        }
    }
}
