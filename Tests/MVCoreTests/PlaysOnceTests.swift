import XCTest
import AVFoundation
@testable import MVCore

final class FlightTests: XCTestCase {
    /// A paid flight clip (also one collected later) is used whole: never cut to a "best loop" that would leave the flight out.
    func testAFlightClipIsKeptWhole() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flight-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
        defer { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("source.mp4")
        try LoopGhostTests.makeClip(source, bird: .flying, seconds: 16, cloudSpeed: 0)
        var p = LoopProject()
        var options = ClipOptions(seconds: 15); options.flyTo = "to the rock"; p.pendingOptions = options
        try await LoopVideo.keepClip(&p, dir: dir, data: Data(contentsOf: source), cost: 0.3, config: Config(), jobID: "job")
        let clip = try XCTUnwrap(p.clip)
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

    func testAPaidMorphIsRecordedAndUsedWithoutReplacingTheClipInUse() async throws {
        let data = Data([0, 1, 2])
        try data.write(to: dir.appendingPathComponent("first.mp4"))
        var p = LoopProject(); p.clips = ["first.mp4"]; p.clip = "first.mp4"
        try LoopVideo.recordLoopJob(.init(id: "morph-job", options: .init(seconds: 5), morph: true), dir: dir)
        try await LoopVideo.keepClip(&p, dir: dir, data: data, cost: 0.1, config: Config(), jobID: "morph-job")
        XCTAssertEqual(p.clip, "first.mp4")
        XCTAssertEqual(p.sceneClips.count, 2); XCTAssertEqual(p.sceneClips.first, "first.mp4")
        XCTAssertNotEqual(p.sceneChange, .never); XCTAssertEqual(p.videoUSD, 0.1)
    }
}

/// "Plays once": one recorded order (mocked: nothing is paid for), exactly your words, first frame only, then the true last picture is held.
final class PlaysOnceTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("once-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
    }
    override func tearDown() { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }

    private let typed = "  The buffalo walks to the river, drinks,\nand walks back.  "

    private func project() throws -> (LoopProject, Data) {
        let source = dir.appendingPathComponent("source.mp4")
        try LoopGhostTests.makeClip(source, bird: .flying, seconds: 10, cloudSpeed: 0)
        let img = try XCTUnwrap(AVAssetImageGenerator(asset: AVURLAsset(url: source)).copyCGImage(at: .zero, actualTime: nil))
        try XCTUnwrap(PictureFit.jpegData(img, quality: 0.9)).write(to: dir.appendingPathComponent("pic.jpg"))
        var p = LoopProject(); p.picture = "pic.jpg"; p.pictures = ["pic.jpg"]; p.clipPlaysOnce = true; p.onceText = typed; p.clipLength = 10
        try LoopVideo.saveChecked(p, dir)
        return (p, try Data(contentsOf: source))
    }

    func testTheOrderIsExactlyTheTypedTextAndTheFirstFrameOnly() throws {
        let body = OpenRouterVideo.requestBody(prompt: typed, firstFrameJPEG: Data([1]), lastFrameJPEG: nil, seconds: 10)
        XCTAssertEqual(body["prompt"] as? String, typed)
        let frames = try XCTUnwrap(body["frame_images"] as? [[String: Any]])
        XCTAssertEqual(frames.map { $0["frame_type"] as? String }, ["first_frame"])
    }

    func testOneRecordedOrderThenItPlaysOnceAndHolds() async throws {
        var (p, data) = try project()
        try await LoopVideo.makeOnceClip(&p, dir: dir, config: Config()) { prompt, _, last, seconds, onJob in
            XCTAssertEqual(prompt, self.typed); XCTAssertNil(last); XCTAssertEqual(seconds, 10)
            try onJob("once"); return .init(data: data, costUSD: 0.2, jobID: "once")
        }
        let held = try XCTUnwrap(p.clip), opening = try XCTUnwrap(p.openings[held])
        XCTAssertEqual(p.clips, [held]); XCTAssertEqual(p.flights, [opening.file]); XCTAssertEqual(opening.text, typed)
        XCTAssertEqual(opening.end, 10, accuracy: 0.05, "the whole clip, to its true last picture")
        XCTAssertEqual(p.videoUSD, 0.2, accuracy: 0.0001)
        XCTAssertFalse(LoopVideo.clipIsOutOfDate(p))
        try LoopVideo.acknowledgeLoopJobs(p, dir: dir)
        XCTAssertTrue(LoopVideo.pendingLoopJobs(dir).isEmpty)
        let saved = try LoopVideo.load(dir)
        XCTAssertEqual(saved.openings, p.openings); XCTAssertTrue(saved.clipPlaysOnce); XCTAssertEqual(saved.onceText, typed)
    }

    func testAPaidOrderIsRecoveredAsPlaysOnceWithoutBuyingAgain() async throws {
        var (p, data) = try project()
        var options = ClipOptions(seconds: 10); options.once = true; options.onceText = typed
        try LoopVideo.recordLoopJob(.init(id: "once", options: options, role: "once"), dir: dir)
        do { try await LoopVideo.makeOnceClip(&p, dir: dir, config: Config()) { _, _, _, _, _ in XCTFail("bought twice"); throw CancellationError() }; XCTFail("must refuse") } catch {}
        _ = await LoopVideo.recoverClip(&p, dir: dir, config: Config()) { _, _ in .finished(data, 0.2) }
        p = try LoopVideo.load(dir)
        XCTAssertEqual(p.openings[try XCTUnwrap(p.clip)]?.text, typed)
    }

    func testEmptyOrOverLongTextIsRefusedBeforeAnyOrderAndNeverCut() async throws {
        var (p, _) = try project()
        for text in ["   ", String(repeating: "a", count: 2001)] {
            p.onceText = text
            XCTAssertNotNil(OpenRouterVideo.onceProblem(text))
            do { try await LoopVideo.makeOnceClip(&p, dir: dir, config: Config()) { _, _, _, _, _ in XCTFail("ordered"); throw CancellationError() }; XCTFail("must refuse") } catch {}
            XCTAssertEqual(p.onceText, text)
        }
        XCTAssertNil(OpenRouterVideo.onceProblem(String(repeating: "a", count: 2000)))
    }

    func testOrdersFromOlderVersionsAreStillCollected() async throws {
        var (p, data) = try project()
        try LoopVideo.recordLoopJob(.init(id: "fly", options: .init(seconds: 10), role: "flight"), dir: dir)
        _ = await LoopVideo.recoverClip(&p, dir: dir, config: Config()) { _, _ in .finished(data, 0.2) }
        p = try LoopVideo.load(dir)
        let flight = try XCTUnwrap(p.flightDraft)
        XCTAssertTrue(p.clips.isEmpty)
        try LoopVideo.acknowledgeLoopJobs(p, dir: dir)
        var q = p
        try await LoopVideo.useWaitingClip(&q, dir: dir)
        XCTAssertEqual(q.openings[try XCTUnwrap(q.clip)]?.file, flight.file); XCTAssertNil(q.flightDraft)
        try LoopVideo.recordLoopJob(.init(id: "rest", options: .init(seconds: 15), role: "rest", opening: .init(file: flight.file, end: flight.end)), dir: dir)
        _ = await LoopVideo.recoverClip(&p, dir: dir, config: Config()) { _, _ in .finished(data, 0.3) }
        p = try LoopVideo.load(dir)
        XCTAssertEqual(p.openings[try XCTUnwrap(p.clip)]?.file, flight.file); XCTAssertNil(p.openings[p.clip!]?.text)
    }

    func testItPlaysOnceAfterTheTitleThenHolds() throws {
        var (p, data) = try project()
        for name in ["hold.mp4", "fly.mp4", "other.mp4"] { try data.write(to: dir.appendingPathComponent(name)) }
        p.clips = ["hold.mp4", "other.mp4"]; p.clip = "hold.mp4"; p.sceneClips = p.clips; p.openings = ["hold.mp4": .init(file: "fly.mp4", end: 9)]
        p.sceneChange = .time; p.sceneMinutes = 1; p.hours = 0.1
        let plan = try XCTUnwrap(LoopVideo.plan(p))
        let titled = LoopVideo.SceneTimeline(p, plan: plan, dir: dir, W: 320, H: 180, title: "A title")
        XCTAssertEqual(titled.fps, 24, "the clip's own rate")
        let start = Int(LoopVideo.titleScreenEnd * 24)
        XCTAssertEqual(titled.flights, [0: start], "only the first time the scene appears")
        XCTAssertEqual(titled.phase(start + 216, 0), 0)
        XCTAssertEqual(LoopVideo.SceneTimeline(p, plan: plan, dir: dir, W: 320, H: 180, title: nil).flights, [0: 36])
    }

    func testTheHeldPictureIsTheTrueLastOne() async throws {
        var (p, data) = try project()
        try await LoopVideo.makeOnceClip(&p, dir: dir, config: Config()) { _, _, _, _, onJob in try onJob("once"); return .init(data: data, costUSD: 0.2, jobID: "once") }
        let held = try XCTUnwrap(p.clip)
        let painter = LoopVideo.LoopPainter(clip: dir.appendingPathComponent(held), W: 320, H: 180, title: nil, trim: p.trims[held] ?? ClipTrim(), sharpen: false,
                                            opening: LoopVideo.opening(p, clip: held, dir: dir))
        func grey(_ frame: Int) throws -> [UInt8] {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 320, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            painter.drawSinceOpening(frame, period: 120, ctx: ctx)
            return Array(UnsafeBufferPointer(start: try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self), count: 320 * 180))
        }
        func difference(_ a: [UInt8], _ b: [UInt8]) -> Double { Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count) }
        let n = painter.openingFrames, hold = try grey(n + 60), first = try grey(0)
        XCTAssertLessThan(difference(try grey(n - 1), hold), 3, "the clip's last picture")
        XCTAssertLessThan(difference(try grey(n), hold), difference(first, hold) / 2 + 0.01, "no flash of the first picture after the clip")
    }

    func testOldProjectsMeanLoopsAndOldCreatureWordsAreDropped() throws {
        let old = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"old","title":"Old","allowTravel":true,"flyTo":"the rock","mover":"deer","flightStays":true,"clips":["a.mp4"],"clip":"a.mp4","clipFlights":{"a.mp4":"the rock"},"motion":"grass sways; the birds stay still","motionByPicture":{"a.jpg":"grass sways; the birds stay still","b.jpg":"water laps the shore"}}"#.utf8))
        XCTAssertFalse(old.clipPlaysOnce); XCTAssertNil(old.flightDraft); XCTAssertTrue(old.openings.isEmpty)
        XCTAssertEqual(old.motion, ""); XCTAssertEqual(old.motionByPicture, ["b.jpg": "water laps the shore"])
        XCTAssertFalse(LoopVideo.clipIsOutOfDate(old))
        var new = old; new.motion = "two birds hop on the rail"
        XCTAssertEqual(try JSONDecoder().decode(LoopProject.self, from: JSONEncoder().encode(new)).motion, new.motion, "your own words typed now are kept")
        let section = try JSONDecoder().decode(SectionClip.self, from: Data(#"{"file":"a.mp4","flight":"the rock","mover":"deer"}"#.utf8))
        XCTAssertNil(section.once); XCTAssertEqual(section.flight, "the rock")
    }
}
