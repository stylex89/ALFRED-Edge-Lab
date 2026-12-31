import SwiftUI
import EdgeCapture

/// Local menu values. These are never transmitted to the controller or to a game.
struct GameProfile: Codable, Equatable {
    static let modes = ["Hüftfeuer", "ADS gesamt", "ADS niedrig", "ADS 2×", "ADS 3×", "ADS 4×", "ADS 5×", "ADS 6×", "ADS 7×", "ADS 8×", "ADS hoch"]
    static let curves = ["Standard", "Linear", "Dynamisch"]
    var edition = "Call of Duty"
    var platform = "PS5"
    var horizontal = 1.0, vertical = 1.0, fov = 100.0
    var leftMin = 3.0, leftMax = 100.0, rightMin = 3.0, rightMax = 100.0
    var curve = "Standard"
    var factors = Array(repeating:1.0, count:modes.count - 1)
    var valid: Bool {
        !edition.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && edition.count <= 80 &&
        ["PS5","Xbox","PC","Andere"].contains(platform) &&
        Self.curves.contains(curve) && [horizontal,vertical].allSatisfy { (0.05...30).contains($0) } &&
        (50...150).contains(fov) && [leftMin,rightMin].allSatisfy { (0...40).contains($0) } &&
        [leftMax,rightMax].allSatisfy { (41...100).contains($0) } &&
        factors.count == Self.modes.count - 1 && factors.allSatisfy { (0.05...5).contains($0) }
    }
    func setting(at mode: Int) -> Double { mode == 0 ? horizontal : factors[mode - 1] }
    func context(_ i:Int) -> String {
        [edition,platform,curve,String(fov),String(rightMin),String(rightMax),
         String(horizontal),String(vertical),String(i),String(setting(at:i))].joined(separator:"|")
    }
}

/// A goal is set by the player. A proportional prediction is only a local trial,
/// never an inferred game formula. Refuse unstable series or large extrapolation.
struct TurnEstimate: Equatable {
    let median, spread: Double
    let suggestion: Double?
    let note: String
    init?(speeds: [Double], reference: Double, goal: Double, range: ClosedRange<Double>) {
        guard !speeds.isEmpty, speeds.allSatisfy({ $0.isFinite && $0 > 0 }),
              range.contains(reference), goal.isFinite, goal > 0 else { return nil }
        let sorted = speeds.sorted()
        median = (sorted[(sorted.count - 1)/2] + sorted[sorted.count/2]) / 2
        spread = (sorted[sorted.count - 1] - sorted[0]) / median
        let ratio = goal / median
        let next = (reference * ratio * 100).rounded() / 100
        if sorted.count < 3 {
            note = "Für einen Testwert fehlen noch \(3 - sorted.count) Durchgänge."
        } else if spread > 0.15 {
            note = "Die Zeiten streuen um mehr als 15 %. Bitte die Messreihe wiederholen."
        } else if !(0.75...1.25).contains(ratio) || !range.contains(next) {
            note = "Ziel zu weit entfernt. Erst ein näheres Tempo messen und dann neu vergleichen."
        } else {
            suggestion = next
            note = "Proportionale Näherung. Nur diesen Wert ändern und im Spiel nachmessen."
            return
        }
        suggestion = nil
    }
}

struct GameSeries {
    var context: String
    var timer = TurnTrials()
    var target = 0.0
    var speeds: [Double] { timer.trials.map(\.speed) }
}

@MainActor
final class GameSettings: ObservableObject {
    @Published var profile = GameProfile() {
        didSet {
            guard oldValue != profile else { return }
            aimRecommendation = nil
            for key in Array(clips.keys) where clips[key]?.context != profile.context(key) {
                clips.removeValue(forKey:key)
            }
            for key in Array(series.keys) where series[key]?.context != profile.context(key) {
                series.removeValue(forKey:key)
            }
        }
    }
    @Published var mode = 0 {
        didSet { if oldValue != mode { aimRecommendation = nil } }
    }
    @Published var aimRecommendation: AimRecommendation?
    @Published var series = [Int:GameSeries]()
    @Published var clips = [Int:ClipMeasurement]()
    @Published var section = GameSection.clip
    @Published var feedback = ""
    let demo: Bool
    var horizontal: Double { profile.horizontal }
    var vertical: Double { profile.vertical }
    var ads: Double { profile.factors[0] }
    var rightMin: Double { profile.rightMin }
    var rightMax: Double { profile.rightMax }
    var curve: String { profile.curve }
    var aimMode: String { GameProfile.modes[mode] }
    var aimFactor: Double { mode == 0 ? 1 : profile.setting(at:mode) }
    var currentSeries: GameSeries {
        get { series[mode] ?? GameSeries(context:profile.context(mode)) }
        set { series[mode] = newValue }
    }
    var currentValue: Double {
        get { profile.setting(at:mode) }
        set { if mode == 0 { profile.horizontal = newValue } else { profile.factors[mode-1] = newValue } }
    }
    var settingRange: ClosedRange<Double> { mode == 0 ? 0.05...30 : 0.05...5 }
    func estimate(_ index:Int) -> TurnEstimate? {
        guard let entry = series[index], entry.context == profile.context(index) else { return nil }
        return TurnEstimate(speeds:entry.speeds, reference:profile.setting(at:index), goal:entry.target,
                            range:index == 0 ? 0.05...30 : 0.05...5)
    }
    var aimText: String? {
        guard let a = aimRecommendation, !demo, !a.simulated, a.mode == aimMode, a.baseline == currentValue,
              a.factor.isFinite, (0.8...1.2).contains(a.factor), settingRange.contains(currentValue * a.factor) else { return nil }
        if mode == 0 {
            guard settingRange.contains(vertical * a.factor) else { return nil }
            return "Zieltest · H \(numeric(horizontal*a.factor,digits:2)) / V \(numeric(vertical*a.factor,digits:2))  ·  \(a.description)"
        }
        return "Zieltest · \(aimMode)  \(numeric(currentValue*a.factor,digits:2))×  ·  \(a.description)"
    }

    private let defaults: UserDefaults
    private let key = "edge.menu.v1"
    init(demo:Bool = false, defaults:UserDefaults = .standard) {
        self.demo = demo
        self.defaults = defaults
        if !demo, let data = defaults.data(forKey:key),
           let saved = try? JSONDecoder().decode(GameProfile.self,from:data), saved.valid {
            profile = saved
            feedback = "Lokale Spielwerte geladen"
        }
    }
    func save() {
        guard !demo, profile.valid, let data = try? JSONEncoder().encode(profile) else {
            feedback = demo ? "Speichern nur für eigene Werte unter USB." : "Bitte die Eingaben prüfen."
            return
        }
        defaults.set(data,forKey:key)
        feedback = "Spielwerte lokal gesichert"
    }
    func useMeasured(_ run:CompletedRun) {
        guard demo == (run.source == .simulation), let r = run.full,
              let left = r.left.stats.candidatePercent, let right = r.right.stats.candidatePercent else { return }
        profile.leftMin = Double(left)
        profile.rightMin = Double(right)
        feedback = demo ? "Beispielwerte in die Vorschau übernommen" : "Minima als lokale Testwerte übernommen"
    }
    var sheetText: String {
        let p = profile
        var lines = ["ALFRED Edge Lab · " + (demo ? "SIMULATION · Beispiel" : "Lokaler Spielplan · manuell prüfen"),
                     p.edition + " · " + p.platform + " · Sichtfeld " + numeric(p.fov,digits:0) + "°",
                     "Profilwerte im Labor · keine Übertragung ins Spiel",
                     "Horizontal " + numeric(horizontal,digits:2) + " · Vertikal " + numeric(vertical,digits:2),
                     "Kurve " + curve,
                     "Links Min / Max  \(numeric(p.leftMin)) / \(numeric(p.leftMax)) %",
                     "Rechts Min / Max  \(numeric(p.rightMin)) / \(numeric(p.rightMax)) %",
                     "ADS je Menüoption · Multiplikatoren einzeln testen"]
        for (i,name) in GameProfile.modes.enumerated() {
            if i != 0 { lines.append(name + "   " + numeric(p.setting(at:i),digits:2) + "×") }
            if let clip = clips[i] {
                lines.append("\(name) · Video-Schätzung \(numeric(clip.median)) °/s · 360° in \(numeric(360/clip.median,digits:2)) s")
                if let suggested = clip.proposal?.suggestion {
                    lines.append("Versuch · " + numeric(suggested,digits:2) + " · " + clip.preference.rawValue)
                }
            }
            if let value = estimate(i), let next = value.suggestion {
                lines.append("\(name) · manuell gestoppt \(numeric(value.median)) °/s · Ziel \(numeric(series[i]?.target ?? 0)) °/s · Versuch \(numeric(next,digits:2))")
            }
        }
        if let aimText { lines.append(aimText) }
        return lines.joined(separator:"\n")
    }
}
enum GameSection: String, CaseIterable {
    case clip = "PS5-Clip", sticks = "Spiel & Sticks", zoom = "ADS & Zoom", timing = "Stoppuhr", sheet = "Werteblatt"
}
