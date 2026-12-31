import Foundation

/// A manually timed observation of the screen. Independent of all controller data.
struct TurnTrials {
    enum Mode: String, CaseIterable { case normal = "Normal", ads = "Zielen (ADS)" }
    struct Trial {
        let mode: Mode
        let turns: Int
        let seconds: Double
        let date: Date
        var speed: Double { Double(turns) * 360 / seconds }
    }
    var mode: Mode = .normal
    var turns = 3
    private(set) var trials = [Trial]()
    private(set) var error: String?
    private var start: (time: Double, mode: Mode, turns: Int)?
    var running: Bool { start != nil }

    func elapsed(_ now: Double) -> Double {
        guard let start else { return 0 }
        return max(0, now - start.time)
    }

    mutating func toggle(at now: Double) {
        error = nil
        guard let start else {
            if now.isFinite { start = (now, mode, turns) }
            return
        }
        self.start = nil
        let seconds = now - start.time
        guard seconds.isFinite, seconds >= 0.5, seconds <= 180 else {
            error = "Zeit außerhalb von 0,5 bis 180 s. Bitte erneut stoppen."
            return
        }
        add(seconds:seconds, mode:start.mode, turns:start.turns)
    }

    mutating func manual(_ seconds:Double) {
        guard !running else { return }
        guard seconds.isFinite, (0.5...180).contains(seconds) else {
            error = "Bitte eine Zeit von 0,5 bis 180 s eingeben."
            return
        }
        error = nil
        add(seconds:seconds, mode:mode, turns:turns)
    }

    private mutating func add(seconds:Double, mode:Mode, turns:Int) {
        let item = Trial(mode: mode, turns: turns, seconds: seconds, date: Date())
        if count(item.mode) >= 3, let first = trials.firstIndex(where: { $0.mode == item.mode }) {
            trials.remove(at: first)
        }
        trials.append(item)
    }

    mutating func cancel() { start = nil; error = nil }
    mutating func undo() { if !running { _ = trials.popLast(); error = nil } }
    func count(_ mode: Mode) -> Int { trials.filter { $0.mode == mode }.count }
    func median(_ mode: Mode) -> Double? {
        let values = trials.filter { $0.mode == mode }.map(\.speed).sorted()
        guard !values.isEmpty else { return nil }
        return (values[(values.count - 1) / 2] + values[values.count / 2]) / 2
    }
}
