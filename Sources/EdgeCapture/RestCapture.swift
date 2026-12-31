import Foundation
import EdgeMetrics

/// All distances use the same normalized units as StickPoint. The trace shows
/// peaks, not means, so a short excursion remains visible even below P99.
public struct RestStats: Codable {
    public let centerX, centerY, radius99, maxRadius, noise99, shift: Double
    public let issues: [String]
    public let timeline: [Double]

    fileprivate init(_ samples: [StickPoint], duration: Double, binCount: Int) {
        let x = median(samples.map(\.x)), y = median(samples.map(\.y))
        centerX = x
        centerY = y
        let radii = samples.map(\.radius)
        let noise = samples.map { hypot($0.x - x, $0.y - y) }
        radius99 = percentile99(radii)
        maxRadius = radii.max() ?? 0
        noise99 = percentile99(noise)

        // Use elapsed time rather than packet count to delimit both windows.
        let first = samples.prefix { $0.time < duration * 0.2 }
        let last = samples.drop { $0.time < duration * 0.8 }
        shift = hypot(median(first.map(\.x)) - median(last.map(\.x)),
                      median(first.map(\.y)) - median(last.map(\.y)))

        var peaks = [Double](repeating: 0, count: binCount)
        for (i, sample) in samples.enumerated() {
            let bin = min(binCount - 1, Int(sample.time / duration * Double(binCount)))
            peaks[bin] = max(peaks[bin], radii[i])
        }
        timeline = peaks

        var warnings: [String] = []
        if samples.count < 100 { warnings.append("Zu wenige Messpunkte. Verbindung prüfen und erneut messen.") }
        if maxRadius > 0.25 {
            warnings.append("Ausschlag über 25 %. Stick loslassen und erneut messen.")
        } else if noise99 > 0.05 || shift > 0.05 {
            warnings.append("Unruhige Stickposition. Messung ohne Berührung wiederholen.")
        } else if noise.contains(where: { $0 > 0.05 }) {
            warnings.append("Kurzer Ausschlag über 5 % von der Mitte. Bitte erneut messen.")
        }
        issues = warnings
    }
}

private func median(_ values: [Double]) -> Double {
    let ordered = values.sorted()
    let mid = ordered.count / 2
    return ordered.count.isMultiple(of: 2) ? (ordered[mid - 1] + ordered[mid]) / 2 : ordered[mid]
}

private func percentile99(_ values: [Double]) -> Double {
    values.sorted()[Int(ceil(0.99 * Double(values.count))) - 1]
}

/// Optional diagnostic points. One monotonic, relative timestamp for both sticks.
public struct RestPoint: Codable {
    public let time, lx, ly, rx, ry: Double
}

public struct RestReport: Encodable {
    public let schema = "alfred.edge.rest.v1"
    public let testType = "neutral"
    public let source: Source
    public let firmware: String?
    public let profile: String
    public let started: Date
    public let frameCount: Int
    public let duration, medianIntervalMS, maxGapMS: Double
    public let left, right: RestStats
    public let points: [RestPoint]?

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// Fixed observation window. A movement invalidates the affected side, without
/// extending the timer or discarding measurements from the opposite stick.
public final class RestCapture {
    public let source: Source
    public let firmware: String?
    public let profile: String
    public let started: Date
    public let duration: Double
    public private(set) var progress = 0.0
    public private(set) var moved = false
    public private(set) var complete = false
    public private(set) var failed = false
    public var frameCount: Int { left.count }
    private var origin, lastTime: Double?
    private var left: [StickPoint] = []
    private var right: [StickPoint] = []

    public init(source: Source, firmware: String?, profile: String, longRest: Bool = false) {
        self.source = source
        self.firmware = source == .usb ? firmware : nil
        let clean = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        self.profile = source == .simulation ? "Simulation" : (clean.isEmpty ? "Unbekannt" : String(clean.prefix(120)))
        started = Date()
        duration = longRest ? 30 : 10
    }

    public func feed(_ frame: Frame) throws {
        guard !failed, !complete else { throw CaptureError.incomplete }
        guard frame.time.isFinite, frame.time >= 0,
              lastTime.map({ frame.time > $0 && frame.time - $0 <= 0.200_001 }) ?? true else {
            failed = true
            throw CaptureError.interrupted
        }
        guard frameCount < 350_000 else { failed = true; throw CaptureError.timeout }

        if origin == nil { origin = frame.time }
        lastTime = frame.time
        let elapsed = frame.time - (origin ?? frame.time)
        left.append(StickPoint(time: elapsed, x: frame.left.x, y: frame.left.y))
        right.append(StickPoint(time: elapsed, x: frame.right.x, y: frame.right.y))
        moved = max(frame.left.radius, frame.right.radius) > 0.25
        progress = min(1, elapsed / duration)
        complete = elapsed >= duration
    }

    public func report(includePoints: Bool = false) throws -> RestReport {
        guard complete, !failed, let elapsed = left.last?.time else { throw CaptureError.incomplete }
        let intervals = zip(left, left.dropFirst()).map { $1.time - $0.time }
        guard let largest = intervals.max(), largest > 0 else { throw CaptureError.incomplete }
        // Keep bins at least as wide as the largest observed interval. This avoids
        // showing artificial zero peaks when a sparse stream skips a time bin.
        let bins = max(1, min(80, Int(elapsed / largest)))
        let points: [RestPoint]? = includePoints ? zip(left, right).map {
            RestPoint(time: $0.time, lx: $0.x, ly: $0.y, rx: $1.x, ry: $1.y)
        } : nil
        return RestReport(source: source, firmware: firmware, profile: profile, started: started,
                          frameCount: frameCount, duration: elapsed, medianIntervalMS: median(intervals) * 1000,
                          maxGapMS: largest * 1000, left: RestStats(left, duration: elapsed, binCount: bins),
                          right: RestStats(right, duration: elapsed, binCount: bins), points: points)
    }
}
