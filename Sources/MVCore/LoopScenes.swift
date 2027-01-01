// A looping video with more than one scene: the picture changes (a slow cross-fade) after a set time, at each song change, or both.
// Each scene is its own loop clip; the long video is still made fast, by writing each scene's encoded loop again and again and drawing only the
// pieces where something changes (the opening, title cards, the cross-fades between scenes, the ending).
import Foundation
import CoreGraphics
import AVFoundation

/// When the scene of a looping video changes.
public enum LoopSceneChange: String, Codable, CaseIterable {
    case never, songs, time
    public var name: String {
        switch self { case .never: "One clip"; case .songs: "At each song change"; case .time: "Every few minutes" }
    }
}

extension LoopVideo {
    public static let sceneFade = 3.0                       // seconds of cross-fade between two scenes
    static let sceneMinGap = 30.0                            // never two scene changes closer than this

    /// The clips in the order they play (Every few minutes), and the clips songs on Auto take turns with (At each song change).
    public static func sceneClips(_ p: LoopProject) -> [String] {
        let list = p.sceneClips.filter { p.clips.contains($0) }
        return list.isEmpty ? (p.clip.map { [$0] } ?? []) : list
    }

    /// The clip each song is shown with at song changes (one per song, in list order): the one you chose, or Auto: the clips in turn down the list
    /// (by the song's place, so choosing a clip for one song never changes another's).
    public static func songClips(_ p: LoopProject) -> [(clip: String?, auto: Bool)] {
        let pool = sceneClips(p)
        return p.tracks.enumerated().map { k, t in
            if let c = t.clip, p.clips.contains(c) { return (c, false) }
            return (pool.isEmpty ? p.clip : pool[k % pool.count], true)
        }
    }

    /// Ties every song to the clip it shows now, so moving or removing a song never changes another song's clip.
    public static func pinSongClips(_ p: inout LoopProject) {
        guard p.sceneChange == .songs else { return }
        let now = songClips(p)
        for k in p.tracks.indices where p.tracks[k].clip == nil || now[k].auto { p.tracks[k].clip = now[k].clip }
    }

    /// Where to start a preview of a song: just after the change to its clip. Nil when the video ends before the song is reached.
    public static func songPreviewStart(_ p: LoopProject, plan: LoopAudio.Plan, track: Int) -> Double? {
        guard let play = plan.turns.first(where: { $0.track == track }) else { return nil }
        return play.start == 0 ? 0 : play.start + play.fadeIn / 2 + sceneFade
    }

    /// Every clip the video needs.
    public static func usedClips(_ p: LoopProject) -> [String] {
        switch p.sceneChange {
        case .never: return p.clip.map { [$0] } ?? []
        case .time: return sceneClips(p)
        case .songs: return Array(Set(songClips(p).compactMap(\.clip))).sorted()
        }
    }

    /// A clip's name on screen: its place in the project's clips.
    public static func sceneName(_ p: LoopProject, _ clip: String?) -> String {
        guard let clip, let k = p.clips.firstIndex(of: clip) else { return "No clip" }
        return "Scene \(k + 1)"
    }

    /// Where each scene starts (seconds into the long video) and which clip it shows.
    public static func sceneStarts(_ p: LoopProject, plan: LoopAudio.Plan) -> [(t: Double, clip: String)] {
        switch p.sceneChange {
        case .never:
            return (p.clip ?? p.clips.first).map { [(0, $0)] } ?? []
        case .time:
            let clips = sceneClips(p)
            guard let first = clips.first else { return [] }
            guard clips.count > 1 else { return [(0, first)] }
            return [(0, first)] + sceneChangeTimes(p, plan: plan).enumerated().map { ($0.element, clips[($0.offset + 1) % clips.count]) }
        case .songs:
            // each song's clip belongs to the song, wherever it plays (order, shuffle, repeats)
            let tied = songClips(p)
            func clip(_ play: LoopAudio.Play) -> String? { tied.indices.contains(play.track) ? tied[play.track].clip : p.clip }
            guard let opening = plan.plays.first.flatMap(clip) ?? p.clip else { return [] }
            var out: [(t: Double, clip: String)] = [(0, opening)]
            for change in songSceneChanges(p, plan: plan) {
                guard let c = clip(plan.plays[change.play]) else { continue }
                out.append((change.t, c))
            }
            return out
        }
    }

    /// The scene changes of "At each song change": the play (an index into `plan.plays`) the video changes into, and the time the 3-second
    /// cross-fade is centred on (so it starts at t - sceneFade/2 and the new scene is fully shown at t + sceneFade/2).
    /// A song that keeps the previous scene has no change; changes avoid the title, the ending and are at least 30 seconds apart.
    public static func songSceneChanges(_ p: LoopProject, plan: LoopAudio.Plan) -> [(play: Int, t: Double)] {
        guard p.sceneChange == .songs else { return [] }
        let tied = songClips(p)
        func clip(_ play: LoopAudio.Play) -> String? { tied.indices.contains(play.track) ? tied[play.track].clip : p.clip }
        guard let opening = plan.plays.first.flatMap(clip) ?? p.clip else { return [] }
        var out: [(play: Int, t: Double)] = []
        var lastT = 0.0, lastClip = opening, scenes = 1                  // the video opens on a scene
        let earliest = titleScreenEnd + 5, latest = plan.songsEnd - 20
        for k in plan.plays.indices.dropFirst() {
            let a = plan.plays[k - 1], b = plan.plays[k]
            guard b.rep == 0 else { continue }                            // a song repeating itself is not a song change
            let t = (a.end + b.start) / 2
            guard t >= earliest, t <= latest, let c = clip(b), c != lastClip else { continue }
            if scenes > 1, t - lastT < sceneMinGap { continue }
            out.append((k, t)); lastT = t; lastClip = c; scenes += 1
        }
        return out
    }

    /// When the scene changes (seconds), whatever the number of clips: song changes and/or every few minutes, never during the title or the ending,
    /// never closer than 30 seconds.
    public static func sceneChangeTimes(_ p: LoopProject, plan: LoopAudio.Plan) -> [Double] {
        guard p.sceneChange != .never else { return [] }
        let earliest = titleScreenEnd + 5, latest = plan.songsEnd - 20
        var songs: [Double] = []
        if p.sceneChange == .songs {
            // between songs' turns (a song repeating itself is not a song change)
            for (a, b) in zip(plan.plays, plan.plays.dropFirst()) where b.rep == 0 { songs.append(b.start < a.end ? (a.end + b.start) / 2 : (a.end + b.start) / 2) }
        }
        var times: [Double] = []
        if p.sceneChange == .time {
            let step = max(1, p.sceneMinutes) * 60
            var t = step
            while t < latest { times.append(t); t += step }
        }
        let all = (songs + times).filter { $0 >= earliest && $0 <= latest }.sorted()
        var kept: [Double] = []
        for t in all where kept.last.map({ t - $0 >= sceneMinGap }) ?? true { kept.append(t) }
        return kept
    }

    /// How many different scenes the video can use well: one for each change, up to four (after that the clips simply take turns).
    public static func scenesWanted(_ p: LoopProject, plan: LoopAudio.Plan) -> Int { min(4, sceneChangeTimes(p, plan: plan).count + 1) }

    /// A small picture of a clip (its first moment), made once and kept beside it.
    public static func clipThumbnail(_ clip: String, dir: URL) -> URL? {
        let out = dir.appendingPathComponent("thumb-" + (clip as NSString).deletingPathExtension + ".jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: dir.appendingPathComponent(clip))); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 480, height: 480)
        guard let img = try? g.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil), let d = PictureFit.jpegData(img, quality: 0.8) else { return nil }
        try? d.write(to: out); return out
    }

    /// The scenes of one long video, ready to draw frame by frame.
    final class SceneTimeline {
        let painters: [LoopPainter]                  // one per clip used
        let starts: [(frame: Int, painter: Int)]     // scene k shows from starts[k].frame until the next one
        let periods: [Int]                           // each painter's loop, in frames
        let fade: Int                                // half the cross-fade, in frames
        let fps: Int                                 // 24 when every generated or own clip is 24 or 25 fps
        let flights: [Int: Int]                      // scene → the frame its one-time flight starts (only the first time a clip appears)
        init(_ p: LoopProject, plan: LoopAudio.Plan, dir: URL, W: Int, H: Int, title: String?) {
            let scenes = LoopVideo.sceneStarts(p, plan: plan)
            var names: [String] = [], ps: [LoopPainter] = []
            var st: [(Double, Int)] = []
            for s in scenes {
                if !names.contains(s.clip) {
                    names.append(s.clip)
                    ps.append(LoopPainter(clip: dir.appendingPathComponent(s.clip), W: W, H: H, title: ps.isEmpty ? title : nil, trim: p.trims[s.clip] ?? ClipTrim(), sharpen: p.sharpenClips, opening: LoopVideo.opening(p, clip: s.clip, dir: dir)))
                }
                st.append((s.t, names.firstIndex(of: s.clip)!))
            }
            // stills and camera moves are made on this Mac and do not decide the rate; a clip that plays once counts by what plays
            let fps = FrameRate.of(names.compactMap { n in
                if let o = LoopVideo.opening(p, clip: n, dir: dir) { return o.file }
                return LoopVideo.isCameraClip(p, n) ? nil : dir.appendingPathComponent(n)
            })
            self.fps = fps
            ps.forEach { $0.fps = fps }
            let starts = st.map { (frame: Int(($0.0 * Double(fps)).rounded()), painter: $0.1) }
            painters = ps; self.starts = starts
            periods = ps.map { max(fps, Int(($0.period * Double(fps)).rounded())) }
            let half = Int(LoopVideo.sceneFade * Double(fps) / 2)
            fade = half
            var fl: [Int: Int] = [:], seen = Set<Int>()
            for (k, s) in starts.enumerated() where seen.insert(s.painter).inserted && ps[s.painter].opening != nil {
                // after the title screen (or the fade from black), and in a later scene after its cross-fade
                fl[k] = k == 0 ? Int(((title != nil ? LoopVideo.titleScreenEnd : 1.5) * Double(fps)).rounded()) : s.frame + half
            }
            flights = fl
        }
        /// The frames drawn one by one for each flight (with its short handover into the resting loop).
        var openingRanges: [(Int, Int)] {
            flights.map { k, at in (k == 0 ? 0 : starts[k].frame - fade, at + painters[starts[k].painter].openingFrames + Int(ceil(LoopPainter.handover * Double(fps))) + 1) }
        }
        /// The scene showing at frame `f`.
        func scene(_ f: Int) -> Int { var k = 0; while k + 1 < starts.count && starts[k + 1].frame <= f { k += 1 }; return k }
        /// Where scene `k`'s loop is at frame `f` (it starts from the beginning of its loop when the scene starts).
        func phase(_ f: Int, _ k: Int) -> Int {
            let m = periods[starts[k].painter]
            let zero = flights[k].map { $0 + painters[starts[k].painter].openingFrames } ?? starts[k].frame     // the resting loop starts where the flight lands
            return ((f - zero) % m + m) % m
        }
        /// The frames around each scene change that are drawn as a cross-fade.
        var changes: [(Int, Int)] { starts.dropFirst().map { ($0.frame - fade, $0.frame + fade) } }
        /// Draws frame `f` (the overlays come from the first painter).
        func draw(_ f: Int, ctx: CGContext, titleTime: Double?, fadeToBlack: Double, fadeFromBlack: Double, cards: [(text: String, t: Double)]) {
            let k = scene(f)
            func t(_ k: Int) -> Double { Double(phase(f, k)) / Double(fps) }
            var from = k, into: Int? = nil, alpha = 0.0
            if k + 1 < starts.count, f >= starts[k + 1].frame - fade { into = k + 1 }
            else if k > 0, f < starts[k].frame + fade { from = k - 1; into = k }
            if let i = into { let x = Double(f - (starts[i].frame - fade)) / Double(2 * fade); alpha = x * x * (3 - 2 * x) }
            func picture(_ k: Int) {
                let painter = painters[starts[k].painter]
                guard let at = flights[k] else { painter.drawLoop(t(k), ctx: ctx); return }
                let landed = at + painter.openingFrames
                if f < landed { painter.drawOpening(Double(f - at) / Double(fps), ctx: ctx) }
                else { painter.drawLoop(t(k), ctx: ctx); painter.drawHandover(Double(f - landed) / Double(fps), ctx: ctx) }
            }
            picture(from)
            if let i = into, alpha > 0 {
                ctx.saveGState(); ctx.setAlpha(CGFloat(min(1, alpha))); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                picture(i)
                ctx.endTransparencyLayer(); ctx.restoreGState()
            }
            painters[0].drawOverlays(ctx: ctx, titleTime: titleTime, fadeToBlack: fadeToBlack, fadeFromBlack: fadeFromBlack, cards: cards)
        }
    }
}
