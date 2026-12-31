import Foundation
import EdgeMetrics

public struct ResultSide: Codable {
    public fileprivate(set) var stats: StickStats
    public let peakOvershoot: Double
    public let neutralFrames, releases, travelFrames, sweepFrames: Int
    public let neutralSeconds, sweepSeconds: Double
    public let cardinalReach: [Double] // up, right, down, left
    init(_ samples: Samples, stats: StickStats, peaks: [Double]) {
        self.stats = stats
        peakOvershoot = samples.releases.map(\.overshoot).max() ?? 0
        neutralFrames = samples.neutral.count
        releases = samples.releases.count
        travelFrames = samples.travel.count
        sweepFrames = samples.sweep.count
        neutralSeconds = (samples.neutral.last?.time ?? 0) - (samples.neutral.first?.time ?? 0)
        sweepSeconds = (samples.sweep.last?.time ?? 0) - (samples.sweep.first?.time ?? 0)
        // The raw travel trace includes retries. Only accepted strokes measure reach.
        cardinalReach = peaks
    }
}

public struct DiagnosticSide: Codable {
    public let side: String
    public let data: Samples
}

public struct Report: Encodable {
    public let schema = "alfred.edge.sticks.v1"
    public let testType = "neutral-release-travel-sweep"
    public let source: Source
    public let firmware: String?
    public let profile: String
    public let started: Date
    public let frameCount: Int
    public private(set) var margin: Double
    public private(set) var left, right: ResultSide
    public let points: [DiagnosticSide]?
    private let leftMeasurement, rightMeasurement: StickMeasurement

    // Exclude the two internal baselines and preserve the existing export schema.
    private enum CodingKeys: String, CodingKey {
        case schema, testType, source, firmware, profile, started, frameCount, margin, left, right, points
    }

    init(source: Source, firmware: String?, profile: String, started: Date, frameCount: Int, margin: Double,
         leftSamples: Samples, rightSamples: Samples, leftPeaks: [Double], rightPeaks: [Double], includePoints: Bool) throws {
        self.source = source
        self.firmware = firmware
        self.profile = profile
        self.started = started
        self.frameCount = frameCount
        self.margin = margin
        leftMeasurement = try leftSamples.measurement()
        rightMeasurement = try rightSamples.measurement()
        left = try ResultSide(leftSamples, stats: leftMeasurement.withMargin(margin), peaks: leftPeaks)
        right = try ResultSide(rightSamples, stats: rightMeasurement.withMargin(margin), peaks: rightPeaks)
        points = includePoints ? [.init(side: "left", data: leftSamples), .init(side: "right", data: rightSamples)] : nil
    }

    /// Returns a new report. Margin is a fraction of the nominal radius.
    /// Diagnostic arrays, when present, are shared without a traversal.
    public func withMargin(_ margin: Double) throws -> Report {
        var copy = self
        copy.left.stats = try leftMeasurement.withMargin(margin)
        copy.right.stats = try rightMeasurement.withMargin(margin)
        copy.margin = margin
        return copy
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
