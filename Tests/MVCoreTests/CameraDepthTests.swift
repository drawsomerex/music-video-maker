import XCTest
import CoreGraphics
import CryptoKit
@testable import MVCore

/// Depth for the 3D look: which source is chosen, the free built-in guess, the saved sidecar and its fingerprint, and the careful model download.
final class CameraDepthTests: XCTestCase {
    private func folder() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("depth-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }
    private func landscape(_ dir: URL, name: String = "p.png", shade: CGFloat = 0.6) throws -> URL {
        let ctx = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.5, green: 0.7, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 180, width: 640, height: 180))
        ctx.setFillColor(CGColor(red: shade, green: 0.4, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 180))
        let u = dir.appendingPathComponent(name)
        let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
        return u
    }

    func testTheBestAvailableSourceIsChosen() {
        XCTAssertEqual(DepthSourceKind.choose(hasEmbedded: true, modelInstalled: true), .embedded, "the photo's own depth is true depth")
        XCTAssertEqual(DepthSourceKind.choose(hasEmbedded: false, modelInstalled: true), .model)
        XCTAssertEqual(DepthSourceKind.choose(hasEmbedded: false, modelInstalled: false), .light, "no download needed to get a 3D look")
        XCTAssertEqual(DepthSourceKind.choose(hasEmbedded: false, modelInstalled: true, wantModel: false), .light)
    }
    func testTheBuiltInGuessAlwaysGivesAUsableMapWithTheGroundNearerThanTheSky() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let m = try XCTUnwrap(DepthEstimator.light(try landscape(dir)))
        XCTAssertTrue(m.isValid); XCTAssertEqual(m.width, 256)
        XCTAssertEqual(Double(m.height) / Double(m.width), 360.0 / 640, accuracy: 0.02)
        func row(_ y: Int) -> Double { (0..<m.width).map { Double(m.pixels[y * m.width + $0]) }.reduce(0, +) / Double(m.width) }
        XCTAssertGreaterThan(row(m.height - 4), row(4) + 6000, "the bottom of a landscape is nearer than the top")
        XCTAssertNil(DepthEstimator.light(dir.appendingPathComponent("missing.png")), "no picture, no map, and no crash")
    }
    func testEnsureUsesTheLightGuessWhenTheModelIsNotInstalledAndSavesIt() throws {
        let dir = try folder(), models = try folder(); defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: models) }
        setenv("MV_DEPTH_MODEL_DIR", models.path, 1); defer { unsetenv("MV_DEPTH_MODEL_DIR") }
        XCTAssertFalse(DepthModel.isInstalled)
        let pic = try landscape(dir)
        let (map, settings) = try XCTUnwrap(DepthEstimator.ensure(picture: pic, settings: CameraDepth(strength: 0.5)))
        XCTAssertTrue(map.isValid); XCTAssertEqual(settings.source, "light"); XCTAssertNotNil(settings.hash)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CameraDepthStore.sidecar(for: pic).path))
        // saved, and found again for the same picture
        let again = try XCTUnwrap(CameraDepthStore.load(for: pic, settings: settings))
        XCTAssertEqual(again.width, map.width)
        for (a, b) in zip(again.pixels.prefix(2000), map.pixels.prefix(2000)) { XCTAssertEqual(Int(a), Int(b), accuracy: 257) }
    }
    func testAChangedPictureNeedsNewDepth() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let pic = try landscape(dir)
        let (_, s) = try XCTUnwrap(DepthEstimator.ensure(picture: pic, settings: CameraDepth(strength: 0.5)))
        XCTAssertNotNil(CameraDepthStore.load(for: pic, settings: s))
        _ = try landscape(dir, shade: 0.2)                                        // the same file, a different picture (fixed, sharpened…)
        XCTAssertNil(CameraDepthStore.load(for: pic, settings: s), "the saved depth belongs to the old picture")
        XCTAssertNil(CameraDepthStore.load(for: pic, settings: CameraDepth()), "no depth chosen: nothing is loaded")
    }
    func testNormalizingStretchesAndIgnoresBadNumbers() {
        let m = DepthMap.normalized([0, .nan, 1, .infinity, 0.5, 0.25, 0.75, 1], width: 4, height: 2, soften: 0)
        XCTAssertNotNil(m); XCTAssertNil(DepthMap.normalized([1, 2], width: 4, height: 2))
        XCTAssertNotNil(DepthMap.normalized([Float](repeating: 3, count: 16), width: 4, height: 4), "a flat map is fine")
    }

    // MARK: the download
    func testTheListingParsesAndOnlyTheSmallModelIsFetched() {
        let json = #"[{"type":"file","path":"DepthAnythingV2SmallF16.mlpackage/Manifest.json","size":617},{"type":"file","path":"DepthAnythingV2SmallF16.mlpackage/Data/com.apple.CoreML/weights/weight.bin","size":49419072,"lfs":{"oid":"fa60","size":49419072}},{"type":"file","path":"DepthAnythingV2SmallF32.mlpackage/Manifest.json","size":617},{"type":"directory","path":"x"}]"#
        let items = try? XCTUnwrap(DepthModel.parseListing(Data(json.utf8)))
        XCTAssertEqual(items?.count, 2); XCTAssertEqual(items?.last?.sha256, "fa60")
        XCTAssertNil(DepthModel.parseListing(Data("nonsense".utf8)))
    }
    func testADownloadThatFailsItsChecksumIsRefusedAndNothingIsInstalled() async throws {
        let web = try folder(), models = try folder(); defer { try? FileManager.default.removeItem(at: web); try? FileManager.default.removeItem(at: models) }
        let pkg = "DepthAnythingV2SmallF16.mlpackage/Data/com.apple.CoreML/model.mlmodel"
        let resolve = web.appendingPathComponent("apple/coreml-depth-anything-v2-small/resolve/main/" + pkg)
        try FileManager.default.createDirectory(at: resolve.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not really a model".utf8).write(to: resolve)
        let api = web.appendingPathComponent("api/models/apple/coreml-depth-anything-v2-small/tree"); try FileManager.default.createDirectory(at: api, withIntermediateDirectories: true)
        let listing = #"[{"type":"file","path":"\#(pkg)","size":18,"lfs":{"oid":"0000000000000000000000000000000000000000000000000000000000000000"}}]"#
        try Data(listing.utf8).write(to: api.appendingPathComponent("main"))
        let port = Int.random(in: 20000...40000)
        let server = Process(); server.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); server.arguments = ["-I", "-m", "http.server", "\(port)", "--bind", "127.0.0.1"]; server.currentDirectoryURL = web
        server.standardOutput = FileHandle.nullDevice; server.standardError = FileHandle.nullDevice
        try server.run(); defer { server.terminate() }
        var up = false
        for _ in 0..<40 where !up { if (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/")!)) != nil { up = true } else { try await Task.sleep(nanoseconds: 250_000_000) } }
        try XCTSkipUnless(up, "the little test server did not start")
        setenv("MV_DEPTH_MODEL_DIR", models.path, 1); setenv("MV_DEPTH_MODEL_HOST", "http://127.0.0.1:\(port)", 1)
        defer { unsetenv("MV_DEPTH_MODEL_DIR"); unsetenv("MV_DEPTH_MODEL_HOST") }
        do { try await DepthModel.install { _ in }; XCTFail("a download with the wrong checksum must be refused") }
        catch { XCTAssertTrue("\(error)".contains("safety check"), "\(error)") }
        XCTAssertFalse(DepthModel.isInstalled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.appendingPathComponent(pkg).path), "the bad file is not kept")
    }
}
