import XCTest
@testable import MVCore

/// The loop clip's instruction: a static camera, slow motion, locked colour and landscape, and the optional frozen clouds.
final class LoopClipPromptTests: XCTestCase {
    private func count(_ needle: String, in text: String) -> Int { text.components(separatedBy: needle).count - 1 }

    func testTheInstructionsStayShortAndKeepTheCameraStill() {
        let long = String(repeating: "grass swaying gently in the wind, ", count: 15)
        for stillClouds in [false, true] {
            let p = LoopVideo.clipPrompt(scene: "a prairie", motion: long, stillClouds: stillClouds, effects: ClipEffect.allCases)
            XCTAssertLessThanOrEqual(OpenRouterVideo.promptLength(p), OpenRouterVideo.promptLimit)
            XCTAssertTrue(p.contains("Static Shot. The camera position and lens remain still."))
            XCTAssertTrue(p.contains(long.trimmingCharacters(in: .whitespaces)), "your words, exactly")
            XCTAssertEqual(p.contains("The sky and clouds are completely still."), stillClouds)
        }
    }

    func testOnlyThePictureAndWhatMovesAreNamed() {
        let p = LoopVideo.clipPrompt(scene: "a herd of buffalo", motion: "grass swaying").lowercased()
        for word in ["buffalo", "bird", "animal", "people", "person", "water", "cloud", "tree"] { XCTAssertFalse(p.contains(word), word) }
        XCTAssertTrue(p.contains("grass swaying"))
    }

    func testStillCloudsDefaultsOffAndRoundTrips() throws {
        let old = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"old","title":"Old"}"#.utf8))
        XCTAssertFalse(old.stillClouds)
        var p = LoopProject(); p.stillClouds = true
        let back = try JSONDecoder().decode(LoopProject.self, from: JSONEncoder().encode(p))
        XCTAssertTrue(back.stillClouds)
    }

    func testTheMotionDescriptionNeverAsksCloudsToMoveWhenTheyAreKeptStill() {
        let off = LoopVideo.motionInstructions()
        XCTAssertTrue(off.contains("clouds and mist only billow softly"))
        XCTAssertTrue(off.contains("clouds billowing softly in place"))

        let on = LoopVideo.motionInstructions(stillClouds: true)
        XCTAssertTrue(on.contains("the clouds and the sky never move at all"))
        XCTAssertFalse(on.contains("billow"))
        XCTAssertTrue(on.contains("the cabin, the clouds and the pines stay still"))
    }

    func testNoCreatureIsNamedUnlessTheUserNamedOne() {
        let calm = LoopVideo.clipPrompt(scene: "a herd of buffalo on the prairie", motion: "grass swaying")
        let blank = LoopVideo.clipPrompt(scene: "a herd of buffalo on the prairie")
        for p in [calm, blank] {
            let words = p.lowercased()
            for w in ["bird", "buffalo", "butterfly", "animal", "people"] { XCTAssertFalse(words.contains(w), w) }
            XCTAssertTrue(p.contains("stays in view, in the same number and place"))
            XCTAssertTrue(p.contains("the last frame matches Picture 1"))
            XCTAssertFalse(p.contains("stays where it is"), "a described there-and-back trip must be possible")
        }
    }
}
