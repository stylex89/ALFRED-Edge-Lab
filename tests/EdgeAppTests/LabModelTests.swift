import Foundation
import XCTest
@testable import EdgeApp
@testable import EdgeUSB
import EdgeCapture

private final class Stub: Monitor {
    var onState: ((USBState) -> Void)?
    var onSample: ((USBSample) -> Void)?
    var running = false
    func start() { running = true; onState?(.searching) }
    func stop() { running = false }
    func input(_ tick: Int) {
        let f = Simulation.frame(tick: tick)
        func byte(_ value: Double) -> UInt8 { UInt8(((value + 1) * 127.5).rounded()) }
        onSample?(USBSample(time: 34567 + f.time, lx: byte(f.left.x), ly: byte(f.left.y), rx: byte(f.right.x), ry: byte(f.right.y)))
    }
}

final class LabModelTests: XCTestCase {
    @MainActor
    func testDemoDoesNotInstantiateTransportAndCanBeRepeated() throws {
        let lab = LabModel { XCTFail("No USB construction in simulation"); return Stub() }
        XCTAssertTrue(lab.demo)
        XCTAssertTrue(lab.canStart)
        lab.zoom = 5
        lab.start()
        lab.cancel()
        XCTAssertEqual(lab.zoom, 5)
        lab.setZone(0.5)
        XCTAssertEqual(lab.zoom, 20)
        lab.setZone(19)
        XCTAssertEqual(lab.zoom, 1)
        for long in [false, true] {
            lab.longRest = long
            lab.start()
            lab.refresh(now: ProcessInfo.processInfo.systemUptime + 60)
            XCTAssertTrue(lab.showingReport)
            XCTAssertTrue(lab.demo)
            let result = try XCTUnwrap(lab.result)
            XCTAssertEqual(result.source, .simulation)
            XCTAssertEqual(result.left.stats.candidatePercent, 2)
            XCTAssertEqual(result.right.stats.candidatePercent, 4)
            XCTAssertEqual(lab.zone, 19)
        }
        lab.changeMargin(2.0)
        XCTAssertEqual(lab.result?.right.stats.candidatePercent, 5)
        lab.close()
    }

    @MainActor
    func testInterruptedReadInvalidatesMeasurementAndRestartsFresh() throws {
        let stub = Stub()
        let lab = LabModel { stub }
        lab.select(.usb)
        XCTAssertTrue(stub.running)
        XCTAssertFalse(lab.canStart)
        stub.input(0)
        XCTAssertFalse(lab.canStart)
        stub.onState?(.connected(firmware: "TEST"))
        stub.input(0)
        XCTAssertTrue(lab.canStart)
        lab.start()
        for i in 1...700 { stub.input(i) }
        XCTAssertEqual(lab.session?.phase, .release)
        stub.onState?(.unavailable("Test"))
        XCTAssertNil(lab.session)
        XCTAssertFalse(lab.canStart)
        XCTAssertNotNil(lab.notice)
        lab.profile = "Testprofil"
        stub.onState?(.connected(firmware: nil))
        stub.input(0)
        lab.start()
        for i in 1...2800 { stub.input(i) }
        let report = try XCTUnwrap(lab.session?.report(margin: 0.005, includePoints: true))
        XCTAssertEqual(report.points?.first?.data.neutral.first?.time, 0)
        XCTAssertEqual(report.profile, "Testprofil")
        XCTAssertNil(report.firmware)
        XCTAssertEqual(report.left.stats.candidatePercent, 2)
        XCTAssertEqual(report.right.stats.candidatePercent, 4)
        stub.onState?(.searching)
        XCTAssertFalse(lab.canStart)
        XCTAssertNotNil(lab.result)
        lab.select(.simulation)
        XCTAssertFalse(stub.running)
        XCTAssertNil(lab.result)
        XCTAssertNil(stub.onSample)
    }
}

extension LabModelTests {
    @MainActor
    func testRetryAfterDisconnectPreservesResultAndIgnoresOldCallbacks() throws {
        let stub = Stub()
        let lab = LabModel { stub }
        lab.select(.usb)
        stub.onState?(.connected(firmware: "A"))
        stub.input(0)
        lab.start()
        for i in 1...2800 { stub.input(i) }
        let id = try XCTUnwrap(lab.selectedID)
        let oldInput = stub.onSample
        let oldState = stub.onState
        lab.showingReport = false
        stub.onState?(.searching)
        XCTAssertTrue(lab.lostConnection)
        lab.select(.usb)
        oldState?(.connected(firmware:"OLD"))
        oldInput?(USBSample(time: 444, lx: 4, ly: 3, rx: 2, ry: 1))
        XCTAssertFalse(lab.canStart)
        XCTAssertEqual(lab.runs.count, 1)
        XCTAssertEqual(lab.selectedID,id)
        XCTAssertEqual(lab.result?.firmware,"A")
        stub.onState?(.connected(firmware:"B"))
        stub.input(0)
        lab.start(.rest)
        for i in 1...300 { stub.input(i) }
        stub.onState?(.searching)
        XCTAssertFalse(lab.recording)
        XCTAssertNil(lab.quick)
        lab.show(id)
        XCTAssertEqual(lab.result?.firmware,"A")
        XCTAssertTrue(lab.showingReport)
    }

    @MainActor
    func testHistoryAndQuickTestsStaySeparateAndDoNotMixSources() throws {
        let stub = Stub()
        let lab = LabModel { stub }
        for i in 0..<8 {
            lab.longRest = (i == 1)
            lab.start(.rest)
            lab.refresh(now:ProcessInfo.processInfo.systemUptime + 60)
            XCTAssertTrue(lab.showingReport)
            XCTAssertNotNil(lab.selected?.rest)
            XCTAssertNil(lab.result)
            XCTAssertEqual(lab.runs.count,min(i+1,6))
            if i == 1 { XCTAssertNil(lab.earlier) }
            if i == 2 { XCTAssertNotNil(lab.earlier) }
        }
        let run = try XCTUnwrap(lab.selected)
        let data = try run.json(includePoints:true)
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(payload["source"] as? String,"simulation")
        XCTAssertNotNil(payload["points"])
        lab.select(.usb)
        lab.show(run.id)
        XCTAssertFalse(lab.showingReport)
        XCTAssertTrue(lab.runs.isEmpty)
        lab.select(.simulation)
        XCTAssertEqual(lab.selectedID, run.id)
        lab.start(.full)
        lab.refresh(now:ProcessInfo.processInfo.systemUptime + 60)
        XCTAssertNil(lab.earlier)
        XCTAssertEqual(lab.runs.count,6)
    }

    @MainActor
    func testPreviewFrozenTraceAndIndependentRings() throws {
        let lab = LabModel { XCTFail("No USB in demo"); return Stub() }
        lab.start(.full)
        let now = ProcessInfo.processInfo.systemUptime + 30
        lab.refresh(now:now)
        lab.previewResult()
        XCTAssertFalse(lab.showingReport)
        XCTAssertFalse(lab.linked)
        XCTAssertEqual(lab.zone,2)
        XCTAssertEqual(lab.rightZone,4)
        lab.setZone(1.5,left:false)
        XCTAssertEqual(lab.zone,2)
        lab.setLinked(true)
        XCTAssertEqual(lab.rightZone,2)
        lab.refresh(now:now + 1)
        let point = try XCTUnwrap(lab.point)
        lab.freeze()
        lab.refresh(now:now + 2)
        XCTAssertFalse(lab.canStart)
        XCTAssertEqual(lab.point,point)
        lab.freeze()
        lab.refresh(now:now + 3)
        XCTAssertTrue(lab.canStart)
        XCTAssertNotEqual(lab.point,point)
    }

    func testTraceIncludesShortSpikesAndAgesOut() throws {
        var trace = PeakTrace()
        for i in 0...4000 {
            trace.add(Frame(time:Double(i)/1000,lx:i == 1 ? 255 : 127,ly:128,rx:128,ry:127))
            if i == 10 { XCTAssertGreaterThan(try XCTUnwrap(trace.bins.first?.left),0.99) }
        }
        XCTAssertLessThanOrEqual(trace.bins.count, 61)
        XCTAssertLessThan(try XCTUnwrap(trace.bins.map(\.left).max()),0.01)
    }

    func testGameFeedbackStaysInRange() {
        XCTAssertTrue(Observation.drift.advice(for:3).contains("4 %"))
        XCTAssertTrue(Observation.sticky.advice(for:3).contains("2 %"))
        XCTAssertFalse(Observation.drift.advice(for:20).contains("21 %"))
        XCTAssertFalse(Observation.sticky.advice(for:0).contains("-1"))
    }
}

extension LabModelTests {
    func testSharedScaleAndTimeSlotsWithDifferentInputRates() {
        for rate in [30, 125, 1000] {
            var trace = PeakTrace()
            for tick in 0..<(rate * 4) {
                trace.add(Frame(time:Double(tick)/Double(rate),lx:128,ly:128,rx:160,ry:127))
            }
            XCTAssertEqual(trace.bins.count, 60)
            XCTAssertEqual(trace.ages, Array((0...59).reversed()).map(Double.init))
            XCTAssertEqual(trace.ceiling(focus:.both, leftZone:3, rightZone:3),0.5)
            XCTAssertEqual(trace.ceiling(focus:.left, leftZone:3, rightZone:3),0.05)
            trace.add(Frame(time:4.15,lx:128,ly:128,rx:160,ry:127))
            XCTAssertGreaterThan(trace.ages[trace.ages.count - 2],1)
            trace.add(Frame(time:5,lx:128,ly:128,rx:160,ry:127))
            XCTAssertEqual(trace.ages,[0])
        }
    }

    @MainActor
    func testRepeatUsesOriginalDurationAndGameFeedbackBelongsToOneRun() throws {
        let lab = LabModel()
        for kind in [RunKind.full,.rest] {
            lab.longRest = true
            lab.start(kind)
            lab.refresh(now:ProcessInfo.processInfo.systemUptime + 60)
            let first = try XCTUnwrap(lab.selected)
            XCTAssertTrue(first.longRest)
            lab.observe(.drift, for:first.id,left:true)
            lab.longRest = false
            lab.repeatRun(first)
            lab.refresh(now:ProcessInfo.processInfo.systemUptime + 60)
            XCTAssertEqual(lab.earlier?.id,first.id)
            XCTAssertEqual(lab.selected?.leftObservation,.open)
            XCTAssertFalse(lab.longRest)
            lab.show(first.id)
            XCTAssertEqual(lab.selected?.leftObservation,kind == .full ? .drift : .open)
            if kind == .full {
                lab.changeMargin(2)
                XCTAssertEqual(lab.selected?.leftObservation,.open)
            }
        }
    }
}

extension LabModelTests {
    func testManualTurnTimingSeparatesADSAndComputesMedianOfSpeeds() throws {
        var clock = TurnTrials()
        clock.turns = 3
        clock.toggle(at:0)
        clock.toggle(at:3)
        XCTAssertEqual(clock.median(.normal),360)
        clock.mode = .ads
        clock.toggle(at:4)
        clock.toggle(at:10)
        XCTAssertEqual(clock.median(.ads),180)
        clock.mode = .normal
        for seconds in [2.0,6,9] {
            clock.toggle(at:12)
            clock.toggle(at:12 + seconds)
        }
        XCTAssertEqual(clock.count(.normal),3)
        XCTAssertEqual(clock.median(.normal),180)
        clock.undo()
        XCTAssertEqual(clock.median(.normal),360)
        XCTAssertEqual(clock.count(.ads),1)
    }

    func testCancelledOrInvalidManualTimesDoNotProduceGameValues() {
        var clock = TurnTrials()
        clock.toggle(at:1)
        clock.cancel()
        XCTAssertFalse(clock.running)
        for t in [1.01,0,500,Double.infinity,Double.nan] {
            clock.toggle(at:1)
            clock.toggle(at:t)
            XCTAssertNotNil(clock.error)
            XCTAssertTrue(clock.trials.isEmpty)
        }
        clock.turns = 5
        clock.toggle(at:20)
        clock.toggle(at:25)
        XCTAssertEqual(clock.median(.normal),360)
        XCTAssertNil(clock.error)
    }
}
