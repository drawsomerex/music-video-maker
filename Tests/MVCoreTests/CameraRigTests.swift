import XCTest
import CoreGraphics
@testable import MVCore

/// The camera director's maths: where the camera is at any moment, how it repeats, the older dots, saving and the join.
final class CameraRigTests: XCTestCase {
    func testEveryPresetIsFiniteAndLegalAtEveryMoment() {
        for p in CameraPreset.allCases {
            for a in [0.0, 0.5, 1.0] {
                let rig = CameraRig(CameraShot.preset(p, amount: a))
                for k in 0...200 {
                    let f = rig.frame(at: Double(k) / 200)
                    XCTAssertTrue(f.isFinite, "\(p) \(k)")
                    XCTAssertTrue((0...1).contains(f.x) && (0...1).contains(f.y) && (1...3).contains(f.zoom) && abs(f.roll) <= 10 && abs(f.yaw) <= 8 && abs(f.pitch) <= 8 && (0...1).contains(f.dolly), "\(p) \(k) \(f)")
                }
            }
        }
    }
    func testRandomKeysNeverGiveANonFiniteFrame() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            let n = Int.random(in: 0...6, using: &rng)
            let keys = (0..<n).map { _ in CameraKey(t: Double.random(in: -1...2, using: &rng), x: Double.random(in: -5...5, using: &rng), y: [Double.nan, 0.3, .infinity].randomElement()!, zoom: Double.random(in: -2...9, using: &rng), roll: Double.random(in: -90...90, using: &rng), hold: Double.random(in: -1...3, using: &rng)) }
            for mode in CameraRepeat.allCases {
                let rig = CameraRig(CameraShot(keys: keys, seconds: Double.random(in: -3...500, using: &rng), repeatMode: mode))
                for k in 0...20 { XCTAssertTrue(rig.frame(at: Double(k) / 20).isFinite) }
                XCTAssertGreaterThanOrEqual(rig.shot.keys.count, 2)
            }
        }
    }
    func testEndlessAndBackAndForthComeRoundExactly() {
        for mode in [CameraRepeat.endless, .roundTrip] {
            for p in CameraPreset.allCases {
                let rig = CameraRig(CameraShot.preset(p).withRepeat(mode))
                let a = rig.frame(at: 0), b = rig.frame(at: 1)
                XCTAssertLessThan(a.distance(to: b), 1e-9, "\(p) \(mode)")
                XCTAssertLessThan(rig.frame(at: 0.37).distance(to: rig.frame(at: 1.37)), 1e-9)
            }
        }
    }
    func testAOneWayMoveEndsAtItsLastStopAndHoldsThere() {
        let rig = CameraRig(CameraShot.preset(.pushIn))
        let a = rig.frame(at: 0), b = rig.frame(at: 1)
        XCTAssertGreaterThan(b.zoom, a.zoom + 0.1, "it really gets closer")
        XCTAssertEqual(rig.frame(at: 1.5).zoom, b.zoom, accuracy: 1e-12)
        XCTAssertEqual(rig.frame(at: -1).zoom, a.zoom, accuracy: 1e-12)
        var last = 0.0
        for k in 0...100 { let z = rig.frame(at: Double(k) / 100).zoom; XCTAssertGreaterThanOrEqual(z, last - 1e-12, "a push in never backs off"); last = z }
    }
    func testEasingStopsAtTheEndsAndSteadyDoesNot() {
        func speed(_ e: CameraEase) -> (start: Double, mid: Double) {
            let keys = [CameraKey(t: 0, x: 0.1, zoom: 1.5, ease: e), CameraKey(t: 1, x: 0.9, zoom: 1.5, ease: e)]
            let rig = CameraRig(CameraShot(keys: keys, repeatMode: .oneWayBlend))
            let h = 1e-4
            return ((rig.frame(at: h).x - rig.frame(at: 0).x) / h, (rig.frame(at: 0.5 + h).x - rig.frame(at: 0.5).x) / h)
        }
        XCTAssertEqual(speed(.smooth).start, 0, accuracy: 0.01); XCTAssertGreaterThan(speed(.smooth).mid, 1.1)
        XCTAssertEqual(speed(.soft).start, 0, accuracy: 0.01)
        XCTAssertEqual(speed(.flow).start, speed(.flow).mid, accuracy: 0.01, "steady = one speed all the way")
    }
    func testRestingHoldsTheCameraStill() {
        var s = CameraShot(keys: [CameraKey(t: 0, x: 0.2, hold: 0.5, ease: .smooth), CameraKey(t: 0.5, x: 0.8, ease: .smooth)], repeatMode: .roundTrip)
        s = s.cleaned
        let rig = CameraRig(s)
        XCTAssertEqual(rig.frame(at: 0.05).x, 0.2, accuracy: 1e-9); XCTAssertEqual(rig.frame(at: 0.12).x, 0.2, accuracy: 1e-9)
        XCTAssertGreaterThan(rig.frame(at: 0.4).x, 0.5)
    }
    func testTheDotsReallyMoveTheViewAtAnyZoom() {
        // the older clamp pinned the camera at the border: a dot dragged to the far left changed nothing
        for z in [1.05, 1.2, 2, 3] {
            let left = CameraFrame(x: 0, y: 0.5, zoom: z).view(w: 1920, h: 1080), right = CameraFrame(x: 1, y: 0.5, zoom: z).view(w: 1920, h: 1080)
            XCTAssertEqual(left.cx - 960 / z, 0, accuracy: 1e-6, "far left touches the left edge at \(z)×")
            XCTAssertEqual(right.cx + 960 / z, 1920, accuracy: 1e-6)
            XCTAssertGreaterThan(right.cx - left.cx, 1920 * (1 - 1 / z) - 1e-6)
        }
        XCTAssertEqual(CameraFrame(x: 0, zoom: 1).view(w: 1920, h: 1080).cx, 960, accuracy: 1e-9, "the whole picture has nowhere to go")
    }
    func testATiltRaisesTheZoomSoTheViewStaysInsideThePicture() {
        for roll in [-10.0, -3, 3, 10] {
            let v = CameraFrame(zoom: 1, roll: roll).view(w: 1920, h: 1080)
            let r = abs(roll) * .pi / 180
            XCTAssertGreaterThanOrEqual(v.zoom, cos(r) + 1920.0 / 1080 * sin(r) - 1e-9)
        }
    }

    // MARK: older dots and saving
    func testOlderDotsBecomeAShotThatPassesThroughTheSameViews() {
        let path = LoopVideo.KenBurnsPath.standard
        let shot = CameraShot(legacy: path)
        XCTAssertEqual(shot.repeatMode, .roundTrip); XCTAssertEqual(shot.seconds, path.seconds)
        let rig = CameraRig(shot)
        for (i, q) in path.points.enumerated() {
            let want = CGFloat(min(max(q.x * 1920, 960 / q.zoom), 1920 - 960 / q.zoom)), cy = min(max(q.y * 1080, 540 / q.zoom), 1080 - 540 / q.zoom)
            let v = rig.frame(at: Double(i) / Double(path.points.count)).view(w: 1920, h: 1080)
            XCTAssertEqual(v.cx, Double(want), accuracy: 0.5); XCTAssertEqual(v.cy, cy, accuracy: 0.5); XCTAssertEqual(v.zoom, q.zoom, accuracy: 1e-9)
        }
        let back = shot.legacyPath
        XCTAssertEqual(back.points.count, path.points.count)
        for (a, b) in zip(back.points, path.points) { XCTAssertEqual(a.zoom, b.zoom, accuracy: 1e-9) }
    }
    func testAProjectFromBeforeTheDirectorStillOpensAndGivesTheSameMove() throws {
        let old = #"{"id":"x","title":"Old","kenBurnsPaths":{"a.png":{"points":[{"x":0.3,"y":0.5,"zoom":1.4},{"x":0.7,"y":0.5,"zoom":1.4}],"seconds":30}},"pictures":["a.png"],"picture":"a.png"}"#
        let p = try JSONDecoder().decode(LoopProject.self, from: Data(old.utf8))
        XCTAssertTrue(p.cameraShots.isEmpty)
        let shot = LoopVideo.cameraShot(p, picture: "a.png")
        XCTAssertEqual(shot.seconds, 30); XCTAssertEqual(shot.keys.count, 2); XCTAssertEqual(shot.repeatMode, .roundTrip)
        XCTAssertEqual(LoopVideo.cameraShot(p, picture: "other.png"), CameraShot(legacy: .standard), "no move chosen: the gentle default")
    }
    func testAShotSurvivesSavingAndAnOlderAppStillFindsAMove() throws {
        var p = LoopProject(); p.picture = "a.png"
        var shot = CameraShot.preset(.float); shot.depth = CameraDepth(strength: 0.4, focus: 0.3, source: "light", hash: "abc")
        LoopVideo.setCameraShot(&p, picture: "a.png", shot)
        let json = try JSONEncoder().encode(p)
        XCTAssertTrue(String(decoding: json, as: UTF8.self).contains("cameraShots"), "the hand-listed coding keys include the new field")
        let q = try JSONDecoder().decode(LoopProject.self, from: json)
        XCTAssertEqual(q.cameraShots["a.png"], shot.cleaned)
        XCTAssertNotNil(q.kenBurnsPaths["a.png"], "older copies of the app read this")
    }
    func testNonFiniteNumbersAreNeverWritten() throws {
        var p = LoopProject()
        let bad = CameraShot(keys: [CameraKey(t: .nan, x: .infinity, y: -.infinity, zoom: .nan, roll: .nan, yaw: .nan, pitch: .infinity, dolly: .nan, hold: .nan), CameraKey(t: 1, x: .nan)],
                             seconds: .nan, blend: .infinity, amount: .nan, depth: CameraDepth(strength: .nan, focus: .infinity))
        p.cameraShots["a.png"] = bad
        let data = try JSONEncoder().encode(p)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.lowercased().contains("nan") || text.lowercased().contains("inf"))
        XCTAssertNoThrow(try JSONDecoder().decode(LoopProject.self, from: data))
    }
    func testNewerOrPartialShotFilesStillOpen() throws {
        let json = #"{"cameraShots":{"a.png":{"keys":[{"x":0.2},{"t":0.5,"x":0.8,"future":"yes"}],"repeatMode":"someday","extra":[1,2],"depth":{"source":"quantum"}}},"id":"z"}"#
        let p = try JSONDecoder().decode(LoopProject.self, from: Data(json.utf8))
        let s = try XCTUnwrap(p.cameraShots["a.png"])
        XCTAssertEqual(s.keys.count, 2); XCTAssertEqual(s.repeatMode, .roundTrip)
        let broken = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"cameraShots":{"a.png":"not a shot"},"id":"z"}"#.utf8))
        XCTAssertTrue(broken.cameraShots.isEmpty, "a damaged move never stops a project opening")
    }

    // MARK: the join
    func testBackAndForthAndEndlessAreSeamlessAndOneWayNeedsTheBlend() {
        for p in CameraPreset.allCases where p != .still {
            XCTAssertTrue(CameraRig(CameraShot.preset(p).withRepeat(.endless)).join().seamless, "\(p) endless")
            XCTAssertTrue(CameraRig(CameraShot.preset(p).withRepeat(.roundTrip)).join().seamless, "\(p) round trip")
        }
        var push = CameraShot.preset(.pushIn, amount: 1); push.blend = 0.4
        let hard = CameraRig(push).join()
        XCTAssertFalse(hard.seamless, "a push in that simply restarts jumps")
        XCTAssertTrue(CameraRig(CameraShot.preset(.pushIn)).join().seamless, "with the soft blend it is fine")
        XCTAssertTrue(CameraRig(CameraRig(push).fixedForJoin()).join().seamless, "the one-click fix works")
        var plain = CameraShot.preset(.pushIn); plain.repeatMode = .oneWayBlend; plain.blend = 0.4
        XCTAssertTrue(CameraRig(CameraRig(plain).fixedForJoin()).join().seamless)
    }
    func testSlidersRebuildTheMoveAndKeepTheRepeatChoice() {
        var s = CameraShot.preset(.pushIn).withRepeat(.roundTrip)
        s = s.rebuilt(amount: 1, seconds: 60, smooth: .soft)
        XCTAssertEqual(s.repeatMode, .roundTrip); XCTAssertEqual(s.seconds, 60); XCTAssertEqual(s.smooth, .soft)
        XCTAssertGreaterThan(CameraRig(s).frame(at: 0.5).zoom, CameraRig(CameraShot.preset(.pushIn, amount: 0)).frame(at: 1).zoom)
    }

    // MARK: stops at exact times
    func testStopsHappenAtTheirExactSecondsAndHoldForTheirHoldSeconds() {
        // wide for 0–5 s, push in 5–9 s, hold 9–12 s
        let keys = [CameraKey(t: 0, zoom: 1.0, holdSeconds: 5, ease: .smooth), CameraKey(t: 9.0 / 12, zoom: 1.6, ease: .smooth), CameraKey(t: 1, zoom: 1.6)]
        let rig = CameraRig(CameraShot(keys: keys, seconds: 12, repeatMode: .oneWayBlend))
        func z(_ sec: Double) -> Double { rig.frame(at: sec / 12).zoom }
        XCTAssertEqual(z(0), 1.0, accuracy: 1e-9); XCTAssertEqual(z(4.99), 1.0, accuracy: 1e-6, "still wide while it holds")
        XCTAssertGreaterThan(z(6), 1.02); XCTAssertLessThan(z(6), 1.6)
        XCTAssertEqual(z(9), 1.6, accuracy: 1e-6, "arrives exactly at 9 s"); XCTAssertEqual(z(12), 1.6, accuracy: 1e-9)
        var last = 0.0; for k in 0...120 { let v = z(Double(k) / 10); XCTAssertGreaterThanOrEqual(v, last - 1e-12); last = v }
    }
    func testEaseAndHoldMath() {
        let slow = CameraRig(CameraShot(keys: [CameraKey(t: 0, x: 0, zoom: 1.5, holdSeconds: 2, ease: .soft), CameraKey(t: 1, x: 1, zoom: 1.5)], seconds: 10, repeatMode: .oneWayBlend))
        XCTAssertEqual(slow.frame(at: 0.19).x, 0, accuracy: 1e-9, "held for 2 of 10 s")
        let mid = slow.frame(at: 0.6).x; XCTAssertEqual(mid, 0.5, accuracy: 1e-6, "symmetric ease: halfway in time is halfway in place")
        XCTAssertEqual(slow.frame(at: 1).x, 1, accuracy: 1e-9)
    }
    func testTimeEditingKeepsStopsInOrderAndApart() {
        let s = CameraShot(keys: [CameraKey(t: 0), CameraKey(t: 0.5, zoom: 1.4), CameraKey(t: 1, zoom: 1.8)], seconds: 20, repeatMode: .oneWayBlend)
        XCTAssertEqual(s.time(of: 1), 10, accuracy: 1e-9)
        XCTAssertEqual(s.settingTime(1, 14).time(of: 1), 14, accuracy: 1e-9)
        XCTAssertEqual(s.settingTime(1, 99).time(of: 1), 19.8, accuracy: 1e-9, "never past the next stop")
        XCTAssertEqual(s.settingTime(1, -5).time(of: 1), 0.2, accuracy: 1e-9)
        XCTAssertEqual(s.settingTime(0, 5).time(of: 0), 0, "the first stop stays at 0")
        let (added, i) = s.addingStop(atSeconds: 4); XCTAssertEqual(added.keys.count, 4); XCTAssertEqual(added.time(of: i), 4, accuracy: 1e-6)
        XCTAssertEqual(added.keys[i].zoom, CameraRig(s).frame(at: 0.2).zoom, accuracy: 1e-9, "the new stop is the camera exactly as it was there")
        let (dup, j) = s.duplicating(1); XCTAssertEqual(dup.keys.count, 4); XCTAssertEqual(dup.keys[j].zoom, 1.4); XCTAssertGreaterThan(dup.time(of: j), 10)
        XCTAssertEqual(s.removingStop(1).keys.count, 2); XCTAssertEqual(s.removingStop(1).removingStop(0).keys.count, 2, "never fewer than two")
        XCTAssertEqual(s.withSeconds(40).time(of: 1), 20, accuracy: 1e-9, "stops keep their share of the length")
    }
    func testHoldSecondsSurviveSavingAndOlderShotsStillDecode() throws {
        let s = CameraShot(keys: [CameraKey(t: 0, holdSeconds: 3), CameraKey(t: 1)], seconds: 12, repeatMode: .oneWayBlend)
        let back = try JSONDecoder().decode(CameraShot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.keys[0].holdSeconds, 3)
        let old = try JSONDecoder().decode(CameraShot.self, from: Data(#"{"keys":[{"t":0,"x":0.2,"hold":0.5},{"t":0.5,"x":0.8}],"seconds":30}"#.utf8))
        XCTAssertEqual(old.keys[0].holdSeconds, 0); XCTAssertEqual(old.keys[0].hold, 0.5)
        let bad = CameraKey(t: 0, holdSeconds: .nan).cleaned; XCTAssertEqual(bad.holdSeconds, 0)
        // a migrated dots path has evenly spaced times and the same looks
        let legacy = CameraShot(legacy: LoopVideo.KenBurnsPath(points: [.init(x: 0.3, y: 0.5, zoom: 1.4), .init(x: 0.7, y: 0.5, zoom: 1.4), .init(x: 0.5, y: 0.5, zoom: 1)], seconds: 30))
        XCTAssertEqual(legacy.keys.map(\.t), [0, 1.0 / 3, 2.0 / 3].map { $0 }); XCTAssertEqual(legacy.time(of: 1), 10, accuracy: 1e-9)
        XCTAssertTrue(CameraRig(legacy).join().seamless)
    }
    func testTheAutomaticSwayKeepsEveryMoveLoopingAndFinite() {
        for p in CameraPreset.allCases {
            var shot = CameraShot.preset(p, amount: 0.6, smooth: .smooth); shot.depth.strength = 0.6
            let rig = CameraRig(shot)
            for k in 0...40 { XCTAssertTrue(rig.frame(at: Double(k) / 40).isFinite) }
            XCTAssertTrue(rig.join().seamless || shot.repeatMode == .oneWayBlend, "\(p) still joins with the sway on")
        }
        var s = CameraShot.preset(.pushIn, amount: 0.5, smooth: .smooth); s.depth.strength = 0.5
        let a = CameraRig(s).frame(at: 0), b = CameraRig(s).frame(at: 1)
        XCTAssertEqual(a.yaw, b.yaw, accuracy: 1e-9)
    }
}
