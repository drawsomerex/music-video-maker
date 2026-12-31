import XCTest
@testable import MVCore

/// Falling snow, glitter and rays of sun: for clips that loop.
final class ClipEffectTests: XCTestCase {
    func testTickedEffectsAreAskedForAndOthersAreNot() {
        let plain = LoopVideo.clipPrompt(scene: "a meadow", motion: "grass swaying")
        XCTAssertEqual(ClipEffect.add(to: plain, []), plain)
        let rays = ClipEffect.add(to: LoopVideo.clipPrompt(scene: "a meadow", effects: [.sunRays]), [.sunRays])
        XCTAssertTrue(rays.contains("Apart from the rays of sun, the light and colours stay"))
        XCTAssertTrue(rays.contains("slowly and gently brighten and dim"))
        XCTAssertFalse(rays.contains("glitter")); XCTAssertFalse(rays.contains("Snow is falling"))
        let snow = ClipEffect.add(to: LoopVideo.clipPrompt(scene: "a meadow", effects: [.snow]), [.snow])
        XCTAssertTrue(snow.contains("Snow is falling from the very first frame"))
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
