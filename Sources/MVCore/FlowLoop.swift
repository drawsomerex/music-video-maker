// The flow loop ("Flowing water, fire or smoke"): for things that only move one way. Generated clips are pinned to start and end on the same picture,
// so the water slows nearly to a stop and starts again where the clip repeats. Here the steady middle of the clip is kept and its last seconds are laid
// over its first seconds, so the movement never has to get back to where it started. Made on this Mac from the clip you already have, and saved beside
// it as flow-<clip>.mp4 (the original is kept).
import Foundation
import AVFoundation
import CoreGraphics

public enum FlowLoop {
    // MARK: the steady part
    struct Plan: Equatable { var first: Int; var count: Int; var overlap: Int; var period: Int { count - overlap } }

    private static func smooth(_ x: [Double], _ k: Int) -> [Double] {
        guard !x.isEmpty else { return x }
        let h = k / 2
        return x.indices.map { i in (-h...h).reduce(0) { $0 + x[min(x.count - 1, max(0, i + $1))] } / Double(2 * h + 1) }
    }
    private static func median(_ x: [Double]) -> Double { x.isEmpty ? 0 : x.sorted()[x.count / 2] }

    /// From small grey pictures (96 × 54): the steady part, the overlap and the repeat point. `range` are the pictures that may be used.
    static func plan(_ pics: [[Float]], fps: Double, range: Range<Int>) -> Plan? {
        let pics = Array(pics[range]), n = pics.count
        guard n >= Int(2 * fps), let G = pics.first?.count else { return nil }
        // the most active 30 % of the picture
        var act = [Float](repeating: 0, count: G)
        for i in stride(from: 0, to: n - 6, by: 6) { for k in 0..<G { act[k] += abs(pics[i + 6][k] - pics[i][k]) } }
        let bar = act.sorted()[G * 7 / 10]
        let mask = (0..<G).filter { act[$0] >= bar }
        // how much moves from each picture to the next, not counting a change of brightness
        let d: [Double] = (0..<(n - 1)).map { i in
            var mean: Float = 0
            for k in 0..<G { mean += pics[i + 1][k] - pics[i][k] }
            mean /= Float(G)
            var s: Float = 0
            for k in mask { s += abs(pics[i + 1][k] - pics[i][k] - mean) }
            return Double(s) / Double(mask.count)
        }
        let top = 3 * median(d)
        let motion = smooth(d.map { min($0, top) }, 17)
        let light = smooth(pics.map { Double($0.reduce(0, +)) / Double(G) }, 13)
        let mid = (n / 5)..<(n * 4 / 5)
        let usualMotion = median(Array(motion[mid.clamped(to: motion.indices)])), usualLight = max(1, median(Array(light[mid])))
        func steady(_ i: Int) -> Bool { motion[min(i, motion.count - 1)] >= 0.7 * usualMotion && abs(light[i] / usualLight - 1) < 0.02 }
        let cap = min(Int(2.5 * fps), n / 4)
        var a = 0; while a < cap && !steady(a) { a += 1 }
        var tailCut = 0; while tailCut < cap && !steady(n - 1 - tailCut) { tailCut += 1 }
        // overlap 2 s, or 1 s when that leaves less than 3 s; still less than 3 s: trim less
        let long = Int((2 * fps).rounded()), short = Int(fps.rounded()), least = Int((3 * fps).rounded())
        var count = n - a - tailCut
        var overlap = count - long >= least ? long : short
        if count - overlap < least {
            var need = min(n, least + overlap) - count
            let back = min(need, tailCut); tailCut -= back; need -= back
            a -= min(need, a)
            count = n - a - tailCut
        }
        overlap = min(overlap, count / 3)
        guard overlap >= 2 else { return nil }
        // the repeat point: within 8 pictures, the step closest to the usual one (the smallest would stall)
        var period = count - overlap
        let usualStep = median(d)
        let options = max(max(1, overlap), period - 8, min(period, least))...period       // never below 3 s for it
        period = options.min { abs(d[a + $0 - 1] - usualStep) < abs(d[a + $1 - 1] - usualStep) } ?? period
        return Plan(first: range.lowerBound + a, count: period + overlap, overlap: overlap)
    }

    // MARK: the file
    /// Where the flow loop of `clip` is kept. A part you chose yourself gets its own file.
    public static func fileURL(_ clip: URL, within: (start: Double, end: Double?) = (0, nil)) -> URL {
        var name = "flow-" + clip.deletingPathExtension().lastPathComponent
        if within.start > 0.001 || within.end != nil { name += String(format: "_%.0f-%.0f", within.start * 100, (within.end ?? 0) * 100) }
        return clip.deletingLastPathComponent().appendingPathComponent(name + ".mp4")
    }

    /// Every flow loop made from `clip` (for backups and removal).
    public static func files(of clip: URL) -> [URL] {
        let base = "flow-" + clip.deletingPathExtension().lastPathComponent, folder = clip.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0 == base + ".mp4" || ($0.hasPrefix(base + "_") && $0.hasSuffix(".mp4")) }.map { folder.appendingPathComponent($0) }
    }

    /// The part of the clip a trim allows.
    public static func range(_ t: ClipTrim) -> (start: Double, end: Double?) {
        t.chosen == true ? (t.start, t.end) : (t.clean?.first ?? 0, t.clean?.last)
    }

    private static let lock = NSLock()
    /// The flow loop of `clip`, made now if it is missing or older than the clip. Nil if the clip can't be used (the caller then plays the clip as before).
    public static func file(for clip: URL, within: (start: Double, end: Double?) = (0, nil)) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let out = fileURL(clip, within: within)
        func made(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
        if let o = made(out), let c = made(clip), o >= c { return out }
        do { try render(clip: clip, output: out, within: within); return out } catch { return nil }
    }

    /// Reads every picture of a clip in order.
    private static func read(_ asset: AVAsset, _ track: AVAssetTrack, size: (Int, Int)? = nil, _ body: (Int, CVPixelBuffer) throws -> Bool) throws {
        let r = try AVAssetReader(asset: asset)
        var s: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        if let size { s[kCVPixelBufferWidthKey as String] = size.0; s[kCVPixelBufferHeightKey as String] = size.1 }
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: s)
        r.add(o)
        guard r.startReading() else { throw MVError("The clip could not be read.") }
        defer { r.cancelReading() }
        var i = 0, more = true
        while more {
            try autoreleasepool {
                guard let sb = o.copyNextSampleBuffer() else { more = false; return }
                guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
                more = try body(i, pb); i += 1
            }
        }
    }

    /// The picture's bytes with no padding (blue, green, red, unused).
    private static func bytes(_ pb: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), bpr = CVPixelBufferGetBytesPerRow(pb), base = CVPixelBufferGetBaseAddress(pb)!
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { o in for y in 0..<h { memcpy(o.baseAddress! + y * w * 4, base + y * bpr, w * 4) } }
        return out
    }

    /// Writes the flow loop (no sound) at the clip's own size and frame rate. Returns the number of pictures.
    @discardableResult
    static func render(clip: URL, output: URL, within: (start: Double, end: Double?) = (0, nil)) throws -> Int {
        let asset = AVURLAsset(url: clip)
        guard let track = asset.tracks(withMediaType: .video).first else { throw MVError("The clip has no picture.") }
        let fps = track.nominalFrameRate > 0 ? Double(track.nominalFrameRate) : 24
        let size = track.naturalSize, W = Int(size.width), H = Int(size.height)

        var small: [[Float]] = []
        try read(asset, track, size: (96, 54)) { _, pb in
            let px = bytes(pb)
            small.append((0..<(96 * 54)).map { (Float(px[$0 * 4]) + 2 * Float(px[$0 * 4 + 1]) + Float(px[$0 * 4 + 2])) / 4 })
            return true
        }
        let from = min(small.count, max(0, Int((within.start * fps).rounded())))
        let to = min(small.count, max(from, within.end.map { Int(($0 * fps).rounded()) } ?? small.count))
        guard let p = plan(small, fps: fps, range: from..<to) else { throw MVError("The clip is too short to smooth.") }

        // the average of each pixel over the part used; and the end pictures that are laid over the beginning
        var sum = [UInt32](repeating: 0, count: W * H * 4), tail: [[UInt8]] = []
        try read(asset, track) { i, pb in
            let k = i - p.first
            guard k >= 0 else { return true }
            let px = bytes(pb)
            sum.withUnsafeMutableBufferPointer { s in px.withUnsafeBufferPointer { q in for j in 0..<q.count { s[j] &+= UInt32(q[j]) } } }
            if k >= p.period { tail.append(px) }
            return k + 1 < p.count
        }
        guard tail.count == p.overlap else { throw MVError("The clip could not be read.") }
        let mean = sum.map { Float($0) / Float(p.count) }

        let tmp = output.deletingLastPathComponent().appendingPathComponent("making-\(UUID().uuidString.prefix(8)).mp4")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let writer = try AVAssetWriter(outputURL: tmp, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000, AVVideoMaxKeyFrameIntervalKey: Int(fps.rounded()),
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        input.expectsMediaDataInRealTime = false
        input.transform = track.preferredTransform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MVError("The smooth loop could not be written.") }
        writer.startSession(atSourceTime: .zero)
        let scale = Int32((fps * 1000).rounded())
        var written = 0
        try read(asset, track) { i, pb in
            let k = i - p.first
            guard k >= 0 else { return true }
            var picture = pb
            if k < p.overlap {
                var out: CVPixelBuffer?
                CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &out)
                guard let out else { throw MVError("Not enough memory to smooth the clip.") }
                lay(bytes(pb), over: tail[k], mean: mean, weight: Float(k) / Float(p.overlap), into: out)
                CVBufferPropagateAttachments(pb, out)
                picture = out
            }
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            guard adaptor.append(picture, withPresentationTime: CMTime(value: CMTimeValue(written) * 1000, timescale: scale)) else {
                throw writer.error ?? MVError("The smooth loop could not be written.")
            }
            written += 1
            return written < p.period
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(written) * 1000, timescale: scale))
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed, written == p.period else { throw writer.error ?? MVError("The smooth loop could not be saved.") }
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: tmp, to: output)
        return written
    }

    /// The beginning laid over the end. Each one's difference from the average picture keeps its strength half way (a plain dissolve looks washed out);
    /// still things are the same in all three, so they stay exactly as they were.
    static func lay(_ head: [UInt8], over tail: [UInt8], mean: [Float], weight: Float, into out: CVPixelBuffer) {
        let w = weight * weight * (3 - 2 * weight), k = (w * w + (1 - w) * (1 - w)).squareRoot()
        let wh = w / k, wt = (1 - w) / k
        CVPixelBufferLockBaseAddress(out, []); defer { CVPixelBufferUnlockBaseAddress(out, []) }
        let W = CVPixelBufferGetWidth(out), H = CVPixelBufferGetHeight(out), bpr = CVPixelBufferGetBytesPerRow(out)
        let base = CVPixelBufferGetBaseAddress(out)!.assumingMemoryBound(to: UInt8.self)
        head.withUnsafeBufferPointer { h in tail.withUnsafeBufferPointer { t in mean.withUnsafeBufferPointer { m in
            for y in 0..<H { for x in 0..<(W * 4) {
                let i = y * W * 4 + x
                let v = m[i] + wt * (Float(t[i]) - m[i]) + wh * (Float(h[i]) - m[i]) + 0.5
                base[y * bpr + x] = UInt8(v < 0 ? 0 : (v > 255 ? 255 : v))
            } }
        } } }
    }
}

/// The frame rate a video is made at: 24 when every moving clip in it is 24 or 25, so no picture is shown twice; otherwise 30.
public enum FrameRate {
    public static func of(_ clips: [URL]) -> Int {
        let rates = clips.compactMap { u -> Float? in AVURLAsset(url: u).tracks(withMediaType: .video).first.map(\.nominalFrameRate) }.filter { $0 > 0 }
        return !rates.isEmpty && rates.allSatisfy { $0 <= 25.5 } ? 24 : 30
    }
}

extension LoopVideo {
    /// A clip the flow loop can be used on: a moving clip that repeats (not a still, a camera move, a scene change or a clip that plays once).
    public static func flowEligible(_ p: LoopProject, clip: String) -> Bool {
        !isCameraClip(p, clip) && p.openings[clip] == nil && p.versionQualities[clip] != "Morph transition"
    }

    /// The words about a clip's scene: its description and "what moves".
    public static func flowWords(_ p: LoopProject, clip: String) -> String {
        if let slot = p.sceneSlots.values.joined().first(where: { $0.clip == clip }) { return slot.idea + ". " + slot.motion }
        return p.sceneWords
    }
    /// The word that asks for the smoothing (nil when the words ask the camera to move, which it cannot follow).
    public static func wantedWord(_ words: String) -> String? { ClipWords.movesCamera(words) ? nil : WordTriggers.flowWord(in: words) }

    /// A moving animal or object where the flow loop lays one moment over another (it would show twice).
    public static func flowWouldGhost(_ clip: URL, trim: ClipTrim) -> Bool {
        if trim.subject != nil { return true }
        let r = FlowLoop.range(trim)
        guard let made = FlowLoop.file(for: clip, within: r) else { return false }
        let full = CMTimeGetSeconds(AVURLAsset(url: clip).duration), period = CMTimeGetSeconds(AVURLAsset(url: made).duration)
        let from = r.start, to = min(r.end ?? full, full), overlap = min(2, max(0.5, to - from - period))
        return LoopGhost.check(clip, trim: ClipTrim(start: from, end: to, blend: overlap))?.subject != nil
    }

    /// Switches the flow smoothing by the scene's words. Off when you turned it off, when a moving animal is found, or when the clip is too short.
    /// Never for stills, camera moves or a clip that plays once. Returns true when something changed.
    @discardableResult
    public static func autoFlow(_ p: inout LoopProject, clip: String, dir: URL) -> Bool {
        let url = dir.appendingPathComponent(clip)
        guard flowEligible(p, clip: clip), FileManager.default.fileExists(atPath: url.path) else { return false }
        let old = p.trims[clip] ?? ClipTrim()
        var t = old
        t.flowWord = wantedWord(flowWords(p, clip: clip))
        if t.flowWord == nil || t.flowOff == true || t.flowRefused == true || t.flowShort == true { t.flow = false }
        else if t.flow != true {
            if flowWouldGhost(url, trim: t) { t.flow = false; t.flowRefused = true }
            else if FlowLoop.file(for: url, within: FlowLoop.range(t)) == nil { t.flow = false; t.flowShort = true }
            else { t.flow = true }
        }
        p.trims[clip] = t
        return t != old
    }

    /// "Turn off" and "Turn on" beside the line that says the smoothing is on. Your choice is kept with the clip.
    public static func setFlowOff(_ p: inout LoopProject, clip: String, dir: URL, off: Bool) {
        p.trims[clip, default: ClipTrim()].flowOff = off ? true : nil
        autoFlow(&p, clip: clip, dir: dir)
    }
}
