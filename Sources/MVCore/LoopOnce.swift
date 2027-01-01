// "Plays once": the clip is ordered from the picture (first frame only) with exactly the words you typed. It plays once, after the title, and then its
// true last frame is held for the rest of the scene. The held picture is a free still clip made on this Mac and is the scene's clip; the bought clip is
// its one-time opening (project.openings), so the long video, previews and Shorts all play it the same way. The order is recorded in the pending-job
// ledger, so it is never lost or bought twice. Older projects' "move once and rest" scenes use the same openings and keep playing.
import Foundation
import AVFoundation

/// From an older version: a bought one-way clip that is not in the video yet.
public struct FlightDraft: Codable, Equatable {
    public var file: String, words: String
    public var end: Double
    public var effects: [ClipEffect]? = nil
}

public struct LoopOpening: Codable, Equatable {
    public var file: String
    public var end: Double
    public var text: String? = nil     // "Plays once": what was typed for it (nil = an older move followed by a resting loop)
}

extension LoopProject {
    /// Every video file the project paid for or added: scenes and clips that play once.
    public var ownedClipFiles: Set<String> { Set(clips).union(flights) }

    /// Cached "what moves" words from older instructions can name creatures the picture does not have; such words are dropped (describe it again, or type).
    mutating func dropStaleMotion() {
        func stale(_ t: String) -> Bool { t.range(of: #"\b(birds?|animals?|creatures?|people|persons?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }
        motionByPicture = motionByPicture.filter { !stale($0.value) }
        if stale(motion) { motion = "" }
        for (k, slots) in sceneSlots { sceneSlots[k] = slots.map { var s = $0; if stale(s.motion) { s.motion = "" }; return s } }
        motionVersion = 2
    }
}

extension LoopVideo {
    /// The clip that plays once before `clip`, if it has one and its file is there.
    public static func opening(_ p: LoopProject, clip: String, dir: URL) -> (file: URL, end: Double)? {
        guard let o = p.openings[clip] else { return nil }
        let file = dir.appendingPathComponent(o.file)
        return FileManager.default.fileExists(atPath: file.path) ? (file, o.end) : nil
    }

    static func clipEnd(_ url: URL) -> Double { CMTimeGetSeconds(AVURLAsset(url: url).duration) }

    /// The free still clip that holds the bought clip's true last frame: the decoded frame itself, written again for a few seconds, at the clip's own
    /// size and with its own colour tags (nothing is converted, so the picture cannot change brightness where the clip ends).
    static func holdClip(dir: URL, after bought: String) async throws -> (file: String, end: Double) {
        let asset = AVURLAsset(url: dir.appendingPathComponent(bought)), end = CMTimeGetSeconds(asset.duration)
        let unreadable = MVError("The last picture of the clip could not be read. The paid clip is kept for recovery.")
        guard end.isFinite, end > 0, let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { throw unreadable }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        reader.add(out); reader.timeRange = CMTimeRange(start: CMTime(seconds: max(0, end - 1), preferredTimescale: 600), end: asset.duration)
        guard reader.startReading() else { throw unreadable }
        var last: CVPixelBuffer?
        while let sample = out.copyNextSampleBuffer() { last = CMSampleBufferGetImageBuffer(sample) ?? last }
        guard reader.status == .completed, let picture = last else { throw unreadable }
        let name = "hold-" + bought, output = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: CVPixelBufferGetWidth(picture), AVVideoHeightKey: CVPixelBufferGetHeight(picture),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000, AVVideoMaxKeyFrameIntervalKey: fps, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        input.transform = track.preferredTransform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw MVError("The held picture could not be saved: \(writer.error?.localizedDescription ?? "unknown")") }
        writer.startSession(atSourceTime: .zero)
        for f in 0..<Int(stillSeconds * Double(fps)) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            adaptor.append(picture, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw MVError("The held picture could not be saved: \(writer.error?.localizedDescription ?? "unknown")") }
        return (name, end)
    }

    /// Makes the held picture the scene's clip, with the bought clip playing once before it.
    static func useOnce(_ p: inout LoopProject, bought: String, hold: (file: String, end: Double), text: String) {
        if !p.flights.contains(bought) { p.flights.append(bought) }
        if !p.clips.contains(hold.file) { p.clips.append(hold.file) }
        p.clip = hold.file
        p.openings[hold.file] = LoopOpening(file: bought, end: hold.end, text: text)
        p.versionQualities[hold.file] = "Plays once, then holds still"; p.versionCosts[hold.file] = 0
        p.trims[hold.file] = ClipTrim(blend: 0); p.loopScores[hold.file] = 0; p.loopDrift[hold.file] = 0; p.clipWarning = nil
        var list = p.sceneClips.filter { p.clips.contains($0) }
        if !list.isEmpty, !list.contains(hold.file) { list.append(hold.file); p.sceneClips = list }
    }

    /// Puts an older version's waiting one-way clip in the video: it plays once, then holds still. Free.
    public static func useWaitingClip(_ p: inout LoopProject, dir: URL) async throws {
        guard let f = p.flightDraft else { return }
        let hold = try await holdClip(dir: dir, after: f.file)
        useOnce(&p, bought: f.file, hold: hold, text: "")
        p.flightDraft = nil
    }

    typealias ClipMaker = (_ prompt: String, _ first: Data, _ last: Data?, _ seconds: Int, _ onJob: @escaping (String) throws -> Void) async throws -> OpenRouterVideo.Clip

    /// "Plays once": one paid clip from the picture (no last frame) with exactly your words.
    public static func makeOnceClip(_ p: inout LoopProject, dir: URL, config: Config = .load(), onPhase: ((String) -> Void)? = nil, words: String? = nil) async throws {
        try await makeOnceClip(&p, dir: dir, config: config, words: words) { prompt, first, last, seconds, onJob in
            try await OpenRouterVideo.generate(prompt: prompt, firstFrameJPEG: first, lastFrameJPEG: last, seconds: seconds, apiKey: config.openRouterKey,
                                               resolution: OpenRouterVideo.resolution, exactPrompt: true, onJob: onJob, onPhase: onPhase)
        }
        if config.videoRealismCheck, let c = p.clip, let bought = p.openings[c]?.file {
            let checkBase = p
            onPhase?("Checking the clip looks physically believable…")
            let check = await Pipeline.realismWarning(clipFile: dir.appendingPathComponent(bought), idea: words ?? p.onceText, config: config)
            p.videoUSD += check.costUSD; p.clipWarning = check.warning
            try saveMediaResult(p, startedFrom: checkBase, dir: dir)
        }
    }
    static func makeOnceClip(_ p: inout LoopProject, dir: URL, config: Config, words: String? = nil, maker: ClipMaker) async throws {
        let said = words ?? p.onceText                  // exactly as typed
        guard pendingLoopJobs(dir).allSatisfy({ p.ownedClipFiles.contains(clipFile(job: $0.id)) }), p.pendingJob == nil else {
            throw MVError("A paid clip is still pending. Reopen this project to recover it before ordering another clip.")
        }
        if let problem = OpenRouterVideo.onceProblem(said) { throw MVError(problem) }
        guard let pic = p.picture, let frame = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(pic)) else { throw MVError("Make or add the picture first. The clip starts from it.") }
        var options = ClipOptions(seconds: p.clipLength); options.once = true; options.onceText = said
        let record = options
        let clip = try await maker(said, frame, nil, options.generatedSeconds()) { id in
            try recordLoopJob(PendingLoopJob(id: id, options: record, role: "once"), dir: dir)
        }
        p.pendingOptions = options
        try await keepClip(&p, dir: dir, data: clip.data, cost: clip.costUSD ?? options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: clip.jobID)
    }
}
