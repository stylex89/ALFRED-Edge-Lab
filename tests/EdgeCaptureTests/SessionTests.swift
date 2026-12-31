import XCTest
import EdgeCapture
import EdgeMetrics

final class SessionTests: XCTestCase {
    func testNormalizationAndSigns() {
        let f = Frame(time: 1, lx: 0, ly: 255, rx: 127, ry: 128)
        XCTAssertEqual(f.left.x, -1)
        XCTAssertEqual(f.left.y, 1)
        XCTAssertEqual(f.right.x, -1.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(f.right.y, 1.0 / 255, accuracy: 1e-10)
    }

    func testRoundTripReplay() throws {
        for long in [false, true] {
            let c = Capture(source: .simulation, firmware: "ignored", profile: "ignored", longRest: long)
            var seen = [Phase]()
            for i in 0...6500 {
                if c.phase != seen.last { seen.append(c.phase) }
                if c.phase == .complete { break }
                try c.feed(Simulation.frame(tick: i, longRest: long))
            }
            XCTAssertEqual(seen, Phase.allCases)
            let result = try c.report(margin: 0.005, includePoints: true)
            XCTAssertNil(result.firmware)
            XCTAssertEqual(result.profile, "Simulation")
            XCTAssertEqual(result.left.releases, 8)
            XCTAssertEqual(result.right.releases, 8)
            XCTAssertEqual(result.left.stats.sectors, 16)
            XCTAssertTrue(result.left.stats.issues.isEmpty, result.left.stats.issues.joined())
            XCTAssertTrue(result.right.stats.issues.isEmpty, result.right.stats.issues.joined())
            XCTAssertGreaterThan(result.right.stats.candidatePercent ?? -1, result.left.stats.candidatePercent ?? 99)
            XCTAssertGreaterThan(result.left.peakOvershoot, result.left.stats.release99)
            XCTAssertGreaterThanOrEqual(result.left.neutralSeconds, long ? 30 : 4)
            XCTAssertEqual(result.points?[0].data.releases.map(\.directionIndex), Array(0..<8))
            XCTAssertTrue(result.left.cardinalReach.allSatisfy { $0 > 0.97 })
            XCTAssertTrue(result.right.cardinalReach.allSatisfy { $0 > 0.97 })
            XCTAssertLessThan(try XCTUnwrap(result.points?[0].data.travel.last?.radius), 0.15)
            let summary = try c.report(margin: 0.02)
            XCTAssertNil(summary.points)
            XCTAssertGreaterThan(summary.left.stats.candidatePercent ?? -1, result.left.stats.candidatePercent ?? 99)
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: summary.json()) as? [String:Any])
            XCTAssertEqual(json["source"] as? String, "simulation")
            XCTAssertNil(json["points"])
            XCTAssertGreaterThan(try result.json().count, try summary.json().count)
        }
    }

    func testInterruptedNeverProducesResult() throws {
        for badTime in [0, -0.01, 0.201, .nan, .infinity] {
            let c = Capture(source: .simulation, firmware: nil, profile: "")
            try c.feed(Simulation.frame(tick: 0))
            XCTAssertThrowsError(try c.feed(Frame(time: badTime, lx: 128, ly: 128, rx: 128, ry: 128)))
            XCTAssertThrowsError(try c.feed(Simulation.frame(tick: 1)))
            XCTAssertThrowsError(try c.report(margin: 0.005))
        }
    }

    func testTouchResetsNeutralAndStationaryFramesCannotCountAsReleases() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        for i in 0...900 {
            try c.feed(Frame(time: Double(i) / 100, lx: i == 380 ? 255 : 128, ly: 128, rx: 127, ry: 128))
            if i == 380 { XCTAssertTrue(c.moved); XCTAssertEqual(c.progress, 0) }
            if i == 600 { XCTAssertEqual(c.phase, .neutral) }
        }
        XCTAssertEqual(c.phase, .release)
        XCTAssertEqual(c.progress, 0)
        // Launch to the right instead of up, then wait near rest. No launch credit.
        for i in 901...1050 {
            try c.feed(Frame(time: Double(i) / 100, lx: i < 950 ? 255 : 128, ly: 128, rx: 128, ry: 128))
        }
        XCTAssertEqual(c.progress, 0)
    }
}

extension SessionTests {
    func testMissingCircleSuppressesOnlyAffectedSideAfterTimeout() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        for i in 0...6500 {
            if c.phase == .complete { break }
            let f = Simulation.frame(tick: i)
            let x = UInt8(((f.left.x + 1) * 127.5).rounded())
            let y = UInt8(((f.left.y + 1) * 127.5).rounded())
            try c.feed(c.phase == .sweep ? Frame(time: f.time, lx: x, ly: y, rx: 127, ry: 128) : f)
        }
        let report = try c.report(margin: 0.005)
        XCTAssertEqual(report.left.stats.candidatePercent, 2)
        XCTAssertNil(report.right.stats.candidatePercent)
        XCTAssertEqual(report.right.stats.sectors, 0)
        XCTAssertFalse(report.right.stats.issues.isEmpty)
        let high = try report.withMargin(0.20)
        XCTAssertEqual(high.right.stats.issues.count, report.right.stats.issues.count + 1)
        let low = try high.withMargin(0)
        XCTAssertEqual(low.right.stats.issues, report.right.stats.issues)
        XCTAssertNil(low.right.stats.candidatePercent)
        XCTAssertEqual(low.left.stats.candidatePercent, 1)
        XCTAssertEqual(try low.json(), try c.report(margin: 0).json())
    }

    func testChangingMarginRetainsMeasurementsAndLeavesOriginalUnchanged() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        for i in 0...2800 where c.phase != .complete {
            try c.feed(Simulation.frame(tick: i))
        }
        let original = try c.report(margin: 0.005, includePoints: true)
        let before = try original.json()
        var current = original
        for value in [0.20, 0.198, 0.18, 0.02, 0.005] {
            current = try current.withMargin(value)
            let recomputed = try c.report(margin: value, includePoints: true)
            XCTAssertEqual(try current.json(), try recomputed.json())
        }
        XCTAssertEqual(try original.json(), before)
        XCTAssertEqual(try current.json(), before)
        XCTAssertEqual(current.left.stats.candidatePercent, 2)
        XCTAssertEqual(current.right.stats.candidatePercent, 4)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: before) as? [String:Any])
        XCTAssertNil(json["leftMeasurement"])
        XCTAssertNil(json["rightMeasurement"])
        for value in [-0.001, 0.201, .nan, .infinity] {
            XCTAssertThrowsError(try original.withMargin(value)) {
                XCTAssertEqual($0 as? MeasurementError, .invalidMargin)
            }
        }
    }

    func testAxialFlicksDoNotCountAsSlowTravel() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        var index = 0
        while c.phase != .travel && index < 1600 {
            try c.feed(Simulation.frame(tick: index))
            index += 1
        }
        XCTAssertEqual(c.phase, .travel)
        for i in 0..<90 {
            let y: UInt8 = i == 30 ? 0 : 127
            try c.feed(Frame(time: Double(index + i) / 125, lx: 127, ly: y, rx: 128, ry: y))
        }
        XCTAssertEqual(c.progress, 0)
        XCTAssertEqual(c.guide(left: true)?.direction, Direction(0))
    }
}

extension SessionTests {
    func testNeutralRestartsCannotPostponePhaseTimeout() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        for i in 0...1200 {
            try c.feed(Frame(time: Double(i) / 10, lx: 255, ly: 128, rx: 128, ry: 128))
        }
        XCTAssertEqual(c.progress, 0)
        XCTAssertThrowsError(try c.feed(Frame(time: 120.1, lx: 128, ly: 128, rx: 128, ry: 128))) {
            guard case CaptureError.timeout = $0 else { return XCTFail("Expected phase timeout") }
        }
        XCTAssertTrue(c.failed)
        XCTAssertThrowsError(try c.report(margin: 0.005))
    }

    func testSlowReturnOrMissingTransitionRequiresNewRelease() throws {
        for skip in [true, false] {
            let c = Capture(source: .simulation, firmware: nil, profile: "")
            for tick in 0...500 { try c.feed(Simulation.frame(tick: tick)) }
            var tick = 501
            func up(_ y: UInt8, _ length: Int) throws {
                for _ in 0..<length {
                    try c.feed(Frame(time: Double(tick) / 125, lx: 128, ly: y, rx: 128, ry: 128))
                    tick += 1
                }
            }
            try up(0, 20)
            XCTAssertEqual(c.guide(left: true)?.action, .letGo)
            if skip {
                tick += 12 // 104 ms between packets would hide the entire return
            } else {
                try up(65, 40) // hold midway for 320 ms
            }
            try up(113, 70)
            XCTAssertEqual(c.guide(left: true)?.count, 0)
            XCTAssertEqual(c.guide(left: true)?.direction, Direction(0))
            XCTAssertNotNil(c.guide(left: true)?.hint)
            try up(0, 20)
            XCTAssertNil(c.guide(left: true)?.hint)
            try up(128, 70)
            XCTAssertEqual(c.guide(left: true)?.count, 1)
            XCTAssertEqual(c.guide(left: true)?.direction, Direction(1))
            XCTAssertEqual(c.guide(left: false)?.count, 0)
        }
    }

    func testRejectedFlickDoesNotOverridePlateauOfAcceptedStroke() throws {
        let c = Capture(source: .simulation, firmware: nil, profile: "")
        var tick = 0
        while c.phase != .travel && tick < 1600 {
            try c.feed(Simulation.frame(tick: tick))
            tick += 1
        }
        XCTAssertEqual(c.phase, .travel)
        func up(_ y: UInt8) throws {
            try c.feed(Frame(time: Double(tick) / 125, lx: 128, ly: y, rx: 128, ry: y))
            tick += 1
        }
        try up(128)
        try up(0)
        try up(128)
        XCTAssertEqual(c.guide(left: true)?.count, 0)
        XCTAssertNotNil(c.guide(left: true)?.hint)
        for i in 1...109 { try up(UInt8(128 - i)) }
        for _ in 0..<30 { try up(19) } // a limited stick stops at about 85%
        XCTAssertEqual(c.guide(left: true)?.action, .returnToCenter)
        XCTAssertNotNil(c.guide(left: true)?.hint)
        try up(128)
        XCTAssertEqual(c.guide(left: true)?.count, 1)
        XCTAssertNil(c.guide(left: true)?.hint)

        // Resume at the second, rightward stroke, using a fresh monotonic clock.
        for replayTick in 1638...3000 {
            if c.phase == .complete { break }
            let frame = Simulation.frame(tick: replayTick)
            func raw(_ value: Double) -> UInt8 { UInt8(((value + 1) * 127.5).rounded()) }
            try c.feed(Frame(time: Double(tick) / 125, lx: raw(frame.left.x), ly: raw(frame.left.y),
                             rx: raw(frame.right.x), ry: raw(frame.right.y)))
            tick += 1
        }
        let report = try c.report(margin: 0.005)
        XCTAssertEqual(report.left.cardinalReach.count, 4)
        XCTAssertEqual(report.left.cardinalReach[0], 108.5 / 127.5, accuracy: 1e-8)
        XCTAssertEqual(report.right.cardinalReach[0], 108.5 / 127.5, accuracy: 1e-8)
    }
}
