import XCTest
import CoreGraphics
import ImageIO
@testable import MVCore

/// "Fly from one spot to another": the landing picture can never show two birds, and a paid half is never bought twice.
final class FlightTests: XCTestCase {
    /// A textured green scene with red birds at the given places (fractions across).
    private func scene(birds: [Double], shift: CGFloat = 0, zoom: CGFloat = 1) -> Data {
        let w = 1366, h = 768
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.translateBy(x: 683 + shift, y: 384); ctx.scaleBy(x: zoom, y: zoom); ctx.translateBy(x: -683, y: -384)
        var rng = SystemRandomSeed(7)
        ctx.setFillColor(CGColor(red: 0.25, green: 0.35, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: -400, y: -400, width: 2200, height: 1600))
        for _ in 0..<700 {
            let x = CGFloat(rng.next() % 1500) - 60, y = CGFloat(rng.next() % 900) - 60, g = 0.2 + CGFloat(rng.next() % 50) / 100
            ctx.setFillColor(CGColor(red: g * 0.7, green: g, blue: g * 0.5, alpha: 1)); ctx.fillEllipse(in: CGRect(x: x, y: y, width: 50, height: 34))
        }
        ctx.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.08, alpha: 1))
        for b in birds { ctx.fillEllipse(in: CGRect(x: CGFloat(b) * 1366 - 40, y: 384 - 28, width: 80, height: 56)) }
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary); CGImageDestinationFinalize(dest)
        return data as Data
    }
    private struct SystemRandomSeed { var s: UInt64; init(_ s: UInt64) { self.s = s }; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s >> 33 } }
    private func red(_ d: Data, at x: Double) -> Bool {
        let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d as CFData, nil)!, 0, nil)!
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: -x * 1366, y: -384, width: 1366, height: 768))
        return px[0] > 180 && px[1] < 80
    }

    func testLandingPictureShowsExactlyOneBirdEvenWhenTheEditorZoomsAndShifts() throws {
        let a = scene(birds: [0.3])
        for b in [scene(birds: [0.7]), scene(birds: [0.7], shift: 40, zoom: 1.08)] {
            let out = try XCTUnwrap(Flight.composite(a: a, b: b, bird: CGPoint(x: 0.3, y: 0.5), spot: CGPoint(x: 0.7, y: 0.5)))
            XCTAssertFalse(red(out, at: 0.3), "the old spot is empty"); XCTAssertTrue(red(out, at: 0.7))
        }
    }

    func testATwoBirdPictureIsNeverReturned() {
        let a = scene(birds: [0.3])
        XCTAssertNil(Flight.composite(a: a, b: scene(birds: [0.3, 0.7]), bird: CGPoint(x: 0.3, y: 0.5), spot: CGPoint(x: 0.7, y: 0.5)))
        XCTAssertNil(Flight.composite(a: a, b: a, bird: CGPoint(x: 0.3, y: 0.5)), "nothing moved")
        XCTAssertNil(Flight.composite(a: a, b: scene(birds: [0.7])), "without knowing where the bird is it can't be checked")
    }

    func testAFailedSecondHalfResumesWithoutBuyingTheFirstAgain() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("flight-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        setenv("MV_PICTURES_DIR", dir.appendingPathComponent("lib").path, 1); setenv("MV_SPEND_FILE", dir.appendingPathComponent("spend.json").path, 1)
        defer { unsetenv("MV_PICTURES_DIR"); unsetenv("MV_SPEND_FILE"); try? FileManager.default.removeItem(at: dir) }
        try scene(birds: [0.3]).write(to: dir.appendingPathComponent("a.jpg")); try scene(birds: [0.7]).write(to: dir.appendingPathComponent("b.jpg"))
        let half = dir.appendingPathComponent("half.mp4")
        try LoopGhostTests.makeClip(half, bird: .none, seconds: 5, cloudSpeed: 0)
        let bytes = try Data(contentsOf: half)
        var p = LoopProject(); p.pictures = ["a.jpg"]; p.picture = "a.jpg"; p.landings = ["a.jpg": "b.jpg"]; p.allowTravel = true
        var orders: [(Data, Data)] = []
        do {
            try await LoopVideo.makeFlightClip(&p, dir: dir, landing: "b.jpg", config: Config(), onPhase: nil, generate: { _, f, l, onJob in
                orders.append((f, l))
                if orders.count == 2 { throw MVError("network") }
                try onJob("job1"); return OpenRouterVideo.Clip(data: bytes, costUSD: 0.1, jobID: "job1")
            })
            XCTFail("the second half should fail")
        } catch { }
        try await LoopVideo.makeFlightClip(&p, dir: dir, landing: "b.jpg", config: Config(), onPhase: nil, generate: { _, f, l, _ in
            orders.append((f, l)); return OpenRouterVideo.Clip(data: bytes, costUSD: 0.1, jobID: "job2")
        })
        XCTAssertEqual(orders.count, 3, "first half ordered once; second tried twice")
        XCTAssertEqual(orders[2].0, orders[0].1, "the way back starts on the landing picture"); XCTAssertEqual(orders[2].1, orders[0].0, "and ends on the first")
        XCTAssertEqual(p.videoUSD, 0.2, accuracy: 0.0001)
        let clip = try XCTUnwrap(p.clip)
        XCTAssertEqual(p.clipFlights[clip], "b.jpg"); XCTAssertEqual(p.trims[clip]?.start, 0); XCTAssertNil(p.trims[clip]?.end, "never cut down")
        XCTAssertEqual(SmallFrames(dir.appendingPathComponent(clip)).length, 10, accuracy: 0.3)
    }
}
