import Foundation

/// A cropped video frame. Values are mean luminance in row-major order.
struct RotationFrame: Sendable {
    let time: Double
    let features: [Double]
}

/// Estimate scene recurrence times in a continuous pan. No controller data,
/// gameplay hooks or access to the original video are involved here.
enum RotationEstimator {
    enum Failure: LocalizedError {
        case input, cadence, short, texture, movement, period, uneven
        var errorDescription: String? {
            switch self {
            case .input: return "Die Bilddaten sind unvollständig. Bitte einen anderen Clip wählen."
            case .cadence: return "Unregelmäßige Bildfolge. Bitte mit 24 bis 60 Bildern pro Sekunde aufnehmen."
            case .short: return "Clip zu kurz. Bitte vier volle Drehungen ohne Pause aufnehmen."
            case .texture: return "Zu wenig Bildstruktur oder Bewegung. Einen Ort mit markanten Gebäuden wählen."
            case .movement: return "Keine eindeutige horizontale Bewegung. Gleichmäßig in eine Richtung drehen."
            case .period: return "Kein eindeutiger Umlauf. Dieselbe Szene ohne Schnitte und Zoomwechsel aufnehmen."
            case .uneven: return "Die Umlaufzeiten schwanken zu stark. Erst bei gleichmäßigem Tempo aufnehmen."
            }
        }
    }

    private static let width = 32, height = 8
    private struct Sample {
        let t: Double
        let image: [Double]
        let coarse: [Double]
    }

    static func estimate(_ frames: [RotationFrame]) throws -> [Double] {
        guard let start = frames.first?.time, let end = frames.last?.time,
              start.isFinite, end.isFinite, start >= 0, end - start <= 30.001,
              frames.count <= 1850 else { throw Failure.input }
        let duration = end - start
        guard frames.count >= 36, duration >= 1.45 else { throw Failure.short }
        let dt = duration / Double(frames.count - 1)
        guard (23.5...60.5).contains(1 / dt) else { throw Failure.cadence }
        for i in frames.indices {
            let frame = frames[i]
            guard frame.features.count == width * height, frame.features.allSatisfy({ (0...1).contains($0) }),
                  frame.time.isFinite else { throw Failure.input }
            if i > 0 {
                let gap = frame.time - frames[i - 1].time
                guard gap >= dt * 0.35, gap <= dt * 2.1 else { throw Failure.cadence }
            }
        }
        let samples = try preprocess(frames, origin: start)
        let period = try dominantPeriod(samples, duration: duration, dt: dt)
        let motion = try verifyPan(samples, period: period, dt: dt)
        // At high speeds a half-frame mismatch can move a landmark by several
        // columns. An exact two-turn match then beats the real one-turn lag.
        if abs(motion) * dt >= 1.8 {
            let divisors = max(1, Int(min(period / 0.25, period * abs(motion) / 45)))
            for divisor in (1...divisors).reversed() {
                let lag = period / Double(divisor)
                if let matches = alignedMatches(samples, period: lag, duration: duration, dt: dt, motion: motion) {
                    return try summarize(matches, duration: duration, dt: dt)
                }
            }
            throw Failure.period
        }
        return try localPeriods(samples, period: period, duration: duration, dt: dt)
    }

    // Center each row to remove exposure changes and static horizontal bands.
    // The overlap of neighboring coarse cells reduces sensitivity to fractional frame lags.
    private static func preprocess(_ frames: [RotationFrame], origin: Double) throws -> [Sample] {
        let count = width * height
        var images = [[Double]]()
        var background = [Double](repeating: 0, count: count)
        for frame in frames {
            var image = frame.features
            for y in 0..<height {
                let row = (y * width)..<((y + 1) * width)
                let mean = image[row].reduce(0, +) / Double(width)
                for i in row {
                    image[i] -= mean
                    background[i] += image[i] / Double(frames.count)
                }
            }
            images.append(image)
        }
        var result = [Sample]()
        var informative = 0
        for (index, var image) in images.enumerated() {
            var coarse = [Double](repeating: 0, count: 8 * height)
            var energy = 0.0
            for i in image.indices {
                image[i] -= background[i]
                energy += image[i] * image[i]
                let bin = i / 4
                let phase = (Double(i % 4) + 0.5) / 4
                coarse[bin] += image[i] * (1 - abs(phase - 0.5))
                if phase < 0.5 && bin % 8 > 0 { coarse[bin - 1] += image[i] * (0.5 - phase) }
                if phase > 0.5 && bin % 8 < 7 { coarse[bin + 1] += image[i] * (phase - 0.5) }
            }
            let length = sqrt(dot(coarse, coarse))
            if energy > Double(count) * 0.008 * 0.008 && length > 1e-8 {
                informative += 1
                for i in coarse.indices { coarse[i] /= length }
            } else {
                coarse = [Double](repeating: 0, count: coarse.count)
            }
            result.append(Sample(t: frames[index].time - origin, image: image, coarse: coarse))
        }
        guard informative * 5 >= frames.count * 4 else { throw Failure.texture }
        return result
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        var sum = 0.0
        for i in a.indices { sum += a[i] * b[i] }
        return sum
    }

    private static func closest(_ samples: [Sample], to target: Double) -> Int {
        var low = 0, high = samples.count - 1
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].t < target { low = mid + 1 } else { high = mid }
        }
        if low > 0 && target - samples[low - 1].t < samples[low].t - target { return low - 1 }
        return low
    }

    // Probe the entire overlapping portion at each lag, including the first
    // sub-limit lags so a short repeated pattern cannot simply double its period.
    private static func dominantPeriod(_ samples: [Sample], duration: Double, dt: Double) throws -> Double {
        let low = max(2, Int(0.25 / dt))
        let high = Int(ceil(min(6, duration * 0.69) / dt)) + 1
        var scores = [Double](repeating: -1, count: high + 1)
        for k in low...high {
            let lag = Double(k) * dt
            let last = closest(samples, to: duration - lag)
            let steps = min(last, 72)
            var sum = 0.0
            for step in 0...steps {
                let a = samples[step * last / steps]
                let b = samples[closest(samples, to: a.t + lag)]
                sum += dot(a.coarse, b.coarse)
            }
            scores[k] = sum / Double(steps + 1)
        }
        let peaks = ((low + 1)..<high).filter { scores[$0] >= scores[$0 - 1] && scores[$0] > scores[$0 + 1] }
        guard let best = peaks.map({ scores[$0] }).max(), best >= 0.5 else { throw Failure.period }
        // Prefer the fundamental over an exact multiple whose cycle happens
        // to fall closer to a frame boundary.
        guard let first = peaks.first(where: { scores[$0] >= max(0.45, best - 0.24) }) else { throw Failure.period }
        let lag = Double(first) * dt
        guard lag >= 0.5 - dt, lag <= 6 + dt else { throw Failure.period }
        return lag
    }

    // Test horizontal motion directly. A periodic flash or a static HUD may
    // have a strong recurrence, but neither gives consistent signed translations.
    private static func verifyPan(_ samples: [Sample], period: Double, dt: Double) throws -> Double {
        let skip = max(1, Int((period / (32 * dt)).rounded()))
        let last = samples.count - 1 - skip
        let steps = min(48, last)
        var shifts = [Double]()
        for step in 0...steps {
            let index = step * last / steps
            let a = samples[index], b = samples[index + skip]
            var left = -1.0, right = -1.0, leftShift = 0, rightShift = 0
            let still = shifted(a.image, b.image, by: 0)
            for x in 1...16 {
                let l = shifted(a.image, b.image, by: -x)
                let r = shifted(a.image, b.image, by: x)
                if l > left { left = l; leftShift = x }
                if r > right { right = r; rightShift = x }
            }
            guard max(left, right) > 0.42, max(left, right) > still + 0.04, abs(left - right) > 0.06 else { continue }
            let shift = left > right ? -leftShift : rightShift
            shifts.append(Double(shift) / (b.t - a.t))
        }
        let positive = shifts.filter { $0 > 0 }.count
        let winner = max(positive, shifts.count - positive)
        guard winner * 5 >= (steps + 1) * 3, winner * 10 >= shifts.count * 9 else { throw Failure.movement }
        let speeds = shifts.map(abs).sorted()
        let middle = speeds[speeds.count / 2]
        let spread = speeds[speeds.count * 9 / 10] - speeds[speeds.count / 10]
        guard middle * period >= 52 else { throw Failure.movement }
        guard spread <= max(middle * 0.85, 2 / (dt * Double(skip))) else { throw Failure.uneven }
        return positive == winner ? middle : -middle
    }

    private static func shifted(_ a: [Double], _ b: [Double], by dx: Int) -> Double {
        let start = max(0, -dx), end = min(width, width - dx)
        var aa = 0.0, ab = 0.0, bb = 0.0
        for y in 0..<height {
            for x in start..<end {
                let i = y * width + x
                let lhs = a[i], rhs = b[i + dx]
                aa += lhs * lhs
                ab += lhs * rhs
                bb += rhs * rhs
            }
        }
        guard aa * bb > 1e-14 else { return 0 }
        return ab / sqrt(aa * bb)
    }

    private struct Match {
        let time, lag: Double
    }

    // Measure the residual translation of the landmark in the nearest frame.
    // Convert its signed offset to time using the observed pan speed. The
    // correlation must hold across the clip, including independent local windows.
    private static func alignedMatches(_ samples: [Sample], period: Double, duration: Double,
                                       dt: Double, motion: Double) -> [Match]? {
        let last = closest(samples, to: duration - period)
        let steps = min(96, last)
        let limit = min(15, Int(ceil(abs(motion) * dt)) + 1)
        var matches = [Match]()
        for step in 0...steps {
            let a = samples[step * last / steps]
            let b = samples[closest(samples, to: a.t + period)]
            var peak = 0, score = -1.0
            for dx in -limit...limit {
                let value = shifted(a.image, b.image, by: dx)
                if value > score { score = value; peak = dx }
            }
            guard score > 0.58 else { continue }
            let l = score - shifted(a.image, b.image, by: peak - 1)
            let r = score - shifted(a.image, b.image, by: peak + 1)
            guard l >= 0, r >= 0, l + r > 1e-6 else { continue }
            let offset = Double(peak) + (l - r) / (2 * (l + r))
            let lag = b.t - a.t - offset / motion
            guard abs(lag - period) < 1.3 * dt else { continue }
            matches.append(Match(time: a.t, lag: lag))
        }
        return matches.count * 5 >= (steps + 1) * 4 ? matches : nil
    }

    private static func localPeriods(_ samples: [Sample], period: Double, duration: Double, dt: Double) throws -> [Double] {
        let last = closest(samples, to: duration - period)
        let steps = min(180, last)
        let tolerance = 0.08 * period + dt
        var matches = [Match]()
        for step in 0...steps {
            let a = samples[step * last / steps]
            let target = a.t + period
            let lo = closest(samples, to: target - tolerance)
            let hi = closest(samples, to: target + tolerance)
            var peak = lo, score = -1.0
            for i in lo...hi {
                let value = dot(a.coarse, samples[i].coarse)
                if value > score { peak = i; score = value }
            }
            guard score > 0.55 else { continue }
            var lag = samples[peak].t - a.t
            if peak > 0 && peak + 1 < samples.count {
                // Three-point quadratic peak fit in actual seconds. Neighbor
                // frame intervals may differ, e.g. after a dropped frame.
                let before = samples[peak - 1], after = samples[peak + 1]
                let l = samples[peak].t - before.t, r = after.t - samples[peak].t
                let dl = (score - dot(a.coarse, before.coarse)) / l
                let dr = (score - dot(a.coarse, after.coarse)) / r
                if dl >= 0, dr >= 0, dl + dr > 1e-6 {
                    lag += (r * dl - l * dr) / (2 * (dl + dr))
                }
            }
            matches.append(Match(time: a.t, lag: lag))
        }
        guard matches.count * 5 >= (steps + 1) * 4 else { throw Failure.period }
        return try summarize(matches, duration: duration, dt: dt)
    }

    private static func summarize(_ matches: [Match], duration: Double, dt: Double) throws -> [Double] {
        let lags = matches.map(\.lag).sorted()
        let central = lags[lags.count / 2]
        guard central >= 0.5 - 0.2 * dt, central <= 6 + 0.2 * dt else { throw Failure.period }
        guard duration + 1.15 * dt >= 3 * central else { throw Failure.short }
        guard lags[lags.count * 9 / 10] - lags[lags.count / 10] < 0.055 * central + dt * 0.5 else {
            throw Failure.uneven
        }
        // Three independent neighborhoods a turn apart, centered on the clip.
        let first = (duration - 3 * central) / 2
        let window = central * 0.22
        var results = [Double]()
        for i in 0..<3 {
            let t = first + Double(i) * central
            let local = matches.filter { abs($0.time - t) <= window }.map(\.lag).sorted()
            guard local.count >= 3 else { throw Failure.short }
            let value = local[local.count / 2]
            guard abs(value - central) <= 0.035 * central + 0.4 * dt else { throw Failure.uneven }
            results.append(max(0.5, min(6, value)))
        }
        return results
    }
}
