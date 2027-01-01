import XCTest
import AppKit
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
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("mv-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    static let W = 384, H = 216
    /// A generated clip pinned to its first picture: water over still rocks that ramps up, brightens, dies away and fades back to the start.
    /// `bird` adds a dark animal flying across. `pinned` off gives water that just flows.
    @discardableResult
    func makeWater(_ name: String, seconds: Double = 10, pinned: Bool = true, bird: Bool = false) throws -> URL {
        let W = Self.W, H = Self.H, fps = 24, T = 2048, N = Int(seconds * 24) + 1
        var seed: UInt64 = 7
        func random() -> Float { seed = seed &* 6364136223846793005 &+ 1; return Float(seed >> 40) / Float(1 << 24) - 0.5 }
        func noise(cell: Int) -> [Float] {
            let gw = W / cell + 2, gh = T / cell
            let g = (0..<(gw * gh)).map { _ in random() }
            var out = [Float](repeating: 0, count: W * T)
            for y in 0..<T { for x in 0..<W {
                let cx = x / cell, cy = (y / cell) % gh, fx = Float(x % cell) / Float(cell), fy = Float(y % cell) / Float(cell)
                let a = g[cy * gw + cx] * (1 - fx) + g[cy * gw + cx + 1] * fx, b = g[((cy + 1) % gh) * gw + cx] * (1 - fx) + g[((cy + 1) % gh) * gw + cx + 1] * fx
                out[y * W + x] = a * (1 - fy) + b * fy
            } }
            return out
        }
        let layers: [(t: [Float], speed: Double, strength: Float)] = [(noise(cell: 4), 2.6, 55), (noise(cell: 8), 1.7, 55), (noise(cell: 16), 1.1, 40)]
        func curve(_ t: Double, _ points: [(Double, Double)]) -> Double {
            if t <= points[0].0 { return points[0].1 }
            for (a, b) in zip(points, points.dropFirst()) where t <= b.0 { return a.1 + (b.1 - a.1) * (t - a.0) / (b.0 - a.0) }
            return points.last!.1
        }
        func water(_ phase: Double, _ light: Double, x: Int, y: Int) -> Float {
            let dx = Double(x - 120), dy = Double(y - 80) * 1.6, ex = Double(x - 290), ey = Double(y - 150) * 1.6
            if dx * dx + dy * dy < 900 || ex * ex + ey * ey < 1600 || y < H / 4 { return Float(light) * (60 + 40 * layers[2].t[y * W + x]) }
            var v: Float = 120
            for l in layers {
                var at = Double(y) - l.speed * phase
                at -= (at / Double(T)).rounded(.down) * Double(T)
                let y0 = Int(at) % T, f = Float(at - Double(Int(at)))
                v += l.strength * (l.t[y0 * W + x] * (1 - f) + l.t[((y0 + 1) % T) * W + x] * f)
            }
            return Float(light) * v
        }
        let url = dir.appendingPathComponent(name)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        var phase = 0.0
        let end = seconds
        for f in 0..<N {
            let t = Double(f) / 24
            let speed = pinned ? curve(t, [(0, 0.55), (0.5, 0.9), (1, 1), (end - 1.5, 1), (end - 1, 0.5), (end - 0.5, 0.25), (end, 0.03)]) : 1
            let light = pinned ? curve(t, [(0, 1), (0.5, 1.045), (1.5, 1.06), (2, 1.10), (end - 1, 1.10), (end - 0.5, 1.06), (end, 1.013)]) : 1
            let back = Float(pinned ? min(1, max(0, (t - (end - 0.7)) / 0.7)) : 0)
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &pb)
            let buf = try XCTUnwrap(pb)
            CVPixelBufferLockBaseAddress(buf, [])
            let base = CVPixelBufferGetBaseAddress(buf)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(buf)
            for y in 0..<H { for x in 0..<W {
                var v = water(phase, light, x: x, y: y)
                if back > 0 { v = v * (1 - back) + water(0, 1, x: x, y: y) * back }
                if bird {
                    let bx = Double(x) - (20 + 340 * t / seconds), by = Double(y) - (110 + 20 * sin(t * 2))
                    if bx * bx / 600 + by * by / 220 < 1 { v = 8 }
                }
                let p = base + y * bpr + x * 4, c = UInt8(max(0, min(255, v)))
                p[0] = c; p[1] = c; p[2] = c; p[3] = 255
            } }
            CVPixelBufferUnlockBaseAddress(buf, [])
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            XCTAssertTrue(adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))))
            phase += speed
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    private func smooth(_ x: [Double], _ k: Int) -> [Double] {
        x.indices.map { i in (-(k / 2)...(k / 2)).reduce(0) { $0 + x[(i + $1 + 2 * x.count) % x.count] } / Double(2 * (k / 2) + 1) }
    }
    /// The diagnosis's measures, on the moving part (below the sky).
    private func measure(_ url: URL) throws -> (slowest: Double, light: Double, contrast: Double, repeatStep: Double, stalled: Int, fps: Double, seconds: Double) {
        let g = try Self.greys(url)
        let f = g.frames.map { Array($0[(320 * 60)...]) }, n = f.count, size = f[0].count
        let d = (0..<n).map { i -> Double in var s: Float = 0; for k in 0..<size { s += abs(f[(i + 1) % n][k] - f[i][k]) }; return Double(s) / Double(size) }
        let typical = d.sorted()[n / 2], r = smooth(d, 13)
        var mean = [Float](repeating: 0, count: size)
        for q in f { for k in 0..<size { mean[k] += q[k] / Float(n) } }
        let c = f.map { q -> Double in
            let diff = (0..<size).map { Double(q[$0] - mean[$0]) }, m = diff.reduce(0, +) / Double(size)
            return (diff.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(size)).squareRoot()
        }
        let cs = smooth(c, 13), l = g.frames.map { Double($0.reduce(0, +)) / Double($0.count) }
        return (r.min()! / r.sorted()[n / 2], (l.max()! - l.min()!) / (l.reduce(0, +) / Double(n)), cs.min()! / cs.sorted()[n / 2], d[n - 1] / typical,
                d.filter { $0 < 0.25 * typical }.count, g.fps, Double(n) / g.fps)
    }
    static func greys(_ url: URL) throws -> (frames: [[Float]], fps: Double) {
        let asset = AVURLAsset(url: url)
        let track = try XCTUnwrap(asset.tracks(withMediaType: .video).first)
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                        kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        r.add(o); r.startReading()
        var frames: [[Float]] = []
        while let sb = o.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(pb)
            var g = [Float](repeating: 0, count: 320 * 180)
            for y in 0..<180 { for x in 0..<320 { let p = base + y * bpr + x * 4; g[y * 320 + x] = (Float(p[0]) + 2 * Float(p[1]) + Float(p[2])) / 4 } }
            CVPixelBufferUnlockBaseAddress(pb, .readOnly)
            frames.append(g)
        }
        return (frames, Double(track.nominalFrameRate))
    }

    private func project(_ clip: String, motion: String) -> LoopProject {
        var p = LoopProject(); p.title = "Falls"; p.motion = motion
        p.clips = [clip]; p.clip = clip; p.sceneClips = [clip]
        return p
    }

    // MARK: words, frame rate, saved choices
    func testOnlyTheRightWordsSwitchThingsOn() {
        for yes in ["water pours over the rocks", "a stream and a waterfall", "a creek, a brook, a cascade and a fountain", "waves break on the shore", "smoke curls, firelight by the campfire",
                    "gentle rain", "fog and mist over the river", "no people by the river", "rocks without moss, water rushing past"] { XCTAssertNotNil(WordTriggers.flowWord(in: yes), yes) }
        for no in ["grass sways", "no water anywhere", "without any smoke", "the rain has stopped", "there isn't a river", "the flag waves in the wind", "a fire truck", "a rainbow in watercolor", "a firefly", ""] {
            XCTAssertNil(WordTriggers.flowWord(in: no), no)
        }
        func fx(_ t: String) -> [ClipEffect] { WordTriggers.effects(in: t).map(\.effect) }
        XCTAssertEqual(fx("snow is falling on the cabin"), [.snow]); XCTAssertEqual(fx("gently falling snow and glitter"), [.snow, .glitter])
        XCTAssertEqual(fx("sunbeams through the trees"), [.sunRays]); XCTAssertEqual(fx("rays of the sun and sparkling lights"), [.glitter, .sunRays])
        for no in ["a snow-capped mountain", "a snowy owl", "a sunflower at sunset", "no snow", "without glitter", "never any falling snow", "snow is not falling", "sparkling water", "snow on the ground"] {
            XCTAssertEqual(fx(no), [], no)
        }
        XCTAssertEqual(ClipEffect.active(words: "a meadow", ticked: [.snow], off: []), [.snow], "an old tick is kept")
        XCTAssertEqual(ClipEffect.active(words: "falling snow", ticked: [], off: [.snow]), [])
    }

    func testYourWordsAreNeverChanged() {
        let words = "a deer walks out of the frame, no people"
        for keep in [false, true] {
            let loop = ClipWords.plan(playsOnce: false, onceText: "", motion: words, keep: keep)
            XCTAssertTrue(loop.prompt.contains(words)); XCTAssertEqual(loop.words, words); XCTAssertNotNil(loop.note)
        }
        XCTAssertEqual(ClipWords.plan(playsOnce: true, onceText: words, motion: "", keep: false).prompt, words, "Plays once is sent exactly, unwrapped")
    }

    func testWordsThatWillNotWorkAreMadeToWork() {
        let away = ClipWords.plan(playsOnce: false, onceText: "", motion: "the boat sails away", keep: false)
        XCTAssertTrue(away.once); XCTAssertEqual(away.prompt, "the boat sails away"); XCTAssertEqual(away.button, "Keep it looping")
        let kept = ClipWords.plan(playsOnce: false, onceText: "", motion: "the boat sails away", keep: true)
        XCTAssertFalse(kept.once); XCTAssertEqual(kept.button, "Make it play once")
        let loop = ClipWords.plan(playsOnce: true, onceText: "the flag stirs in a seamless loop", motion: "", keep: false)
        XCTAssertFalse(loop.once); XCTAssertTrue(loop.prompt.contains("the flag stirs in a seamless loop"))
        let pan = ClipWords.plan(playsOnce: false, onceText: "", motion: "the camera slowly pans across the river", keep: false)
        XCTAssertFalse(pan.prompt.contains("Static Shot")); XCTAssertTrue(pan.prompt.contains("returns to the exact framing"))
        XCTAssertNil(LoopVideo.wantedWord("the camera slowly pans across the river"), "no smoothing when the camera moves")
        XCTAssertNil(ClipWords.plan(playsOnce: false, onceText: "", motion: "water flows and the grass sways", keep: false).note, "ready")
        XCTAssertTrue(ClipWords.plan(playsOnce: false, onceText: "", motion: "mist, no birds", keep: false).note?.contains("draw it") == true)
        XCTAssertFalse(LoopVideo.clipPrompt(scene: "", motion: "lightning flashes behind the hill").contains("colours stay unchanged"))
    }

    func testOnlyTheAppsOwnWordingIsShortened() {
        let long = String(repeating: "grass sways gently in the wind, ", count: 45) + "end"
        let p = LoopVideo.clipPrompt(scene: "", motion: long, effects: ClipEffect.allCases)
        XCTAssertLessThanOrEqual(OpenRouterVideo.promptLength(p), OpenRouterVideo.promptLimit)
        XCTAssertTrue(p.contains(long))
        let tooLong = String(repeating: "x", count: 2100)
        let plan = ClipWords.plan(playsOnce: false, onceText: "", motion: tooLong, keep: false)
        XCTAssertEqual(plan.prompt, tooLong); XCTAssertTrue(plan.note?.contains("Too long") == true)
        XCTAssertTrue(LoopVideo.clipPrompt(scene: "", motion: "grass sways").hasSuffix("non_diegetic_music: N/A"))
    }

    func testPromptForFlowingWater() {
        let flow = LoopVideo.clipPrompt(scene: "", motion: "water falls over the rocks", seconds: 10, flow: "a waterfall")
        XCTAssertTrue(flow.contains("Water flows at a constant speed over the rocks in continuous, unbroken motion"))
        XCTAssertTrue(flow.contains("10.00-second mark"))
        XCTAssertTrue(LoopVideo.clipPrompt(scene: "", motion: "grass sways").contains("the last frame matches Picture 1"))
        XCTAssertTrue(LoopVideo.motionInstructions().contains("except water"))
    }

    func testOldProjectsAreNeverChangedSilently() throws {
        let old = try JSONDecoder().decode(ClipTrim.self, from: Data(#"{"start":0,"hardCut":true}"#.utf8))
        XCTAssertNil(old.flow)
        var t = old; t.flow = true; t.chosen = true
        XCTAssertEqual(try JSONDecoder().decode(ClipTrim.self, from: JSONEncoder().encode(t)), t)
        try makeWater("clip.mp4", seconds: 5)
        var p = project("clip.mp4", motion: "water falls")
        _ = LoopVideo.checkIfNeeded(&p, dir: dir)
        XCTAssertEqual(p.trims["clip.mp4"]?.flow, true, "a clip you already have follows its words (free, the original is kept)")
        XCTAssertEqual(p.trims["clip.mp4"]?.flowWord, "water")
        LoopVideo.setFlowOff(&p, clip: "clip.mp4", dir: dir, off: true)
        _ = LoopVideo.checkIfNeeded(&p, dir: dir)
        XCTAssertEqual(p.trims["clip.mp4"]?.flow, false, "your Turn off is remembered")
        LoopVideo.setFlowOff(&p, clip: "clip.mp4", dir: dir, off: false)
        XCTAssertEqual(p.trims["clip.mp4"]?.flow, true)
        var once = project("clip.mp4", motion: "water falls"); once.openings["clip.mp4"] = LoopOpening(file: "clip.mp4", end: 5, text: "x")
        XCTAssertFalse(LoopVideo.autoFlow(&once, clip: "clip.mp4", dir: dir), "never a clip that plays once")
    }

    func testStraightCutOnlyWhenTheEndsReallyMatch() throws {
        XCTAssertNotNil(LoopVideo.nativeJoin(try makeWater("same.mp4", seconds: 5)), "ends pinned to the start are joined straight")
        XCTAssertNil(LoopVideo.nativeJoin(try makeWater("runs.mp4", seconds: 5, pinned: false)), "water that never comes back is not cut straight")
    }

    // MARK: the flow loop
    func testSteadyFlowFromAPinnedClip() throws {
        let clip = try makeWater("clip.mp4")
        let raw = try measure(clip)
        XCTAssertLessThan(raw.slowest, 0.6, "the test clip slows down, as the generated ones do")
        XCTAssertGreaterThan(raw.light, 0.05)
        let made = try XCTUnwrap(FlowLoop.file(for: clip))
        XCTAssertEqual(made.lastPathComponent, "flow-clip.mp4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.path), "the original is kept")
        let m = try measure(made)
        print(String(format: "FLOW before: slowest %.2f light %.1f%% contrast %.2f repeat %.2fx", raw.slowest, raw.light * 100, raw.contrast, raw.repeatStep))
        print(String(format: "FLOW after:  slowest %.2f light %.1f%% contrast %.2f repeat %.2fx, %.1f s, %d stalled", m.slowest, m.light * 100, m.contrast, m.repeatStep, m.seconds, m.stalled))
        XCTAssertGreaterThanOrEqual(m.slowest, 0.9)
        XCTAssertLessThanOrEqual(m.light, 0.02)
        XCTAssertGreaterThanOrEqual(m.contrast, 0.95)
        XCTAssertGreaterThan(m.repeatStep, 0.5); XCTAssertLessThan(m.repeatStep, 1.5)
        XCTAssertEqual(m.stalled, 0); XCTAssertEqual(m.fps, 24, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(m.seconds, 3)
        // a newer clip (or a changed part) is made again
        XCTAssertNotEqual(FlowLoop.file(for: clip, within: (1, 9)), made)
        XCTAssertEqual(FlowLoop.files(of: clip).count, 2)
    }

    func testShortClipsStillLoop() throws {
        for seconds in [5.0, 3.0] {
            let clip = try makeWater("c\(Int(seconds)).mp4", seconds: seconds)
            let made = try XCTUnwrap(FlowLoop.file(for: clip), "\(seconds) s")
            XCTAssertGreaterThanOrEqual(try measure(made).seconds, seconds >= 5 ? 2.99 : 1.9)
        }
        XCTAssertNil(FlowLoop.file(for: try makeWater("tiny.mp4", seconds: 1)))
    }

    func testAMovingBirdIsRefused() throws {
        try makeWater("bird.mp4", bird: true)
        var p = project("bird.mp4", motion: "water falls")
        p.trims["bird.mp4"] = ClipTrim()
        LoopVideo.autoFlow(&p, clip: "bird.mp4", dir: dir)
        XCTAssertEqual(p.trims["bird.mp4"]?.flow, false)
        XCTAssertEqual(p.trims["bird.mp4"]?.flowRefused, true)
        try makeWater("plain.mp4")
        p.trims["plain.mp4"] = ClipTrim(); p.clips.append("plain.mp4")
        LoopVideo.autoFlow(&p, clip: "plain.mp4", dir: dir)
        XCTAssertEqual(p.trims["plain.mp4"]?.flow, true, "water alone is not taken for an animal")
    }

    func testPreviewPainterScenesAndExportAgree() async throws {
        let clip = try makeWater("clip.mp4")
        var p = project("clip.mp4", motion: "water falls")
        p.trims["clip.mp4"] = ClipTrim(hardCut: true); p.trims["clip.mp4"]?.flow = true
        p.hours = LoopVideo.tenMinutes; p.cards = .none; p.sharpenClips = false
        let painter = LoopVideo.LoopPainter(clip: clip, W: 320, H: 180, title: nil, trim: p.trims["clip.mp4"]!, sharpen: false)
        XCTAssertEqual(painter.fps, 24)
        XCTAssertEqual(painter.blend?.drift, SIMD3<Float>(repeating: 1), "no colour step is added")
        XCTAssertEqual(painter.fade, 0)
        let made = try XCTUnwrap(FlowLoop.file(for: clip))
        XCTAssertEqual(painter.period, try measure(made).seconds, accuracy: 0.02)

        let preview = dir.appendingPathComponent("preview.mp4")
        try await LoopVideo.makePreview(clip: clip, output: preview, trim: p.trims["clip.mp4"]!, width: 320, height: 180, sharpen: false)
        let pm = try measure(preview)
        XCTAssertEqual(pm.fps, 24, accuracy: 0.1); XCTAssertEqual(pm.stalled, 0, "no picture is shown twice")

        let plan = try XCTUnwrap(LoopVideo.plan(p))
        XCTAssertEqual(LoopVideo.SceneTimeline(p, plan: plan, dir: dir, W: 320, H: 180, title: nil).fps, 24)
        let out = dir.appendingPathComponent("long.mp4")
        try await LoopVideo.render(p, dir: dir, output: out, W: 320, H: 180) { _, _ in }
        let asset = AVURLAsset(url: out)
        XCTAssertEqual(CMTimeGetSeconds(asset.duration), 600, accuracy: 1)
        XCTAssertEqual(Double(try XCTUnwrap(asset.tracks(withMediaType: .video).first).nominalFrameRate), 24, accuracy: 0.1)
        // the same picture at the same moment, in the preview and in the finished video (12 s in: the second time round, after the opening)
        func picture(_ u: URL, _ t: Double) throws -> [UInt8] {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
            let img = try g.copyCGImage(at: CMTime(value: CMTimeValue((t * 24).rounded()), timescale: 24), actualTime: nil)
            var px = [UInt8](repeating: 0, count: 320 * 180)
            CGContext(data: &px, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 320, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                .draw(img, in: CGRect(x: 0, y: 0, width: 320, height: 180))
            return px
        }
        let period = (painter.period * 24).rounded() / 24, at = 1.0
        let a = try picture(preview, at), b = try picture(out, at + period * (12 / period).rounded(.up))
        XCTAssertLessThan(Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count), 3)
    }

    func testAMusicVideoPlaysTheSameFlowLoopAt24() async throws {
        let clip = try makeWater("clip.mp4", seconds: 6)
        let src = FrameComposer.repeating(clip, start: 0, end: nil, flow: true, maxPixel: 384, sharpenFor: nil)
        XCTAssertEqual(src.blendOverride, 0)
        let made = try XCTUnwrap(FlowLoop.file(for: clip))
        XCTAssertEqual(src.playSeconds, try measure(made).seconds, accuracy: 0.05)
        XCTAssertNil(src.looped(at: src.playSeconds + 0.01, sceneLength: 20, always: true).over, "straight round, no dissolve")
        XCTAssertNil(FrameComposer.repeating(clip, start: 0, end: nil, flow: false, maxPixel: 384, sharpenFor: nil).blendOverride)

        let line = LyricLine(id: 0, text: "Water", words: [TimedWord(text: "Water", start: 0.5, end: 2)])
        let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("scene.png"))
        var cand = ImageCandidate(id: "local:1", provider: "local", thumbURL: "", fullURL: "", pageURL: "", width: 320, height: 180, credit: "", query: "", rank: 0)
        cand.fullFile = "scene.png"
        let song = dir.appendingPathComponent("audio.wav")
        try AmbientRenderer.exportAudio(mix: AmbientMix.fromPreset(AmbientCatalog.presets[0]), seconds: 12, format: .wav, ending: .fadeOut, to: song)
        var sec = PhotoSection(id: 0, start: 0, end: 12, lineIDs: [0], queries: [], candidates: [cand], selected: 0, seed: 1)
        var made6 = SectionClip(); made6.file = "clip.mp4"; made6.seconds = 6
        sec.clips = [made6]; sec.useClips = true; sec.repeatClips = true; sec.smoothFlow = true
        let blank = PhotoSection(id: -1, start: 0, end: 0, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 1)
        var plan = Plan(title: "Falls", subject: "", audioPath: song.path, audioFile: "audio.wav", songDuration: 12, lines: [line], intro: blank, sections: [sec], description: "", style: "", introDuration: 0, audioOffset: 0, alignmentCoverage: 1)
        plan.showTitleCard = false; plan.showCaptions = false
        let out = dir.appendingPathComponent("music.mp4")
        var settings = VideoSettings(height: 180); settings.width = 320
        try await VideoRenderer.render(plan: plan, work: dir, output: out, settings: settings)
        let asset = AVURLAsset(url: out)
        XCTAssertEqual(Double(try XCTUnwrap(asset.tracks(withMediaType: .video).first).nominalFrameRate), 24, accuracy: 0.1)
        let lengths = await VideoRenderer.lengths(of: out)
        XCTAssertEqual(try XCTUnwrap(lengths).video, 12, accuracy: 0.1); XCTAssertEqual(try XCTUnwrap(lengths).audio, 12, accuracy: 0.1, "the song still fits the picture")
        XCTAssertEqual(try measure(out).stalled, 0)
    }

    func testMixedRatesStayAt30() throws {
        let a = try makeWater("a.mp4", seconds: 1)
        XCTAssertEqual(FrameRate.of([a]), 24); XCTAssertEqual(FrameRate.of([]), 30)
    }

    /// Real clips, when MV_FLOW_CLIPS names a folder of them (made in a temporary copy).
    func testRealClips() throws {
        let from = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MV_FLOW_CLIPS"] ?? "/nonexistent")
        let clips = ((try? FileManager.default.contentsOfDirectory(at: from, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "mp4" }
        try XCTSkipIf(clips.isEmpty, "set MV_FLOW_CLIPS to a folder of clips")
        for c in clips.sorted(by: { $0.path < $1.path }) {
            let copy = dir.appendingPathComponent(c.lastPathComponent)
            try FileManager.default.copyItem(at: c, to: copy)
            let raw = try MotionReport(copy)
            let made = try XCTUnwrap(FlowLoop.file(for: copy))
            let after = try MotionReport(made)
            print("REAL \(c.lastPathComponent) refused=\(LoopVideo.flowWouldGhost(copy, trim: ClipTrim())) straightCut=\(LoopVideo.nativeJoin(copy) != nil)")
            print("REAL   clip \(raw.line)")
            print("REAL   flow \(after.line)")
        }
    }
}
