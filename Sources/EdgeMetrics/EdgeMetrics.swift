import Foundation

/// A normalized stick sample. Time is monotonic host time in seconds, Y increases downwards.
public struct StickPoint: Codable, Equatable, Sendable {
    public let time, x, y: Double

    public init(time: Double, x: Double, y: Double) {
        self.time = time
        self.x = x
        self.y = y
    }

    public var radius: Double { hypot(x, y) }
}

/// Distances are fractions of the nominal stick radius. Only candidatePercent uses whole percent.
public struct StickStats: Codable, Equatable, Sendable {
    public let centerX, centerY, noise99, neutral99, release99, releaseSpread: Double
    public let maxRange, circularityError: Double
    public fileprivate(set) var candidatePercent: Int?
    public fileprivate(set) var issues: [String]
    public let medianIntervalMS: Double?
    public let sectors: Int
}

/// Validated, margin-independent measurements. No sample arrays are retained.
/// Each proposal starts with the original quality issues, so removing a large
/// margin cannot accidentally erase a pre-existing measurement failure.
package struct StickMeasurement: Sendable {
    fileprivate let measured: StickStats

    package func withMargin(_ margin: Double) throws -> StickStats {
        guard (0...0.2).contains(margin) else { throw MeasurementError.invalidMargin }
        var stats = measured
        let proposed = max(stats.neutral99, stats.release99) + margin
        if proposed > 0.2 {
            stats.issues.append("Mit Reserve über 20 %. Ruhelage, Rückstellung und Reserve prüfen.")
        } else if stats.issues.isEmpty {
            stats.candidatePercent = Int(ceil(proposed * 100))
        }
        return stats
    }
}

public enum MeasurementError: LocalizedError, Equatable {
    case invalidMargin, invalidPoint

    public var errorDescription: String? {
        switch self {
        case .invalidMargin: return "Die Reserve muss zwischen 0 und 20 % liegen."
        case .invalidPoint: return "Ungültiger Zeitstempel oder Achsenwert außerhalb von −1 bis +1."
        }
    }
}

private func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    let ordered = values.sorted()
    let middle = ordered.count / 2
    if !ordered.count.isMultiple(of: 2) { return ordered[middle] }
    return (ordered[middle - 1] + ordered[middle]) / 2
}

// Nearest rank, deliberately without interpolation to match core/deadzone.mjs.
private func p99(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    return values.sorted()[Int(ceil(0.99 * Double(values.count))) - 1]
}

private struct Window {
    let count: Int
    let duration: Double
    let intervals: [Double]

    init(_ samples: [StickPoint]) {
        count = samples.count
        duration = (samples.last?.time ?? 0) - (samples.first?.time ?? 0)
        intervals = zip(samples, samples.dropFirst()).map { $1.time - $0.time }
    }

    func complete(seconds: Double) -> Bool {
        count >= 100 && duration >= seconds
            && intervals.allSatisfy { $0 > 0 && $0 <= 0.200_001 }
    }
}

/// Shared by the live capture guide and the offline analysis.
public struct RimTracker {
    static let sectors = 16
    public private(set) var visits = Array(repeating: 0, count: sectors)
    private var lastVisit = Array(repeating: -Double.infinity, count: sectors)
    private var lastSector: Int?
    private var peaks = Array(repeating: 0.0, count: sectors)
    private(set) var maximum = 0.0

    public init() {}

    public mutating func add(_ point: StickPoint) {
        guard point.time.isFinite, abs(point.x) <= 1, abs(point.y) <= 1 else { return }
        let r = point.radius
        maximum = max(maximum, r)
        guard r >= 0.75 else { lastSector = nil; return }
        let angle = atan2(point.y, point.x) + 2 * Double.pi
        let sector = Int((angle * 8 / .pi).rounded()) % Self.sectors
        peaks[sector] = max(peaks[sector], r)
        if sector != lastSector, point.time - lastVisit[sector] > 0.25 {
            visits[sector] = min(2, visits[sector] + 1)
            lastVisit[sector] = point.time
        }
        lastSector = sector
    }

    var coverage: Int { visits.filter { $0 > 0 }.count }
    var circularityError: Double {
        let covered = peaks.filter { $0 > 0 }
        guard !covered.isEmpty else { return 0 }
        return covered.reduce(0) { $0 + abs($1 - 1) } / Double(covered.count)
    }
}

/// Each release is one settled endpoint, with distinct launch directions checked during capture.
/// A failed quality check suppresses the recommendation, but retains the diagnostic measurements.
public func analyzeStick(
    neutral: [StickPoint], releases: [StickPoint], sweep: [StickPoint], margin: Double = 0.005
) throws -> StickStats {
    guard (0...0.2).contains(margin) else { throw MeasurementError.invalidMargin }
    return try measureStick(neutral: neutral, releases: releases, sweep: sweep).withMargin(margin)
}

package func measureStick(
    neutral: [StickPoint], releases: [StickPoint], sweep: [StickPoint]
) throws -> StickMeasurement {
    for phase in [neutral, releases, sweep] {
        guard phase.allSatisfy({
            $0.time.isFinite && $0.time >= 0 && abs($0.x) <= 1 && abs($0.y) <= 1
        }) else { throw MeasurementError.invalidPoint }
    }

    var issues = [String]()
    let rest = Window(neutral)
    let restOK = rest.complete(seconds: 3)
    if !restOK { issues.append("Ruhelage mindestens 3 s ohne Datenlücken messen.") }
    if releases.count < 8 || Window(releases).intervals.contains(where: { $0 < 0.099_999 }) {
        issues.append("Acht einzelne Rückstellungen aus acht Richtungen erfassen.")
    }
    var outline = RimTracker()
    for point in sweep { outline.add(point) }
    if !Window(sweep).complete(seconds: 2) {
        issues.append("Kreisbewegung mindestens 2 s ohne Datenlücken messen.")
    }
    if outline.coverage < RimTracker.sectors {
        issues.append("Am Rand fehlen Richtungen (\(outline.coverage)/\(RimTracker.sectors) erreicht).")
    } else if outline.visits.contains(1) {
        issues.append("Mindestens zwei volle Kreise am Rand drehen.")
    }

    let centerX = median(neutral.map(\.x)), centerY = median(neutral.map(\.y))
    let releaseX = median(releases.map(\.x)), releaseY = median(releases.map(\.y))
    let deviations = neutral.map { hypot($0.x - centerX, $0.y - centerY) }
    let noise99 = p99(deviations)
    if noise99 > 0.05 || deviations.contains(where: { $0 > 0.25 }) {
        issues.append("Zu viel Bewegung in der Ruhelage. Stick loslassen und erneut messen.")
    }
    let neutral99 = p99(neutral.map(\.radius))
    let release99 = p99(releases.map(\.radius))
    return StickMeasurement(measured: StickStats(
        centerX: centerX, centerY: centerY,
        noise99: noise99,
        neutral99: neutral99, release99: release99,
        releaseSpread: p99(releases.map { hypot($0.x - releaseX, $0.y - releaseY) }),
        maxRange: outline.maximum, circularityError: outline.circularityError,
        candidatePercent: nil,
        issues: issues, medianIntervalMS: restOK ? median(rest.intervals) * 1000 : nil,
        sectors: outline.coverage
    ))
}
