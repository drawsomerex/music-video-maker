import XCTest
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
