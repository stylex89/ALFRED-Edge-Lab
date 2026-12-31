import Foundation
import EdgeCapture
import EdgeMetrics

/// One timed crossing. The 70 percentage points refer to the nominal stick radius.
struct SpeedCrossing: Encodable, Equatable {
    let startOffsetSeconds: Double
    let interiorSamples: Int
    let milliseconds: Double
    let percentPerSecond: Double
}

struct SpeedTrial: Encodable, Equatable {
    let outward: SpeedCrossing
    let inward: SpeedCrossing?
}

struct SpeedMedian: Encodable, Equatable {
    let count: Int
    let milliseconds: Double
    let percentPerSecond: Double

    init?(_ values: [SpeedCrossing]) {
        guard !values.isEmpty else { return nil }
        func median(_ numbers: [Double]) -> Double {
            let sorted = numbers.sorted()
            return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        }
        count = values.count
        milliseconds = median(values.map(\.milliseconds))
        percentPerSecond = median(values.map(\.percentPerSecond))
    }
}

struct StickSpeedResult: Encodable, Equatable {
    let attempts: Int
    let trials: [SpeedTrial]
    let outward: SpeedMedian?
    let inward: SpeedMedian?

    init(_ stick: SpeedStick) {
        attempts = stick.attempts
        trials = stick.trials
        outward = SpeedMedian(trials.map(\.outward))
        inward = SpeedMedian(trials.compactMap(\.inward))
    }
}

struct StickSpeedReport: Encodable {
    let testType = "radial-10-80-v1"
    let source: Source
    let started: Date
    let firmware: String?
    let profile: String
    let sampleCount: Int
    let durationSeconds: Double
    let left, right: StickSpeedResult

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// Independent for each stick. A completed stroke only counts once the stick has settled.
struct SpeedStick {
    enum Phase { case center, ready, outward, release, inward, done }
    static let target = 3
    private static let low = 0.10, high = 0.80
    private(set) var phase: Phase = .center
    private(set) var attempts = 0
    private(set) var trials = [SpeedTrial]()
    private(set) var hint: String?
    private var centeredSince: Double?
    private var start = 0.0, extreme = 0.0
    private var inside = 0
    private var outward, inward: SpeedCrossing?

    private mutating func reset(_ message: String?) {
        hint = message
        phase = .center
        centeredSince = nil
        outward = nil
        inward = nil
    }

    private func crossing(ending end: Double) -> SpeedCrossing? {
        let seconds = end - start
        guard inside >= 2, seconds >= 0.002, seconds <= 0.8 else { return nil }
        return SpeedCrossing(startOffsetSeconds: start, interiorSamples: inside,
                             milliseconds: seconds * 1000, percentPerSecond: 70 / seconds)
    }

    mutating func feed(_ point: StickPoint, previous: StickPoint?, origin: Double) {
        guard phase != .done else { return }
        let r = point.radius, t = point.time - origin
        if let previous, point.time - previous.time > 0.012_001 {
            reset("Datenlücke · erneut aus der Mitte starten")
            return
        }
        if phase == .center {
            guard r < Self.low else { centeredSince = nil; return }
            guard let since = centeredSince else { centeredSince = t; return }
            guard t - since >= 0.16 else { return }
            if let outward {
                trials.append(SpeedTrial(outward: outward, inward: inward))
                reset(inward == nil ? "Rückweg nicht sicher messbar" : nil)
            }
            phase = trials.count == Self.target ? .done : .ready
            return
        }
        guard let previous else { return }
        // Interpolate only inside the pair bracketing the threshold, never across a gap.
        func instant(_ threshold: Double) -> Double {
            let fraction = (threshold - previous.radius) / (r - previous.radius)
            return (previous.time - origin) + fraction * (point.time - previous.time)
        }
        switch phase {
        case .ready:
            guard r >= Self.low else { return }
            attempts += 1
            hint = nil
            start = instant(Self.low)
            inside = 0
            extreme = r
            phase = .outward
            fallthrough
        case .outward:
            extreme = max(extreme, r)
            if r >= Self.high {
                outward = crossing(ending: instant(Self.high))
                guard outward != nil else {
                    reset(inside < 2 ? "Zu wenige Messpunkte · etwas langsamer" : "Dauer ungültig · erneut versuchen")
                    return
                }
                phase = .release
            } else if r < Self.low || extreme - r > 0.08 || t - start > 0.8 {
                reset("Zügig bis über 80 % bewegen")
            } else {
                inside += 1
            }
        case .release:
            guard r < Self.high else { return }
            start = instant(Self.high)
            inside = 0
            extreme = r
            phase = .inward
            fallthrough
        case .inward:
            extreme = min(extreme, r)
            if r >= Self.high {
                phase = .release
            } else if r <= Self.low || r - extreme > 0.08 || t - start > 0.8 {
                // A fast snap back may be under-sampled. Keep the validated outward value.
                inward = r <= Self.low ? crossing(ending: instant(Self.low)) : nil
                phase = .center
                centeredSince = r < Self.low ? t : nil
            } else {
                inside += 1
            }
        case .center, .done: break
        }
    }
}

/// Consumes the full input stream. SwiftUI redraws on LabModel's slower display clock.
final class StickSpeedRun {
    let source: Source
    let started = Date()
    let firmware: String?
    let profile: String
    private(set) var left = SpeedStick(), right = SpeedStick()
    private(set) var trace = PeakTrace()
    private(set) var leftTrace: PeakTrace?, rightTrace: PeakTrace?
    private(set) var sampleCount = 0
    private(set) var elapsed = 0.0
    private(set) var error: String?
    private(set) var report: StickSpeedReport?
    var running: Bool { error == nil && report == nil }
    private let minimumTime: Double
    private var first: Double?
    private var previous: Frame?
    private var demoStart: Double?

    init(source: Source, firmware: String?, profile: String, minimumTime: Double) {
        self.source = source
        self.firmware = source == .usb ? firmware : nil
        let name = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        self.profile = source == .simulation ? "Simulation" : (name.isEmpty ? "Unbekannt" : String(name.prefix(120)))
        self.minimumTime = minimumTime
    }

    func cancel(_ reason: String) {
        guard running else { return }
        error = reason
    }

    func receive(_ frame: Frame, source current: Source) {
        guard running else { return }
        guard current == source else { cancel("Quelle gewechselt. Bitte neu starten."); return }
        guard frame.time.isFinite, frame.time >= 0 else { cancel("Ungültige Zeit. Bitte neu starten."); return }
        if first == nil && frame.time < minimumTime { return }
        if source == .usb {
            feed(frame)
        } else {
            // Preview ticks only pace the demo. Never reuse their axes or their 30 Hz cadence.
            if demoStart == nil { demoStart = frame.time }
            let goal = min(6, max(0, frame.time - (demoStart ?? frame.time)))
            while running && Double(sampleCount) / 500 <= goal {
                feed(Self.simulated(tick: sampleCount))
            }
            if running && goal >= 6 { cancel("Simulation unvollständig. Bitte neu starten.") }
        }
    }

    private func feed(_ frame: Frame) {
        if let previous, frame.time <= previous.time || frame.time - previous.time > 0.200_001 {
            cancel("Messsignal unterbrochen. USB prüfen und neu starten.")
            return
        }
        if first == nil { first = frame.time }
        guard let first else { return }
        elapsed = frame.time - first
        guard elapsed <= 90 else { cancel("Zeit abgelaufen. Bitte beide Sticks erneut testen."); return }
        sampleCount += 1
        left.feed(frame.left, previous: previous?.left, origin: first)
        right.feed(frame.right, previous: previous?.right, origin: first)
        previous = frame
        trace.add(frame)
        if left.phase == .done && leftTrace == nil { leftTrace = trace }
        if right.phase == .done && rightTrace == nil { rightTrace = trace }
        if left.phase == .done && right.phase == .done {
            report = StickSpeedReport(source: source, started: started, firmware: firmware,
                                      profile: profile, sampleCount: sampleCount, durationSeconds: elapsed,
                                      left: StickSpeedResult(left), right: StickSpeedResult(right))
        }
    }

    private static func simulated(tick: Int) -> Frame {
        let cycle = tick % 800, attempt = tick / 800
        func ramp(_ offset: Int, _ up: Int, _ down: Int) -> UInt8 {
            let t = cycle - offset
            let rise = Double(t) / Double(up)
            let fall = 1 - Double(t - up - 130) / Double(down)
            let radius = max(0, min(1, rise, fall))
            return UInt8((127.5 * (1 - radius)).rounded())
        }
        return Frame(time: Double(tick) / 500,
                     lx: 128, ly: ramp(240, 55 + attempt * 5, 28 - attempt * 2),
                     rx: 128, ry: ramp(335, 42 - attempt * 4, 20 + attempt * 2))
    }
}
