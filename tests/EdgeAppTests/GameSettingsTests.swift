import XCTest
@testable import EdgeApp

final class GameSettingsTests: XCTestCase {
    func testPredictionRequiresStableComparableSeriesAndNearbyTarget() throws {
        func compare(_ values:[Double], _ goal:Double) -> TurnEstimate? {
            TurnEstimate(speeds:values,reference:1.5,goal:goal,range:0.05...5)
        }
        let good = try XCTUnwrap(compare([203,200,198],220))
        XCTAssertEqual(good.median,200)
        XCTAssertEqual(good.suggestion,1.65)
        XCTAssertNil(compare([200,200],220)?.suggestion)
        XCTAssertNil(compare([140,200,201],220)?.suggestion)
        XCTAssertNil(compare([200,200,200],290)?.suggestion)
        XCTAssertNil(compare([200,200,.infinity],220))
        XCTAssertNil(compare([200,200,200],0))
    }

    @MainActor
    func testZoomModesKeepSeparateTimersAndReferences() {
        let settings = GameSettings(demo:true)
        settings.mode = 3
        settings.currentValue = 0.9
        settings.currentSeries.timer.turns = 3
        for _ in 0..<3 { settings.currentSeries.timer.manual(6) }
        settings.currentSeries.target = 198
        XCTAssertEqual(settings.estimate(3)?.suggestion,0.99)
        XCTAssertTrue(settings.sheetText.contains("SIMULATION"))
        XCTAssertTrue(settings.sheetText.contains("0,99"))
        settings.mode = 4
        XCTAssertTrue(settings.currentSeries.timer.trials.isEmpty)
        settings.currentValue = 1.15
        XCTAssertEqual(settings.estimate(3)?.suggestion,0.99)
        settings.profile.horizontal = 1.5
        XCTAssertNil(settings.estimate(3))
        XCTAssertTrue(settings.series.isEmpty)
    }

    @MainActor
    func testProfilesKeepSimulationOutOfUserDefaults() throws {
        let id = "Tests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName:id))
        defer { store.removePersistentDomain(forName:id) }
        let user = GameSettings(defaults:store)
        user.profile.edition = "Test-Edition"
        user.profile.horizontal = 2.45
        user.profile.factors[5] = 0.85
        user.save()
        let example = GameSettings(demo:true,defaults:store)
        XCTAssertEqual(example.profile,GameProfile())
        example.save()
        XCTAssertEqual(GameSettings(defaults:store).profile,user.profile)
        var invalid = user.profile
        invalid.factors = []
        store.set(try JSONEncoder().encode(invalid),forKey:"edge.menu.v1")
        XCTAssertEqual(GameSettings(defaults:store).profile,GameProfile())
    }

    @MainActor
    func testDemoResultsStaySeparateAndEditedInputsInvalidateAdvice() throws {
        let demo = LabModel()
        demo.start()
        demo.refresh(now: ProcessInfo.processInfo.systemUptime + 60)
        let run = try XCTUnwrap(demo.selected)
        let user = GameSettings(defaults:.init(suiteName:UUID().uuidString)!)
        user.useMeasured(run)
        XCTAssertEqual(user.profile.leftMin,3)
        let preview = GameSettings(demo:true)
        preview.useMeasured(run)
        XCTAssertEqual(preview.profile.leftMin,2)
        XCTAssertEqual(preview.rightMin,4)
        user.aimRecommendation = AimRecommendation(mode:user.aimMode,factor:1.1,description:"Test",simulated:true,baseline:1)
        XCTAssertNil(user.aimText)
        user.aimRecommendation = AimRecommendation(mode:user.aimMode,factor:1.1,description:"Test",simulated:false,baseline:1)
        XCTAssertTrue(user.aimText?.contains("1,10") == true)
        user.profile.curve = "Linear"
        XCTAssertNil(user.aimText)
    }

    func testManualStopwatchCannotAcceptInvalidTimeAndRespectsCount() {
        var clock = TurnTrials()
        clock.turns = 5
        for v in [Double.nan,0,-1,181] { clock.manual(v) }
        XCTAssertTrue(clock.trials.isEmpty)
        for t in [10.0,12,10,9] { clock.manual(t) }
        XCTAssertEqual(clock.trials.count,3)
        XCTAssertEqual(clock.median(.normal),180)
    }
}

extension GameSettingsTests {
    @MainActor
    func testClipRequiresConfirmedReferenceBeforePredictingAndNeverMixesZoomLevels() throws {
        let settings = GameSettings(demo:true)
        settings.mode = 3
        var clip = try XCTUnwrap(ClipMeasurement(periods:[1.99,2.0,2.01],frameCount:300,duration:10,profile:settings.profile,mode:3))
        XCTAssertEqual(clip.median,180)
        XCTAssertNil(clip.proposal)
        clip.preference = .slower
        clip.reference = 0.90
        clip.referenceConfirmed = true
        XCTAssertEqual(clip.proposal?.suggestion,0.81)
        settings.clips[3] = clip
        settings.mode = 4
        XCTAssertNil(settings.clips[4])
        XCTAssertTrue(settings.sheetText.contains("ADS 2× · Video-Schätzung"))
        settings.profile.horizontal = 1.65
        XCTAssertTrue(settings.clips.isEmpty)
    }

    func testInsufficientClipEvidenceCannotSupplySettings() {
        for periods in [[0.5], [2,Double.nan,2], [4,2,9], [0.2,0.2,0.2]] {
            XCTAssertNil(ClipMeasurement(periods:periods,frameCount:300,duration:10,profile:GameProfile(),mode:0))
        }
        XCTAssertNil(ClipMeasurement(periods:[1,1,1],frameCount:100,duration:4,profile:GameProfile(),mode:-1))
    }
}
