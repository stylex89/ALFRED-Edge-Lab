import XCTest
@testable import EdgeApp

final class RotationEstimatorTests: XCTestCase {
    /// A synthetic wraparound panorama. Interpolate source columns so a
    /// fractional-frame lap is not artificially snapped to an integer lag.
    private func pan(period: Double = 2, fps: Double = 30, laps: Double = 4.5,
                     columns: Int = 135, reverse: Bool = false,
                     phase: ((Double) -> Double)? = nil) -> [RotationFrame] {
        var seed: UInt64 = 6528
        let image: [Double] = (0..<(8 * columns)).map { _ in
            seed = seed &* 6364136223846793005 &+ 1
            return 0.1 + Double(seed >> 48) / 65536 * 0.8
        }
        let count = Int((laps * period * fps).rounded())
        return (0..<count).map { frame in
            let time = Double(frame) / fps
            let travel = (phase?(time) ?? time / period) * Double(columns) * (reverse ? -1 : 1)
            let column = Int(floor(travel)), weight = travel - floor(travel)
            var cells = [Double]()
            for i in 0..<256 {
                let x = ((i % 32 + column) % columns + columns) % columns
                let base = i / 32 * columns
                cells.append(image[base + x] * (1 - weight) + image[base + (x + 1) % columns] * weight)
            }
            return RotationFrame(time: time + 9.5, features: cells)
        }
    }

    private func check(_ input: [RotationFrame], period: Double, tolerance: Double = 0.012,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let laps = try RotationEstimator.estimate(input)
        XCTAssertEqual(laps.count, 3, file: file, line: line)
        for lap in laps {
            XCTAssertTrue((0.5...6).contains(lap), file: file, line: line)
            XCTAssertEqual(lap, period, accuracy: tolerance, file: file, line: line)
        }
    }

    func testFundamentalBeatsMultiplesBothDirections() throws {
        try check(pan(), period: 2)
        try check(pan(period: 1.65, reverse: true), period: 1.65)
        try check(pan(period: 2.314, fps: 29.97, laps: 6.2), period: 2.314)
    }

    func testFastHalfFrameLapsDoNotDoublePeriod() throws {
        // The image repeats exactly at 33 frames, but each actual lap takes 16.5.
        try check(pan(period: 0.55, fps: 30, laps: 8), period: 0.55)
        try check(pan(period: 0.65, fps: 24, laps: 7, reverse: true), period: 0.65)
        try check(pan(period: 1.25, fps: 30, laps: 7), period: 1.25)
    }

    func testDurationLimitsAndFrameRates() throws {
        try check(pan(period: 0.5, fps: 24), period: 0.5)
        try check(pan(period: 6, fps: 60, laps: 5), period: 6)
        try check(pan(period: 2, fps: 30, laps: 3), period: 2)
        XCTAssertThrowsError(try RotationEstimator.estimate(pan(period: 0.4, fps: 60, laps: 12)))
        XCTAssertThrowsError(try RotationEstimator.estimate(pan(period: 6.5, fps: 24, laps: 4)))
    }

    func testFewFramesCorruptionAndInvalidTimes() {
        var good = pan()
        XCTAssertThrowsError(try RotationEstimator.estimate([]))
        XCTAssertThrowsError(try RotationEstimator.estimate(Array(good.prefix(15))))
        XCTAssertThrowsError(try RotationEstimator.estimate(pan(laps: 2.7)))
        for time in [good[4].time, good[3].time, Double.nan, Double.infinity] {
            good[5] = RotationFrame(time: time, features: good[5].features)
            XCTAssertThrowsError(try RotationEstimator.estimate(good))
        }
        for pixels in [[0.1], [Double](repeating: .nan, count: 256), [Double](repeating: 1.001, count: 256)] {
            good[5] = RotationFrame(time: good[4].time + 1/30, features: pixels)
            XCTAssertThrowsError(try RotationEstimator.estimate(good))
        }
    }

    func testUnreliablePatternsAreRejected() {
        let data = pan()
        let still = data.map { RotationFrame(time: $0.time, features: data[0].features) }
        XCTAssertThrowsError(try RotationEstimator.estimate(still))
        let flash = still.map { frame in
            let gain = 0.65 + 0.25 * sin(frame.time * .pi)
            return RotationFrame(time: frame.time, features: frame.features.map { $0 * gain })
        }
        XCTAssertThrowsError(try RotationEstimator.estimate(flash))
        let oscillating = pan(phase: { sin($0 * .pi) })
        XCTAssertThrowsError(try RotationEstimator.estimate(oscillating))
        let uneven = pan(phase: { $0 / 2 + 0.018 * $0 * $0 })
        XCTAssertThrowsError(try RotationEstimator.estimate(uneven))
    }

    func testTimestampsSurviveSparseDroppedFrames() throws {
        let input = pan(period: 1.6, fps: 60).enumerated().compactMap { index, f in
            index % 57 == 12 ? nil : f
        }
        try check(input, period: 1.6)
    }
}
