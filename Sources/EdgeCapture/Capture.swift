import Foundation
import EdgeMetrics

public enum Source: String, Codable { case simulation, usb }
public enum Phase: Int, Codable, CaseIterable {
    case neutral, release, travel, sweep, complete
}

public struct Frame: Equatable {
    public let left, right: StickPoint
    public var time: Double { left.time }
    public init(time: Double, lx: UInt8, ly: UInt8, rx: UInt8, ry: UInt8) {
        func axis(_ value: UInt8) -> Double { (Double(value) - 127.5) / 127.5 }
        left = StickPoint(time: time, x: axis(lx), y: axis(ly))
        right = StickPoint(time: time, x: axis(rx), y: axis(ry))
    }
}

public struct Direction: Equatable {
    public let index: Int   // clockwise from up, 45 degrees per step
    public init(_ index: Int) { self.index = (index % 8 + 8) % 8 }
    public var name: String {
        ["Oben", "Rechts oben", "Rechts", "Rechts unten", "Unten", "Links unten", "Links", "Links oben"][index]
    }
    public var angle: Double { (Double(index) - 2) * Double.pi / 4 }
    public var x: Double { cos(angle) }
    public var y: Double { sin(angle) }

    func projection(_ p: StickPoint) -> Double { x * p.x + y * p.y }
    func matches(_ p: StickPoint) -> Bool { projection(p) >= 0.929 * p.radius }
}

public struct Release: Codable {
    public let directionIndex: Int
    public let endpoint: StickPoint
    public let overshoot: Double
}

public struct Samples: Codable {
    public fileprivate(set) var neutral: [StickPoint] = []
    public fileprivate(set) var releases: [Release] = []
    public fileprivate(set) var travel: [StickPoint] = []
    public fileprivate(set) var sweep: [StickPoint] = []

    func measurement() throws -> StickMeasurement {
        try measureStick(neutral: neutral, releases: releases.map(\.endpoint), sweep: sweep)
    }
}

public struct Guide {
    public enum Action { case aim, letGo, wait, returnToCenter, done }
    public let direction: Direction?
    public let action: Action
    public let count: Int
    public let total: Int
    public let sectors: [Int]
    public let hint: String?
    public var fraction: Double { Double(count) / Double(total) }
}

// Each stick advances independently. Repeated samples at the same endpoint cannot
// count as multiple releases. Wait for the transient, then average the stable tail.
private struct ReleaseTracker {
    var heldSince: Double?
    var lastOuter: Double?
    var previous: Double?
    var armed = false
    var returningSince: Double?
    var low = Double.infinity
    var tail: [StickPoint] = []
    var hint: String?

    private mutating func retry(_ reason: String) {
        self = ReleaseTracker()
        hint = reason
    }

    mutating func add(_ p: StickPoint, target: Direction) -> Release? {
        // A missing transition could hide the snapback. Only this direction
        // needs repeating for gaps below the capture-wide interruption limit.
        if let previous, p.time - previous > 0.050_001 {
            retry("Datenlücke · erneut versuchen")
            return nil
        }
        if p.radius >= 0.72 {
            if returningSince != nil {
                retry("Unruhig · erneut versuchen")
                return nil
            }
            guard target.matches(p) else {
                retry("Richtung korrigieren")
                return nil
            }
            hint = nil
            previous = p.time
            lastOuter = p.time
            if heldSince == nil { heldSince = p.time }
            if p.time - (heldSince ?? p.time) >= 0.075 { armed = true }
            return nil
        }
        guard armed, let lastOuter else {
            if heldSince != nil { retry("Am Ziel kurz halten") }
            return nil
        }
        previous = p.time
        if returningSince == nil && p.time - lastOuter > 0.150_001 {
            retry("Frei zurückfedern lassen")
            return nil
        }
        if p.radius > 0.32 {
            if returningSince != nil || (!target.matches(p) && p.radius > 0.55) {
                retry("Frei zurückfedern lassen")
            }
            return nil
        }
        if returningSince == nil { returningSince = p.time }
        low = min(low, target.projection(p))
        let elapsed = p.time - (returningSince ?? p.time)
        if elapsed > 0.16 { tail.append(p) }
        guard elapsed >= 0.43 else { return nil }
        guard tail.count >= 12 else {
            retry("Zu wenig Daten · wiederholen")
            return nil
        }
        let x = tail.reduce(0) { $0 + $1.x } / Double(tail.count)
        let y = tail.reduce(0) { $0 + $1.y } / Double(tail.count)
        guard tail.allSatisfy({ hypot($0.x - x, $0.y - y) < 0.04 }) else {
            retry("Unruhig · erneut versuchen")
            return nil
        }
        let rest = StickPoint(time: p.time, x: x, y: y)
        defer { self = ReleaseTracker() }
        return Release(directionIndex: target.index, endpoint: rest, overshoot: max(0, target.projection(rest) - low))
    }
}

private struct TravelTracker {
    var peaks: [Double] = []
    var count: Int { peaks.count }
    var peak = 0.0
    var lastIncrease = 0.0
    var hint: String?
    var atCenter = false
    var reached = false
    var askForCenter = false
    var start: Double?
    var bands: Set<Int> = []

    mutating func add(_ p: StickPoint) {
        guard count < 4 else { return }
        if p.radius <= 0.14 {
            // Complete the stroke on return. Advancing at 82% would cut off
            // the maximum of the fourth direction in the travel data.
            if reached {
                peaks.append(peak)
                reached = false
                hint = nil
            }
            peak = 0
            atCenter = true
            askForCenter = false
            start = nil
            bands.removeAll(keepingCapacity: true)
            return
        }
        guard atCenter || reached else { return }
        let target = Direction(count * 2)
        let aligned = target.matches(p)
        if aligned, target.projection(p) > peak {
            peak = target.projection(p)
            lastIncrease = p.time
        }
        if reached {
            if p.radius >= 0.965 || p.radius < 0.8 || p.time - lastIncrease >= 0.18 {
                askForCenter = true
                hint = "Ziel erreicht · zur Mitte"
            }
            return
        }
        guard aligned else {
            if p.radius > 0.30 {
                atCenter = false
                askForCenter = true
                hint = "Richtung korrigieren"
            }
            return
        }
        hint = nil
        if start == nil { start = p.time }
        bands.insert(Int(p.radius * 10))
        if p.radius >= 0.82 {
            reached = bands.count >= 6 && p.time - (start ?? p.time) >= 0.28
            askForCenter = !reached
            if !reached { hint = "Langsamer wiederholen" }
            atCenter = false
        }
    }
}

private struct StickRun {
    var samples = Samples()
    var release = ReleaseTracker()
    var travel = TravelTracker()
    var rim = RimTracker()

    mutating func consume(_ point: StickPoint, phase: Phase) {
        switch phase {
        case .neutral: samples.neutral.append(point)
        case .release:
            let index = samples.releases.count
            if index < 8, let sample = release.add(point, target: Direction(index)) { samples.releases.append(sample) }
        case .travel:
            guard travel.count < 4 else { return }
            samples.travel.append(point)
            travel.add(point)
        case .sweep:
            samples.sweep.append(point)
            rim.add(point)
        case .complete: break
        }
    }

    func guide(_ phase: Phase) -> Guide? {
        switch phase {
        case .release:
            let n = samples.releases.count
            let action: Guide.Action = n == 8 ? .done : (release.returningSince != nil ? .wait : (release.armed ? .letGo : .aim))
            return Guide(direction: n == 8 ? nil : Direction(n), action: action, count: n, total: 8, sectors: [], hint: release.hint)
        case .travel:
            let n = travel.count
            let back = travel.askForCenter || (!travel.atCenter && !travel.reached)
            let hint = travel.askForCenter && !travel.reached ? "Erst zurück zur Mitte" : travel.hint
            return Guide(direction: n == 4 || back ? nil : Direction(n * 2),
                         action: n == 4 ? .done : (back ? .returnToCenter : .aim), count: n, total: 4, sectors: [], hint: hint)
        case .sweep:
            let count = rim.visits.reduce(0,+)
            return Guide(direction: nil, action: count == 32 ? .done : .aim, count: count, total: 32, sectors: rim.visits, hint: nil)
        default: return nil
        }
    }
}

public enum CaptureError: Error, LocalizedError {
    case interrupted, timeout, incomplete
    public var errorDescription: String? {
        switch self {
        case .interrupted: return "Zeitlücke oder ungültige Reihenfolge. Messung verworfen. Bitte erneut starten."
        case .timeout: return "Messschritt zu lang oder zu viele Daten. Bitte den Test wiederholen."
        case .incomplete: return "Die Messung ist noch nicht abgeschlossen."
        }
    }
}

public final class Capture {
    public let source: Source
    public let started: Date
    public let profile: String
    public let firmware: String?
    public let restDuration: Double
    public private(set) var phase: Phase = .neutral
    public private(set) var elapsed: Double = 0
    public private(set) var frameCount = 0
    public private(set) var moved = false
    public private(set) var failed = false
    private var origin: Double?
    private var lastTime: Double?
    private var phaseStart: Double?
    private var since: Double?
    private var left = StickRun(), right = StickRun()

    public init(source: Source, firmware: String?, profile: String, longRest: Bool = false) {
        self.source = source
        started = Date()
        self.profile = source == .simulation ? "Simulation" : (profile.isEmpty ? "Unbekannt" : String(profile.prefix(120)))
        self.firmware = source == .usb ? firmware : nil
        restDuration = longRest ? 30 : 4
    }

    public func guide(left isLeft: Bool) -> Guide? { isLeft ? left.guide(phase) : right.guide(phase) }
    public var progress: Double {
        if phase == .complete { return 1 }
        guard let l = left.guide(phase), let r = right.guide(phase) else { return min(1, elapsed / restDuration) }
        return min((l.fraction + r.fraction) / 2, phase == .sweep ? elapsed / 4 : 1)
    }

    public func feed(_ frame: Frame) throws {
        guard !failed, phase != .complete else { throw CaptureError.incomplete }
        if !frame.time.isFinite || frame.time < 0 || lastTime.map({ frame.time <= $0 || frame.time - $0 > 0.200_001 }) == true {
            failed = true
            throw CaptureError.interrupted
        }
        if origin == nil { origin = frame.time }
        lastTime = frame.time
        frameCount += 1
        if phaseStart == nil { phaseStart = frame.time }
        if since == nil { since = frame.time }
        elapsed = frame.time - (since ?? frame.time)
        guard frame.time - (phaseStart ?? frame.time) <= 120, frameCount <= 350_000 else {
            failed = true
            throw CaptureError.timeout
        }

        if phase == .neutral, max(frame.left.radius, frame.right.radius) > 0.25 {
            if !moved {
                left = StickRun()
                right = StickRun()
            }
            moved = true
            elapsed = 0
            since = nil
            return
        }
        moved = false
        let relative = frame.time - (origin ?? frame.time)
        left.consume(StickPoint(time: relative, x: frame.left.x, y: frame.left.y), phase: phase)
        right.consume(StickPoint(time: relative, x: frame.right.x, y: frame.right.y), phase: phase)
        switch phase {
        case .neutral where elapsed >= restDuration: advance(.release)
        case .release where left.samples.releases.count == 8 && right.samples.releases.count == 8: advance(.travel)
        case .travel where left.travel.count == 4 && right.travel.count == 4: advance(.sweep)
        case .sweep where (elapsed >= 4 && progress >= 1) || elapsed >= 30: advance(.complete)
        default: break
        }
    }

    private func advance(_ next: Phase) {
        phase = next
        phaseStart = nil
        since = nil
        elapsed = 0
    }

    public func report(margin: Double, includePoints: Bool = false) throws -> Report {
        guard phase == .complete, !failed else { throw CaptureError.incomplete }
        return try Report(source: source, firmware: firmware, profile: profile, started: started, frameCount: frameCount,
                          margin: margin, leftSamples: left.samples, rightSamples: right.samples,
                          leftPeaks: left.travel.peaks, rightPeaks: right.travel.peaks, includePoints: includePoints)
    }
}
