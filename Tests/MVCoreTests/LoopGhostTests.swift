import XCTest
import AVFoundation
import CoreGraphics
import AppKit
@testable import MVCore

/// Ghosts at the loop's join: a moving bird shows twice in a plain dissolve; clouds do not count as a subject; the bird is kept out of the slow
/// dissolve; clips without a subject are drawn exactly as before. The clips are made here (a synthetic "bird" over a sky with sliding clouds).
final class LoopGhostTests: XCTestCase {
    enum Bird { case none, still, flying }
    /// A 480 × 270 clip: a sky with soft clouds sliding right, and (optionally) a bright bird that rests at spot A, flies to spot B, rests, and flies back (8 s cycle).
    static func makeClip(_ url: URL, bird: Bird, seconds: Double = 16, cloudSpeed: Double = 6, fps: Int = 24, wholeSkySlides: Bool = false) throws {
        try? FileManager.default.removeItem(at: url)
        let w = 480, h = 270
        let wr = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let inp = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000]])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: inp, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        wr.add(inp); wr.startWriting(); wr.startSession(atSourceTime: .zero)
        func S(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        for i in 0..<Int(seconds * Double(fps)) {
            let t = Double(i) / Double(fps)
            while !inp.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            var pb: CVPixelBuffer?; CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            for y in 0..<h { let v = 0.32 + 0.25 * Double(y) / Double(h); ctx.setFillColor(CGColor(red: v * 0.6, green: v * 0.8, blue: v, alpha: 1)); ctx.fill(CGRect(x: 0, y: y, width: w, height: 1)) }
            // clouds: soft grey-white blobs sliding right, wrapping round
            for k in 0..<7 {
                let cx = (Double(k) * 97 + cloudSpeed * t).truncatingRemainder(dividingBy: Double(w + 240)) - 120, cy = 150.0 + Double(k % 3) * 25 - (wholeSkySlides ? 100 : 0)
                for layer in 0..<4 {
                    ctx.setFillColor(CGColor(gray: 0.85, alpha: 0.12)); let r = 70.0 - Double(layer) * 14
                    ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r * 0.35, width: 2 * r, height: r * 0.7))
                }
            }
            if bird != .none {
                let q = t.truncatingRemainder(dividingBy: 8)
                let f = bird == .still ? 0 : (q < 2 ? 0 : (q < 3 ? S(q - 2) : (q < 6 ? 1 : (q < 7 ? 1 - S(q - 6) : 0))))
                let x = 90 + 290 * f, y = 140 + 30 * sin(f * .pi)
                ctx.setFillColor(CGColor(gray: 0.98, alpha: 1)); ctx.fillEllipse(in: CGRect(x: x - 18, y: y - 10, width: 36, height: 20))
                ctx.setFillColor(CGColor(gray: 0.1, alpha: 1)); ctx.fillEllipse(in: CGRect(x: x + 6, y: y - 3, width: 5, height: 5))
            }
            CVPixelBufferUnlockBaseAddress(pb!, [])
            ad.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
        }
        inp.markAsFinished()
        let d = DispatchSemaphore(value: 0); wr.finishWriting { d.signal() }; d.wait()
        XCTAssertEqual(wr.status, .completed)
    }
    static var cache: [String: URL] = [:]
    func clip(_ bird: Bird, speed: Double = 6, slides: Bool = false) throws -> URL {
        let key = "\(bird)-\(speed)-\(slides)"
        if let u = Self.cache[key], FileManager.default.fileExists(atPath: u.path) { return u }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ghost-test-\(key).mp4")
        try Self.makeClip(u, bird: bird, cloudSpeed: speed, wholeSkySlides: slides)
        Self.cache[key] = u; return u
    }
    /// The loop from 1 s to 11.6 s with the usual 1.6 s dissolve: the bird's 8 s cycle is 2 s out of step at the join (10 s).
    let join = ClipTrim(start: 1, end: 11.6, blend: 1.6)

    func testAMovingBirdIsARiskAndCloudsAreNot() throws {
        let bird = try XCTUnwrap(LoopGhost.check(try clip(.flying), trim: join, useVision: false))
        let still = try XCTUnwrap(LoopGhost.check(try clip(.still), trim: join, useVision: false))
        let clouds = try XCTUnwrap(LoopGhost.check(try clip(.none), trim: join, useVision: false))
        let fast = try XCTUnwrap(LoopGhost.check(try clip(.none, speed: 40), trim: join, useVision: false))
        print(String(format: "ghost risk: flying bird %.2f (left %.2f), resting bird %.2f, clouds %.2f, fast clouds %.2f", bird.risk, bird.left, still.risk, clouds.risk, fast.risk))
        XCTAssertGreaterThan(bird.risk, LoopGhost.noticeable, "a bird in two places at the join shows twice")
        XCTAssertNotNil(bird.subject)
        XCTAssertLessThan(bird.left, bird.risk * 0.5, "kept to its quick fade, far less of it shows twice")
        XCTAssertLessThan(still.risk, 0.1, "a resting bird is in the same place on both sides")
        XCTAssertLessThan(clouds.risk, 0.1); XCTAssertNil(clouds.subject, "sliding clouds are not a subject")
        XCTAssertLessThan(fast.risk, 0.1)
    }

    func testTheRealVisionPathRunsAndAgreesOnClouds() throws {
        let clouds = try XCTUnwrap(LoopGhost.check(try clip(.none), trim: join))
        XCTAssertLessThan(clouds.risk, 0.1)
        let bird = try XCTUnwrap(LoopGhost.check(try clip(.flying), trim: join))
        print(String(format: "with Vision: bird risk %.2f left %.2f subject %@", bird.risk, bird.left, bird.subject == nil ? "none" : "found"))
        XCTAssertTrue(bird.risk.isFinite && bird.left.isFinite)
    }

    func testTheSubjectNeverGetsTheSlowDissolve() throws {
        let u = try clip(.flying, speed: 40, slides: true)
        var t = join
        let plain = try XCTUnwrap(LoopVideo.loopBlend(u, trim: t))
        let r = try XCTUnwrap(LoopGhost.check(u, trim: t, useVision: false))
        t.subject = r.subject
        let fixed = try XCTUnwrap(LoopVideo.loopBlend(u, trim: t))
        let sj = try XCTUnwrap(fixed.subject)
        var inside = 0, changedOutside = 0
        for x in 0..<(LoopBlend.gw * LoopBlend.gh) {
            if sj[x] > 0.5 { inside += 1; XCTAssertEqual(fixed.mask[x], 0, accuracy: 1e-6, "subject square \(x)") }
            else if sj[x] == 0, abs(fixed.mask[x] - plain.mask[x]) > 1e-6 { changedOutside += 1 }
        }
        XCTAssertGreaterThan(inside, 0)
        XCTAssertEqual(changedOutside, 0, "clouds and water far from the subject are blended exactly as before")
    }

    func testTheSubjectHasItsOwnQuickFade() {
        var b = LoopBlend(mask: [Float](repeating: 1, count: LoopBlend.gw * LoopBlend.gh), before: 2, after: 2, drift: SIMD3(repeating: 1), share: 1, score: 1)
        b.fade = 1.6; var sj = [Float](repeating: 0, count: b.mask.count); sj[10] = 1; b.subject = sj; b.mask[10] = 0
        XCTAssertEqual(b.alpha(cell: 10, at: -1), 0, "the subject shows only the end before the start point")
        XCTAssertEqual(b.alpha(cell: 10, at: 0.3), 1, "and only the start 0.25 s after it")
        XCTAssertGreaterThan(b.alpha(cell: 11, at: -1), 0.05, "the rest still dissolves slowly")
        XCTAssertLessThan(b.alpha(cell: 11, at: 0.3), 0.9)
        let off = LoopBlend(mask: b.mask, before: 0, after: 0, drift: SIMD3(repeating: 1), share: 0, score: 1)
        XCTAssertNil(off.subject)
    }

    func testAHardCutHasNoDissolve() throws {
        var t = ClipTrim(start: 1, end: 11, blend: 1.6, hardCut: true)
        let times = LoopVideo.loopTimes(t, length: 16)
        XCTAssertEqual(times.fade, 0); XCTAssertEqual(times.period, 10)
        var b = LoopBlend(mask: [Float](repeating: 0, count: LoopBlend.gw * LoopBlend.gh), before: 0, after: 0, drift: SIMD3(repeating: 1), share: 0, score: 1)
        b.hardCut = true; b.subject = [Float](repeating: 0, count: b.mask.count)
        for u in [-0.5, -0.01] { XCTAssertEqual(b.alpha(cell: 3, at: u), 0) }
        for u in [0.0, 0.3] { XCTAssertEqual(b.alpha(cell: 3, at: u), 1) }
        t.hardCut = false; XCTAssertEqual(LoopVideo.loopTimes(t, length: 16).fade, 1.6)
        let u = try clip(.flying)
        let blend = try XCTUnwrap(LoopVideo.loopBlend(u, trim: ClipTrim(start: 1, end: 11, blend: 1.6, hardCut: true)))
        XCTAssertTrue(blend.score.isFinite)
    }

    func testTheBestLoopDoesNotLengthenTheDissolveForAMovingSubject() throws {
        let u = try clip(.flying)
        let r = try XCTUnwrap(LoopVideo.bestLoop(u))
        print(String(format: "best loop: %.2f–%.2f blend %.2f risk %.2f left %.2f score %.2f", r.trim.start, r.trim.end ?? 16, r.trim.blend ?? 0, r.trim.ghostRisk ?? -1, r.trim.ghostLeft ?? -1, r.score))
        XCTAssertLessThanOrEqual(r.trim.blend ?? 0, LoopVideo.clipBlend + 1e-9, "a subject that moves is not helped by a longer dissolve")
        XCTAssertNotNil(r.trim.ghostRisk, "every new loop has been checked")
        XCTAssertLessThan(r.trim.ghostLeft ?? 1, 0.5)
        // a join chosen without caring is worse than the one found
        let bad = try XCTUnwrap(LoopGhost.check(u, trim: join))
        XCTAssertLessThanOrEqual(r.trim.ghostLeft ?? 1, bad.risk + 1e-9)
    }

    func testClipsWithoutASubjectAreDrawnExactlyAsBefore() throws {
        let u = try clip(.none)
        let r = try XCTUnwrap(LoopVideo.bestLoop(u))
        XCTAssertNil(r.trim.subject)
        var old = r.trim; old.ghostRisk = nil; old.ghostLeft = nil
        let a = LoopVideo.LoopPainter(clip: u, W: 160, H: 90, title: nil, trim: old, sharpen: false)
        let b = LoopVideo.LoopPainter(clip: u, W: 160, H: 90, title: nil, trim: r.trim, sharpen: false)
        for t in [0.0, 0.7, a.period - 0.8, a.period - 0.1] {
            XCTAssertEqual(pixels(a, t), pixels(b, t), "t = \(t)")
        }
        XCTAssertNil(a.blend?.subject)
    }

    func testPreviewFinalAndShortsUseTheSamePainterAndTheSubjectFade() throws {
        let u = try clip(.flying)
        var t = join; let r = try XCTUnwrap(LoopGhost.check(u, trim: t, useVision: false)); t.subject = r.subject
        let painter = LoopVideo.LoopPainter(clip: u, W: 160, H: 90, title: nil, trim: t, sharpen: false)
        XCTAssertNotNil(painter.blend?.subject)
        let s = painter.shot(painter.period - 0.5)              // just before the loop comes round: the map exists and keeps the subject on the end side
        XCTAssertNotNil(s.late)
    }

    func pixels(_ p: LoopVideo.LoopPainter, _ t: Double, W: Int = 160, H: Int = 90) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: W * H * 4)
        let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        p.draw(loopTime: t, ctx: ctx); return px
    }

    // MARK: saving and old projects
    func testOldTrimsStillLoadAndNumbersThatAreNotFiniteAreNeverSaved() throws {
        let old = try JSONDecoder().decode(ClipTrim.self, from: Data(#"{"start":1.5,"end":9,"blend":1.6,"clean":[0,12]}"#.utf8))
        XCTAssertEqual(old.start, 1.5); XCTAssertNil(old.subject); XCTAssertNil(old.ghostRisk); XCTAssertNil(old.hardCut)
        let empty = try JSONDecoder().decode(ClipTrim.self, from: Data("{}".utf8)); XCTAssertEqual(empty, ClipTrim())
        let proj = try JSONDecoder().decode(LoopProject.self, from: Data(#"{"id":"x","title":"T","trims":{"clip.mp4":{"start":0,"end":8}}}"#.utf8))
        XCTAssertEqual(proj.trims["clip.mp4"]?.end, 8)
        var bad = ClipTrim(start: .nan, end: .infinity, blend: .nan); bad.ghostRisk = .nan; bad.ghostLeft = .infinity
        let data = try JSONEncoder().encode(bad)
        let back = try JSONDecoder().decode(ClipTrim.self, from: data)
        XCTAssertNil(back.end); XCTAssertNil(back.ghostRisk); XCTAssertNil(back.ghostLeft); XCTAssertEqual(back.start, 0)
        var good = ClipTrim(start: 1, end: 9, blend: 1, clean: [0, 10], hardCut: true); good.subject = LoopGhost.encode((0..<(LoopBlend.gw * LoopBlend.gh)).map { $0 == 5 }); good.ghostRisk = 0.4; good.ghostLeft = 0.1
        XCTAssertEqual(try JSONDecoder().decode(ClipTrim.self, from: JSONEncoder().encode(good)), good)
        XCTAssertEqual(LoopGhost.cells(good.subject)?.reduce(0, +), 1)
        XCTAssertNil(LoopGhost.cells("not a mask"))
    }

    /// Evidence for the owner: the join before and after, written as PNGs when GHOST_OUT names a folder (otherwise skipped).
    func testWriteTheJoinFramesBeforeAndAfter() throws {
        guard let out = ProcessInfo.processInfo.environment["GHOST_OUT"] else { throw XCTSkip("GHOST_OUT not set") }
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for (name, speed, slides) in [("bird-over-clouds", 6.0, false), ("bird-over-sliding-sky", 40.0, true)] {
            let u = try clip(.flying, speed: speed, slides: slides)
            var after = join; let r = try XCTUnwrap(LoopGhost.check(u, trim: after, useVision: true)); after.subject = r.subject
            var m = after; m.subject = nil
            let before = LoopVideo.LoopPainter(clip: u, W: 480, H: 270, title: nil, trim: m, sharpen: false)
            let fixed = LoopVideo.LoopPainter(clip: u, W: 480, H: 270, title: nil, trim: after, sharpen: false)
            let b = before.blend
            if let sj = fixed.blend?.subject { for row in 8..<19 { print(String(sj[(row * 48)..<(row * 48 + 48)].map { $0 > 0.5 ? "#" : "." })) }; print("alpha A cell u=0.4:", fixed.blend!.alpha(cell: 13 * 48 + 9, at: 0.4), "u=-0.5", fixed.blend!.alpha(cell: 13 * 48 + 9, at: -0.5)) }
            print(String(format: "%@: risk %.2f -> %.2f; slow dissolve %.1f s, share %.2f", name, r.risk, r.left, b?.slowSeconds ?? 0, b?.share ?? 0))
            // a contact sheet: rows = before / after, columns = moments around the join
            let moments = [-0.8, 0.0, 0.4, 0.8, 1.2, 2.0]
            var sheet = [UInt8](repeating: 0, count: 480 * moments.count * 270 * 2 * 4)
            let W = 480 * moments.count, H = 270 * 2
            let ctx = CGContext(data: &sheet, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (row, painter) in [before, fixed].enumerated() { for (col, u) in moments.enumerated() {
                ctx.saveGState(); ctx.translateBy(x: CGFloat(col * 480), y: CGFloat((1 - row) * 270)); painter.drawLoop(u < 0 ? painter.period + u : u, ctx: ctx); ctx.restoreGState()
            } }
            let img = ctx.makeImage()!
            let rep = NSBitmapImageRep(cgImage: img)
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/join-" + name + ".png"))
        }
    }
}
