import XCTest
import CoreGraphics
import ImageIO
@testable import MVCore

/// Real-world check, only when MV_REAL_CAMERA_TEST=<folder with a picture.png> is set: downloads the real depth model (MV_DEPTH_MODEL_DIR), measures depth and saves frames.
final class CameraRealWorldTests: XCTestCase {
    func testRealPictureWithRealModel() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dirPath = env["MV_REAL_CAMERA_TEST"], let out = env["MV_REAL_CAMERA_OUT"] else { throw XCTSkip("not asked") }
        let dir = URL(fileURLWithPath: dirPath), outDir = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let pic = dir.appendingPathComponent("picture.png")
        func save(_ img: CGImage, _ name: String) { let d = CGImageDestinationCreateWithURL(outDir.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d) }
        var t = Date()
        let (light, _) = try XCTUnwrap(DepthEstimator.ensure(picture: pic, settings: CameraDepth(strength: 0.5), wantModel: false, force: true))
        print("LIGHT depth \(Date().timeIntervalSince(t)) s")
        if !DepthModel.isInstalled {
            t = Date(); var last = -1
            try await DepthModel.install { p in let k = Int(p * 10); if k != last { last = k; print("download \(Int(p * 100))%") } }
            print("DOWNLOAD+COMPILE \(Date().timeIntervalSince(t)) s")
        }
        XCTAssertTrue(DepthModel.isInstalled)
        t = Date()
        let (model, s) = try XCTUnwrap(DepthEstimator.ensure(picture: pic, settings: CameraDepth(strength: 0.5), wantModel: true, force: true))
        print("MODEL depth \(Date().timeIntervalSince(t)) s source=\(s.source) \(model.width)x\(model.height)")
        XCTAssertEqual(s.source, "model")
        let r = try XCTUnwrap(CameraRenderer.shared)
        let img = try XCTUnwrap(loadImage(pic, maxPixel: 2048))
        for (name, d) in [("light", light), ("model", model)] {
            save(depthPreview(d), "depth-\(name).png")
            let sc = try XCTUnwrap(r.makeScene(image: img, depth: d))
            var shot = CameraShot.preset(.float, amount: 1); shot.depth.strength = 0.8
            let rig = CameraRig(shot)
            for (i, u) in [0.0, 0.25, 0.5, 0.75].enumerated() { save(try XCTUnwrap(r.image(sc, depth: shot.depth, layers: [.init(rig.frame(at: u))], width: 960, height: 540)), "float-\(name)-\(i).png") }
        }
        // a real clip with depth, timed
        var shot = CameraShot.preset(.float); shot.seconds = 10; shot.depth.strength = 0.6
        t = Date()
        try await LoopVideo.makeCameraClip(shot: shot, picture: pic, depth: model, output: outDir.appendingPathComponent("float-3d.mp4"))
        print("CLIP 10 s 3D render \(Date().timeIntervalSince(t)) s")
    }
}
func depthPreview(_ m: DepthMap) -> CGImage {
    let prov = CGDataProvider(data: Data(m.pixels.map { UInt8($0 >> 8) }) as CFData)!
    return CGImage(width: m.width, height: m.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: m.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}
