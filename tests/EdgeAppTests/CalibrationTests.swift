import XCTest
import EdgeCapture
import EdgeMetrics
@testable import EdgeApp

final class CalibrationTests: XCTestCase {
    func testUsesSelectedFullRunAndRejectsRestOrWrongSource() throws {
        let session = Capture(source: .simulation, firmware: nil, profile: "")
        let rest = RestCapture(source: .simulation, firmware: nil, profile: "")
        for i in 0..<3000 {
            if session.phase != .complete { try session.feed(Simulation.frame(tick: i)) }
            if !rest.complete { try rest.feed(Simulation.preview(time: Double(i) / 125)) }
        }
        let report = try session.report(margin: 0.2)
        XCTAssertNil(report.left.stats.candidatePercent)
        let run = CompletedRun(data: .full(session, report))
        let left = try Calibration(run: run, source: .simulation, left: true)
        let right = try Calibration(run: run, source: .simulation, left: false)
        XCTAssertEqual(left.x.center, report.left.stats.centerX)
        XCTAssertEqual(right.y.center, report.right.stats.centerY)
        XCTAssertNotEqual(left.x.center, right.x.center)
        XCTAssertEqual(right.x.positive, report.right.cardinalReach[1])
        XCTAssertNil(run.full?.left.stats.candidatePercent)
        XCTAssertThrowsError(try Calibration(run: nil, source: .usb, left: true))
        XCTAssertThrowsError(try Calibration(run: run, source: .usb, left: true))
        let quick = CompletedRun(data: .rest(rest, try rest.report()))
        XCTAssertThrowsError(try Calibration(run: quick, source: .simulation, left: false)) {
            XCTAssertEqual($0 as? Calibration.Problem, .restOnly)
        }
    }

    func testQualityIsIndependentPerStick() throws {
        let session = Capture(source: .simulation, firmware: nil, profile: "")
        for i in 0..<3000 where session.phase != .complete {
            if session.phase == .neutral {
                try session.feed(Frame(time: Double(i) / 125, lx: i.isMultiple(of: 2) ? 106 : 149,
                                       ly: 128, rx: 128, ry: 128))
            } else {
                try session.feed(Simulation.frame(tick: i))
            }
        }
        let run = CompletedRun(data: .full(session, try session.report(margin: 0)))
        XCTAssertThrowsError(try Calibration(run: run, source: .simulation, left: true))
        XCTAssertNoThrow(try Calibration(run: run, source: .simulation, left: false))
    }

    func testDirectionSpecificNormalizationCenterAndLimits() throws {
        let c = try Calibration(centerX: 0.03, centerY: -0.02, reach: [0.97, 0.98, 0.99, 1])
        let center = StickPoint(time: 1, x: 0.03, y: -0.02)
        XCTAssertEqual(c.preview(center, curve: .init(midpoint: 70)), StickPoint(time: 1, x: 0, y: 0))
        XCTAssertEqual(c.x.apply(0.98), 1)
        XCTAssertEqual(c.x.apply(-1), -1)
        XCTAssertEqual(c.y.apply(0.99), 1)
        XCTAssertEqual(c.y.apply(-0.97), -1)
        XCTAssertEqual(c.x.apply(0.505), 0.5, accuracy: 1e-12)
        XCTAssertEqual(c.y.apply(-0.495), -0.5, accuracy: 1e-12)
        XCTAssertEqual(c.y.apply(-1), -1)
        XCTAssertNil(c.preview(.init(time: 0, x: .nan, y: 0), curve: .init()))
        XCTAssertNil(c.preview(.init(time: 0, x: 0, y: 1.01), curve: .init()))
    }

    func testEarlyReturnUnstableCenterAndCorruptReachRejected() throws {
        let full = [1.0, 1, 1, 1]
        for i in full.indices {
            var peaks = full
            peaks[i] = 0.85
            XCTAssertThrowsError(try Calibration(centerX: 0, centerY: 0, reach: peaks)) {
                XCTAssertEqual($0 as? Calibration.Problem, .reach(i, 0.85))
            }
            peaks[i] = Calibration.minReach
            XCTAssertNoThrow(try Calibration(centerX: 0, centerY: 0, reach: peaks))
        }
        for peaks in [[], [1, 1, 1], [1, 1, 1, 1, 1], [1, 1, Double.nan, 1], [1, 1, 1, 1.02]] {
            XCTAssertThrowsError(try Calibration(centerX: 0, centerY: 0, reach: peaks))
        }
        XCTAssertThrowsError(try Calibration(centerX: 0.08, centerY: -0.08, reach: full))
        XCTAssertThrowsError(try Calibration(centerX: .nan, centerY: 0, reach: full))
        XCTAssertThrowsError(try Calibration(centerX: 0, centerY: -0.08, reach: [0.97, 1, 1, 1])) {
            XCTAssertEqual($0 as? Calibration.Problem, .span(0))
        }
    }

    func testCurveStrictlyIncreasingWithStableEndpointsAndDiagonals() throws {
        let c = try Calibration(centerX: 0, centerY: 0, reach: [1, 1, 1, 1])
        for settings in [-100.0, 30, 45, 50, 59, 70, 200, .nan] {
            let curve = CalibrationCurve(midpoint: settings)
            XCTAssertTrue(CalibrationCurve.limits.contains(curve.midpoint))
            XCTAssertEqual(curve.output(0), 0)
            XCTAssertEqual(curve.output(0.5), curve.midpoint / 100, accuracy: 1e-12)
            XCTAssertEqual(curve.output(1), 1)
            for i in 1...1415 {
                XCTAssertGreaterThan(curve.output(Double(i) / 1000), curve.output(Double(i - 1) / 1000))
            }
            let diagonal = StickPoint(time: 3, x: 1, y: -1)
            XCTAssertEqual(c.preview(diagonal, curve: curve), diagonal)
            let p = StickPoint(time: 4, x: -0.3, y: 0.4)
            let result = try XCTUnwrap(c.preview(p, curve: curve))
            XCTAssertEqual(result.radius, curve.output(0.5), accuracy: 1e-12)
            XCTAssertEqual(result.x / result.y, -0.75, accuracy: 1e-12)
            XCTAssertEqual(result.time, p.time)
        }
    }
}
