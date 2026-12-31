import AVFoundation
import XCTest
@testable import EdgeApp

final class RotationVideoReaderTests: XCTestCase {
    private var temporaryMovie: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
    }

    func testRotatingMovieYieldsThreeTwoSecondTurns() async throws {
        let url = temporaryMovie
        defer { try? FileManager.default.removeItem(at: url) }
        try await SyntheticPanorama.write(url)
        let frames = try await RotationVideoReader.read(url)
        XCTAssertEqual(frames.count, 270)
        for (index, frame) in frames.enumerated() {
            XCTAssertEqual(frame.time, Double(index) / 30, accuracy: 0.0001)
            XCTAssertEqual(frame.features.count, 256)
            XCTAssertTrue(frame.features.allSatisfy { (0...1).contains($0) })
        }
        let periods = try RotationEstimator.estimate(frames)
        XCTAssertEqual(periods.count, 3)
        for period in periods { XCTAssertEqual(period, 2, accuracy: 1.0 / 30) }

        let repeated = try await RotationVideoReader.read(url)
        XCTAssertEqual(try RotationEstimator.estimate(repeated), periods)
    }

    func testStationaryMovieCannotProduceMeasurements() async throws {
        let url = temporaryMovie
        defer { try? FileManager.default.removeItem(at: url) }
        try await SyntheticPanorama.write(url, step: 0)
        let frames = try await RotationVideoReader.read(url)
        XCTAssertThrowsError(try RotationEstimator.estimate(frames))
    }

    func testFrameRateBoundsAndRowMajorLuminanceWithoutHUD() async throws {
        for (ext, fps) in [("mp4", Int32(24)), ("m4v", Int32(60))] {
            let url = temporaryMovie.deletingPathExtension().appendingPathExtension(ext)
            defer { try? FileManager.default.removeItem(at: url) }
            try await SyntheticPanorama.write(url, step: 0, fps: fps, count: 12, grid: true)
            let frames = try await RotationVideoReader.read(url)
            let cells = try XCTUnwrap(frames.first?.features)
            XCTAssertEqual(frames.count, 12)
            XCTAssertEqual(cells.count, 256)
            for row in 0..<8 {
                for col in 0..<32 {
                    let expected = row < 4 ? (col < 16 ? 0.0 : 1.0) : (col < 16 ? 0.75 : 0.25)
                    XCTAssertEqual(cells[row * 32 + col], expected, accuracy: 0.08)
                }
            }
        }
    }

    func testRejectsUnsupportedRatesAndLongClips() async throws {
        for fps: Int32 in [15, 75, 30] {
            let url = temporaryMovie
            defer { try? FileManager.default.removeItem(at: url) }
            try await SyntheticPanorama.write(url, fps: fps, count: 8, duration: fps == 30 ? 31 : nil)
            do {
                _ = try await RotationVideoReader.read(url)
                XCTFail("Unzulässiges Video akzeptiert")
            } catch let error as RotationVideoReader.Failure {
                XCTAssertEqual(error, fps == 30 ? .duration : .frameRate)
            }
        }
    }

    func testRejectsNonlocalFilesInvalidMediaAndCancellation() async throws {
        let invalid = temporaryMovie
        defer { try? FileManager.default.removeItem(at: invalid) }
        try Data("Kein Video".utf8).write(to: invalid)
        for url in [URL(string: "https://example.invalid/video.mov")!,
                    URL(string: "file://example.invalid/video.mp4")!, invalid.appendingPathExtension("pdf"), invalid] {
            do {
                _ = try await RotationVideoReader.read(url)
                XCTFail("Ungültige Quelle akzeptiert")
            } catch let error as RotationVideoReader.Failure {
                XCTAssertEqual(error, url == invalid ? .unreadable : .localOnly)
            }
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await RotationVideoReader.read(invalid)
        }
        do {
            _ = try await task.value
            XCTFail("Abbruch ignoriert")
        } catch is CancellationError {}
    }
}

/// A deterministic, silent panorama. Moving the 640-pixel window by 36 pixels per frame
/// over a 2160-pixel loop produces exactly one turn per 60 frames.
private enum SyntheticPanorama {
    private static let width = 640, height = 360, wrap = 2160
    private enum Problem: Error { case writer, buffer }

    private static func panorama() -> [UInt32] {
        // Distinct blocks of colour. Duplicate the first window at
        // the end of each scanline so even frames crossing the seam are contiguous.
        let palette: [UInt32] = [0xFF11223B, 0xFF304966, 0xFF288586, 0xFF78D8BA,
                                 0xFFD9F6EB, 0xFFF9BD6D, 0xFFF38D76, 0xFF533E6C]
        var seed: UInt64 = 1234567
        var image = [UInt32](repeating: 0, count: (wrap + width) * height)
        for y in stride(from: 0, to: height, by: 30) {
            for x in stride(from: 0, to: wrap, by: 40) {
                seed = seed &* 6364136223846793005 &+ 1
                let color = palette[Int((seed >> 32) % UInt64(palette.count))]
                for dy in 0..<30 {
                    let row = (y + dy) * (wrap + width)
                    for dx in 0..<40 {
                        let pixel = dy < 2 || dx < 2 ? 0xFF162943 : color
                        image[row + x + dx] = pixel
                        if x + dx < width { image[row + wrap + x + dx] = pixel }
                    }
                }
            }
        }
        return image
    }

    private static func quadrants() -> [UInt32] {
        // The bright border occupies the 10% sides and 25% top and bottom HUD regions.
        var image = [UInt32](repeating: 0xFFFFFFFF, count: (wrap + width) * height)
        for y in 90..<270 {
            for x in 64..<576 {
                let gray: UInt32 = y < 180 ? (x < 320 ? 0 : 255) : (x < 320 ? 192 : 64)
                image[y * (wrap + width) + x] = 0xFF000000 | gray * 0x010101
            }
        }
        return image
    }

    static func write(_ url: URL, step: Int = 36, fps: Int32 = 30,
                      count: Int = 270, duration: Int64? = nil, grid: Bool = false) async throws {
        let type: AVFileType = url.pathExtension == "mp4" ? .mp4 : (url.pathExtension == "m4v" ? .m4v : .mov)
        let writer = try AVAssetWriter(outputURL: url, fileType: type)
        let track = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(track) else { throw Problem.writer }
        writer.add(track)
        guard writer.startWriting() else { throw writer.error ?? Problem.writer }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Problem.buffer }
        let pixels = grid ? quadrants() : panorama()
        for index in 0..<count {
            let deadline = ContinuousClock.now + .seconds(5)
            while !track.isReadyForMoreMediaData {
                guard writer.status == .writing, ContinuousClock.now < deadline else { throw writer.error ?? Problem.writer }
                try await Task.sleep(for: .milliseconds(2))
            }
            try autoreleasepool {
                var target: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target) == kCVReturnSuccess, let target,
                      CVPixelBufferLockBaseAddress(target, []) == kCVReturnSuccess else { throw Problem.buffer }
                let stride = CVPixelBufferGetBytesPerRow(target)
                let base = CVPixelBufferGetBaseAddress(target)!
                pixels.withUnsafeBufferPointer { source in
                    for y in 0..<height {
                        let offset = y * (wrap + width) + (step * index) % wrap
                        memcpy(base + stride * y, source.baseAddress! + offset, width * 4)
                    }
                }
                CVPixelBufferUnlockBaseAddress(target, [])
                let time = CMTime(value: Int64(index), timescale: fps)
                guard adaptor.append(target, withPresentationTime: time) else { throw writer.error ?? Problem.writer }
            }
        }
        if let duration { writer.endSession(atSourceTime: CMTime(value: duration, timescale: 1)) }
        track.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Problem.writer }
    }
}
