// "Fly over once and stay there" in a looping video. Two paid orders, one at a time:
//   1. the flight: one way, first frame only. It waits (project.flightDraft) until you say the bird landed where you wanted.
//   2. the resting loop: its first AND last frame is a settled frame near the end of that flight (read from the clip, never edited or pasted).
// The resting clip is the scene's clip; the flight is its one-time opening (project.openings). The long video, previews and Shorts play the flight
// once and then loop the rest. Both orders are recorded in the pending-job ledger, so neither is lost or bought twice.
import Foundation
import AVFoundation

public struct FlightDraft: Codable, Equatable {
    public var file: String, words: String
    public var end: Double          // where it has arrived and settled (seconds into the flight); the flight plays up to here
    public var mover: String? = nil, effects: [ClipEffect]? = nil     // what it was made with; the resting clip uses the same
}

public struct LoopOpening: Codable, Equatable {
    public var file: String
    public var end: Double
}

extension LoopProject {
    /// Every video file the project paid for or added: scenes and flights.
    public var ownedClipFiles: Set<String> { Set(clips).union(flights) }
}

extension Flight {
    /// The stillest moment in the last second and a half (the latest one when several are about as still).
    public static func settledEnd(_ url: URL) -> Double {
        let fr = SmallFrames(url)
        guard fr.t.count > 2, let last = fr.t.last else { return max(0, CMTimeGetSeconds(AVURLAsset(url: url).duration) - 0.1) }
        let candidates = fr.t.indices.dropFirst().filter { fr.t[$0] >= last - 1.5 }
        let moved = candidates.map { i -> (Double, Float) in
            let a = fr.grey(i - 1), b = fr.grey(i)
            return (fr.t[i], a.indices.map { abs(a[$0] - b[$0]) }.reduce(0, +) / Float(a.count))
        }
        guard let least = moved.map(\.1).min() else { return last }
        return moved.last { $0.1 <= least * 1.25 + 0.3 }?.0 ?? last
    }

    /// The exact picture of the clip at `time`, as a JPEG for the video maker.
    static func frameJPEG(_ url: URL, at time: Double) -> Data? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        guard let img = try? g.copyCGImage(at: CMTime(seconds: max(0, time), preferredTimescale: 600), actualTime: nil) else { return nil }
        return PictureFit.jpegData(img, quality: 0.95)
    }
}

extension LoopVideo {
    /// The flight that plays once before `clip`, if it has one and its file is there.
    public static func opening(_ p: LoopProject, clip: String, dir: URL) -> (file: URL, end: Double)? {
        guard let o = p.openings[clip] else { return nil }
        let file = dir.appendingPathComponent(o.file)
        return FileManager.default.fileExists(atPath: file.path) ? (file, o.end) : nil
    }

    typealias ClipMaker = (_ prompt: String, _ first: Data, _ last: Data?, _ seconds: Int, _ onJob: @escaping (String) throws -> Void) async throws -> OpenRouterVideo.Clip

    static func paidMaker(_ config: Config, _ onPhase: ((String) -> Void)?) -> ClipMaker {
        { prompt, first, last, seconds, onJob in
            try await OpenRouterVideo.generate(prompt: prompt, firstFrameJPEG: first, lastFrameJPEG: last, seconds: seconds, apiKey: config.openRouterKey,
                                               resolution: OpenRouterVideo.resolution, exactPrompt: true, onJob: onJob, onPhase: onPhase)
        }
    }

    private static func requireNothingPending(_ p: LoopProject, dir: URL) throws {
        guard pendingLoopJobs(dir).allSatisfy({ p.ownedClipFiles.contains(clipFile(job: $0.id)) }), p.pendingJob == nil else {
            throw MVError("A paid clip is still pending. Reopen this project to recover it before ordering another clip.")
        }
    }

    /// Step 1: the one-way flight. The video is not changed until the resting clip is made.
    public static func makeFlight(_ p: inout LoopProject, dir: URL, config: Config = .load(), onPhase: ((String) -> Void)? = nil) async throws {
        try await makeFlight(&p, dir: dir, config: config, maker: paidMaker(config, onPhase))
    }
    static func makeFlight(_ p: inout LoopProject, dir: URL, config: Config, maker: ClipMaker) async throws {
        try requireNothingPending(p, dir: dir)
        guard let pic = p.picture, let frame = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(pic)) else { throw MVError("Make or add the picture first. The clip starts from it.") }
        var options = ClipOptions(seconds: Flight.loopSeconds); options.flyTo = p.flyTo
        options.mover = p.mover; options.effects = p.effects
        let record = options
        let clip = try await maker(Flight.clipPrompt(to: p.flyTo, returning: false, mover: p.mover, effects: p.effects), frame, nil, options.generatedSeconds()) { id in
            try recordLoopJob(PendingLoopJob(id: id, options: record, role: "flight"), dir: dir)
        }
        p.pendingOptions = options
        try keepClip(&p, dir: dir, data: clip.data, cost: clip.costUSD ?? options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: clip.jobID)
    }

    /// Step 2: the calm loop at the landed spot, from the flight that is waiting.
    public static func makeRestingClip(_ p: inout LoopProject, dir: URL, config: Config = .load(), onPhase: ((String) -> Void)? = nil) async throws {
        try await makeRestingClip(&p, dir: dir, config: config, maker: paidMaker(config, onPhase))
    }
    static func makeRestingClip(_ p: inout LoopProject, dir: URL, config: Config, maker: ClipMaker) async throws {
        try requireNothingPending(p, dir: dir)
        guard let flight = p.flightDraft, let frame = Flight.frameJPEG(dir.appendingPathComponent(flight.file), at: flight.end) else { throw MVError("Make step 1 first.") }
        var options = ClipOptions(seconds: p.clipLength); options.flyTo = flight.words
        options.mover = flight.mover; options.effects = flight.effects
        let record = options
        let clip = try await maker(Flight.resting(mover: flight.mover ?? "", effects: flight.effects ?? []), frame, frame, options.generatedSeconds()) { id in
            try recordLoopJob(PendingLoopJob(id: id, options: record, role: "rest", opening: LoopOpening(file: flight.file, end: flight.end)), dir: dir)
        }
        p.pendingOptions = options
        try keepClip(&p, dir: dir, data: clip.data, cost: clip.costUSD ?? options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: clip.jobID)
    }
}
