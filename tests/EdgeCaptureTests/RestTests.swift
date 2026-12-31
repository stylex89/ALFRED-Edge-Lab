import Foundation
import XCTest
import EdgeCapture

final class RestTests: XCTestCase {
    private func fixture(_ t: Double, lx: UInt8 = 127, rx: UInt8 = 128) -> Frame {
        Frame(time: t, lx: lx, ly: 128, rx: rx, ry: 127)
    }

    private func simulation(long: Bool = false) -> RestCapture {
        RestCapture(source: .simulation, firmware: "ignored", profile: "ignored", longRest: long)
    }

    func testReplayOfBothRestDurationsAndExport() throws {
        for long in [false, true] {
            let capture = simulation(long: long)
            let seconds = long ? 30 : 10
            XCTAssertEqual(capture.duration, Double(seconds))
            XCTAssertThrowsError(try capture.report())
            for tick in 0...(seconds * Simulation.rate) {
                XCTAssertFalse(capture.complete)
                try capture.feed(Simulation.frame(tick: tick, longRest: true))
            }
            XCTAssertTrue(capture.complete)
            XCTAssertFalse(capture.moved)
            XCTAssertEqual(capture.progress, 1)
            XCTAssertThrowsError(try capture.feed(fixture(100)))
            let report = try capture.report()
            XCTAssertEqual(report.duration, Double(seconds))
            XCTAssertEqual(report.frameCount, seconds * Simulation.rate + 1)
            XCTAssertEqual(report.medianIntervalMS, 8, accuracy: 1e-8)
            XCTAssertEqual(report.maxGapMS, 8, accuracy: 1e-8)
            XCTAssertTrue(report.left.issues.isEmpty)
            XCTAssertTrue(report.right.issues.isEmpty)
            XCTAssertGreaterThan(report.right.radius99, report.left.radius99)
            XCTAssertEqual(report.left.timeline.count, 80)
            XCTAssertEqual(report.right.timeline.max(), report.right.maxRadius)
            XCTAssertNil(report.points)
            XCTAssertNil(report.firmware)
            XCTAssertEqual(report.profile, "Simulation")
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: report.json()) as? [String: Any])
            XCTAssertEqual(json["source"] as? String, "simulation")
            XCTAssertEqual(json["testType"] as? String, "neutral")
            XCTAssertNil(json["points"])
            let side = try XCTUnwrap(json["left"] as? [String: Any])
            XCTAssertNil(side["candidatePercent"])
        }
    }

    func testDirectionTimeShiftAndRelativeDiagnostics() throws {
        let c = RestCapture(source: .usb, firmware: "fixture", profile: "  TEST  ")
        for i in 0...1000 {
            try c.feed(fixture(259_200 + Double(i) / 100, lx: i < 800 ? 127 : 130))
        }
        let report = try c.report(includePoints: true)
        XCTAssertEqual(report.profile, "TEST")
        XCTAssertEqual(report.firmware, "fixture")
        XCTAssertEqual(report.left.centerX, -1.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(report.left.centerY, 1.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(report.left.shift, 6.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(report.left.noise99, 6.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(report.left.radius99, hypot(5, 1) / 255, accuracy: 1e-10)
        XCTAssertEqual(report.right.shift, 0)
        XCTAssertTrue(report.left.issues.isEmpty)
        let points = try XCTUnwrap(report.points)
        XCTAssertEqual(points.count, report.frameCount)
        XCTAssertEqual(points.first?.time, 0)
        XCTAssertEqual(points.last?.time, 10)
        XCTAssertEqual(try XCTUnwrap(points.last?.lx), 5.0 / 255, accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(points.first?.ry), -1.0 / 255, accuracy: 1e-10)
        XCTAssertNoThrow(try report.json())
    }

    func testOneSidedTouchDoesNotEraseOtherStickOrExtendWindow() throws {
        let capture = simulation()
        for i in 0...1000 {
            try capture.feed(fixture(Double(i) / 100, rx: 255))
            XCTAssertTrue(capture.moved)
        }
        let report = try capture.report()
        XCTAssertTrue(report.left.issues.isEmpty)
        XCTAssertFalse(report.right.issues.isEmpty)
        XCTAssertEqual(report.duration, 10)
        XCTAssertEqual(report.frameCount, 1001)
        XCTAssertEqual(report.left.radius99, hypot(1, 1) / 255, accuracy: 1e-10)
    }

    func testRareOutlierIsVisibleInCorrectTimeBinAndNotP99() throws {
        let c = simulation()
        for i in 0...1000 {
            try c.feed(fixture(Double(i) / 100, lx: i == 750 ? 145 : 127))
        }
        let r = try c.report()
        XCTAssertTrue(r.right.issues.isEmpty)
        XCTAssertFalse(r.left.issues.isEmpty)
        XCTAssertGreaterThan(r.left.maxRadius, 0.13)
        XCTAssertEqual(r.left.timeline[60], r.left.maxRadius)
        XCTAssertEqual(r.left.radius99, hypot(1, 1) / 255, accuracy: 1e-10)
        XCTAssertEqual(r.left.noise99, 0)
    }

    func testInvalidTimestampsPermanentlyInvalidateWindow() throws {
        for bad in [Double.nan, .infinity, -1, 0, 0.201] {
            let c = simulation()
            try c.feed(fixture(0))
            XCTAssertThrowsError(try c.feed(fixture(bad)))
            XCTAssertTrue(c.failed)
            XCTAssertThrowsError(try c.feed(fixture(0.002)))
            XCTAssertThrowsError(try c.report())
        }
    }

    func testSparseFramesFlaggedWithoutInventingZeroRadius() throws {
        let c = simulation()
        for i in 0...50 { try c.feed(fixture(Double(i) / 5)) }
        let r = try c.report()
        XCTAssertFalse(r.left.issues.isEmpty)
        XCTAssertFalse(r.right.issues.isEmpty)
        XCTAssertLessThan(r.left.timeline.count, 80)
        XCTAssertTrue(r.left.timeline.allSatisfy { $0 == r.left.maxRadius })
    }
}
