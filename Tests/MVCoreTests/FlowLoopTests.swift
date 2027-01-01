import XCTest
import AVFoundation
@testable import MVCore

/// How much the picture changes from one frame to the next, all the way round a clip that repeats (the last step is last frame → first frame).
struct MotionReport {
    var steps: [Double], detail: [Double], fps: Double
    var median: Double { steps.sorted()[steps.count / 2] }
    var wrap: Double { steps.last! / median }
    var worst: Double { steps.max()! / median }
    var worstAt: Double { Double(steps.firstIndex(of: steps.max()!)!) / fps }
    var still: Int { steps.filter { $0 < median * 0.25 }.count }            // frames that hardly move: a stutter in moving water
    var softest: Double { detail.min()! / detail.sorted()[detail.count / 2] }     // < 1: some frame is blurrier than usual
    var line: String {
        String(format: "%4d frames @%.0f  step %.2f  repeat %.2fx  worst %.2fx at %.2f s  stalled %d  softest %.2f",
               steps.count, fps, median, wrap, worst, worstAt, still, softest)
    }

    /// Every decoded frame as 320 × 180 grey.
    init(_ url: URL) throws {
        let W = 320, H = 180
        let asset = AVURLAsset(url: url)
        let track = try XCTUnwrap(asset.tracks(withMediaType: .video).first)
        fps = Double(track.nominalFrameRate)
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                        kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        r.add(o); r.startReading()
        var frames: [[Float]] = []
        while let sb = o.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(pb)
            var g = [Float](repeating: 0, count: W * H)
            for y in 0..<H { for x in 0..<W { let p = base + y * bpr + x * 4; g[y * W + x] = (Float(p[0]) + 2 * Float(p[1]) + Float(p[2])) / 4 } }
            CVPixelBufferUnlockBaseAddress(pb, .readOnly)
            frames.append(g)
        }
        XCTAssertGreaterThan(frames.count, 2)
        steps = frames.indices.map { i in
            let a = frames[i], b = frames[(i + 1) % frames.count]
            var s: Float = 0
            for k in a.indices { s += abs(a[k] - b[k]) }
            return Double(s) / Double(a.count)
        }
        detail = frames.map { a in
            var s: Float = 0
            for y in 0..<H { for x in 1..<W { s += abs(a[y * W + x] - a[y * W + x - 1]) } }
            return Double(s) / Double(H * (W - 1))
        }
    }
}

final class FlowLoopTests: XCTestCase {
    func testPlanComesRoundWithoutSkipping() {
        let p = FlowLoop.plan(frames: 240, overlap: 48)
        XCTAssertEqual(p.count, 192)
        XCTAssertEqual(p[0], FlowLoop.Step(head: 0, tail: 192, headWeight: 0))     // after step 191 (frame 191) comes frame 192
        XCTAssertEqual(p[24], FlowLoop.Step(head: 24, tail: 216, headWeight: 0.5))
        XCTAssertEqual(p[47].tail, 239)
        XCTAssertEqual(p[48], FlowLoop.Step(head: 48, tail: nil, headWeight: 1))
        XCTAssertEqual(p.last, FlowLoop.Step(head: 191, tail: nil, headWeight: 1))
    }

    func testPlanLimitsTheOverlap() {
        XCTAssertEqual(FlowLoop.plan(frames: 100, overlap: 90).count, 50)
        XCTAssertEqual(FlowLoop.plan(frames: 100, overlap: 0).count, 100)
        XCTAssertTrue(FlowLoop.plan(frames: 0, overlap: 10).isEmpty)
    }

    private var outDir: URL {
        let u = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MV_FLOW_OUT"] ?? NSTemporaryDirectory() + "mv-flowloop")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Water running steadily down over still rocks: it never returns to where it began.
    private func makeWater(_ url: URL, seconds: Int) async throws {
        let W = 640, H = 360, fps = 24, T = 1024
        var seed: UInt64 = 7
        func random() -> Float { seed = seed &* 6364136223846793005 &+ 1; return Float(seed >> 40) / Float(1 << 24) }
        // soft noise, tall enough that the flow never repeats within the clip
        func noise(cell: Int) -> [Float] {
            let gw = W / cell + 2, gh = T / cell + 2
            let g = (0..<(gw * gh)).map { _ in random() }
            var out = [Float](repeating: 0, count: W * T)
            for y in 0..<T { for x in 0..<W {
                let cx = x / cell, cy = y / cell, fx = Float(x % cell) / Float(cell), fy = Float(y % cell) / Float(cell)
                let a = g[cy * gw + cx] * (1 - fx) + g[cy * gw + cx + 1] * fx, b = g[(cy + 1) * gw + cx] * (1 - fx) + g[(cy + 1) * gw + cx + 1] * fx
                out[y * W + x] = a * (1 - fy) + b * fy
            } }
            return out
        }
        let coarse = noise(cell: 14), fine = noise(cell: 5)
        let rocks: [(x: Float, y: Float, r: Float)] = [(140, 120, 60), (430, 200, 80), (260, 300, 45), (560, 70, 40)]

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for f in 0..<(seconds * fps) {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &pb)
            let buf = try XCTUnwrap(pb)
            CVPixelBufferLockBaseAddress(buf, [])
            let base = CVPixelBufferGetBaseAddress(buf)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(buf)
            for y in 0..<H { for x in 0..<W {
                let a = coarse[((y - f * 3) & (T - 1)) * W + x], b = fine[((y - f * 5) & (T - 1)) * W + x]
                var v = 70 + 110 * a + 60 * b
                var wet = true
                for rock in rocks {
                    let dx = Float(x) - rock.x, dy = (Float(y) - rock.y) * 1.6
                    if dx * dx + dy * dy < rock.r * rock.r { v = 45 + 30 * coarse[y * W + x]; wet = false }
                }
                let p = base + y * bpr + x * 4
                p[0] = UInt8(min(255, wet ? v + 20 : v)); p[1] = UInt8(min(255, v)); p[2] = UInt8(min(255, wet ? v * 0.8 : v)); p[3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(buf, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            XCTAssertTrue(adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    /// Today's join (what the app chooses for a new clip, drawn by the app's own painter) against the flow loop.
    private func compare(_ clip: URL, name: String) async throws -> (raw: MotionReport, today: MotionReport, flow: [Double: MotionReport]) {
        let work = outDir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: work)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: clip, to: work.appendingPathComponent("clip.mp4"))
        let copy = work.appendingPathComponent("clip.mp4")
        var p = LoopProject()
        LoopVideo.applyCheck(&p, clip: "clip.mp4", dir: work)
        let trim = p.trims["clip.mp4"] ?? ClipTrim()
        let today = work.appendingPathComponent("today.mp4")
        try await LoopVideo.makePreview(clip: copy, output: today, trim: trim, width: 960, height: 540, sharpen: false)
        let raw = try MotionReport(copy), t = try MotionReport(today)
        print("[\(name)] today's trim: start \(trim.start) end \(String(describing: trim.end)) blend \(String(describing: trim.blend)) hardCut \(trim.hardCut == true)")
        print("[\(name)] raw clip    \(raw.line)")
        print("[\(name)] today       \(t.line)")
        var flow: [Double: MotionReport] = [:]
        for n in [1.0, 2.0, 3.0] where n * 2 < Double(raw.steps.count) / raw.fps {
            let u = work.appendingPathComponent("flow-\(Int(n))s.mp4")
            let count = try await FlowLoop.render(clip: copy, output: u, overlapSeconds: n)
            let m = try MotionReport(u)
            XCTAssertEqual(m.steps.count, count)
            XCTAssertEqual(count, raw.steps.count - Int((n * raw.fps).rounded()))
            print("[\(name)] flow \(Int(n)) s    \(m.line)")
            flow[n] = m
        }
        return (raw, t, flow)
    }

    func testFlowLoopOnMovingWater() async throws {
        let u = outDir.appendingPathComponent("synthetic-water.mp4")
        try await makeWater(u, seconds: 10)
        let r = try await compare(u, name: "water")
        XCTAssertGreaterThan(r.raw.wrap, 1.5, "cutting straight back is a jump")
        XCTAssertLessThan(try XCTUnwrap(r.flow[2]).wrap, 1.25, "the flow loop comes round like any other frame")
        XCTAssertLessThan(try XCTUnwrap(r.flow[2]).worst, 1.35)
    }

    /// Real clips, when MV_FLOW_CLIPS names a folder of them.
    func testFlowLoopOnRealClips() async throws {
        let dir = try XCTUnwrap(ProcessInfo.processInfo.environment["MV_FLOW_CLIPS"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: "/nonexistent"))
        let clips = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "mp4" }
        try XCTSkipIf(clips.isEmpty, "set MV_FLOW_CLIPS to a folder of clips")
        for c in clips.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) { _ = try await compare(c, name: c.deletingPathExtension().lastPathComponent) }
    }
}
