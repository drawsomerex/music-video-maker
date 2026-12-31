import XCTest
@testable import MVCore

/// "Something moves from one spot to another" with any animal, and falling snow, glitter and rays of sun.
final class MoverEffectTests: XCTestCase {
    private let tail = " Exactly one bird, whole and solid, visible the whole way: no copies, no ghosting, no fading out and reappearing. " +
        "Static locked camera: no pan, no tilt, no zoom, no cuts. The background, light and colours stay as in the picture; leaves or water may stir gently. No text."

    func testABirdKeepsThePaidTestedWordingExactly() {
        let expected = "The bird flies from its perch to the rock, rests there a moment, then flies back to its perch. It takes off within the first second, with real wingbeats at natural speed, and ends exactly as in the first frame." + tail
        for mover in ["", "bird", "Bird", "a bird"] {
            XCTAssertEqual(Flight.clipPrompt(to: "the rock", returning: true, mover: mover), expected, mover)
        }
        XCTAssertEqual(Flight.clipPrompt(to: "the rock", returning: true), expected)
        XCTAssertEqual(Flight.resting(mover: ""), Flight.restingPrompt)
    }

    func testEachKindMovesInItsOwnWayAndGroundAnimalsGetNoWings() {
        for (mover, verb) in [("deer", "The deer walks"), ("antelope", "The antelope runs"), ("squirrel", "The squirrel hops"),
                              ("butterfly", "The butterfly flutters"), ("dragonfly", "The dragonfly darts"), ("sailboat", "The sailboat moves")] {
            for returning in [true, false] {
                let p = Flight.clipPrompt(to: "the far side", returning: returning, mover: mover)
                XCTAssertTrue(p.hasPrefix(verb), p)
                XCTAssertTrue(p.contains("own natural way, facing where it goes"))
                XCTAssertTrue(p.contains("Exactly one \(mover),"))
                XCTAssertFalse(p.lowercased().contains("bird"))
                XCTAssertFalse(p.contains("perch"))
                if Flight.isWalker(mover) { XCTAssertFalse(p.lowercased().contains("wing")); XCTAssertFalse(p.contains("flies")) }
            }
        }
        for mover in ["deer", "antelope", "squirrel"] { XCTAssertTrue(Flight.isWalker(mover)) }
        for mover in ["", "bird", "butterfly", "dragonfly", "sailboat"] { XCTAssertFalse(Flight.isWalker(mover)) }
        XCTAssertFalse(Flight.resting(mover: "deer").lowercased().contains("feathers"))
    }

    func testMoreThanOneIsNotCalledExactlyOne() {
        for mover in ["butterflies", "two deer", "some dragonflies", "geese"] {
            XCTAssertTrue(Flight.isPlural(mover), mover)
            for p in [Flight.clipPrompt(to: "the left", returning: true, mover: mover), Flight.resting(mover: mover)] {
                XCTAssertFalse(p.contains("Exactly one"), p)
                XCTAssertTrue(p.contains("each one whole and solid"), p)
            }
        }
        XCTAssertFalse(Flight.isPlural("walrus")); XCTAssertFalse(Flight.isPlural("deer"))
        XCTAssertTrue(Flight.clipPrompt(to: "the left", returning: false, mover: "butterflies").hasPrefix("The butterflies flutter from where they are to the left and stop there."))
    }

    func testTickedEffectsLiftOnlyTheRulesThatWouldForbidThem() {
        let plain = LoopVideo.clipPrompt(scene: "a meadow", motion: "grass swaying")
        XCTAssertEqual(plain, LoopVideo.clipPrompt(scene: "a meadow", motion: "grass swaying", effects: []))
        XCTAssertEqual(ClipEffect.add(to: plain, []), plain)
        XCTAssertTrue(plain.contains("no fading, no flashes"))

        let rays = ClipEffect.add(to: LoopVideo.clipPrompt(scene: "a meadow", effects: [.sunRays]), [.sunRays])
        XCTAssertFalse(rays.contains("the light stays exactly as in the first frame"))
        XCTAssertTrue(rays.contains("no brightness pumping, no flashes"))
        XCTAssertTrue(rays.contains("Apart from the rays of sun, everything else stays perfectly still."))
        XCTAssertTrue(rays.contains("slowly and gently brighten and dim"))
        XCTAssertFalse(rays.contains("glitter")); XCTAssertFalse(rays.contains("Snow is falling"))

        let snow = ClipEffect.add(to: LoopVideo.clipPrompt(scene: "a meadow", effects: [.snow]), [.snow])
        XCTAssertTrue(snow.contains("the light stays exactly as in the first frame"), "snow needs no change of light")
        XCTAssertTrue(snow.contains("nothing entering or leaving the frame except the falling snow"))
        XCTAssertTrue(snow.contains("Snow is falling from the very first frame"))

        let all = ClipEffect.add(to: LoopVideo.clipPrompt(scene: "a meadow", effects: ClipEffect.allCases), ClipEffect.allCases)
        XCTAssertTrue(all.contains("the falling snow, the glitter sparkles and the rays of sun"))
        XCTAssertTrue(all.contains("Static locked camera"))
    }

    func testEffectsWorkTogetherWithSomethingMoving() {
        for p in [Flight.clipPrompt(to: "the rock", returning: true, effects: [.glitter]),
                  Flight.clipPrompt(to: "the rock", returning: false, mover: "deer", effects: [.glitter]),
                  Flight.resting(mover: "deer", effects: [.glitter]), Flight.resting(effects: [.glitter])] {
            XCTAssertTrue(p.contains("Small glitter sparkles are twinkling"), p)
            XCTAssertFalse(p.contains("The background, light and colours stay as in the picture"), p)
        }
    }

    func testOldProjectsMeanABirdAndAChangeAsksForANewClip() throws {
        let old = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"old","title":"Old","allowTravel":true,"flyTo":"the rock","clips":["a.mp4"],"clip":"a.mp4","clipFlights":{"a.mp4":"the rock"}}"#.utf8))
        XCTAssertEqual(Flight.noun(old.mover), "bird"); XCTAssertTrue(old.effects.isEmpty)
        XCTAssertFalse(LoopVideo.clipIsOutOfDate(old))
        var p = old; p.mover = "deer"; XCTAssertTrue(LoopVideo.clipIsOutOfDate(p))
        p = old; p.effects = [.snow]; XCTAssertTrue(LoopVideo.clipIsOutOfDate(p))
        p.clipEffects = ["a.mp4": [.snow]]; XCTAssertFalse(LoopVideo.clipIsOutOfDate(p))
        let back = try JSONDecoder().decode(LoopProject.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.effects, [.snow]); XCTAssertEqual(back.clipEffects, p.clipEffects)
        var o = ClipOptions(seconds: 10); o.mover = "deer"; o.effects = [.sunRays]
        XCTAssertEqual(try JSONDecoder().decode(ClipOptions.self, from: JSONEncoder().encode(o)), o)
    }
}
