import Foundation

/// Deterministic 125 Hz replay. All four values are quantized like 8-bit USB axes.
/// No transport objects, no firmware, no recorded device data.
public enum Simulation {
    public static let rate = 125
    public static func frame(tick: Int, longRest: Bool = false) -> Frame {
        let time = Double(tick) / Double(rate)
        let active = time - (longRest ? 30.1 : 4.1)
        func position(_ right: Bool) -> (UInt8, UInt8) {
            let jitter = sin(time * 61.0) * 0.0025
            var x = (right ? -0.015 : 0.004) + jitter
            var y = (right ? 0.007 : -0.004) + cos(time * 73.0) * 0.0025
            if (0..<8).contains(active) {
                let t = active - floor(active)
                let dir = Direction(Int(active))
                let radius: Double
                switch t {
                case ..<0.17: radius = 0.91 * t / 0.17
                case ..<0.39: radius = 0.91
                case ..<0.46: radius = -0.05 * exp(-38 * (t - 0.39))
                default: radius = right ? 0.012 : 0.004
                }
                x += radius * dir.x
                y += radius * dir.y
            } else if (8..<12).contains(active) {
                let t = active - floor(active)
                let dir = Direction((Int(active) - 8) * 2)
                let r = min(1, max(0, min((t - 0.05) / 0.65, (0.95 - t) / 0.24)))
                x += r * dir.x
                y += r * dir.y
            } else if active >= 12 {
                let angle = (active - 12) * .pi * (right ? -1 : 1)
                x = cos(angle) * (right ? 0.964 : 0.989)
                y = sin(angle) * (right ? 0.992 : 0.98)
            }
            return (byte(x), byte(y))
        }
        let l = position(false), r = position(true)
        return Frame(time: time, lx: l.0, ly: l.1, rx: r.0, ry: r.1)
    }

    private static func byte(_ value: Double) -> UInt8 {
        UInt8(clamping: Int(((value + 1) * 127.5).rounded()))
    }

    public static func preview(time: Double) -> Frame {
        let t = time.truncatingRemainder(dividingBy: 120)
        return Frame(time: time, lx: byte(0.012 + 0.009 * cos(t * 3)), ly: byte(-0.005 + 0.012 * sin(t * 2)),
                     rx: byte(0.05 * cos(t * 1.6) - 0.012), ry: byte(0.044 * sin(t * 1.6)))
    }
}
