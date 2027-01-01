// Frame composition and the video writer: parallel Core Graphics frames into hardware H.264 + AAC.
import Foundation
import AVFoundation
import CoreVideo
import CoreGraphics

/// Composes any frame of the video from the plan; stateless per call, so frames render in parallel.
public final class FrameComposer: @unchecked Sendable {
    let W: Int, H: Int
    let hasIntro: Bool
    let dyn: Bool                       // dynamic Shorts style kit
    let style: ShortStyle
    let scenes: [PhotoScene]            // [intro,] s0, s1, …
    let bounds: [Double]                // bounds[i] = video time of the transition scene i-1 → i (bounds[0] unused)
    let kinds: [TransitionKind]
    let lyrics: LyricRendering
    let showCaptions: Bool
    let intro: IntroLayer?
    let hook: HookTitleLayer?
    let cta: CTALayer?
    let beats: [Double]
    let loop: Bool
    /// Caption block position (fraction of height from the bottom). Read on every frame, so it can change live in the preview.
    public var captionBottom: Double? { didSet { lyrics.bottom = captionBottom; loopLock.lock(); loopFirstImage = nil; loopLock.unlock() } }
    let D: Double
    let fadeIn: Double, fadeOut: Double
    public let totalDuration: Double
    /// "Sharpening video clips…" when this video has clips that are enlarged picture by picture as it is made (empty = none), for the progress line.
    public var sharpenNote: String { scenes.compactMap { sc -> String? in
        let all = ([sc.video].compactMap { $0 }) + sc.clipTrack.map { $0.source }
        return all.map { $0.upscalePath.sentence }.first { !$0.isEmpty }
    }.first ?? "" }
    private var loopFirstImage: CGImage?
    private let loopLock = NSLock()

    /// `short` renders only that song range (vertical, no title card, times shifted to start at 0).
    public init(plan fullPlan: Plan, work: URL, settings: VideoSettings, short: ShortClip? = nil, beats: [Double] = []) {
        W = settings.width; H = settings.height
        var plan = short.map { FrameComposer.clip(fullPlan, to: $0) } ?? fullPlan
        plan.sections = TimelineEditor.renderSections(plan.sections)
        hasIntro = short == nil && fullPlan.showTitleCard
        dyn = short?.dynamic ?? false
        style = ShortStyle.make(seed: short?.styleSeed ?? 1, clip: short)
        self.beats = beats
        let whole = short?.isWhole(of: fullPlan.songDuration) ?? false
        loop = dyn && (short?.loop ?? false)
        D = dyn ? (style.calm ? 0.65 : 0.40) : 1.1
        fadeIn = short == nil ? 0.6 : (dyn ? 0 : 0.25)
        fadeOut = short == nil ? 1.5 : (loop && dyn ? 0 : (short?.fadeOut ?? (whole && !loop ? 1.5 : (dyn ? 0.4 : 0.5))))
        let off = hasIntro ? plan.audioOffset : 0
        var b: [Double] = hasIntro ? [0, plan.introDuration] : [0]
        for (i, s) in plan.sections.enumerated() where i > 0 { b.append(s.start + off) }
        totalDuration = plan.songDuration + off
        bounds = b
        // A 16:9 picture shown in a 9:16 frame is cropped to its height, so it must be decoded ~H·zoom tall (long side ≈ that × 16/9).
        // Calm motion never zooms past ~1.45×, so it needs far fewer pixels (and megabytes) than punchy.
        let maxPx = settings.vertical ? Int(Double(settings.height) * (dyn && !style.calm ? 1.7 : 1.45) * 16.0 / 9.0) : Int(Double(settings.width) * 1.85)
        let all = hasIntro ? [plan.intro] + plan.sections : plan.sections
        let sharpenFor: Int? = plan.sharpenClips ? ClipUpscale.targetLong(renderWidth: settings.width, renderHeight: settings.height) : nil
        // Pictures are decoded lazily (when their section starts) and released afterwards; see `releaseImages`.
        let boxes: [ImageBox?] = all.map { s in s.selectedCandidate?.fullFile.map { ImageBox(url: work.appendingPathComponent($0), maxPixel: maxPx) } }
        var sc: [PhotoScene] = []
        var prevMode = -1
        for i in all.indices {
            let a = i == 0 ? 0 : b[i] - D / 2
            let e = i + 1 < b.count ? b[i + 1] + D / 2 : totalDuration
            let c = all[i].selectedCandidate
            let sceneSeed = all[i].seed &+ UInt64(i)
            // The automatic camera alternates its direction from picture to picture (pictures with their own focal points always go 1 → 2).
            var candidateMode = prevMode == 2 ? 3 : 2
            prevMode = candidateMode
            let sec = all[i]
            // What plays in this scene: generated clips (or an imported clip) once, then the last frame holds and the camera moves; or a single clip that repeats with a crossfade.
            var segs: [ClipSegment] = [], repeatSource: VideoClipSource? = nil
            var tailFocal: [CGPoint] = []
            if sec.useClips && !sec.clips.isEmpty {
                if sec.repeatClips && sec.clips.count == 1, let c1 = sec.clips.first {
                    repeatSource = Self.repeating(work.appendingPathComponent(c1.file), start: c1.trimStart, end: c1.trimEnd, flow: sec.smoothFlow == true, maxPixel: maxPx, sharpenFor: sharpenFor)
                } else {
                    segs = sec.clips.map { ClipSegment(source: VideoClipSource(url: work.appendingPathComponent($0.file), maxPixel: maxPx, start: $0.trimStart, end: $0.trimEnd, sharpenFor: sharpenFor), offset: $0.offset, seconds: $0.playSeconds) }
                    if let l = sec.clips.last, l.trimEnd == nil, let ax = l.focalAX, let ay = l.focalAY, let bx = l.focalBX, let by = l.focalBY { tailFocal = [CGPoint(x: ax, y: ay), CGPoint(x: bx, y: by)] }
                }
            } else if let c, let vf = c.videoFile {
                if c.videoRepeat {
                    repeatSource = Self.repeating(work.appendingPathComponent(vf), start: c.videoStart, end: c.videoEnd, flow: sec.smoothFlow == true, maxPixel: maxPx, sharpenFor: sharpenFor)
                } else {
                    let src = VideoClipSource(url: work.appendingPathComponent(vf), maxPixel: maxPx, start: c.videoStart, end: c.videoEnd, sharpenFor: sharpenFor)
                    segs = [ClipSegment(source: src, offset: 0, seconds: src.playSeconds)]
                }
            }
            let hasTail = !segs.isEmpty
            if hasTail { candidateMode = 0 }
            var sceneBox: ImageBox? = boxes[i]
            if hasTail {
                // the held frame: the clip's saved last picture when the whole clip plays (no video decoding), otherwise read from the video
                let saved = sec.useClips ? sec.clips.last.flatMap { $0.trimEnd == nil && !$0.lastFrame.isEmpty ? work.appendingPathComponent($0.lastFrame) : nil } : nil
                if let u = saved, FileManager.default.fileExists(atPath: u.path) {
                    sceneBox = ImageBox(url: u, maxPixel: maxPx)
                    if tailFocal.isEmpty { tailFocal = ImageScorer.subjects(fileURL: u) }
                } else if let lastImg = segs.last?.source.lastFrameImage() {
                    sceneBox = ImageBox(image: lastImg)
                    if tailFocal.isEmpty { tailFocal = ImageScorer.subjects(image: lastImg) }
                }
            }
            let scene = PhotoScene(box: sceneBox, a: a, b: max(e, a + 1), seed: sceneSeed,
                                 focus: CGPoint(x: c?.focusX ?? 0.5, y: c?.focusY ?? 0.5), vertical: settings.vertical,
                                 shotInterval: dyn ? style.shotInterval : nil, shake: dyn && style.shake, calm: dyn && style.calm,
                                 video: repeatSource, beats: beats, preferredMode: candidateMode, camera: c?.cameraPath, shot: c?.cameraShot)
            Self.configureScene(scene, section: sec, candidate: c, sourceStart: i == 0 ? 0 : sec.start + off, segments: segs, tailFocal: tailFocal, work: work)
            sc.append(scene)
        }
        scenes = sc
        var rng = SeededRNG((dyn ? short!.styleSeed : 0xC0FFEE) ^ UInt64(plan.title.hashValue & 0xFFFF)); var last = -1; var ks: [TransitionKind] = []
        for _ in all.indices {
            let (k, id) = dyn ? TransitionKind.short(&rng, pool: style.cuts, calm: style.calm, avoiding: last) : TransitionKind.random(&rng, avoiding: last)
            ks.append(k); last = id
        }
        kinds = ks
        if dyn && style.textMode != .sweep {
            let mode: WordLayer.Mode = style.textMode == .pill ? .pill : (style.textMode == .stack ? .stack : .pop)
            lyrics = WordLayer(lines: plan.lines, W: W, H: H, timeOffset: off + fullPlan.captionShift, mode: mode, accent: style.accent, window: 0...totalDuration)
        } else {
            lyrics = LyricLayer(lines: plan.lines, W: W, H: H, timeOffset: off + fullPlan.captionShift, vertical: settings.vertical, window: 0...totalDuration)
        }
        captionBottom = short != nil ? short?.captionY : fullPlan.captionY        // a Short has its own caption position; it never borrows the main video's
        lyrics.bottom = captionBottom
        showCaptions = fullPlan.showCaptions && !plan.lines.isEmpty
        intro = hasIntro ? IntroLayer(title: plan.title, subject: plan.subject, W: W, H: H, end: plan.introDuration) : nil
        if dyn, let sh = short {
            // The opening title is the song's title (unless the user typed something else).
            var text = sh.hook.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { text = plan.title }
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?—-"))
            hook = HookTitleLayer(text: text, W: W, H: H, mode: style.titleMode, accent: style.accent)
            cta = sh.cta.isEmpty ? nil : CTALayer(text: sh.cta, W: W, H: H, start: max(2.5, totalDuration - 2.6), accent: style.accent)
        } else { hook = nil; cta = nil }
    }

    /// A clip that repeats until its part of the song ends. With "Flowing water, fire or smoke" the made flow loop plays straight round.
    static func repeating(_ url: URL, start: Double, end: Double?, flow: Bool, maxPixel: Int, sharpenFor: Int?) -> VideoClipSource {
        if flow, let made = FlowLoop.file(for: url, within: (start, end)) {
            let src = VideoClipSource(url: made, maxPixel: maxPixel, sharpenFor: sharpenFor)
            src.blendOverride = 0
            return src
        }
        return VideoClipSource(url: url, maxPixel: maxPixel, start: start, end: end, sharpenFor: sharpenFor)
    }

    /// Every video file the plan plays.
    static func clipFiles(_ p: Plan) -> [String] {
        TimelineEditor.renderSections(p.sections).flatMap { s in s.useClips && !s.clips.isEmpty ? s.clips.map(\.file) : [s.selectedCandidate?.videoFile].compactMap { $0 } }
    }

    // Keep scene configuration separate from the initializer: the Swift 6.3 release optimizer otherwise leaks a PhotoScene ownership value.
    @inline(never) private static func configureScene(_ scene: PhotoScene, section sec: PhotoSection, candidate c: ImageCandidate?, sourceStart: Double, segments segs: [ClipSegment], tailFocal: [CGPoint], work: URL) {
            scene.sourceStart = sourceStart
            scene.sourceTimeOffset = sec.playbackOffset
            if !segs.isEmpty {
                scene.clipTrack = segs; scene.tail = true; scene.holdStill = sec.useClips && sec.clips.last?.once == true
                if let l = segs.last { scene.kbStart = scene.sourceStart + l.offset + l.seconds - sec.playbackOffset }
                scene.subjects = tailFocal; scene.subjectsOrdered = tailFocal.count == 2 && sec.clips.last?.focalAX != nil && sec.clips.last?.trimEnd == nil
            } else if let c, let ax = c.focalAX, let ay = c.focalAY, let bx = c.focalBX, let by = c.focalBY {
                scene.subjects = [CGPoint(x: ax, y: ay), CGPoint(x: bx, y: by)]; scene.subjectsOrdered = true        // the picture's own two focal points, 1 → 2
            } else {
                let subjectFile = c?.thumbFile ?? c?.fullFile
                scene.subjects = subjectFile.map { ImageScorer.subjects(fileURL: work.appendingPathComponent($0)) } ?? []
            }
    }

    private static func hasMovie(_ section: PhotoSection) -> Bool {
        TimelineEditor.renderSections([section]).contains { ($0.useClips && !$0.clips.isEmpty) || $0.selectedCandidate?.videoFile != nil }
    }

    /// The song cut to [start, end]: sections clipped and shifted, lyrics shifted, no title card.
    static func clip(_ p: Plan, to c: ShortClip) -> Plan {
        var q = p
        q.songDuration = c.duration; q.audioOffset = 0; q.introDuration = 0
        q.lines = p.lines.map { l in var l = l; l.words = l.words.map { var w = $0; w.start -= c.start; w.end -= c.start; return w }; return l }
        q.sections = p.sections.filter { $0.end > c.start && $0.start < c.end }.map { s in
            let cropped = TimelineEditor.cropped(s, from: max(s.start, c.start), to: min(s.end, c.end))
            return TimelineEditor.shifted(cropped, by: -c.start) }
        if q.sections.isEmpty { q.sections = [p.sections.first ?? p.intro] }
        // No picture change in the first/last 3 s: the title and the ending sit on one steady picture.
        if q.sections.count > 1, q.sections[0].duration < 3.0, !Self.hasMovie(q.sections[0]), !Self.hasMovie(q.sections[1]) { q.sections.removeFirst(); q.sections[0].start = 0 }
        if q.sections.count > 1, let l = q.sections.last, l.duration < 3.0, !Self.hasMovie(l), !Self.hasMovie(q.sections[q.sections.count - 2]) { q.sections.removeLast(); q.sections[q.sections.count - 1].end = c.duration }
        return q
    }

    /// Frees the pictures of scenes that are finished (called by the renderer between batches).
    public func releaseImages(before t: Double) {
        if loop, loopFirstImage == nil, t > 1.0 { _ = cachedLoopFirstFrame() }
        for s in scenes where s.b + 1.5 < t { s.box?.unload() }
    }

    private func cachedLoopFirstFrame() -> CGImage? {
        loopLock.lock()
        if let img = loopFirstImage { loopLock.unlock(); return img }
        loopLock.unlock()
        let first = makeContext(W, H)
        renderBase(t: 0, ctx: first)
        let img = first.makeImage()
        loopLock.lock()
        loopFirstImage = img
        loopLock.unlock()
        return img
    }

    func drawScene(_ i: Int, t: Double, ctx: CGContext) {
        scenes[i].draw(t: t, ctx: ctx, W: W, H: H)
        if i == 0, let intro { intro.draw(t: t, ctx: ctx) }
    }

    func pulseScale(_ t: Double) -> Double {
        var s = 1.0
        if dyn {
            let settle = style.calm ? 1.1 : 0.85, amt = style.calm ? 0.025 : 0.055
            if t < settle {
                let p = 0.5 * (1.0 + cos(.pi * (t / settle)))
                s *= 1 + amt * p
            }
            if style.pulse > 0 {
                let attack = 0.045
                let decay = 0.16
                var env = 0.0
                for b in beats {
                    let dt = t - (b - attack)
                    if dt >= 0 && dt < attack {
                        env = max(env, smooth(dt / attack))
                    } else if dt >= attack && dt < attack + 0.55 {
                        env = max(env, exp(-(dt - attack) / decay))
                    }
                }
                s *= 1 + style.pulse * env
            }
        }
        return s
    }

    func renderBase(t: Double, ctx: CGContext) {
        ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.saveGState()
        let ps = pulseScale(t)
        if ps != 1 { ctx.translateBy(x: Double(W) / 2, y: Double(H) / 2); ctx.scaleBy(x: ps, y: ps); ctx.translateBy(x: -Double(W) / 2, y: -Double(H) / 2) }
        var tr = -1
        for i in 1..<max(1, bounds.count) where t >= bounds[i] - D / 2 && t < bounds[i] + D / 2 { tr = i; break }
        if tr > 0 {
            let p = (t - (bounds[tr] - D / 2)) / D
            Transition.draw(kinds[tr], p: p, ctx: ctx, W: W, H: H,
                            drawA: { self.drawScene(tr - 1, t: t, ctx: ctx) }, drawB: { self.drawScene(tr, t: t, ctx: ctx) })
        } else {
            var cur = 0
            for i in 1..<max(1, bounds.count) where t >= bounds[i] + D / 2 { cur = i }
            drawScene(cur, t: t, ctx: ctx)
        }
        ctx.restoreGState()
        if let hook, hook.dimAmount(t: t) > 0 { ctx.setFillColor(CGColor(gray: 0, alpha: hook.dimAmount(t: t))); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
        if showCaptions {
            let vis = lyrics.visibleAmount(t: t)
            lyrics.drawScrim(ctx: ctx, strength: 0.42 + 0.58 * vis)
            lyrics.draw(t: t, ctx: ctx)
        }
        hook?.draw(t: t, ctx: ctx)
        cta?.draw(t: t, ctx: ctx, captionBottom: captionBottom)
        var fade = 0.0
        if fadeIn > 0 { fade = max(fade, 1 - clamp01(t / fadeIn)) }
        if fadeOut > 0 { fade = max(fade, clamp01((t - (totalDuration - fadeOut)) / fadeOut)) }
        if fade > 0 { ctx.setFillColor(CGColor(gray: 0, alpha: fade)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
    }

    public func render(t: Double, ctx: CGContext) {
        renderBase(t: t, ctx: ctx)
        // Loop ending: dissolve back into the cached opening frame so the replay is seamless.
        let ld = 0.5
        if loop && t > totalDuration - ld {
            if let img = cachedLoopFirstFrame() {
                ctx.saveGState(); ctx.setAlpha(smooth((t - (totalDuration - ld)) / ld))
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H)); ctx.restoreGState()
            }
        }
    }

    public func still(at t: Double) -> CGImage {
        let ctx = makeContext(W, H); render(t: t, ctx: ctx); return ctx.makeImage()!
    }
}

extension LyricLayer {
    func visibleAmount(t: Double) -> Double {
        var vis = 0.0
        for v in visuals where t >= v.show && t <= v.hide {
            vis = max(vis, min(smooth((t - v.show) / 0.3), 1 - smooth((t - (v.hide - 0.22)) / 0.22)))
        }
        return vis
    }
}

public enum VideoRenderer {
    public static func render(plan: Plan, work: URL, output: URL, settings: VideoSettings = .init(), short: ShortClip? = nil, progress: ProgressHandler? = nil) async throws {
        if let s = short, s.duration > ShortClip.maxDuration + 0.05 { throw MVError("A YouTube Short can't be longer than 3:00 (this clip is \(Int(s.duration / 60)):\(String(format: "%02d", Int(s.duration) % 60))). Shorten it, or use Whole song to split it into parts.") }
        try ExportHealth.music(plan, work: work, height: settings.height, short: short).requireReady()
        progress?("Preparing frames", 0)
        let wantsBeats = short.map {
            let st = ShortStyle.make(seed: $0.styleSeed, clip: $0)
            return $0.dynamic && (st.pulse > 0 || !st.calm)
        } ?? false
        let beats: [Double] = (wantsBeats && plan.hasAudioFile) ? await BeatDetector.beats(audioPath: Pipeline.audioURL(plan, work: work).path, start: short!.start, end: short!.end, work: work) : []
        try Task.checkCancellation()
        var settings = settings
        if settings.fps == 30 { settings.fps = FrameRate.of(FrameComposer.clipFiles(plan).map { work.appendingPathComponent($0) }) }      // 24 fps clips are not padded to 30
        let composer = FrameComposer(plan: plan, work: work, settings: settings, short: short, beats: beats)
        let W = settings.width, H = settings.height, fps = settings.fps
        let total = Int(ceil(composer.totalDuration * Double(fps)))
        let sharpen = composer.sharpenNote
        if !sharpen.isEmpty { progress?(sharpen + "…", 0) }

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true      // moov atom first → YouTube-friendly fast start

        var comp: [String: Any] = [
            AVVideoAverageBitRateKey: settings.bitrate,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoAllowFrameReorderingKey: true,
        ]
        if !settings.hevc { comp[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let vSettings: [String: Any] = [
            AVVideoCodecKey: settings.hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: comp,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ]
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: vSettings)
        vIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        writer.add(vIn)

        // Audio:
        // - Silent / no-music export (no effective audio file and no ambient soundscape) omits the audio track completely.
        // - Original song only (no replacement, no ambient) uses the fast AVMutableComposition path.
        // - Replacement audio, muted song + ambient, or song + ambient uses the 48 kHz stereo PCM mixer.
        let effAudioURL = Pipeline.exportAudioURL(plan, work: work)
        let hasAmbient = plan.ambient?.isActive ?? false
        let hasAnyAudio = effAudioURL != nil || hasAmbient
        let effOffset = (short == nil && plan.showTitleCard) ? plan.audioOffset : 0
        let useFastOriginalSongOnly = (effAudioURL != nil && !plan.hasReplacementAudio && !hasAmbient)

        var aIn: AVAssetWriterInput? = nil
        if hasAnyAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            aIn = input
        }

        var reader: AVAssetReader? = nil
        var aOut: AVAssetReaderAudioMixOutput? = nil
        var pcmSong: [Float] = []
        var pcmOffsetFrames = 0
        var pcmTotalFrames = Int((composer.totalDuration * 48000).rounded())
        var pcmFadeInFrames = 0
        var pcmFadeOutFrames = Int(1.5 * 48000)
        let ambientRenderer: AmbientRenderer? = hasAmbient ? AmbientRenderer(mix: plan.ambient!, seed: LoopVideo.stableSeed(plan.projectID)) : nil
        let musicScale: Float = hasAmbient ? Float(plan.ambient!.musicVolume) : 1.0

        if hasAnyAudio && useFastOriginalSongOnly, let songURL = effAudioURL {
            let audioAsset = AVURLAsset(url: songURL)
            guard let srcTrack = try await audioAsset.loadTracks(withMediaType: .audio).first else { throw MVError("No audio track in file") }
            let srcDur = try await audioAsset.load(.duration)
            let composition = AVMutableComposition()
            let cTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
            let ts: CMTimeScale = 48000
            let audioLen: Double
            if let c = short {
                let s = max(0, c.start), e = min(CMTimeGetSeconds(srcDur), c.end)
                try cTrack.insertTimeRange(CMTimeRange(start: CMTime(seconds: s, preferredTimescale: ts), duration: CMTime(seconds: e - s, preferredTimescale: ts)), of: srcTrack, at: .zero)
                audioLen = e - s
            } else {
                try cTrack.insertTimeRange(CMTimeRange(start: .zero, duration: srcDur), of: srcTrack, at: CMTime(seconds: effOffset, preferredTimescale: ts))
                audioLen = effOffset + CMTimeGetSeconds(srcDur)
            }
            let params = AVMutableAudioMixInputParameters(track: cTrack)
            let fadeLen = short == nil ? 1.5 : ((short!.dynamic && short!.loop) ? 0.12 : (short!.fadeOut ?? ((short!.isWhole(of: plan.songDuration) && !short!.loop) ? 1.5 : 0.5)))
            if let s = short { params.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: s.dynamic ? 1.8 : 0.15, preferredTimescale: ts))) }
            params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: CMTime(seconds: max(0, audioLen - fadeLen), preferredTimescale: ts), duration: CMTime(seconds: min(fadeLen, audioLen), preferredTimescale: ts)))
            let mix = AVMutableAudioMix(); mix.inputParameters = [params]
            let r = try AVAssetReader(asset: composition)
            let ao = AVAssetReaderAudioMixOutput(audioTracks: [cTrack], audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            ao.audioMix = mix
            r.add(ao)
            guard r.startReading() else { throw MVError("Audio reader failed: \(r.error?.localizedDescription ?? "?")") }
            reader = r; aOut = ao
        } else if hasAnyAudio {
            let fadeLen = short == nil ? 1.5 : ((short!.dynamic && short!.loop) ? 0.12 : (short!.fadeOut ?? 0.5))
            pcmFadeInFrames = short.map { Int(($0.dynamic ? 1.8 : 0.15) * 48000) } ?? 0
            pcmFadeOutFrames = Int(fadeLen * 48000)
            if let u = effAudioURL {
                if let c = short {
                    let assetDur = CMTimeGetSeconds((try? await AVURLAsset(url: u).load(.duration)) ?? .zero)
                    if plan.hasReplacementAudio && assetDur.isFinite && assetDur > 0.5 && c.start >= assetDur - 0.5 {
                        let wrapped = c.start.truncatingRemainder(dividingBy: assetDur)
                        pcmSong = (try? LoopAudio.decode(u, from: wrapped, to: min(assetDur, wrapped + c.duration))) ?? []
                    } else {
                        pcmSong = (try? LoopAudio.decode(u, from: max(0, c.start), to: c.end)) ?? []
                    }
                    pcmOffsetFrames = 0
                } else {
                    pcmSong = (try? LoopAudio.decode(u, from: 0, to: plan.hasReplacementAudio ? composer.totalDuration : nil)) ?? []
                    pcmOffsetFrames = plan.hasReplacementAudio ? 0 : Int((effOffset * 48000).rounded())
                }
                if short == nil && !plan.hasReplacementAudio && pcmSong.count > 0 {
                    pcmTotalFrames = max(pcmTotalFrames, pcmOffsetFrames + pcmSong.count / 2)
                }
            }
        }

        guard writer.startWriting() else { throw MVError("Writer failed: \(writer.error?.localizedDescription ?? "?")") }
        writer.startSession(atSourceTime: .zero)

        // Fanless Macs (Air) throttle when hot: back off the thread count when the system asks for it.
        func workers() -> Int {
            let pi = ProcessInfo.processInfo, cores = max(2, pi.activeProcessorCount)
            switch pi.thermalState { case .critical: return max(2, cores / 4); case .serious: return max(2, cores / 2); default: return pi.isLowPowerModeEnabled ? max(2, cores / 2) : cores }
        }
        let startTime = Date()
        let vq = DispatchQueue(label: "mv.video"), aq = DispatchQueue(label: "mv.audio")
        let ends = ExportWait(tracks: aIn == nil ? ["video"] : ["video", "audio"])
        nonisolated(unsafe) var next = 0
        nonisolated(unsafe) var pendingQueue: [(Int, CVPixelBuffer)] = []
        nonisolated(unsafe) var vDone = false, aDone = false, cancelled = false

        func cleanupTempFiles() {
            if let siblings = try? FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path) {
                for f in siblings where f.hasPrefix(output.lastPathComponent + ".sb-") { try? FileManager.default.removeItem(at: output.deletingLastPathComponent().appendingPathComponent(f)) }
            }
        }

        vIn.requestMediaDataWhenReady(on: vq) {
            guard !vDone else { return }
            while vIn.isReadyForMoreMediaData {
                if cancelled {
                    pendingQueue.removeAll()
                    vDone = true; vIn.markAsFinished(); ends.finish("video"); return
                }
                if !pendingQueue.isEmpty {
                    let (frameIdx, buf) = pendingQueue.removeFirst()
                    if !adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))) { vDone = true; return }
                    ends.alive()
                    let written = frameIdx + 1
                    if written % max(1, workers()) == 0 || written == total {
                        let done = Double(written) / Double(total)
                        let el = Date().timeIntervalSince(startTime)
                        progress?("Rendering video (\(String(format: "%.1f", Double(written) / max(el, 0.01))) fps)" + (sharpen.isEmpty ? "" : " · " + sharpen), done)
                    }
                    continue
                }
                if next >= total {
                    vDone = true; vIn.markAsFinished(); ends.finish("video"); return
                }
                // Bound uncompressed frames by bytes as well as CPU count (4K BGRA is ~33 MB/frame).
                let frameBytes = max(1, W * H * 4)
                let budget = min(UInt64(512 * 1024 * 1024), ProcessInfo.processInfo.physicalMemory / 16)
                let capacity = max(1, Int(budget) / max(1, frameBytes * 2)) // leave room for concurrent drawing/encoding
                let n = min(workers() * 2, capacity, total - next)
                composer.releaseImages(before: Double(next) / Double(fps))
                var bufs = [CVPixelBuffer?](repeating: nil, count: n)
                let base = next
                bufs.withUnsafeMutableBufferPointer { bp in
                    let ptr = bp.baseAddress!
                    DispatchQueue.concurrentPerform(iterations: n) { k in
                        if cancelled { return }
                        var pb: CVPixelBuffer?
                        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let buf = pb else { return }
                        CVPixelBufferLockBaseAddress(buf, [])
                        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: W, height: H, bitsPerComponent: 8,
                                            bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: exportColorSpace, bitmapInfo: bitmapInfo)!
                        ctx.interpolationQuality = .high
                        composer.render(t: Double(base + k) / Double(fps), ctx: ctx)
                        CVPixelBufferUnlockBaseAddress(buf, [])
                        ptr[k] = buf
                    }
                }
                for k in 0..<n { if let b = bufs[k] { pendingQueue.append((base + k, b)) } }
                next += n
            }
        }
        var asbd = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var afmt: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &afmt)
        nonisolated(unsafe) var pcmCursor = 0
        nonisolated(unsafe) var pcmChunk = [Float](repeating: 0, count: 4800 * 2)

        if let aIn {
        aIn.requestMediaDataWhenReady(on: aq) {
            guard !aDone else { return }
            while aIn.isReadyForMoreMediaData {
                if cancelled { aDone = true; aIn.markAsFinished(); ends.finish("audio"); return }
                if let aOut {
                    if let sb = aOut.copyNextSampleBuffer() { if !aIn.append(sb) { aDone = true; return }; ends.alive() } else { aDone = true; aIn.markAsFinished(); ends.finish("audio"); return }
                } else {
                    if pcmCursor >= pcmTotalFrames { aDone = true; aIn.markAsFinished(); ends.finish("audio"); return }
                    let n = min(4800, pcmTotalFrames - pcmCursor)
                    for i in 0..<(n * 2) { pcmChunk[i] = 0 }
                    let songFrames = pcmSong.count / 2
                    if songFrames > 0 {
                        for f in 0..<n {
                            let sf = (pcmCursor + f) - pcmOffsetFrames
                            if sf >= 0 && sf < songFrames {
                                var env: Float = musicScale
                                let gf = pcmCursor + f
                                if pcmFadeInFrames > 0 && gf < pcmFadeInFrames { env *= Float(gf) / Float(pcmFadeInFrames) }
                                if pcmFadeOutFrames > 0 && gf >= pcmTotalFrames - pcmFadeOutFrames { env *= Float(pcmTotalFrames - gf) / Float(pcmFadeOutFrames) }
                                pcmChunk[f * 2] = pcmSong[sf * 2] * env
                                pcmChunk[f * 2 + 1] = pcmSong[sf * 2 + 1] * env
                            }
                        }
                    }
                    if let amb = ambientRenderer {
                        let baseFrame = pcmCursor
                        amb.fill(&pcmChunk, count: n, addToExisting: true) { f in
                            let gf = baseFrame + f
                            var w: Float = 1
                            if pcmFadeInFrames > 0 && gf < pcmFadeInFrames { w *= Float(gf) / Float(pcmFadeInFrames) }
                            if pcmFadeOutFrames > 0 && gf >= pcmTotalFrames - pcmFadeOutFrames { w *= Float(pcmTotalFrames - gf) / Float(pcmFadeOutFrames) }
                            return w
                        }
                    }
                    var block: CMBlockBuffer?
                    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 8, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 8, flags: 0, blockBufferOut: &block)
                    if let block, let afmt {
                        pcmChunk.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: n * 8) }
                        var sb: CMSampleBuffer?
                        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: afmt, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(pcmCursor), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sb)
                        if let sb, !aIn.append(sb) { aDone = true; return }
                    }
                    pcmCursor += n; ends.alive()
                }
            }
        }
        }
        func giveUp() { cancelled = true; reader?.cancelReading(); writer.cancelWriting(); try? FileManager.default.removeItem(at: output); cleanupTempFiles() }
        do {
            try await withTaskCancellationHandler { try await ends.wait(writer: writer, output: output) } onCancel: { cancelled = true }
        } catch { giveUp(); throw error }
        if cancelled || Task.isCancelled { giveUp(); throw CancellationError() }
        await writer.finishWriting()
        cleanupTempFiles()
        if writer.status != .completed { throw MVError("Encoding failed: \(writer.error?.localizedDescription ?? "unknown")") }
        progress?("Done", 1)
    }

    /// The finished file's picture and sound lengths, to double-check that they end together (and with the song).
    public static func lengths(of url: URL) async -> (video: Double, audio: Double)? {
        let asset = AVURLAsset(url: url)
        guard let v = try? await asset.loadTracks(withMediaType: .video).first, let a = try? await asset.loadTracks(withMediaType: .audio).first,
              let vr = try? await v.load(.timeRange), let ar = try? await a.load(.timeRange) else { return nil }
        return (CMTimeGetSeconds(vr.end), CMTimeGetSeconds(ar.end))
    }
    /// Nil when the picture and the sound end together (within three frames) and the sound is as long as the song; otherwise a plain sentence.
    public static func endCheck(video: Double, audio: Double, expected: Double) -> String? {
        if abs(video - audio) > 0.1 { return String(format: "The finished video's picture is %.1f s %@ than its sound. Make it again, or tell the maker.", abs(video - audio), video > audio ? "longer" : "shorter") }
        if abs(audio - expected) > 0.25 { return String(format: "The finished video's sound is %.1f s %@ than the song, so the last captions may not match. Make it again, or tell the maker.", abs(audio - expected), audio > expected ? "longer" : "shorter") }
        return nil
    }
}
