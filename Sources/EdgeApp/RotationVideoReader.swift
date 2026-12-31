import AVFoundation
import Foundation

/// Decodes only the selected local video track. No audio, camera or external media references.
enum RotationVideoReader {
    enum Failure: LocalizedError {
        case localOnly, unreadable, duration, frameRate, dimensions, timing

        var errorDescription: String? {
            switch self {
            case .localOnly: "Bitte eine lokal gespeicherte MOV-, MP4-, M4V- oder WebM-Datei auswählen."
            case .unreadable: "Der Mac kann das Video nicht lesen. Bitte als MP4 oder MOV mit H.264 oder HEVC sichern."
            case .duration: "Bitte einen Clip mit höchstens 30 Sekunden Länge auswählen."
            case .frameRate: "Bitte einen Clip mit 24 bis 60 Bildern pro Sekunde auswählen."
            case .dimensions: "Bitte ein Video im Querformat mit höchstens 4096 × 2160 Pixeln auswählen."
            case .timing: "Die Bildzeiten sind unvollständig oder ungeordnet. Bitte einen anderen Clip verwenden."
            }
        }
    }

    static func read(_ url: URL) async throws -> [RotationFrame] {
        try Task.checkCancellation()
        guard url.isFileURL, ["", "localhost"].contains(url.host ?? ""),
              ["mov", "mp4", "m4v", "webm"].contains(url.pathExtension.lowercased()) else {
            throw Failure.localOnly
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let file = try url.resourceValues(forKeys: [.isRegularFileKey, .volumeIsLocalKey, .ubiquitousItemDownloadingStatusKey])
            guard file.isRegularFile == true, file.volumeIsLocal == true,
                  file.ubiquitousItemDownloadingStatus != .notDownloaded else { throw Failure.localOnly }
            let asset = AVURLAsset(url: url, options: [
                AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
                AVURLAssetShouldSupportAliasDataReferencesKey: false
            ])
            let duration = try await asset.load(.duration).seconds
            try Task.checkCancellation()
            guard duration.isFinite, duration > 0 else { throw Failure.unreadable }
            guard duration <= 30 else { throw Failure.duration }
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard tracks.count == 1, let track = tracks.first else { throw Failure.unreadable }
            let (size, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
            try Task.checkCancellation()
            guard size.width > size.height, size.height > 0, size.width <= 4096, size.height <= 2160,
                  transform.b == 0, transform.c == 0 else { throw Failure.dimensions }
            // Include 23.976 and 59.94 fps. For unspecified rates check the actual timestamps below.
            guard rate == 0 || (23.95...60.05).contains(rate) else { throw Failure.frameRate }
            return try decode(asset, track)
        } catch {
            try Task.checkCancellation()
            throw error as? Failure ?? Failure.unreadable
        }
    }

    private static func decode(_ asset: AVAsset, _ track: AVAssetTrack) throws -> [RotationFrame] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: 320,
            kCVPixelBufferHeightKey as String: 192
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failure.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw Failure.unreadable }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var frames: [RotationFrame] = []
        var origin: Double?
        while true {
            try Task.checkCancellation()
            let frame: RotationFrame? = try autoreleasepool {
                guard let sample = output.copyNextSampleBuffer() else { return nil }
                guard frames.count < 1800 else { throw Failure.frameRate }
                let stamp = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                if origin == nil { origin = stamp }
                let time = stamp - (origin ?? stamp)
                guard time.isFinite, time > (frames.last?.time ?? -1) else { throw Failure.timing }
                guard time < 30 else { throw Failure.duration }
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { throw Failure.unreadable }
                return RotationFrame(time: time, features: try features(buffer))
            }
            guard let frame else { break }
            frames.append(frame)
        }
        try Task.checkCancellation()
        guard reader.status == .completed else { throw Failure.unreadable }
        guard let last = frames.last, last.time > 0 else { throw Failure.timing }
        let rate = Double(frames.count - 1) / last.time
        guard (23.95...60.05).contains(rate) else { throw Failure.frameRate }
        return frames
    }

    private static func features(_ buffer: CVPixelBuffer) throws -> [Double] {
        // The middle 80% × 50% excludes most HUD elements. 256 × 96 pixels give 32 × 8 cells.
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferGetWidthOfPlane(buffer, 0) == 320, CVPixelBufferGetHeightOfPlane(buffer, 0) == 192,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw Failure.unreadable }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let plane = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { throw Failure.unreadable }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let pixels = plane.assumingMemoryBound(to: UInt8.self)
        var values = [Double]()
        values.reserveCapacity(256)
        for row in 0..<8 {
            for col in 0..<32 {
                var sum = 0
                for dy in 0..<12 {
                    let start = (48 + row * 12 + dy) * stride + 32 + col * 8
                    for dx in 0..<8 { sum += Int(pixels[start + dx]) }
                }
                // Video-range Y' codes 16 and 235 denote black and white.
                values.append(min(1, max(0, (Double(sum) / 96 - 16) / 219)))
            }
        }
        return values
    }
}
