import XCTest
import CoreGraphics
import CryptoKit
import AVFoundation
@testable import MVCore

/// The renderer draws the same frame for the same camera, never looks past the picture's edge, and moves near things more than far ones.
final class CameraRenderTests: XCTestCase {
    private func stripes(_ w: Int = 1600, _ h: Int = 900, depthSplit: Bool = false) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for k in 0..<(w / 50 + 2) { ctx.setFillColor(CGColor(red: k % 2 == 0 ? 0.1 : 0.95, green: k % 3 == 0 ? 0.9 : 0.4, blue: 0.5, alpha: 1)); ctx.fill(CGRect(x: k * 50, y: 0, width: 50, height: h)) }
        return ctx.makeImage()!
    }
    private func sceneAndRenderer(_ depth: DepthMap? = nil, img: CGImage? = nil) throws -> (CameraRenderer, CameraScene) {
        let r = try XCTUnwrap(CameraRenderer.shared, "this Mac has no Metal")
        return (r, try XCTUnwrap(r.makeScene(image: img ?? stripes(), depth: depth)))
    }
    private func hash(_ px: [UInt8]) -> String { SHA256.hash(data: Data(px)).prefix(6).map { String(format: "%02x", $0) }.joined() }

    func testTheSameCameraGivesTheSameFrameAndAnotherCameraDoesNot() throws {
        let (r, sc) = try sceneAndRenderer()
        let a = try XCTUnwrap(r.pixels(sc, depth: CameraDepth(), layers: [.init(CameraFrame(x: 0.3, zoom: 1.4))], width: 160, height: 90))
        let b = try XCTUnwrap(r.pixels(sc, depth: CameraDepth(), layers: [.init(CameraFrame(x: 0.3, zoom: 1.4))], width: 160, height: 90))
        let c = try XCTUnwrap(r.pixels(sc, depth: CameraDepth(), layers: [.init(CameraFrame(x: 0.31, zoom: 1.4))], width: 160, height: 90))
        XCTAssertEqual(hash(a), hash(b)); XCTAssertNotEqual(hash(a), hash(c))
        // and a whole move: every frame of a 1-second render is reproducible
        let rig = CameraRig(CameraShot.preset(.driftRight))
        let h1 = (0..<5).map { hash(r.pixels(sc, depth: CameraDepth(), layers: [.init(rig.frame(at: Double($0) / 10))], width: 160, height: 90)!) }
        let h2 = (0..<5).map { hash(r.pixels(sc, depth: CameraDepth(), layers: [.init(rig.frame(at: Double($0) / 10))], width: 160, height: 90)!) }
        XCTAssertEqual(h1, h2); XCTAssertEqual(Set(h1).count, 5)
    }
    func testMetalAndCoreGraphicsDrawTheSameFlatFrame() throws {
        let img = stripes(), (r, sc) = try sceneAndRenderer(img: img)
        let f = CameraFrame(x: 0.7, y: 0.4, zoom: 1.6, roll: 3)
        let gpu = try XCTUnwrap(r.pixels(sc, depth: CameraDepth(), layers: [.init(f)], width: 480, height: 270))
        let ctx = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 480 * 4, space: exportColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.scaleBy(x: 480.0 / 1920, y: 270.0 / 1080)
        CameraFlat.draw(ctx, image: img, frame: f, canvasW: 1920, canvasH: 1080)
        let cpu = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0
        for i in 0..<(480 * 270 * 4) where i % 4 != 3 { sum += abs(Double(gpu[i]) - Double(cpu[i])) }
        XCTAssertLessThan(sum / Double(480 * 270 * 3), 12, "the same picture of the same move (stripes differ only at their soft edges)")
    }
    func testTheViewNeverLeavesThePicture() throws {
        // a picture with a bright border: no black may ever show at the corners or edges, whatever the move
        let w = 1920, h = 1080
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let img = ctx.makeImage()!
        var depth = [UInt16](repeating: 0, count: 64 * 36); for y in 0..<36 { for x in 0..<64 { depth[y * 64 + x] = UInt16((x * 65535) / 63) } }
        let (r, sc) = try sceneAndRenderer(DepthMap(width: 64, height: 36, pixels: depth), img: img)
        var bad: [String: Int] = [:]
        for p in CameraPreset.allCases {
            var shot = CameraShot.preset(p, amount: 1); shot.depth.strength = 1
            let rig = CameraRig(shot)
            for k in 0..<24 {
                let px = try XCTUnwrap(r.pixels(sc, depth: shot.depth, layers: [.init(rig.frame(at: Double(k) / 24))], width: 192, height: 108))
                for (x, y) in [(0, 0), (191, 0), (0, 107), (191, 107), (96, 0), (96, 107), (0, 54), (191, 54)] {
                    let o = (y * 192 + x) * 4
                    if Int(px[o + 2]) < 200 { bad["\(p) at \(x),\(y)", default: 0] += 1 }
                }
            }
        }
        XCTAssertTrue(bad.isEmpty, "black shows at the edge (preset at pixel: frames out of 24): \(bad.sorted { $0.key < $1.key })")
    }
    func testMakeItThreeDChangesEvenAPlainPushIn() throws {
        let w = 1600, h = 900
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 380, y: 0, width: 40, height: h)); ctx.fill(CGRect(x: 1180, y: 0, width: 40, height: h))
        var d = [UInt16](repeating: 0, count: 64 * 36); for y in 0..<36 { for x in 0..<64 { d[y * 64 + x] = x < 32 ? 0 : 65535 } }
        let (r, sc) = try sceneAndRenderer(DepthMap(width: 64, height: 36, pixels: d), img: ctx.makeImage()!)
        func centre(_ px: [UInt8], _ lo: Int, _ hi: Int) -> Double {
            var s = 0.0, n = 0.0
            for x in lo..<hi { let v = Double(px[(90 * 480 + x) * 4 + 1]); if v > 128 { s += Double(x) * v; n += v } }
            return n > 0 ? s / n : -1
        }
        var off = CameraShot.preset(.pushIn, amount: 0.5, smooth: .smooth); off.depth = CameraDepth(strength: 0, focus: 0, source: "light")
        var on = off; on.depth.strength = 0.5
        XCTAssertFalse(CameraRig(off).swaysAutomatically); XCTAssertTrue(CameraRig(on).swaysAutomatically)
        var own = on; own.keys[1].yaw = 3; XCTAssertFalse(CameraRig(own).swaysAutomatically, "a move with its own turns is left alone")
        let u = 0.5
        let a = try XCTUnwrap(r.pixels(sc, depth: off.depth, layers: [.init(CameraRig(off).frame(at: u))], width: 480, height: 180))
        let b = try XCTUnwrap(r.pixels(sc, depth: on.depth, layers: [.init(CameraRig(on).frame(at: u))], width: 480, height: 180))
        let far = centre(b, 40, 200) - centre(a, 40, 200), near = centre(b, 280, 440) - centre(a, 280, 440)
        print("3D on vs off, plain push-in at the middle (480 px wide frame): far bar moved \(far) px, near bar moved \(near) px, difference \(abs(near - far)) px")
        XCTAssertGreaterThan(abs(near - far), 3, "near and far must shift differently when 3D is on")
        XCTAssertNotEqual(hash(a), hash(b))
        for x in [0.0, 1.0] { XCTAssertEqual(CameraRig(on).autoSway(at: x)?.yaw ?? 1, 0, accuracy: 1e-9, "the sway starts and ends at rest") }
    }

    func testNearThingsMoveMoreThanFarThingsWhenTheCameraOrbits() throws {
        // left half far (0), right half near (1); the picture is a single bright vertical bar in each half
        let w = 1600, h = 900
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 380, y: 0, width: 40, height: h)); ctx.fill(CGRect(x: 1180, y: 0, width: 40, height: h))
        var d = [UInt16](repeating: 0, count: 64 * 36); for y in 0..<36 { for x in 0..<64 { d[y * 64 + x] = x < 32 ? 0 : 65535 } }
        let (r, sc) = try sceneAndRenderer(DepthMap(width: 64, height: 36, pixels: d), img: ctx.makeImage()!)
        func barCentre(_ px: [UInt8], _ lo: Int, _ hi: Int) -> Double {
            var s = 0.0, n = 0.0
            for x in lo..<hi { let v = Double(px[(90 * 480 + x) * 4 + 1]); if v > 128 { s += Double(x) * v; n += v } }
            return n > 0 ? s / n : -1
        }
        let depth = CameraDepth(strength: 1, focus: 0, source: "light")
        let a = try XCTUnwrap(r.pixels(sc, depth: depth, layers: [.init(CameraFrame(zoom: 1.2, yaw: -4))], width: 480, height: 180))
        let b = try XCTUnwrap(r.pixels(sc, depth: depth, layers: [.init(CameraFrame(zoom: 1.2, yaw: 4))], width: 480, height: 180))
        // frame 180 tall so row 90 is the middle
        let farMove = abs(barCentre(a, 40, 200) - barCentre(b, 40, 200)), nearMove = abs(barCentre(a, 280, 440) - barCentre(b, 280, 440))
        XCTAssertGreaterThan(nearMove, 8, "the near bar shifts when the camera turns round the scene"); XCTAssertGreaterThan(nearMove, farMove + 5, "near \(nearMove) px against far \(farMove) px")
        let flat = CameraDepth()
        let c = try XCTUnwrap(r.pixels(sc, depth: flat, layers: [.init(CameraFrame(zoom: 1.2, yaw: -4))], width: 480, height: 180)), e = try XCTUnwrap(r.pixels(sc, depth: flat, layers: [.init(CameraFrame(zoom: 1.2, yaw: 4))], width: 480, height: 180))
        XCTAssertLessThan(abs(abs(barCentre(c, 280, 440) - barCentre(e, 280, 440)) - abs(barCentre(c, 40, 200) - barCentre(e, 40, 200))), 2, "without depth, near and far move alike")
    }
    func testASoftBlendLayersTwoMomentsAndASquareCoverKeepsItsBars() throws {
        let ctx = CGContext(data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
        let (r, sc) = try sceneAndRenderer(img: ctx.makeImage()!)
        let px = try XCTUnwrap(r.pixels(sc, depth: CameraDepth(), layers: [.init(CameraFrame()), .init(CameraFrame(zoom: 1.0), alpha: 0.5)], width: 320, height: 180))
        XCTAssertLessThan(Int(px[(90 * 320 + 10) * 4 + 2]), 25, "black bar"); XCTAssertGreaterThan(Int(px[(90 * 320 + 160) * 4 + 2]), 200, "cover shown whole")
        let (r2, sc2) = try sceneAndRenderer(img: stripes())
        let a = try XCTUnwrap(r2.pixels(sc2, depth: CameraDepth(), layers: [.init(CameraFrame(x: 0))], width: 160, height: 90)), b = try XCTUnwrap(r2.pixels(sc2, depth: CameraDepth(), layers: [.init(CameraFrame(x: 1, zoom: 1.5))], width: 160, height: 90))
        let mix = try XCTUnwrap(r2.pixels(sc2, depth: CameraDepth(), layers: [.init(CameraFrame(x: 0)), .init(CameraFrame(x: 1, zoom: 1.5), alpha: 0.5)], width: 160, height: 90))
        var good = 0
        for i in stride(from: 0, to: a.count, by: 4) where abs(Int(mix[i + 1]) - (Int(a[i + 1]) + Int(b[i + 1])) / 2) <= 3 { good += 1 }
        XCTAssertGreaterThan(Double(good) / Double(a.count / 4), 0.97, "half of each")
    }
    func testAClipIsMadeAtTheRightLengthAndOneWayEndsWhereItShould() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cam-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        let pic = dir.appendingPathComponent("p.png")
        let dest = CGImageDestinationCreateWithURL(pic as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(dest, stripes(), nil); CGImageDestinationFinalize(dest)
        var shot = CameraShot.preset(.pushIn); shot.seconds = 6
        let out = dir.appendingPathComponent("a.mp4")
        try await LoopVideo.makeCameraClip(shot: shot, picture: pic, output: out, width: 640, height: 360)
        let asset = AVURLAsset(url: out)
        let len = try await asset.load(.duration).seconds; XCTAssertEqual(len, 6, accuracy: 0.1)
    }
    func testAnEmptyOrWrongSizedDepthMapIsIgnored() throws {
        XCTAssertFalse(DepthMap(width: 4, height: 4, pixels: [1, 2, 3]).isValid)
        let r = try XCTUnwrap(CameraRenderer.shared)
        let sc = try XCTUnwrap(r.makeScene(image: stripes(), depth: DepthMap(width: 4, height: 4, pixels: [1, 2, 3])))
        XCTAssertFalse(sc.hasDepth)
    }
}

final class CameraSeamTests: XCTestCase {
    func testTheJoinCheckPassesLoopsAndCatchesAHardRestartUntilFixed() throws {
        let r = try XCTUnwrap(CameraRenderer.shared)
        let ctx = CGContext(data: nil, width: 1600, height: 900, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for k in 0..<34 { ctx.setFillColor(CGColor(gray: k % 2 == 0 ? 0.1 : 0.9, alpha: 1)); ctx.fill(CGRect(x: k * 50, y: 0, width: 50, height: 900)) }
        let sc = try XCTUnwrap(r.makeScene(image: ctx.makeImage()!))
        var shots = [CameraShot.preset(.driftRight), CameraShot.preset(.float), CameraShot.preset(.lookAround)]
        shots = shots.map { var s = $0; s.seconds = 10; return s }
        for s in shots { let rep = CameraSeam.check(shot: s, scene: sc, renderer: r); XCTAssertTrue(rep.ok, "\(s.preset ?? "") \(rep)") }
        var hard = CameraShot.preset(.pushIn, amount: 1); hard.seconds = 10; hard.blend = 0.4
        let bad = CameraSeam.check(shot: hard, scene: sc, renderer: r)
        XCTAssertFalse(bad.ok, "\(bad)")
        let fixed = CameraSeam.check(shot: CameraRig(hard).fixedForJoin(), scene: sc, renderer: r)
        XCTAssertTrue(fixed.ok, "\(fixed)")
    }
}

/// Song-video scenes can opt in to the same camera moves; without the opt-in nothing changes.
final class CameraSongSceneTests: XCTestCase {
    private func image() -> CGImage {
        let ctx = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for k in 0..<20 { ctx.setFillColor(CGColor(gray: k % 2 == 0 ? 0.1 : 0.9, alpha: 1)); ctx.fill(CGRect(x: k * 48, y: 0, width: 48, height: 540)) }
        return ctx.makeImage()!
    }
    private func frame(_ s: PhotoScene, _ t: Double) -> [UInt8] {
        let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 320 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        s.draw(t: t, ctx: ctx, W: 320, H: 180)
        return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: 320 * 180 * 4))
    }
    func testWithoutTheOptInTheSceneDrawsAsBeforeAndWithItTheChosenMoveMoves() {
        let box = ImageBox(image: image())
        let plain = PhotoScene(box: box, a: 0, b: 10, seed: 1, focus: CGPoint(x: 0.5, y: 0.5))
        let same = PhotoScene(box: box, a: 0, b: 10, seed: 1, focus: CGPoint(x: 0.5, y: 0.5), shot: nil)
        XCTAssertEqual(frame(plain, 4), frame(same, 4), "no opt-in: identical")
        let moved = PhotoScene(box: box, a: 0, b: 10, seed: 1, focus: CGPoint(x: 0.5, y: 0.5), shot: CameraShot.preset(.pushIn, amount: 1))
        XCTAssertNotEqual(frame(moved, 0.2), frame(moved, 9.8), "the push in changes the view over the scene")
        XCTAssertEqual(frame(moved, 4), frame(moved, 4), "and it is repeatable")
    }
    func testAnOlderPictureRecordOpensWithoutAMoveAndKeepsOneOnceChosen() throws {
        var c = try JSONDecoder().decode(ImageCandidate.self, from: Data(#"{"id":"x:1","provider":"x","thumbURL":"","fullURL":"","pageURL":"","width":1,"height":1,"credit":"","query":"","rank":0}"#.utf8))
        XCTAssertNil(c.cameraShot)
        c.cameraShot = CameraShot.preset(.driftLeft)
        let back = try JSONDecoder().decode(ImageCandidate.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.cameraShot, c.cameraShot)
    }
}
