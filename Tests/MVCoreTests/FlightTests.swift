import XCTest
import AVFoundation
@testable import MVCore

final class FlightTests: XCTestCase {
    /// A paid flight clip (also one collected later) is used whole: never cut to a "best loop" that would leave the flight out.
    func testAFlightClipIsKeptWhole() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flight-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
        defer { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("source.mp4")
        try LoopGhostTests.makeClip(source, bird: .flying, seconds: 16, cloudSpeed: 0)
        var p = LoopProject()
        var options = ClipOptions(seconds: 15); options.flyTo = "to the rock"; p.pendingOptions = options
        try LoopVideo.keepClip(&p, dir: dir, data: Data(contentsOf: source), cost: 0.3, config: Config(), jobID: "job")
        let clip = try XCTUnwrap(p.clip)
        XCTAssertEqual(p.clipFlights[clip], "to the rock")
        XCTAssertEqual(p.trims[clip]?.start, 0); XCTAssertNil(p.trims[clip]?.end)
    }
}

final class MorphAndJoinTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("morph-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
    }
    override func tearDown() { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }

    func testAPaidMorphIsRecordedAndUsedWithoutReplacingTheClipInUse() throws {
        let data = Data([0, 1, 2])
        try data.write(to: dir.appendingPathComponent("first.mp4"))
        var p = LoopProject(); p.clips = ["first.mp4"]; p.clip = "first.mp4"
        try LoopVideo.recordLoopJob(.init(id: "morph-job", options: .init(seconds: 5), morph: true), dir: dir)
        try LoopVideo.keepClip(&p, dir: dir, data: data, cost: 0.1, config: Config(), jobID: "morph-job")
        XCTAssertEqual(p.clip, "first.mp4")
        XCTAssertEqual(p.sceneClips.count, 2); XCTAssertEqual(p.sceneClips.first, "first.mp4")
        XCTAssertNotEqual(p.sceneChange, .never); XCTAssertEqual(p.videoUSD, 0.1)
    }
}

/// "Fly over once and stay there": two recorded orders (mocked: nothing is paid for), and the flight plays once, after the title.
final class StayFlightTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("stay-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
    }
    override func tearDown() { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }

    private func project() throws -> (LoopProject, Data) {
        let source = dir.appendingPathComponent("source.mp4")
        try LoopGhostTests.makeClip(source, bird: .flying, seconds: 10, cloudSpeed: 0)
        let img = try XCTUnwrap(AVAssetImageGenerator(asset: AVURLAsset(url: source)).copyCGImage(at: .zero, actualTime: nil))
        try XCTUnwrap(PictureFit.jpegData(img, quality: 0.9)).write(to: dir.appendingPathComponent("pic.jpg"))
        var p = LoopProject(); p.picture = "pic.jpg"; p.pictures = ["pic.jpg"]; p.allowTravel = true; p.flightStays = true; p.flyTo = "to the left branch"
        try LoopVideo.saveChecked(p, dir)
        return (p, try Data(contentsOf: source))
    }

    func testTwoStepsAreRecordedAndTheFlightIsNotAScene() async throws {
        var (p, data) = try project()
        try await LoopVideo.makeFlight(&p, dir: dir, config: Config()) { prompt, _, last, seconds, onJob in
            XCTAssertNil(last); XCTAssertEqual(seconds, 10); XCTAssertTrue(prompt.contains("stays where it lands"))
            try onJob("fly"); return .init(data: data, costUSD: 0.2, jobID: "fly")
        }
        let flight = try XCTUnwrap(p.flightDraft)
        XCTAssertTrue(p.clips.isEmpty); XCTAssertNil(p.clip); XCTAssertEqual(p.flights, [flight.file])
        XCTAssertGreaterThan(flight.end, 8)
        XCTAssertEqual(LoopVideo.pendingLoopJobs(dir).first?.role, "flight")
        try LoopVideo.acknowledgeLoopJobs(p, dir: dir)
        XCTAssertTrue(LoopVideo.pendingLoopJobs(dir).isEmpty)

        try await LoopVideo.makeRestingClip(&p, dir: dir, config: Config()) { prompt, first, last, seconds, onJob in
            XCTAssertEqual(first, last); XCTAssertEqual(seconds, 15); XCTAssertFalse(prompt.contains("left branch"))
            try onJob("rest"); return .init(data: data, costUSD: 0.3, jobID: "rest")
        }
        let rest = try XCTUnwrap(p.clip)
        XCTAssertEqual(p.clips, [rest]); XCTAssertNil(p.flightDraft)
        XCTAssertEqual(p.openings[rest], LoopOpening(file: flight.file, end: flight.end))
        XCTAssertEqual(p.videoUSD, 0.5, accuracy: 0.0001)
        let saved = try LoopVideo.load(dir)
        XCTAssertEqual(saved.openings, p.openings); XCTAssertEqual(saved.flights, p.flights); XCTAssertTrue(saved.flightStays)
    }

    func testPaidOrdersAreRecoveredWithoutBuyingAgain() async throws {
        var (p, data) = try project()
        try LoopVideo.recordLoopJob(.init(id: "fly", options: .init(seconds: 10), role: "flight"), dir: dir)
        do { try await LoopVideo.makeFlight(&p, dir: dir, config: Config()) { _, _, _, _, _ in XCTFail("bought twice"); throw CancellationError() }; XCTFail("must refuse") } catch {}
        _ = await LoopVideo.recoverClip(&p, dir: dir, config: Config()) { _, _ in .finished(data, 0.2) }
        p = try LoopVideo.load(dir)
        let flight = try XCTUnwrap(p.flightDraft)
        XCTAssertTrue(p.clips.isEmpty)
        try LoopVideo.acknowledgeLoopJobs(p, dir: dir)
        try LoopVideo.recordLoopJob(.init(id: "rest", options: .init(seconds: 15), role: "rest", opening: .init(file: flight.file, end: flight.end)), dir: dir)
        _ = await LoopVideo.recoverClip(&p, dir: dir, config: Config()) { _, _ in .finished(data, 0.3) }
        p = try LoopVideo.load(dir)
        XCTAssertEqual(p.openings[try XCTUnwrap(p.clip)]?.file, flight.file); XCTAssertNil(p.flightDraft)
    }

    func testTheFlightPlaysOnceAfterTheTitleThenTheRestingLoopRuns() throws {
        var (p, data) = try project()
        for name in ["rest.mp4", "fly.mp4", "other.mp4"] { try data.write(to: dir.appendingPathComponent(name)) }
        p.clips = ["rest.mp4", "other.mp4"]; p.clip = "rest.mp4"; p.sceneClips = p.clips; p.openings = ["rest.mp4": .init(file: "fly.mp4", end: 9)]
        p.sceneChange = .time; p.sceneMinutes = 1; p.hours = 0.1
        let plan = try XCTUnwrap(LoopVideo.plan(p))
        let titled = LoopVideo.SceneTimeline(p, plan: plan, dir: dir, W: 320, H: 180, title: "A title")
        let start = Int(LoopVideo.titleScreenEnd * 30)
        XCTAssertEqual(titled.flights, [0: start], "only the first time the scene appears")
        XCTAssertEqual(titled.phase(start + 270, 0), 0, "the resting loop starts where the flight lands")
        XCTAssertEqual(LoopVideo.SceneTimeline(p, plan: plan, dir: dir, W: 320, H: 180, title: nil).flights, [0: 45])
        let old = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"old","title":"Old"}"#.utf8))
        XCTAssertFalse(old.flightStays); XCTAssertNil(old.flightDraft); XCTAssertTrue(old.openings.isEmpty)
    }
}
