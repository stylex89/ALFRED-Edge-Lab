import XCTest
@testable import EdgeApp
import EdgeMetrics

final class AimTests: XCTestCase {
    private let setup = AimSetup(horizontal: 1, vertical: 1, aimFactor: 1, rightMin: 0, rightMax: 100,
                                 mode: "Hüftfeuer", curve: "Linear")
    private func sample(_ time: Double, _ x: Double = 0, _ y: Double = 0) -> StickPoint {
        StickPoint(time: time, x: x, y: y)
    }

    func testCurvesMonotoneBoundedAndIndependentOfTargets() {
        for name in ["Linear", "Standard", "Dynamisch"] {
            var previous = 0.0
            for i in -10...1010 {
                let v = AimCurve.value(Double(i)/1000, curve: name)
                XCTAssertGreaterThanOrEqual(v, previous)
                XCTAssertLessThanOrEqual(v, 1)
                previous = v
            }
            XCTAssertEqual(AimCurve.value(.nan, curve:name),0)
            XCTAssertEqual(previous,1)
        }
        let ads = AimSetup(horizontal: 2, vertical: 1, aimFactor: 0.5, rightMin: 5, rightMax: 95,
                           mode: "ADS 2×", curve: "Linear")
        XCTAssertEqual(ads.baseline,0.5)
        XCTAssertEqual(ads.velocity(sample(0,0.04), speed:.base),.zero)
        XCTAssertEqual(ads.velocity(sample(0,1), speed:.slower).x,0.9,accuracy:1e-10)
        XCTAssertEqual(ads.velocity(sample(0,0,-0.5), speed:.faster).y,-0.275,accuracy:1e-10)
    }

    func testCounterbalancedIdenticalSequences() {
        let sequence = AimTask.sequence(order:[.base,.slower,.faster])
        XCTAssertEqual(sequence.count,18)
        for speed in AimSpeed.allCases {
            XCTAssertEqual(sequence.filter { $0.speed == speed }.map(\.target),AimTask.targets)
            let offsets = sequence.indices.filter { sequence[$0].speed == speed && $0.isMultiple(of:2) }
            XCTAssertEqual(Set(offsets.map { ($0 % 6)/2 }), Set([0,1,2]))
        }
    }

    func testManualHoldRequiresContinuousContactAndNewRest() throws {
        var s = AimSession(setup:setup,order:[.base,.slower,.faster])
        for i in 0...400 { s.feed(sample(Double(i)/1000)) }
        XCTAssertTrue(s.active)
        // Constant test vectors, no system input. A brief crossing alone cannot score.
        for i in 401...1100 { s.feed(sample(Double(i)/1000,0.8,-0.1077)) }
        XCTAssertTrue(s.attempts.isEmpty)
        for i in 1101...1400 { s.feed(sample(Double(i)/1000)) }
        let a = try XCTUnwrap(s.attempts.first)
        XCTAssertTrue(a.hit)
        XCTAssertFalse(s.active)
        XCTAssertEqual(s.reticle,.zero)
        for i in 1401...2100 { s.feed(sample(Double(i)/1000,0.3)) }
        XCTAssertFalse(s.active)
        XCTAssertEqual(s.attempts.count,1)
    }

    func testInterruptionsAndTimeoutNeverYieldRecommendation() {
        for invalid in [Double.nan,.infinity,0,-0.1,0.21] {
            var s = AimSession(setup:setup)
            s.feed(sample(0))
            s.feed(sample(invalid))
            XCTAssertNotNil(s.error)
            XCTAssertNil(s.comparison)
        }
        var s = AimSession(setup:setup)
        for i in 0...5500 { s.feed(sample(Double(i)/100)) }
        XCTAssertTrue(s.complete)
        XCTAssertTrue(s.attempts.allSatisfy { !$0.hit && $0.seconds == 2.4 })
        XCTAssertNotNil(s.comparison)
        XCTAssertNil(s.comparison?.fastest)
    }

    func testRankingRequiresPairedTimeAndAccuracyAgreement() {
        let sequence = AimTask.sequence(order:AimSpeed.allCases)
        func compare(_ adjustment: (AimTask) -> Double, overshoot: Bool = false) -> AimComparison {
            AimComparison(sequence.map { task in
                AimAttempt(task: task,seconds: 1 + adjustment(task),hit:true,
                           overshoot: overshoot && task.speed == .faster ? 0.1 : 0)
            })
        }
        XCTAssertEqual(compare { $0.speed == .faster ? -0.2 : 0 }.fastest,.faster)
        XCTAssertNil(compare { $0.speed == .faster ? -0.03 : 0 }.fastest)
        XCTAssertNil(compare { $0.speed == .faster && $0.index < 3 ? -0.2 : 0 }.fastest)
        XCTAssertNil(compare({ $0.speed == .faster ? -0.2 : 0 },overshoot:true).fastest)
        XCTAssertNil(compare { ($0.index < 3 ? -0.3 : 0.3) + ($0.speed == .slower ? -0.18 : 0) }.fastest)
        XCTAssertNil(AimComparison([]).fastest)
    }

    @MainActor
    func testDemoNeverProducesScoredSessionAndSourceChangeAborts() {
        let d = AimDriver()
        d.begin(setup,demo:true)
        for i in 0...300 { XCTAssertNil(d.feed(sample(Double(i)/30), demo:true)) }
        XCTAssertFalse(d.running)
        XCTAssertNil(d.session)
        d.begin(setup,demo:false)
        XCTAssertNil(d.feed(sample(100),demo:true))
        XCTAssertNil(d.session)
        XCTAssertFalse(d.running)
    }
}

extension AimTests {
    func testHeldStickDoesNotStartTestOrLeaveItWaitingForever() {
        var s = AimSession(setup: setup)
        for i in 0...1600 { s.feed(sample(Double(i) / 100, -0.5)) }
        XCTAssertFalse(s.active)
        XCTAssertTrue(s.attempts.isEmpty)
        XCTAssertNotNil(s.error)
        XCTAssertNil(s.comparison)
    }

    func testInvalidRangesAndOneBadSampleStopTrials() {
        for value in [0.05, 30, .infinity, .nan] {
            let atLimit = AimSetup(horizontal: value, vertical: 1, aimFactor: 1, rightMin: 5, rightMax: 95,
                                   mode: "Hüftfeuer", curve: "Linear")
            XCTAssertFalse(atLimit.valid)
            XCTAssertNotNil(AimSession(setup: atLimit).error)
        }
        var s = AimSession(setup: setup)
        s.feed(sample(0))
        s.feed(sample(0.01, .nan))
        XCTAssertNotNil(s.error)
        XCTAssertNil(s.comparison)
    }
}
