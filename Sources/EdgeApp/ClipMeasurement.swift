import Foundation

enum TempoPreference: String, CaseIterable {
    case slower = "Langsamer", match = "Passt", faster = "Schneller"
    var gain: Double {
        switch self { case .slower: return 0.9; case .match: return 1; case .faster: return 1.1 }
    }
}

/// Ephemeral local analysis of ONE imported clip, independent of USB and demo
/// data. Keep no URL, frames, sound, game account, or copy of the recording.
struct ClipMeasurement {
    let source = "local-video"
    let testType = "horizontal-rotation-estimate"
    let date = Date()
    let context: String
    let frameCount: Int
    let mode: Int
    var reference: Double
    let speeds: [Double]
    let median: Double
    let duration: Double
    var preference = TempoPreference.match
    var referenceConfirmed = false

    init?(periods:[Double], frameCount:Int, duration:Double, profile:GameProfile, mode:Int) {
        guard periods.count == 3, periods.allSatisfy({ (0.5...6).contains($0) }),
              frameCount > 0, duration.isFinite, duration > 0, GameProfile.modes.indices.contains(mode), profile.valid else { return nil }
        context = profile.context(mode)
        self.mode = mode
        reference = profile.setting(at:mode)
        self.frameCount = frameCount
        self.duration = duration
        speeds = periods.map { 360 / $0 }
        median = speeds.sorted()[1]
    }

    var proposal: TurnEstimate? {
        guard referenceConfirmed else { return nil }
        return TurnEstimate(speeds:speeds,reference:reference,goal:median * preference.gain,range:mode == 0 ? 0.05...30 : 0.05...5)
    }
}
