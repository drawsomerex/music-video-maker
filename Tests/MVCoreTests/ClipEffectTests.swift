import XCTest
@testable import MVCore

/// Falling snow, glitter and rays of sun: for clips that loop.
final class ClipEffectTests: XCTestCase {
    func testTickedEffectsAreAskedForAndOthersAreNot() {
        let plain = LoopVideo.clipPrompt(scene: "a meadow", motion: "grass swaying")
        XCTAssertFalse(plain.contains("Snow falls")); XCTAssertTrue(plain.contains("The light and colours stay unchanged."))
        let rays = LoopVideo.clipPrompt(scene: "a meadow", effects: [.sunRays])
        XCTAssertTrue(rays.contains("slowly and gently brightening and dimming"))
        XCTAssertFalse(rays.contains("light and colours stay unchanged")); XCTAssertFalse(rays.contains("glitter")); XCTAssertFalse(rays.contains("Snow falls"))
        XCTAssertTrue(LoopVideo.clipPrompt(scene: "a meadow", effects: [.snow]).contains("Snow falls softly and steadily"))
    }

    func testAChangedTickAsksForANewClip() throws {
        var p = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"old","title":"Old","clips":["a.mp4"],"clip":"a.mp4"}"#.utf8))
        XCTAssertFalse(LoopVideo.clipIsOutOfDate(p))
        p.effects = [.snow]; XCTAssertTrue(LoopVideo.clipIsOutOfDate(p))
        p.clipEffects = ["a.mp4": [.snow]]; XCTAssertFalse(LoopVideo.clipIsOutOfDate(p))
        var o = ClipOptions(seconds: 10); o.effects = [.sunRays]; o.once = true; o.onceText = "x"
        XCTAssertEqual(try JSONDecoder().decode(ClipOptions.self, from: JSONEncoder().encode(o)), o)
    }
}
