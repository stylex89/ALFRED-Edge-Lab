import XCTest
import Combine
import EdgeCapture
@testable import EdgeApp
@testable import EdgeUSB

private final class SpeedTestInput: Monitor {
    var onState: ((USBState) -> Void)?
    var onSample: ((USBSample) -> Void)?
    func start() { onState?(.connected(firmware: "Stub")) }
    func stop() {}
}

final class StickSpeedTests: XCTestCase {
    private func usb(start: Double = 0) -> StickSpeedRun {
        StickSpeedRun(source: .usb, firmware: "Test", profile: "  Beispiel  ", minimumTime: start)
    }

    private func sample(_ time: Double, _ left: Double = 0, _ right: Double = 0) -> Frame {
        func byte(_ value: Double) -> UInt8 { UInt8((127.5 * (1 - value)).rounded()) }
        return Frame(time: time, lx: 128, ly: byte(left), rx: byte(right), ry: 128)
    }

    private func cycle(_ run: StickSpeedRun, from start: Int, up: Int = 100, down: Int = 50,
                       left: Bool = true, right: Bool = true) {
        for i in 0..<800 {
            let r = max(0, min(1, Double(i - 200) / Double(up), 1 - Double(i - 400) / Double(down)))
            run.receive(sample(Double(i + start) / 1000, left ? r : 0, right ? r : 0), source: .usb)
        }
    }

    func testIndependentSticksMedianAndLocalExport() throws {
        let run = usb()
        cycle(run, from: 0, up: 100, right: false)
        cycle(run, from: 800, up: 70, right: false)
        cycle(run, from: 1600, up: 140, right: false)
        XCTAssertEqual(run.left.phase, .done)
        XCTAssertEqual(run.right.phase, .ready)
        XCTAssertNil(run.report)
        let held = run.leftTrace?.bins.last?.slot
        for i in 3...5 { cycle(run, from: i * 800, up: 50, down: 100) }
        let report = try XCTUnwrap(run.report)
        XCTAssertEqual(run.leftTrace?.bins.last?.slot, held)
        XCTAssertEqual(report.left.attempts, 3)
        XCTAssertEqual(report.right.attempts, 3)
        let out = try XCTUnwrap(report.left.outward)
        XCTAssertEqual(out.count, 3)
        XCTAssertEqual(out.milliseconds, 70, accuracy: 1)
        XCTAssertEqual(out.percentPerSecond, 1000, accuracy: 15)
        XCTAssertEqual(try XCTUnwrap(report.left.inward?.milliseconds), 35, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(report.right.outward?.percentPerSecond), 2000, accuracy: 35)
        XCTAssertEqual(try XCTUnwrap(report.right.inward?.milliseconds), 70, accuracy: 1)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: report.json()) as? [String: Any])
        XCTAssertEqual(json["testType"] as? String, "radial-10-80-v1")
        XCTAssertEqual(json["source"] as? String, "usb")
        XCTAssertEqual(json["firmware"] as? String, "Test")
        XCTAssertEqual(json["profile"] as? String, "Beispiel")
        XCTAssertEqual(json["sampleCount"] as? Int, run.sampleCount)
        XCTAssertNotNil(json["started"] as? String)
    }

    func testDemoUsesOwnSignalAndIgnoresPresentationCadence() throws {
        func simulate(_ fps: Int, radius: Double) throws -> StickSpeedReport {
            let run = StickSpeedRun(source: .simulation, firmware: "USB", profile: "Mein Profil", minimumTime: 50)
            for i in 0...(6 * fps) {
                run.receive(sample(50 + Double(i) / Double(fps), radius, radius), source: .simulation)
            }
            return try XCTUnwrap(run.report)
        }
        let a = try simulate(30, radius: 0)
        let b = try simulate(9, radius: 1)
        XCTAssertEqual(a.source, .simulation)
        XCTAssertEqual(a.profile, "Simulation")
        XCTAssertNil(a.firmware)
        XCTAssertEqual(a.sampleCount, b.sampleCount)
        XCTAssertEqual(a.left, b.left)
        XCTAssertEqual(a.right, b.right)
        XCTAssertEqual(a.left.inward?.count, 3)
        XCTAssertEqual(a.right.outward?.count, 3)
        XCTAssertNotEqual(a.left, a.right)
    }

    @MainActor
    func testFrameStreamCapturesMovementBetweenDisplayRefreshes() throws {
        let input = SpeedTestInput()
        let model = LabModel { input }
        model.select(.usb)
        let run = StickSpeedRun(source: model.source, firmware: model.firmware, profile: "", minimumTime: 0)
        let stream = model.frameStream.sink { run.receive($0, source: model.source) }
        defer { stream.cancel(); model.close() }
        for i in 0...1499 {
            let t = i % 500
            // Both strokes are entirely inside a 33 ms display interval.
            let radius = max(0, min(1, Double(t - 201) / 12, 1 - Double(t - 216) / 12))
            let byte = UInt8((127.5 * (1 - radius)).rounded())
            let time = Double(i) / 1000
            input.onSample?(USBSample(time: time, lx: 128, ly: byte, rx: 128, ry: byte))
            if t % 33 == 0 { model.refresh(now: time) }
        }
        let report = try XCTUnwrap(run.report)
        XCTAssertTrue(model.trail.allSatisfy { $0.left.radius < 0.1 })
        XCTAssertEqual(report.left.outward?.count, 3)
        XCTAssertEqual(try XCTUnwrap(report.right.inward?.milliseconds), 8.4, accuracy: 0.1)
        XCTAssertEqual(report.profile, "Unbekannt")
        XCTAssertEqual(report.firmware, "Stub")
    }

    func testRejectsSingleJumpAndKeepsValidOutboundOnFastReturn() throws {
        let run = usb()
        cycle(run, from: 0, up: 1)
        XCTAssertTrue(run.left.trials.isEmpty)
        XCTAssertEqual(run.left.attempts, 1)
        XCTAssertNotNil(run.left.hint)
        for i in 1...3 { cycle(run, from: i * 800, down: 1) }
        let report = try XCTUnwrap(run.report)
        XCTAssertEqual(report.left.attempts, 4)
        XCTAssertEqual(report.left.outward?.count, 3)
        XCTAssertNil(report.left.inward)
        XCTAssertNil(report.right.inward)
    }

    func testHeldAtStartRequiresRestAndReturnRequiresSettling() {
        let run = usb()
        for i in 0...1000 {
            let r = i < 250 ? 1 : max(0, min(1, Double(i - 500) / 80, 1 - Double(i - 760) / 60))
            run.receive(sample(Double(i) / 1000, r), source: .usb)
            if i == 800 { XCTAssertEqual(run.left.attempts, 1) }
            if i == 910 { XCTAssertTrue(run.left.trials.isEmpty) }
        }
        XCTAssertEqual(run.left.trials.count, 1)
        XCTAssertEqual(run.left.phase, .ready)
        XCTAssertTrue(run.right.trials.isEmpty)
    }

    func testReversalOrShortGapRequiresRearming() {
        let run = usb()
        for i in 0..<700 where !(235...252).contains(i) {
            let r = i < 430 ? max(0, min(1, Double(i - 200) / 100, 1 - Double(i - 300) / 100))
                            : max(0, min(0.52, Double(i - 590) / 60, 0.52 - Double(i - 630) / 60))
            run.receive(sample(Double(i) / 1000, r), source: .usb)
        }
        XCTAssertEqual(run.left.attempts, 2)
        XCTAssertTrue(run.left.trials.isEmpty)
        XCTAssertTrue(run.running)
    }

    func testTimingErrorsCancellationAndSourceMismatchFailClosed() {
        for time in [1.0, 0.99, 1.21, .nan, .infinity, -1.0] {
            let run = usb()
            run.receive(sample(1), source: .usb)
            run.receive(sample(time), source: .usb)
            XCTAssertNotNil(run.error)
            XCTAssertFalse(run.running)
            XCTAssertNil(run.report)
        }
        let run = usb(start: 10)
        run.receive(sample(9.9), source: .usb)
        XCTAssertEqual(run.sampleCount, 0)
        run.receive(sample(10), source: .simulation)
        XCTAssertFalse(run.running)
        XCTAssertEqual(run.sampleCount, 0)
        let cancelled = usb()
        cycle(cancelled, from: 0)
        cancelled.cancel("USB unterbrochen")
        for i in 1...3 { cycle(cancelled, from: i * 800) }
        XCTAssertEqual(cancelled.error, "USB unterbrochen")
        XCTAssertNil(cancelled.report)
    }

    func testTimeoutAndIndependentMediansForTwoValidReturns() throws {
        let inactive = usb()
        for i in 0...901 { inactive.receive(sample(Double(i) / 10), source: .usb) }
        XCTAssertNotNil(inactive.error)
        let run = usb()
        cycle(run, from: 0, down: 50)
        cycle(run, from: 800, down: 1)
        cycle(run, from: 1600, down: 150)
        let median = try XCTUnwrap(run.report?.right.inward)
        XCTAssertEqual(median.count, 2)
        XCTAssertEqual(median.milliseconds, 70, accuracy: 1)
        XCTAssertEqual(median.percentPerSecond, (2000 + 1000 / 1.5) / 2, accuracy: 20)
    }
}
