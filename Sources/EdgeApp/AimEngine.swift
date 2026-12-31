import Foundation
import EdgeMetrics

/// These are local response models. No game function or system cursor is involved.
enum AimCurve {
    static func value(_ x: Double, curve: String) -> Double {
        guard x.isFinite else { return 0 }
        let u = min(1, max(0, x))
        switch curve {
        case "Standard": return u * u
        case "Dynamisch": return u + 0.68 * u * (1 - u) * (1 - 2 * u)
        default: return u
        }
    }
}

struct AimRecommendation: Equatable {
    let mode: String
    let factor: Double
    let description: String
    let simulated: Bool
    let baseline: Double
}

struct AimSetup: Equatable {
    let horizontal, vertical, aimFactor, rightMin, rightMax: Double
    let mode, curve: String
    var hip: Bool { mode == "Hüftfeuer" }
    var baseline: Double { hip ? horizontal : aimFactor }
    var valid: Bool {
        guard GameProfile.modes.contains(mode), GameProfile.curves.contains(curve),
              (0...40).contains(rightMin), (41...100).contains(rightMax) else { return false }
        return AimSpeed.allCases.allSatisfy { speed in
            let axisFactor = hip ? speed.factor : 1
            return (0.05...30).contains(horizontal * axisFactor) && (0.05...30).contains(vertical * axisFactor)
                && (0.05...5).contains(aimFactor * (hip ? 1 : speed.factor))
        }
    }

    // One field-height per second at sensitivity 1, full deflection and ADS 1.
    // The chosen speed acts on H/V together or equivalently on their ADS multiplier.
    func velocity(_ p: StickPoint, speed: AimSpeed) -> AimPosition {
        let r = p.radius
        guard r > 0, rightMax > rightMin else { return .zero }
        let input = (r * 100 - rightMin) / (rightMax - rightMin)
        let gain = AimCurve.value(input, curve: curve) * speed.factor * (hip ? 1 : aimFactor)
        return AimPosition(p.x / r * gain * horizontal, p.y / r * gain * vertical)
    }
}

enum AimSpeed: Int, CaseIterable {
    case slower, base, faster
    var factor: Double { [0.9, 1, 1.1][rawValue] }
    var label: String { ["−10 %", "Basis", "+10 %"][rawValue] }
}

struct AimPosition: Equatable {
    var x, y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static let zero = AimPosition(0, 0)
    var radius: Double { hypot(x, y) }
    func distance(to other: AimPosition) -> Double { hypot(x - other.x, y - other.y) }
}

struct AimTask: Equatable {
    let speed: AimSpeed
    let index: Int
    var target: AimPosition { Self.targets[index] }
    var kind: String { ["Wechsel", "Feinbewegung", "Wechsel", "Feinbewegung", "Diagonal", "Diagonal"][index] }
    static let targets = [
        AimPosition(0.52, -0.07), AimPosition(-0.15, 0.03),
        AimPosition(-0.52, 0.07), AimPosition(0.15, -0.03),
        AimPosition(0.29, 0.26), AimPosition(-0.29, -0.26)
    ]

    // The first order is randomized. Rotate it to give each speed an equal
    // number of first, middle and last positions within the three blocks.
    static func sequence(order: [AimSpeed]) -> [AimTask] {
        let speeds = Set(order) == Set(AimSpeed.allCases) && order.count == 3 ? order : AimSpeed.allCases
        var tasks: [AimTask] = []
        for block in 0..<3 {
            for i in 0..<3 {
                let speed = speeds[(i + block) % 3]
                tasks.append(AimTask(speed: speed, index: 2 * block))
                tasks.append(AimTask(speed: speed, index: 2 * block + 1))
            }
        }
        return tasks
    }
}

struct AimAttempt {
    let task: AimTask
    let seconds: Double
    let hit: Bool
    let overshoot: Double
}

struct AimSummary {
    let speed: AimSpeed
    let attempts: [AimAttempt]
    let median, spread: Double
    let hits, overshoots: Int

    init(_ speed: AimSpeed, attempts: [AimAttempt]) {
        self.speed = speed
        let rows = attempts.filter { $0.task.speed == speed }.sorted { $0.task.index < $1.task.index }
        self.attempts = rows
        hits = rows.filter(\.hit).count
        overshoots = rows.filter { $0.overshoot > 0 }.count
        let center = Self.middle(rows.map(\.seconds))
        median = center
        spread = Self.middle(rows.map { abs($0.seconds - center) })
    }

    private static func middle(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
}

struct AimComparison {
    let summaries: [AimSummary]
    let fastest: AimSpeed?
    let message: String

    init(_ attempts: [AimAttempt]) {
        let rows = AimSpeed.allCases.map { AimSummary($0, attempts: attempts) }
        summaries = rows
        guard rows.allSatisfy({ row in
            row.attempts.map(\.task.index) == Array(AimTask.targets.indices)
                && row.attempts.allSatisfy { $0.seconds.isFinite && $0.seconds > 0 && $0.seconds <= AimSession.limit }
        }) else {
            fastest = nil
            message = "Es fehlen vergleichbare Versuche. Bitte den Test wiederholen."
            return
        }
        let ranked = rows.sorted { $0.median < $1.median }
        let first = ranked[0]
        guard first.hits >= 5, ranked.allSatisfy({ $0.hits >= 4 }) else {
            fastest = nil
            message = "Zu viele verfehlte Ziele. Versuche zuerst, die Markierung ruhig zu halten."
            return
        }
        for other in ranked.dropFirst() {
            let pairs = zip(first.attempts, other.attempts)
            let leads = pairs.filter { $0.hit && $1.seconds - $0.seconds >= 0.05 }.count
            let threshold = max(0.06, first.spread, other.spread)
            guard first.hits >= other.hits, first.overshoots <= other.overshoots + 1,
                  other.median - first.median >= threshold, leads >= 4 else {
                fastest = nil
                message = "Zeitvorteil und Genauigkeit sind nicht eindeutig. Basis beibehalten und später wiederholen."
                return
            }
        }
        fastest = first.speed
        message = first.speed == .base
            ? "Die Basis war im Modell am schnellsten. Aktuellen Wert beibehalten und erneut prüfen."
            : "Das Tempo \(first.speed.label) war im Modell am schnellsten. Als Einzeländerung im Training gegen die Basis prüfen."
    }
}

/// Pure local trial state. Uses the last observed stick value over its own
/// interval. The target only influences scoring, never the reticle velocity.
struct AimSession {
    static let limit = 2.4
    static let hold = 0.18
    static let radius = 0.052
    static let width = 1.8
    let setup: AimSetup
    let tasks: [AimTask]
    private(set) var attempts: [AimAttempt] = []
    private(set) var reticle = AimPosition.zero
    private(set) var elapsed = 0.0
    private(set) var held = 0.0
    private(set) var error: String?
    private var overshoot = 0.0
    private var previous: StickPoint?
    private var waitingSince: Double?
    private var restingSince: Double?
    private var trialStart: Double?
    private var insideSince: Double?
    var next: AimTask? { complete ? nil : tasks[attempts.count] }
    var complete: Bool { attempts.count == tasks.count }
    var active: Bool { trialStart != nil }
    var comparison: AimComparison? { complete && error == nil ? AimComparison(attempts) : nil }

    init(setup: AimSetup, order: [AimSpeed] = AimSpeed.allCases.shuffled()) {
        self.setup = setup
        tasks = AimTask.sequence(order: order)
        if !setup.valid { error = "Bitte die Empfindlichkeit, Kurve und rechten Stickgrenzen prüfen." }
    }

    mutating func feed(_ p: StickPoint) {
        guard let task = next, error == nil else { return }
        guard p.time.isFinite, p.time >= 0, abs(p.x) <= 1, abs(p.y) <= 1,
              previous.map({ p.time > $0.time && p.time - $0.time <= 0.200_001 }) ?? true else {
            error = "Ungültiges Signal oder Zeitlücke. Bitte neu starten."
            return
        }
        defer { previous = p }
        guard let start = trialStart, let last = previous else {
            if waitingSince == nil { waitingSince = p.time }
            if let waitingSince, p.time - waitingSince > 15 {
                error = "Stick nicht in der Mitte. Bitte loslassen und neu starten."
                return
            }
            if p.radius > 0.12 { restingSince = nil; return }
            if let restingSince {
                if p.time - restingSince >= 0.36 { trialStart = p.time }
            } else { restingSince = p.time }
            return
        }

        elapsed = min(Self.limit, p.time - start)
        let dt = min(p.time, start + Self.limit) - last.time
        let speed = setup.velocity(last, speed: task.speed)
        let edge = Self.width / 2 - 0.015
        reticle.x = min(edge, max(-edge, reticle.x + speed.x * dt))
        reticle.y = min(0.485, max(-0.485, reticle.y + speed.y * dt))
        let goal = task.target
        let beyond = (reticle.x * goal.x + reticle.y * goal.y) / goal.radius - goal.radius - Self.radius
        overshoot = max(overshoot, beyond)
        if reticle.distance(to: goal) <= Self.radius {
            if insideSince == nil { insideSince = elapsed }
            held = elapsed - (insideSince ?? elapsed)
        } else {
            insideSince = nil
            held = 0
        }

        let hit = held >= Self.hold
        if hit || elapsed >= Self.limit {
            attempts.append(AimAttempt(task: task, seconds: elapsed, hit: hit, overshoot: overshoot))
            reticle = .zero
            trialStart = nil
            waitingSince = nil
            restingSince = nil
            insideSince = nil
            elapsed = 0
            held = 0
            overshoot = 0
        }
    }
}
