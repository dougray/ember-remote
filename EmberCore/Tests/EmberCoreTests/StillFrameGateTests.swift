import Testing
@testable import EmberCore

@Suite struct StillFrameGateTests {
    @Test func showsStillUntilSecondPictureOfARun() {
        var gate = StillFrameGate()
        #expect(gate.showStill)
        gate.saw(nalType: 7); gate.saw(nalType: 8)
        #expect(gate.saw(nalType: 5) == .keepStill)   // screenrecord's black first frame
        #expect(gate.showStill)
        #expect(gate.saw(nalType: 1) == .showVideo)
        #expect(!gate.showStill)
        #expect(gate.saw(nalType: 1) == .showVideo)
    }

    @Test func restartedRunGoesBackToStill() {
        var gate = StillFrameGate()
        for t: UInt8 in [7, 8, 5, 1] { gate.saw(nalType: t) }
        #expect(!gate.showStill)
        #expect(gate.saw(nalType: 7) == .newRun)
        gate.saw(nalType: 8)
        #expect(gate.saw(nalType: 5) == .keepStill)
        #expect(gate.showStill)
    }

    @Test func nonPictureUnitsChangeNothing() {
        var gate = StillFrameGate()
        for t: UInt8 in [7, 8, 5] { gate.saw(nalType: t) }
        #expect(gate.saw(nalType: 6) == .ignore)
        #expect(gate.showStill)
    }
}
