import Foundation
import EdgeCapture
import EdgeMetrics

/// Radius in units of nominal travel. The slider sets the output at half travel.
struct CalibrationCurve: Equatable {
    static let limits = 30.0...70.0
    let midpoint: Double

    init(midpoint: Double = 50) {
        self.midpoint = midpoint.isFinite ? min(Self.limits.upperBound, max(Self.limits.lowerBound, midpoint)) : 50
    }

    func output(_ radius: Double) -> Double {
        guard radius.isFinite, radius > 0 else { return 0 }
        // Diagonals can exceed 100 %. Keep their radius and direction.
        guard radius < 1 else { return radius }
        let strength = (midpoint - 50) / 25
        return radius + strength * radius * (1 - radius)
    }
}

/// A temporary display transform. The measured report and live input stay unchanged.
struct Calibration {
    struct Axis {
        let center, negative, positive: Double

        func apply(_ value: Double) -> Double {
            let offset = value - center
            let span = offset < 0 ? negative + center : positive - center
            return max(-1, min(1, offset / span))
        }
    }

    enum Problem: Error, Equatable {
        case missing, restOnly, invalid(String), center, reach(Int, Double), span(Int)
    }

    let x, y: Axis
    static let minReach = 0.965
    static let minSpan = 0.90
    static let maxCenter = 0.10

    init(run: CompletedRun?, source: Source, left: Bool) throws {
        guard let run, run.source == source else { throw Problem.missing }
        guard let original = run.full else { throw Problem.restOnly }
        // Keep the original quality checks independent of a user-selected reserve.
        let report = try original.withMargin(0)
        let side = left ? report.left : report.right
        if let message = side.stats.issues.first { throw Problem.invalid(message) }
        try self.init(centerX: side.stats.centerX, centerY: side.stats.centerY, reach: side.cardinalReach)
    }

    init(centerX: Double, centerY: Double, reach: [Double]) throws {
        guard centerX.isFinite, centerY.isFinite, hypot(centerX, centerY) <= Self.maxCenter else {
            throw Problem.center
        }
        // Capture reports peaks in this order: up, right, down, left.
        guard reach.count == 4, reach.allSatisfy({ (0...1.000_001).contains($0) }) else {
            throw Problem.invalid("Vier gültige Achsenanschläge erforderlich.")
        }
        let centers = [-centerY, centerX, centerY, -centerX]
        for (index, peak) in reach.enumerated() {
            guard peak >= Self.minReach else { throw Problem.reach(index, peak) }
            guard peak - centers[index] >= Self.minSpan else { throw Problem.span(index) }
        }
        x = Axis(center: centerX, negative: reach[3], positive: reach[1])
        y = Axis(center: centerY, negative: reach[0], positive: reach[2])
    }

    func normalize(_ p: StickPoint) -> StickPoint? {
        guard (-1...1).contains(p.x), (-1...1).contains(p.y), p.time.isFinite, p.time >= 0 else { return nil }
        return StickPoint(time: p.time, x: x.apply(p.x), y: y.apply(p.y))
    }

    func preview(_ p: StickPoint, curve: CalibrationCurve) -> StickPoint? {
        guard let normalized = normalize(p) else { return nil }
        let r = normalized.radius
        guard r > 0 else { return normalized }
        let k = curve.output(r) / r
        return StickPoint(time: p.time, x: normalized.x * k, y: normalized.y * k)
    }
}
