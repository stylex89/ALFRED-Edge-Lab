import Foundation
import XCTest
import EdgeMetrics

final class EdgeMetricsTests: XCTestCase {
    // All generated samples are synthetic. One endpoint represents each settled release.
    private func rest(count: Int = 401, step: Double = 0.01) -> [StickPoint] {
        (0..<count).map { StickPoint(time: Double($0) * step, x: 0.01, y: -0.02) }
    }

    private func endpoints(count: Int = 8) -> [StickPoint] {
        (0..<count).map { StickPoint(time: Double($0) + 5, x: $0 == 0 ? 0.03 : 0, y: 0) }
    }

    private func circles(radius: Double = 1, turns: Double = 2, reverse: Bool = false) -> [StickPoint] {
        (0...400).map { i in
            let fraction = Double(reverse && i > 200 ? 400 - i : i) / 400
            let angle = fraction * turns * 2 * Double.pi
            return StickPoint(time: 15 + Double(i) / 100, x: radius * cos(angle), y: radius * sin(angle))
        }
    }

    func testReplayAndDiagnostics() throws {
        let inputs = [rest(), endpoints(), circles(radius: 0.9, turns: 2.5, reverse: true)]
        let replay = try JSONDecoder().decode([[StickPoint]].self, from: JSONEncoder().encode(inputs))
        let stats = try analyzeStick(neutral: replay[0], releases: replay[1], sweep: replay[2])
        XCTAssertTrue(stats.issues.isEmpty, "\(stats.issues)")
        XCTAssertEqual(stats.centerX, 0.01)
        XCTAssertEqual(stats.centerY, -0.02)
        XCTAssertEqual(stats.noise99, 0)
        XCTAssertEqual(stats.neutral99, hypot(0.01, 0.02), accuracy: 1e-12)
        XCTAssertEqual(stats.release99, 0.03)
        XCTAssertEqual(stats.releaseSpread, 0.03)
        XCTAssertEqual(stats.maxRange, 0.9, accuracy: 1e-12)
        XCTAssertEqual(stats.circularityError, 0.1, accuracy: 1e-12)
        XCTAssertEqual(stats.sectors, 16)
        XCTAssertEqual(try XCTUnwrap(stats.medianIntervalMS), 10, accuracy: 1e-10)
        XCTAssertEqual(stats.candidatePercent, 4)
        XCTAssertEqual(try JSONDecoder().decode(StickStats.self, from: JSONEncoder().encode(stats)), stats)
    }

    func testEmptyPhasesAndWeakTimingWithholdRecommendation() throws {
        let empty = try analyzeStick(neutral: [], releases: [], sweep: [])
        XCTAssertNil(empty.candidatePercent)
        XCTAssertNil(empty.medianIntervalMS)
        XCTAssertEqual(empty.sectors, 0)
        XCTAssertFalse(empty.issues.isEmpty)

        var duplicate = rest()
        duplicate[100] = duplicate[99]
        var gap = rest()
        gap.removeSubrange(100...125)
        let invalid = [
            rest(count: 99, step: 0.04), rest(step: 0.002), duplicate, gap, Array(rest().reversed())
        ]
        for samples in invalid {
            let stats = try analyzeStick(neutral: samples, releases: endpoints(), sweep: circles())
            XCTAssertNil(stats.candidatePercent)
            XCTAssertNil(stats.medianIntervalMS)
            XCTAssertFalse(stats.issues.isEmpty)
        }
    }

    func testMissingOrRepeatedReleasesAreRejected() throws {
        var repeated = endpoints()
        repeated[1] = repeated[0]
        for samples in [endpoints(count: 7), repeated, Array(endpoints().reversed())] {
            let stats = try analyzeStick(neutral: rest(), releases: samples, sweep: circles())
            XCTAssertNil(stats.candidatePercent)
            XCTAssertFalse(stats.issues.isEmpty)
        }
    }

    func testNeutralMovementBlocksCandidateDespiteSmallOffset() throws {
        let moving = rest().enumerated().map { index, point in
            StickPoint(time: point.time, x: index.isMultiple(of: 3) ? 0.08 : 0, y: 0)
        }
        var singleExcursion = rest()
        singleExcursion[20] = StickPoint(time: 0.2, x: 0.35, y: 0)
        for neutral in [moving, singleExcursion] {
            let stats = try analyzeStick(neutral: neutral, releases: endpoints(), sweep: circles())
            XCTAssertLessThan(stats.neutral99, 0.1)
            XCTAssertNil(stats.candidatePercent)
            XCTAssertTrue(stats.issues.contains { $0.contains("Bewegung") })
        }
    }

    func testPartialSweepExcludesMissingSectorsFromCircularity() throws {
        let sweep = circles(radius: 0.95).filter { $0.x > 0.5 }
        let stats = try analyzeStick(neutral: rest(), releases: endpoints(), sweep: sweep)
        XCTAssertGreaterThan(stats.sectors, 0)
        XCTAssertLessThan(stats.sectors, 16)
        XCTAssertNil(stats.candidatePercent)
        XCTAssertEqual(stats.circularityError, 0.05, accuracy: 1e-12)
    }

    func testCircleQualityRequiresCoverageRangeTimeAndTravel() throws {
        let missing = circles().filter { $0.x < 0.95 }
        let fast = circles().map { StickPoint(time: $0.time / 3, x: $0.x, y: $0.y) }
        var gap = circles()
        gap.removeSubrange(40...70)
        for sweep in [missing, circles(radius: 0.7), circles(turns: 1), fast, gap] {
            let stats = try analyzeStick(neutral: rest(), releases: endpoints(), sweep: sweep)
            XCTAssertNil(stats.candidatePercent)
            XCTAssertFalse(stats.issues.isEmpty)
        }
    }

    func testRejectsInvalidInputAndOptions() {
        for margin in [Double.nan, .infinity, -.infinity, -0.001, 0.201] {
            XCTAssertThrowsError(try analyzeStick(neutral: rest(), releases: endpoints(), sweep: circles(), margin: margin)) {
                XCTAssertEqual($0 as? MeasurementError, .invalidMargin)
            }
        }
        let invalid = [
            StickPoint(time: .nan, x: 0, y: 0), StickPoint(time: -1, x: 0, y: 0),
            StickPoint(time: .infinity, x: 0, y: 0), StickPoint(time: 0, x: .nan, y: 0),
            StickPoint(time: 0, x: 0, y: -.infinity), StickPoint(time: 0, x: -1.01, y: 0),
            StickPoint(time: 0, x: 0, y: 1.01)
        ]
        for sample in invalid {
            XCTAssertThrowsError(try analyzeStick(neutral: [sample], releases: [], sweep: []))
            XCTAssertThrowsError(try analyzeStick(neutral: [], releases: [sample], sweep: []))
            XCTAssertThrowsError(try analyzeStick(neutral: [], releases: [], sweep: [sample]))
        }
    }

    func testAgainstOriginalNodeEstimator() throws {
        struct Reference: Decodable {
            let neutral, releases: [[Double]]
            let margin, neutralRadius, releaseRadius: Double
            let candidatePercent: Int?
        }
        // Run the unmodified starter estimator, including rank, rounding and 20% boundary cases.
        let source = #"""
        import { recommendDeadzone } from './core/deadzone.mjs';
        function fixture(neutralPoint, releasePoint, margin = 0.005, outliers = 0) {
          const neutral = Array.from({length: 400}, (_, i) =>
            i < outliers ? [0.23, 0] : neutralPoint);
          const releases = Array.from({length: 8}, (_, i) => i ? [0,0] : releasePoint);
          return {neutral, releases, ...recommendDeadzone(neutral, releases, {margin})};
        }
        console.log(JSON.stringify([
          fixture([0,0], [0,0]), fixture([0,0], [0,0], 0), fixture([0.001,0], [0.03,0]),
          fixture([0.3,0], [0,0]), fixture([0.2,0], [0,0], 0),
          fixture([0,0], [0.2,0], 0.0001), fixture([0.03,-0.04], [0,0], 0.01),
          fixture([0.012,0.008], [0,0], 0.005, 4), fixture([0.012,0.008], [0,0], 0.005, 5),
          fixture([1/255, -3/255], [3/255, -7/255], 0.015)
        ]));
        """#
        let node = Process()
        node.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        node.currentDirectoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        node.arguments = ["node", "--input-type=module", "-e", source]
        let output = Pipe()
        node.standardOutput = output
        try node.run()
        let json = output.fileHandleForReading.readDataToEndOfFile()
        node.waitUntilExit()
        XCTAssertEqual(node.terminationStatus, 0, "Für den Paritätstest wird Node.js ab Version 18 benötigt.")
        let fixtures = try JSONDecoder().decode([Reference].self, from: json)
        XCTAssertEqual(fixtures.count, 10)
        for (index, fixture) in fixtures.enumerated() {
            let neutral = fixture.neutral.enumerated().map {
                StickPoint(time: Double($0.offset) / 100, x: $0.element[0], y: $0.element[1])
            }
            let releases = fixture.releases.enumerated().map {
                StickPoint(time: 5 + Double($0.offset), x: $0.element[0], y: $0.element[1])
            }
            let stats = try analyzeStick(neutral: neutral, releases: releases, sweep: circles(), margin: fixture.margin)
            XCTAssertEqual(stats.neutral99, fixture.neutralRadius, accuracy: 1e-12)
            XCTAssertEqual(stats.release99, fixture.releaseRadius, accuracy: 1e-12)
            XCTAssertEqual(stats.candidatePercent, fixture.candidatePercent, "Fixture \(index)")
            XCTAssertEqual(stats.issues.isEmpty, fixture.candidatePercent != nil)
        }
    }
}
