// Looping long music video: one song (any length) and one 15-second scene that loops seamlessly, made into a video of 10 minutes to 12 hours (study music).
//
//   • the picture: drawn from your scene idea (or your own picture)            → the first frame of the clip
//   • the clip: one TBC Mischief 2 clip with a locked-off still frame and gentle, cyclical motion; its first and last frames are anchored to the same picture so it repeats without a seam
//   • the song: silence trimmed at both ends, its last seconds blended into its beginning, so it repeats without a gap
//   • the video: a title screen that fades into the loop, the loop for hours, a fade-out at the very end
//
// Making hours of video fast: only three short pieces are drawn and encoded (the opening with the title, one loop, the ending). The long middle is the
// same encoded loop written again and again, and the song is generated sample by sample into one continuous audio track (so there is never a click).
import Foundation
import AVFoundation
import CoreGraphics
import VideoToolbox

/// What the next picture keeps: the place (the same spot at another time), the building (kept accurate, another angle and time) or the subject (in another place).
public enum NextFocus: String, Codable, CaseIterable, Sendable {
    case place, building, subject
    public var name: String { switch self { case .place: "The place"; case .building: "The building"; case .subject: "The subject" } }
    /// What to keep when you haven't chosen: the subject photo decides (a creature → the subject, a building or landscape → the building), otherwise the place.
    /// What to keep: your choice, or what the reference picture shows (a creature → the subject, a building → the building, a landscape → the place).
    public static func resolve(_ chosen: NextFocus?, reference: URL?) -> NextFocus {
        if let c = chosen { return c }
        return reference.map(SubjectPicture.focus) ?? .place
    }
    /// What the button does, in words.
    public var action: String { switch self { case .place: "Next scene: same place, new moment"; case .building: "Next scene: same building, new view"; case .subject: "Next scene: same subject, new place" } }
}

/// Weather for a landscape picture (any = what the scene says).
public enum LoopWeather: String, Codable, CaseIterable, Sendable {
    case any, clear, softClouds, overcast, rain, storm, snow, mist, clearingStorm
    public var name: String {
        switch self { case .any: "As the scene says"; case .clear: "Clear sky"; case .softClouds: "Soft clouds"; case .overcast: "Overcast"; case .rain: "Gentle rain"
        case .storm: "Thunderstorm"; case .snow: "Falling snow"; case .mist: "Mist and fog"; case .clearingStorm: "Clearing storm" }
    }
    public var words: String {
        switch self { case .any: ""; case .clear: "a clear, cloudless sky"; case .softClouds: "a few soft, still clouds"; case .overcast: "a soft, grey overcast sky"
        case .rain: "gentle steady rain falling, wet surfaces and soft grey clouds"; case .storm: "a dramatic thunderstorm: dark, heavy storm clouds, driving rain and a moody, stormy atmosphere"
        case .snow: "snow gently falling, a snowy landscape"; case .mist: "soft mist and fog drifting low over the land and water"; case .clearingStorm: "a storm clearing: breaking dark clouds with light spilling through" }
    }
}
/// Time of day for a landscape picture (any = what the scene says).
public enum LoopTimeOfDay: String, Codable, CaseIterable, Sendable {
    case any, dawn, morning, midday, goldenEvening, dusk, night
    public var name: String {
        switch self { case .any: "As the scene says"; case .dawn: "Dawn"; case .morning: "Morning"; case .midday: "Midday"; case .goldenEvening: "Golden evening"; case .dusk: "Dusk"; case .night: "Moonlit night" }
    }
    public var words: String {
        switch self { case .any: ""; case .dawn: "at dawn, soft first light"; case .morning: "in fresh morning light"; case .midday: "at midday, bright even daylight"
        case .goldenEvening: "in the golden light of early evening"; case .dusk: "at dusk, the last light fading"; case .night: "at night under moonlight" }
    }
}

/// The type of shot (the camera's position and the framing) for the pictures drawn (any = what each picture's words say).
public enum ShotType: String, Codable, CaseIterable, Sendable {
    case any, landscape, drone, epic, lowAngle, eyeLevel, closeUp, telephoto, leadingLines, framed, symmetry
    public var name: String {
        switch self {
        case .any: "As the scene says"; case .landscape: "Wide landscape"; case .drone: "Drone shot (from above)"; case .epic: "Epic wide (small figure, vast land)"
        case .lowAngle: "Dramatic low angle"; case .eyeLevel: "Eye level, natural"; case .closeUp: "Close-up"; case .telephoto: "Telephoto (layered distance)"
        case .leadingLines: "Leading lines"; case .framed: "Framed through the foreground"; case .symmetry: "Centred and symmetrical"
        }
    }
    public var words: String {
        switch self {
        case .any: ""
        case .landscape: "a wide landscape shot showing the whole scene, with a clear foreground, middle ground and far distance"
        case .drone: "an aerial drone shot from high above, looking down and across the land"
        case .epic: "an epic ultra-wide shot: the main subject is small against a vast landscape, showing its great scale"
        case .lowAngle: "a dramatic low-angle shot looking up, with bold diagonal lines and a powerful composition"
        case .eyeLevel: "a natural eye-level view, as if standing there"
        case .closeUp: "an intimate close-up of the main subject, filling much of the frame, the background softly out of focus"
        case .telephoto: "a long-lens telephoto shot that compresses the distance, with layers of hills, trees or buildings stacked one behind another"
        case .leadingLines: "a composition with strong leading lines (a path, river, shoreline, road or fence) drawing the eye deep into the picture"
        case .framed: "framed through something in the foreground (an archway, branches, a window or rocks) that surrounds the view"
        case .symmetry: "a centred, symmetrical composition with the main subject in the middle"
        }
    }
}

/// The part of a clip that loops (seconds into the clip; end nil = to the end).
public struct ClipTrim: Codable, Equatable { public var start = 0.0; public var end: Double? = nil; public var blend: Double? = nil      // blend: the dissolve from the end back to the start (nil = 1.6 s)
    public var clean: [Double]? = nil          // the usable part of the clip [start, end] when it flips, cuts or turns the other way (nil = all of it); the slow dissolve stays inside it
    /// A moving animal or object near the join, found by the ghost check: its squares (48 × 27, 0 or 255 each) as base64. nil = not checked yet or none found.
    public var subject: String? = nil
    public var ghostRisk: Double? = nil        // 0…1: how much that subject would show twice with the plain dissolve (nil = not checked yet)
    public var ghostLeft: Double? = nil        // 0…1: how much of it still shows twice with the subject-aware blend
    public var hardCut: Bool? = nil            // jump from the end straight to the start (no dissolve at all)
    public var chosen: Bool? = nil             // you moved the markers yourself
    public var flow: Bool? = nil               // the flow smoothing is on (switched on by the scene's words)
    public var flowWord: String? = nil         // the word that did it
    public var flowOff: Bool? = nil            // you turned it off
    public var flowRefused: Bool? = nil        // a moving animal was found, so it stays off
    public var flowShort: Bool? = nil          // the clip is too short for it
    var steady = false                         // not saved: playing a made flow loop, which needs no colour lock
    public init(start: Double = 0, end: Double? = nil, blend: Double? = nil, clean: [Double]? = nil, hardCut: Bool? = nil) { self.start = start; self.end = end; self.blend = blend; self.clean = clean; self.hardCut = hardCut }
    // Written by hand: older projects lack the newer keys, and a number that is not finite (NaN) can never be written to the project file.
    enum CodingKeys: String, CodingKey { case start, end, blend, clean, subject, ghostRisk, ghostLeft, hardCut, chosen, flow, flowWord, flowOff, flowRefused, flowShort }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        start = (try c.decodeIfPresent(Double.self, forKey: .start)) ?? 0
        end = try c.decodeIfPresent(Double.self, forKey: .end); blend = try c.decodeIfPresent(Double.self, forKey: .blend)
        clean = try c.decodeIfPresent([Double].self, forKey: .clean)
        subject = try? c.decodeIfPresent(String.self, forKey: .subject)
        ghostRisk = try? c.decodeIfPresent(Double.self, forKey: .ghostRisk); ghostLeft = try? c.decodeIfPresent(Double.self, forKey: .ghostLeft)
        hardCut = try? c.decodeIfPresent(Bool.self, forKey: .hardCut)
        chosen = try? c.decodeIfPresent(Bool.self, forKey: .chosen); flow = try? c.decodeIfPresent(Bool.self, forKey: .flow)
        flowRefused = try? c.decodeIfPresent(Bool.self, forKey: .flowRefused)
        flowWord = try? c.decodeIfPresent(String.self, forKey: .flowWord); flowOff = try? c.decodeIfPresent(Bool.self, forKey: .flowOff); flowShort = try? c.decodeIfPresent(Bool.self, forKey: .flowShort)
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        func fin(_ v: Double?) -> Double? { v.flatMap { $0.isFinite ? $0 : nil } }
        try c.encode(start.isFinite ? start : 0, forKey: .start)
        try c.encodeIfPresent(fin(end), forKey: .end); try c.encodeIfPresent(fin(blend), forKey: .blend)
        try c.encodeIfPresent(clean.map { $0.filter(\.isFinite) }, forKey: .clean)
        try c.encodeIfPresent(subject, forKey: .subject)
        try c.encodeIfPresent(fin(ghostRisk), forKey: .ghostRisk); try c.encodeIfPresent(fin(ghostLeft), forKey: .ghostLeft)
        try c.encodeIfPresent(hardCut, forKey: .hardCut)
        try c.encodeIfPresent(chosen, forKey: .chosen); try c.encodeIfPresent(flow, forKey: .flow); try c.encodeIfPresent(flowRefused, forKey: .flowRefused)
        try c.encodeIfPresent(flowWord, forKey: .flowWord); try c.encodeIfPresent(flowOff, forKey: .flowOff); try c.encodeIfPresent(flowShort, forKey: .flowShort)
    } }

/// Title cards: none (the default), only the video's title at the beginning, or the video's title and then a card for every song.
public enum LoopCards: String, Codable, CaseIterable { case none, beginning, everySong
    public var name: String { switch self { case .none: "None"; case .beginning: "Only at the beginning"; case .everySong: "Every song" } }
}

public struct LoopProject: Codable, Equatable {
    public var id = UUID().uuidString
    public var title = ""
    public var screenTitle = ""                 // the title screen at the start (empty = the song title)
    public var songFile = ""                    // older projects: their one song (now the first track)
    public var songSeconds = 0.0
    public var tracks: [LoopTrack] = []         // the music: one song or a playlist (up to 100), in playing order
    public var analysis: [String: TrackAnalysis] = [:]   // what listening to each song found (by file)
    public var transition: LoopTransition? = nil          // nil = the default for the number of songs
    public var crossfade = 6.0, gap = 2.0       // seconds, for Crossfade and Album gaps
    public var evenVolume: Bool? = nil          // nil = on for two or more songs
    public var shuffle = false                  // shuffle each time the playlist repeats (the first time through is in your order)
    public var playOnce = false                 // each song once: the video is as long as the album (or the one song)
    public var cards: LoopCards = .none
    public var songVideos = false               // also make a separate video of each song (with its repeats) beside the long video
    public var effectiveTransition: LoopTransition { transition ?? (tracks.count > 1 ? .automatic : .seamless) }
    public var effectiveEvenVolume: Bool { evenVolume ?? (tracks.count > 1) }
    public var scene = ""                       // what the scene shows
    public var style = ""                       // the look (an art style), optional
    public var motion = ""                      // what moves in the loop clip (written from the picture; you can edit it)
    public var about = ""                       // "About the music": your own words; steers the scene ideas and the YouTube text
    public var pictures: [String] = []          // every picture made or added, oldest first
    public var picture: String?                 // the one the clip starts from
    public var clips: [String] = []             // every loop clip made or added
    public var clip: String?                    // the one in use
    public var shortOptions = LoopShortOptions()
    public var clipLength: Int? = nil          // seconds: 5, 10 or 15 (older 3 and 8 become 5 and 10); nil = 15
    public var motionByPicture: [String: String] = [:]
    public var versionCosts: [String: Double] = [:]
    public var versionQualities: [String: String] = [:]
    public var pendingOptions: ClipOptions? = nil
    public var sharpClip = false                // no longer used (clips are always 768p); kept so older projects open
    public var sceneClips: [String] = []        // the clips the long video changes between (empty or one = only the clip in use)
    public var sceneChange: LoopSceneChange = .songs     // when the scene changes
    public var scenesV2 = true                  // false only while reading an older project ("Both", and the clip in use always joining the list)
    public var sceneMinutes = 10.0              // for a change by time: every this many minutes
    public var subjectClose: [String: Double] = [:]   // pictures drawn from the subject photo that came out too much like it (picture → distance), for a warning
    public var subjectKind: SubjectKind = .auto
    public var nextFocus: NextFocus? = nil      // what "Next scene" keeps (nil = decided from the subject: a creature → the subject, a building → the building, none → the place)
    public var sceneChanges: [String] = []
    public var sceneSlots: [String: [LoopSlot]] = [:]   // the New Design's scenes in playing order, for each way of changing scene (see LoopSlots.swift)
    public var pictureQuality: PictureQuality = .high   // how the pictures are drawn
    public var sharpenClips = true                      // "Sharpen video clips": clips are enlarged picture by picture when the video is made
    public var brightness: Brightness = .bright        // bright unless you approve otherwise
    public var source: String?                  // the source image every "Next scene" starts from (stays the same however many pictures are drawn)
    public var weather: LoopWeather = .any      // a landscape's weather for the pictures drawn (any = what the scene says)
    public var timeOfDay: LoopTimeOfDay = .any  // and its time of day
    public var shot: ShotType = .any            // the type of shot (camera position and framing) of the pictures drawn
    public var checks: [String: [String]] = [:] // the automatic picture check found a fault: picture → [what is wrong, the one change that fixes it]
    public var enlarged: [String] = []           // successful on-device enlargements only
    public var enhanced: [String] = []          // pictures made highest quality
    public var cast = ""                        // the recurring animals, objects and places with the traits that never change (every picture restates them)
    public var castSheet: String? = nil         // a picture of that cast, made once; every picture is drawn to match it
    public var sceneDrawn: String?              // the scene words the picture in use was drawn from (words typed since then are your next scene)      // the major changes used for "next scene" pictures so far (not repeated)
    public var subject: String?                 // a photo of the subject the drawn picture shows (redrawn in the style), in the project folder
    public var clearSky = true                  // new pictures are drawn with a cloudless sky (it loops most cleanly); older projects keep their clouds
    public var kenBurnsPaths: [String: LoopVideo.KenBurnsPath] = [:]     // each picture's own slow pan and zoom (its points), kept per picture so every scene has its own
    public var cameraShots: [String: CameraShot] = [:]     // each picture's camera move made with the camera director (kenBurnsPaths is still written beside it, for older copies of the app)
    public var stillClouds = false               // the clip's instructions freeze the clouds and the sky (no billowing, no drifting)
    public var clipPlaysOnce = false             // the next clip: false = "Loops (repeats smoothly)", true = "Plays once" (see LoopOnce.swift)
    public var onceText = ""                     // "Describe what should happen": sent exactly as typed
    public var motionVersion = 2                 // which instructions wrote the cached "what moves" words (see dropStaleMotion)
    public var effects: [ClipEffect] = []        // falling snow, glitter, rays of sun ticked in an older version
    public var effectsOff: [ClipEffect] = []     // effects you turned off although the words ask for them
    public var keepClipKind = false              // keep "Loops" or "Plays once" as picked, whatever the words suggest
    public var clipEffects: [String: [ClipEffect]] = [:]   // clip → the effects it was made with
    public var flights: [String] = []           // bought clips that play once (originals; the scene is the held picture or an older resting loop)
    public var flightDraft: FlightDraft?        // from an older version: a bought one-way clip not yet put in the video
    public var openings: [String: LoopOpening] = [:]   // scene clip → the clip that plays once before it
    public var pendingJob: String?              // a video clip job that was paid for but not collected yet (the app was closed)
    public var hours = 1.0
    public var imagesUSD = 0.0, videoUSD = 0.0, pictureCount = 0
    public var output: String?                  // the last long video made (full path)
    public var thumbnail: String?, listing: String?     // the YouTube thumbnail and description beside it (full paths)
    public var trims: [String: ClipTrim] = [:]  // for each clip, the part that loops
    public var thumbText = ThumbnailText()       // what is written on the YouTube thumbnail
    public var thumbDesign: ThumbnailDesign? = nil   // how the YouTube thumbnail looks (nil = the app's own design)
    public var ambient: AmbientMix? = nil        // optional ambient nature/noise soundscape (standalone with 0 songs, or blended under songs)
    public var includeMusic = true               // false mutes the input songs on export & preview while keeping them for scene timing/duration
    public var exportAudioFile = ""              // optional replacement audio file inside the loop folder for export & previews
    public var exportAudioName = ""              // original display filename of the replacement audio
    public var exportHeight: Int = 1080          // 1080 (HD) or 2160 (4K)
    public var exportHEVC: Bool = false          // true uses hardware HEVC (hvc1) — ~40-50% smaller files at equal crispness
    public var hasReplacementAudio: Bool { !exportAudioFile.isEmpty }
    public var clipWarning: String?             // what the check found in the clip in use (a mirror flip or a cut), if anything
    public var loopScores: [String: Double] = [:]   // for each clip, how closely the loop's end matches its start (1 = as close as two neighbouring frames)
    public var loopDrift: [String: Double] = [:]    // for each clip, the share of the picture that drifts one way and so gets the slow dissolve (0…1)
    public var trim: ClipTrim { clip.flatMap { trims[$0] } ?? ClipTrim() }
    public init() {}
    public var shownTitle: String { screenTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? title : screenTitle }

    enum CodingKeys: String, CodingKey { case kenBurnsPaths, songVideos, sceneSlots, scenesV2, id, title, screenTitle, about, songFile, songSeconds, tracks, analysis, transition, crossfade, gap, evenVolume, shuffle, playOnce, cards, scene, style, motion, pictures, picture, clips, clip, sharpClip, shortOptions, clipLength, motionByPicture, versionCosts, versionQualities, pendingOptions, clearSky, subject, sceneClips, sceneChange, sceneMinutes, subjectClose, subjectKind, sceneChanges, nextFocus, sceneDrawn, weather, timeOfDay, shot, checks, enhanced, enlarged, cast, castSheet, source, pictureQuality, sharpenClips, brightness, pendingJob, hours, imagesUSD, videoUSD, pictureCount, output, thumbnail, listing, trims, clipWarning, loopScores, loopDrift, thumbText, thumbDesign, ambient, includeMusic, exportAudioFile, exportAudioName, exportHeight, exportHEVC, stillClouds, clipPlaysOnce, onceText, motionVersion, cameraShots, flights, flightDraft, openings, effects, effectsOff, keepClipKind, clipEffects }
    public init(from d: Decoder) throws {                          // every field has a default, so older loop projects always open
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""; screenTitle = try c.decodeIfPresent(String.self, forKey: .screenTitle) ?? ""
        songFile = try c.decodeIfPresent(String.self, forKey: .songFile) ?? ""; songSeconds = try c.decodeIfPresent(Double.self, forKey: .songSeconds) ?? 0
        tracks = try c.decodeIfPresent([LoopTrack].self, forKey: .tracks) ?? []
        if tracks.isEmpty && !songFile.isEmpty { tracks = [LoopTrack(file: songFile, title: title, seconds: songSeconds)] }     // a project from before playlists
        analysis = try c.decodeIfPresent([String: TrackAnalysis].self, forKey: .analysis) ?? [:]
        transition = try c.decodeIfPresent(LoopTransition.self, forKey: .transition)
        crossfade = try c.decodeIfPresent(Double.self, forKey: .crossfade) ?? 6; gap = try c.decodeIfPresent(Double.self, forKey: .gap) ?? 2
        evenVolume = try c.decodeIfPresent(Bool.self, forKey: .evenVolume); shuffle = try c.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        playOnce = try c.decodeIfPresent(Bool.self, forKey: .playOnce) ?? false
        cards = try c.decodeIfPresent(LoopCards.self, forKey: .cards) ?? .none
        songVideos = try c.decodeIfPresent(Bool.self, forKey: .songVideos) ?? false
        scene = try c.decodeIfPresent(String.self, forKey: .scene) ?? ""; style = try c.decodeIfPresent(String.self, forKey: .style) ?? ""
        motion = try c.decodeIfPresent(String.self, forKey: .motion) ?? ""
        about = try c.decodeIfPresent(String.self, forKey: .about) ?? ""
        pictures = try c.decodeIfPresent([String].self, forKey: .pictures) ?? []; picture = try c.decodeIfPresent(String.self, forKey: .picture)
        clips = try c.decodeIfPresent([String].self, forKey: .clips) ?? []; clip = try c.decodeIfPresent(String.self, forKey: .clip)
        shortOptions = try c.decodeIfPresent(LoopShortOptions.self, forKey: .shortOptions) ?? LoopShortOptions()
        clipLength = try c.decodeIfPresent(Int.self, forKey: .clipLength)
        motionByPicture = try c.decodeIfPresent([String: String].self, forKey: .motionByPicture) ?? [:]
        versionCosts = try c.decodeIfPresent([String: Double].self, forKey: .versionCosts) ?? [:]
        versionQualities = try c.decodeIfPresent([String: String].self, forKey: .versionQualities) ?? [:]
        pendingOptions = try c.decodeIfPresent(ClipOptions.self, forKey: .pendingOptions)
        sharpClip = try c.decodeIfPresent(Bool.self, forKey: .sharpClip) ?? false; pendingJob = try c.decodeIfPresent(String.self, forKey: .pendingJob)
        clearSky = try c.decodeIfPresent(Bool.self, forKey: .clearSky) ?? false
        stillClouds = try c.decodeIfPresent(Bool.self, forKey: .stillClouds) ?? false
        clipPlaysOnce = try c.decodeIfPresent(Bool.self, forKey: .clipPlaysOnce) ?? false
        onceText = try c.decodeIfPresent(String.self, forKey: .onceText) ?? ""
        effects = (try? c.decodeIfPresent([ClipEffect].self, forKey: .effects)) ?? []
        effectsOff = (try? c.decodeIfPresent([ClipEffect].self, forKey: .effectsOff)) ?? []
        keepClipKind = (try? c.decodeIfPresent(Bool.self, forKey: .keepClipKind)) ?? false
        clipEffects = (try? c.decodeIfPresent([String: [ClipEffect]].self, forKey: .clipEffects)) ?? [:]
        flights = try c.decodeIfPresent([String].self, forKey: .flights) ?? []
        flightDraft = (try? c.decodeIfPresent(FlightDraft.self, forKey: .flightDraft)) ?? nil
        openings = (try? c.decodeIfPresent([String: LoopOpening].self, forKey: .openings)) ?? [:]
        motionVersion = try c.decodeIfPresent(Int.self, forKey: .motionVersion) ?? 1
        kenBurnsPaths = try c.decodeIfPresent([String: LoopVideo.KenBurnsPath].self, forKey: .kenBurnsPaths) ?? [:]
        cameraShots = ((try? c.decodeIfPresent([String: CameraShot].self, forKey: .cameraShots)) ?? nil) ?? [:]     // a newer or damaged move never stops a project opening
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        sceneClips = try c.decodeIfPresent([String].self, forKey: .sceneClips) ?? []
        subjectClose = try c.decodeIfPresent([String: Double].self, forKey: .subjectClose) ?? [:]
        subjectKind = try c.decodeIfPresent(SubjectKind.self, forKey: .subjectKind) ?? .auto
        sceneChanges = try c.decodeIfPresent([String].self, forKey: .sceneChanges) ?? []
        sceneSlots = (try? c.decodeIfPresent([String: [LoopSlot]].self, forKey: .sceneSlots)) ?? [:]
        if motionVersion < 2 { dropStaleMotion() }
        nextFocus = try c.decodeIfPresent(NextFocus.self, forKey: .nextFocus)
        sceneDrawn = try c.decodeIfPresent(String.self, forKey: .sceneDrawn)
        weather = try c.decodeIfPresent(LoopWeather.self, forKey: .weather) ?? .any
        source = try c.decodeIfPresent(String.self, forKey: .source)
        pictureQuality = try c.decodeIfPresent(PictureQuality.self, forKey: .pictureQuality) ?? .high
        sharpenClips = try c.decodeIfPresent(Bool.self, forKey: .sharpenClips) ?? true
        brightness = try c.decodeIfPresent(Brightness.self, forKey: .brightness) ?? .bright
        if source == nil, let s = subject { source = s }            // one reference picture now: an older subject photo becomes it
        subject = nil
        timeOfDay = try c.decodeIfPresent(LoopTimeOfDay.self, forKey: .timeOfDay) ?? .any
        shot = try c.decodeIfPresent(ShotType.self, forKey: .shot) ?? .any
        enlarged = try c.decodeIfPresent([String].self, forKey: .enlarged) ?? []
        checks = try c.decodeIfPresent([String: [String]].self, forKey: .checks) ?? [:]; enhanced = try c.decodeIfPresent([String].self, forKey: .enhanced) ?? []
        cast = try c.decodeIfPresent(String.self, forKey: .cast) ?? ""; castSheet = try c.decodeIfPresent(String.self, forKey: .castSheet)
        sceneChange = (try? c.decodeIfPresent(LoopSceneChange.self, forKey: .sceneChange)) ?? .songs     // "Both" (no longer offered) reads as nil
        let wasBoth = (try? c.decodeIfPresent(String.self, forKey: .sceneChange)).flatMap { $0 } == "both" || !c.contains(.sceneChange)
        sceneMinutes = try c.decodeIfPresent(Double.self, forKey: .sceneMinutes) ?? 10
        hours = try c.decodeIfPresent(Double.self, forKey: .hours) ?? 1
        imagesUSD = try c.decodeIfPresent(Double.self, forKey: .imagesUSD) ?? 0; videoUSD = try c.decodeIfPresent(Double.self, forKey: .videoUSD) ?? 0
        pictureCount = try c.decodeIfPresent(Int.self, forKey: .pictureCount) ?? 0; output = try c.decodeIfPresent(String.self, forKey: .output)
        thumbnail = try c.decodeIfPresent(String.self, forKey: .thumbnail); listing = try c.decodeIfPresent(String.self, forKey: .listing)
        trims = try c.decodeIfPresent([String: ClipTrim].self, forKey: .trims) ?? [:]; clipWarning = try c.decodeIfPresent(String.self, forKey: .clipWarning)
        loopScores = try c.decodeIfPresent([String: Double].self, forKey: .loopScores) ?? [:]
        loopDrift = try c.decodeIfPresent([String: Double].self, forKey: .loopDrift) ?? [:]
        thumbText = try c.decodeIfPresent(ThumbnailText.self, forKey: .thumbText) ?? ThumbnailText()
        thumbDesign = try c.decodeIfPresent(ThumbnailDesign.self, forKey: .thumbDesign)
        ambient = try c.decodeIfPresent(AmbientMix.self, forKey: .ambient)
        includeMusic = try c.decodeIfPresent(Bool.self, forKey: .includeMusic) ?? true
        exportAudioFile = try c.decodeIfPresent(String.self, forKey: .exportAudioFile) ?? ""
        exportAudioName = try c.decodeIfPresent(String.self, forKey: .exportAudioName) ?? ""
        exportHeight = try c.decodeIfPresent(Int.self, forKey: .exportHeight) ?? 1080
        exportHEVC = try c.decodeIfPresent(Bool.self, forKey: .exportHEVC) ?? false
        if try c.decodeIfPresent(Bool.self, forKey: .scenesV2) != true {      // once, for a project from before 2.0.5
            if wasBoth { sceneChange = tracks.count > 1 ? .songs : .time }
            if let shown = clip, !sceneClips.isEmpty, !sceneClips.contains(shown) { sceneClips.insert(shown, at: 0) }     // it always played, so it stays in the list
        }
    }
}

public enum LoopVideo {
    public static let fileName = "loop.json"
    public static let clipSeconds = 15
    public static let fps = 30
    public static let width = 1920, height = 1080
    public static let videoBitrate = 3_500_000, audioBitrate = 192_000          // "1080p, efficient": about 1.7 GB per hour
    public static let songBlend = 3.0                                           // seconds of the song's end blended into its beginning
    public static let clipBlend = 1.6                                           // seconds of the clip's end dissolved into its beginning
    public static let cardSeconds = 5.0                                         // a song's title card: 1 s in, 3 s held, 1 s out
    public static let titleScreenEnd = 8.5                                      // the video's title has faded by then

    // MARK: project folder
    public static func isLoopProject(_ dir: URL) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent(fileName).path) }
    public static func load(_ dir: URL) throws -> LoopProject { try JSONDecoder().decode(LoopProject.self, from: Data(contentsOf: dir.appendingPathComponent(fileName))) }
    /// Checked boundary for UI changes, paid jobs and backups: callers can keep the project open and retry a failed write.
    public static func saveChecked(_ p: LoopProject, _ dir: URL) throws {
        projectWriteLock.lock(); defer { projectWriteLock.unlock() }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(p).write(to: dir.appendingPathComponent(fileName), options: .atomic)
        SpendLedger.record(p.id, SpendLedger.Entry(title: p.title + " (looping video)", path: dir.path, imagesUSD: p.imagesUSD, videoUSD: p.videoUSD, pictures: p.pictureCount))
    }
    /// Compatibility for optional derived analysis. User edits and accepted paid jobs must use saveChecked.
    @discardableResult
    public static func save(_ p: LoopProject, _ dir: URL) -> Bool {
        do { try saveChecked(p, dir); return true } catch { return false }
    }

    /// A new looping project: its own folder "<title> – looping video" (never overwriting another), with optional songs and/or an ambient soundscape.
    public static func create(songs: [URL], title: String, ambient: AmbientMix? = nil, config: Config = .load()) async throws -> (LoopProject, URL) {
        let fm = FileManager.default
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = songs.first?.deletingPathExtension().lastPathComponent ?? ambient?.presetName ?? "Ambient Video"
        let base = (cleanTitle.isEmpty ? fallbackName : cleanTitle).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var dir = config.projectsRoot.appendingPathComponent("\(base) – looping video"), n = 2
        while fm.fileExists(atPath: dir.path) { dir = config.projectsRoot.appendingPathComponent("\(base) – looping video \(n)"); n += 1 }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var p = LoopProject(); p.title = cleanTitle.isEmpty ? base : cleanTitle
        p.ambient = ambient
        p.sceneChange = songs.count > 1 ? .songs : .time        // one song or ambient-only has no song changes
        if !songs.isEmpty { try await addTracks(&p, dir: dir, files: songs) }
        else { try saveChecked(p, dir) }
        return (p, dir)
    }
    public static func create(song: URL, title: String, config: Config = .load()) async throws -> (LoopProject, URL) { try await create(songs: [song], title: title, config: config) }

    public static let maxTracks = 100
    /// Copies songs into the project (in "tracks"), named after their files; their names default to the file name.
    public static func addTracks(_ p: inout LoopProject, dir: URL, files: [URL]) async throws {
        let taskBase = p
        let fm = FileManager.default
        let folder = dir.appendingPathComponent("tracks")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let room = maxTracks - p.tracks.count
        guard room > 0 else { throw MVError("A looping video can have at most \(maxTracks) songs.") }
        for src in files.prefix(room) {
            var name = src.lastPathComponent, k = 2
            while fm.fileExists(atPath: folder.appendingPathComponent(name).path) { name = src.deletingPathExtension().lastPathComponent + " \(k)." + src.pathExtension; k += 1 }
            try fm.copyItem(at: src, to: folder.appendingPathComponent(name))
            let secs = (try? await AVURLAsset(url: folder.appendingPathComponent(name)).load(.duration)).map(CMTimeGetSeconds) ?? 0
            p.tracks.append(LoopTrack(file: "tracks/" + name, title: src.deletingPathExtension().lastPathComponent, seconds: secs))
        }
        if let f = p.tracks.first { p.songFile = f.file; p.songSeconds = f.seconds }
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
        if files.count > room { throw MVError("Only \(room) more song\(room == 1 ? "" : "s") could be added: a looping video can have at most \(maxTracks).") }
    }

    /// Listens to every song not listened to yet (where its sound starts and ends, its loudness, how it ends and begins). Returns true if any was new.
    @discardableResult
    public static func ensureAnalysis(_ p: inout LoopProject, dir: URL, progress: ((String, Double) -> Void)? = nil) throws -> Bool {
        let taskBase = p
        let todo = p.tracks.filter { (p.analysis[$0.file]?.version ?? 0) < TrackAnalysis.currentVersion }       // new songs, and songs measured the old way
        for (k, t) in todo.enumerated() {
            try Task.checkCancellation()
            progress?("Listening to “\(t.title)” (\(k + 1) of \(todo.count))…", Double(k) / Double(max(1, todo.count)))
            p.analysis[t.file] = try LoopAudio.analyze(dir.appendingPathComponent(t.file))
        }
        if !todo.isEmpty { try saveMediaResult(p, startedFrom: taskBase, dir: dir) }
        return !todo.isEmpty
    }

    /// The same number every time for the same project (Swift's own hashes change on every launch), so the shuffle in the video and in its chapters always match.
    static func stableSeed(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h | 1
    }

    /// The plan of the music (needs every song listened to): which song plays when, the joins, and the exact length.
    /// When there are no songs (ambient soundscape or silent loop), schedules the exact chosen length directly.
    public static func plan(_ p: LoopProject) -> LoopAudio.Plan? {
        if p.tracks.isEmpty {
            let secs = max(60.0, p.hours * 3600.0)
            return LoopAudio.Plan(plays: [], total: secs, songsEnd: secs)
        }
        let an = p.tracks.compactMap { p.analysis[$0.file] }
        guard !an.isEmpty, an.count == p.tracks.count else { return nil }
        return LoopAudio.plan(analyses: an, transition: p.effectiveTransition, crossfade: p.crossfade, gap: p.gap, evenVolume: p.effectiveEvenVolume,
                              shuffle: p.shuffle, minimum: p.hours * 3600, seed: stableSeed(p.id), onePass: p.playOnce,
                              repeats: p.tracks.map { $0.repeatMode.resolved(sceneMinutes: p.sceneMinutes) })
    }

    /// Replaces the song of an open project.
    public static func replaceSong(_ p: inout LoopProject, dir: URL, song: URL) async throws {
        let taskBase = p
        let fm = FileManager.default
        let name = "song-\(Int(Date().timeIntervalSince1970))." + (song.pathExtension.isEmpty ? "mp3" : song.pathExtension.lowercased())
        try fm.copyItem(at: song, to: dir.appendingPathComponent(name))
        p.songFile = name
        p.songSeconds = (try? await AVURLAsset(url: dir.appendingPathComponent(name)).load(.duration)).map(CMTimeGetSeconds) ?? 0
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    // MARK: ideas, picture, clip
    /// Ten calm scenes that loop well, written by the local model from the song title (and the look, if chosen).
    public static func suggestScenes(title: String, style: String, about: String = "", avoid: [String] = [], config: Config = .load()) async throws -> [String] {
        let omlx = OMLX(config: config); try await omlx.ensureReady()
        let prompt = """
        A song called "\(title)" will play for hours as calm background (study) music over ONE looping video scene.\(style.isEmpty ? "" : " The look: \(style).")\(about.isEmpty ? "" : " About the music, in the maker's words (the scenes must suit it): \(about)")
        Suggest 10 different scenes that loop beautifully: a fixed viewpoint with gentle, continuous, repeating motion (rain on a window, a crackling fireplace, a waterfall, \
        a river, falling snow, steam from a cup, city lights in the rain, waves, candle light, mist over a lake). Motion that repeats in place, never something travelling across. \
        Prefer water, fire, light, rain, snow and mist; avoid falling petals, leaves, paper or hair blowing about (the clip maker animates those poorly). No people walking in or out, no text.
        \(avoid.isEmpty ? "" : "Do not repeat these: " + avoid.prefix(20).joined(separator: " | ") + "\n")Each scene is one vivid sentence of 12–25 words. Reply with ONLY the 10 scenes, one per line, no numbers.
        """
        let r = try await omlx.chat(model: omlx.llm, parts: [.text(prompt)], maxTokens: 900)
        let lines = r.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*\"0123456789.)")) }.filter { $0.count > 20 }
        guard !lines.isEmpty else { throw MVError("No scene ideas came back. Try again.") }
        return Array(lines.prefix(10))
    }

    /// Scene ideas from a picture (the picture in use, or the subject photo): ten next scenes that keep what you chose. The place: the same spot at other
    /// times, in other weather or seasons. The building: the same building from other viewpoints and at other times. The subject: the same subject in ten other places.
    public static func suggestScenes(picture: URL, focus: NextFocus, about: String = "", avoid: [String] = [], config: Config = .load()) async throws -> [String] {
        guard let img = loadImage(picture, maxPixel: 768), let jpeg = PictureFit.jpegData(img, quality: 0.8) else { throw MVError("The picture couldn't be read.") }
        var text = "This picture is the starting point for a long, calm looping video (study music)."
        if !about.isEmpty { text += " About the music: \(about)." }
        switch focus {
        case .place: text += " Suggest 10 scenes of the SAME place (the same landmarks and layout), each with one clear change: another time of day, weather (rain, a storm, snow, mist), season, or a calm new element that belongs there."
        case .building: text += " Suggest 10 scenes of the SAME main building, kept true to life: each from another natural viewpoint and at another time, in other weather or another season."
        case .subject: text += " Suggest 10 scenes of the SAME main subject (the main creature, person or object in the picture) in 10 completely different calm places."
        }
        text += " Each must suit a fixed camera with gentle motion that repeats in place (water, rain, snow, mist, fire, smoke, flickering light); nothing walking or travelling across, no text."
        if !avoid.isEmpty { text += " Do not repeat these: " + avoid.prefix(20).joined(separator: " | ") + "." }
        text += " Each scene is one vivid sentence of 12–25 words. Reply with ONLY the 10 scenes, one per line, no numbers."
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!); req.httpMethod = "POST"; req.timeoutInterval = 60
        req.setValue("Bearer \(config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [[String: Any]] = [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]]
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": "meta/muse-ember-1.1", "temperature": 0.9, "messages": [["role": "user", "content": content]]] as [String: Any])
        let (d, resp) = try await OpenRouterRetry.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let ch = (j["choices"] as? [[String: Any]])?.first,
              let msg = (ch["message"] as? [String: Any])?["content"] as? String else { throw MVError("No scene ideas came back. Try again.") }
        let lines = msg.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*\"0123456789.)")) }.filter { $0.count > 20 }
        guard !lines.isEmpty else { throw MVError("No scene ideas came back. Try again.") }
        return Array(lines.prefix(10))
    }

    /// Draws the picture the clip starts from. Returns its cost.
    @discardableResult
    public static func makePicture(_ p: inout LoopProject, dir: URL, config: Config = .load()) async throws -> Double {
        let taskBase = p
        let scene = p.scene.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scene.isEmpty else { throw MVError("Describe the scene first (or press “Suggest scenes”).") }
        let cloudless = p.clearSky && !mentionsSky(scene) && (p.weather == .any || p.weather == .clear)
        let prompt = "\(scene)\(conditions(p)) \(p.brightness.words)\(StylePreset.styleClause(p.style)) A calm, beautiful scene for a long looping background video: a fixed viewpoint, balanced composition, " +
            "elements that can move gently and endlessly (water, light, weather, smoke, leaves)." + (cloudless ? " A clear, cloudless sky." : "") + " Widescreen 16:9 landscape composition, no text, no lettering, no watermark."
        // the reference picture (if any): what to keep from it, never a copy of it
        let reference = p.source.flatMap { SubjectPicture.referenceJPEG(dir.appendingPathComponent($0)) }
        let focus = nextFocus(p, dir: dir)
        var roles: [String] = [], refs: [Data] = []
        if let r = reference { refs.append(r); roles.append(SubjectPicture.referenceRole(focus)) }
        if let c = castSheetJPEG(p, dir: dir) { refs.append(c); roles.append(castSheetRole) }
        let gen = try await OpenRouter.generateImage(prompt: prompt + castWords(p) + rolesText(roles),
                                                     apiKey: config.openRouterKey, referenceJPEGs: refs, scene: scene,
                                                     quality: p.pictureQuality, rule: p.brightness.words)
        let stored = try await storePicture(gen, dir: dir)
        let name = stored.file; if stored.enlarged { p.enlarged.append(name) }
        p.versionCosts[name] = gen.costUSD; p.versionQualities[name] = p.pictureQuality.name
        _ = PictureLibrary.save(dir.appendingPathComponent(name), title: p.title, config: config)
        p.pictures.append(name); p.picture = name; p.imagesUSD += gen.costUSD; p.pictureCount += 1; p.sceneDrawn = scene
        await checkPicture(&p, dir: dir, picture: name, idea: scene, config: config)
        if reference != nil, let s = p.source, let d = SubjectPicture.distance(dir.appendingPathComponent(s), dir.appendingPathComponent(name)), d < SubjectPicture.tooClose(focus) { p.subjectClose[name] = Double(d) }
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
        return gen.costUSD
    }

    /// The next scene, from the picture in use: a vision model looks at it and picks one MAJOR change (time of day, weather, season, light, or a calm new
    /// element) that makes it clearly a different scene in the SAME place, plus a slightly different camera angle. Returns the new scene in words, the change, and the cost.
    /// What "Next scene" keeps when you haven't chosen: the subject photo decides (a creature → the subject, a building or landscape → the building), otherwise the place.
    public static func nextFocus(_ p: LoopProject, dir: URL) -> NextFocus {
        NextFocus.resolve(p.nextFocus, reference: p.source.map { dir.appendingPathComponent($0) })
    }

    public static func nextSceneIdea(picture: URL, scene: String, focus: NextFocus = .place, avoid: [String] = [], keep: String = "", config: Config = .load()) async throws -> (scene: String, change: String, cost: Double) {
        guard let img = loadImage(picture, maxPixel: 768), let jpeg = PictureFit.jpegData(img, quality: 0.8) else { throw MVError("The picture couldn't be read.") }
        let described: String = scene.isEmpty ? "" : " (it was described as: \(scene))"
        var text = "This picture is one scene of a long, calm looping video" + described + ". "
        if focus == .subject {
            text += "Plan the NEXT scene: the SAME main subject (the main creature, person or object in the picture, with exactly the same look) in a completely DIFFERENT location "
            text += "that suits a calm video (another landscape, a different place in nature, a cosy interior, a shore, a forest, a meadow), seen from a different angle. "
            text += "The subject stays calm and moves only a little in place (no walking or travelling across). "
            if !avoid.isEmpty { text += "Do not repeat these places: " + avoid.joined(separator: "; ") + ". " }
            text += "Reply with exactly two lines. Line 1: the new scene in one vivid sentence of 15–35 words, naming the subject and the new place. Line 2: CHANGE: the new place in 3–8 words."
        } else {
            text += "Plan the NEXT scene of the video: the SAME location, "
            if focus == .building { text += "with the main building kept exactly as it is (its true architecture), " }
            text += "with its landmarks, buildings, landforms and art style unchanged, but ONE major change that makes it clearly a different scene, such as a different time of day "
            text += "(dawn, golden evening, moonlit night), different weather (gentle rain, falling snow, mist, a clearing storm), a different season, or a calm new element that belongs there "
            text += "(lanterns lit in the windows, a boat moored at the shore, a campfire, fireflies). Motion in the clip must repeat in place, so no people or animals walking, no vehicles travelling. "
            if !avoid.isEmpty { text += "Do not repeat these changes: " + avoid.joined(separator: "; ") + ". " }
            if !keep.isEmpty { text += "The weather and time of day are fixed (\(keep)), so the major change must be something else (the season, a calm new element, the view). " }
            if focus == .building { text += "Choose a noticeably different but natural viewpoint of the building. " }
            text += "Reply with exactly two lines. Line 1: the new scene in one vivid sentence of 15–35 words, naming the location and the change. Line 2: CHANGE: the major change in 3–8 words."
        }
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!); req.httpMethod = "POST"; req.timeoutInterval = 60
        req.setValue("Bearer \(config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [[String: Any]] = [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]]
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": "meta/muse-ember-1.1", "temperature": 0.9, "usage": ["include": true], "messages": [["role": "user", "content": content]]] as [String: Any])
        let (d, resp) = try await OpenRouterRetry.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let ch = (j["choices"] as? [[String: Any]])?.first,
              let msg = (ch["message"] as? [String: Any])?["content"] as? String else { throw MVError("No idea for the next scene came back. Try again.") }
        let lines = msg.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”*")) }.filter { !$0.isEmpty }
        guard let first = lines.first(where: { !$0.uppercased().hasPrefix("CHANGE") && $0.count > 15 }) else { throw MVError("No idea for the next scene came back. Try again.") }
        let change = lines.first { $0.uppercased().hasPrefix("CHANGE") }.map { String($0.drop(while: { $0 != ":" }).dropFirst()).trimmingCharacters(in: .whitespaces) } ?? ""
        return (first.replacingOccurrences(of: "Line 1:", with: "").trimmingCharacters(in: .whitespaces), change, ((j["usage"] as? [String: Any])?["cost"] as? NSNumber)?.doubleValue ?? 0)
    }

    /// Draws the next scene from the picture in use: the same place and look, one major change, a slightly different angle. The new picture becomes the one in use
    /// (make a clip from it and add it to "Scenes"). Returns the cost.
    @discardableResult
    public static func makeNextPicture(_ p: inout LoopProject, dir: URL, config: Config = .load()) async throws -> Double {
        let taskBase = p
        // the source image: chosen once (the picture in use the first time) and kept, so every next scene starts from the same picture
        if p.source == nil || !FileManager.default.fileExists(atPath: dir.appendingPathComponent(p.source!).path) { p.source = p.picture }
        guard let pic = p.source else { throw MVError("Draw or add the first picture first.") }
        let prevURL = dir.appendingPathComponent(pic)
        let focus = nextFocus(p, dir: dir)
        // a scene you typed since the last picture is drawn as it is (your words, never replaced); otherwise the app picks the change
        let typed = p.scene.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixed = [p.weather.words, p.timeOfDay.words].filter { !$0.isEmpty }
        let idea = !typed.isEmpty && typed != p.sceneDrawn ? (scene: typed, change: typed, cost: 0.0)
                                                           : try await nextSceneIdea(picture: prevURL, scene: p.scene, focus: focus, avoid: p.sceneChanges, keep: fixed.joined(separator: ", "), config: config)
        guard let img = loadImage(prevURL, maxPixel: 1024), let prev = PictureFit.jpegData(img, quality: 0.85) else { throw MVError("The picture couldn't be read.") }
        let change = idea.change.isEmpty ? idea.scene : idea.change
        let keep: String
        switch focus {
        case .place: keep = "Keep the SAME location: the same landmarks, buildings, landforms and layout, and the same art style. Show it from a SLIGHTLY different camera angle (a small step to one side, a little higher or lower). Make this major change so it is clearly a different scene: \(change)."
        case .building: keep = "Keep the SAME main building exactly as it is (its true architecture: shape, proportions, towers, windows, rooflines, materials) and the same art style. Show it from a noticeably different but natural camera angle, and make this major change so it is clearly a different scene: \(change)."
        case .subject: keep = "Keep the SAME main subject (the main creature, person or object in the reference: exactly the same look, colours, markings and features) and the same art style, but put it in a completely DIFFERENT place: \(change). Show it from a different angle, in a calm, natural pose. Do not reuse the reference's background or composition."
        }
        var refs = [prev]
        if let c = castSheetJPEG(p, dir: dir) { refs.append(c) }
        let prompt = "\(idea.scene)\(conditions(p)) \(p.brightness.words)\(StylePreset.styleClause(p.style)) A calm, beautiful scene for a long looping background video: a fixed viewpoint, balanced composition. " +
            "The attached reference picture is the picture this video is based on (never copy it). " +
            keep + castWords(p) + (refs.count > 1 ? " The second attached picture is \(castSheetRole)." : "") + " Widescreen 16:9 landscape composition, no text, no lettering, no watermark."
        let gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, referenceJPEGs: refs, scene: idea.scene, quality: p.pictureQuality, rule: p.brightness.words)
        let stored = try await storePicture(gen, dir: dir)
        let name = stored.file; if stored.enlarged { p.enlarged.append(name) }
        p.versionCosts[name] = gen.costUSD; p.versionQualities[name] = p.pictureQuality.name
        _ = PictureLibrary.save(dir.appendingPathComponent(name), title: p.title, config: config)
        p.pictures.append(name); p.picture = name; p.imagesUSD += gen.costUSD + idea.cost; p.pictureCount += 1
        p.scene = idea.scene; p.sceneDrawn = idea.scene
        await checkPicture(&p, dir: dir, picture: name, idea: idea.scene, config: config)
        if !idea.change.isEmpty { p.sceneChanges.append(idea.change) }
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
        return gen.costUSD + idea.cost
    }

    // MARK: the same picture features as a music video (see "Feature parity" in CLAUDE.md)
    /// Saves a drawn picture in the folder: made 4× sharper on this Mac when it can (3840 wide), otherwise as drawn. Returns its file name.
    static func storePicture(_ gen: OpenRouter.GeneratedImage, dir: URL, prefix: String = "picture") async throws -> (file: String, enlarged: Bool) {
        var stamp = Int(Date().timeIntervalSince1970)
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(prefix)-\(stamp).jpg").path) || FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(prefix)-\(stamp).\(gen.fileExtension)").path) { stamp += 1 }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mv_\(UUID().uuidString).\(gen.fileExtension)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try gen.data.write(to: tmp)
        let sharp = "\(prefix)-\(stamp).jpg"
        if await SuperRes.enlarge(tmp, to: dir.appendingPathComponent(sharp)) { return (sharp, true) }
        let name = "\(prefix)-\(stamp).\(gen.fileExtension)"
        try gen.data.write(to: dir.appendingPathComponent(name))
        return (name, false)
    }
    /// The automatic picture check (about a tenth of a cent): a fault is kept with the picture, with its one-change fix.
    static func checkPicture(_ p: inout LoopProject, dir: URL, picture: String, idea: String, config: Config) async {
        guard let r = await PictureCheck.check(dir.appendingPathComponent(picture), idea: idea, focal: [], cast: p.cast, config: config) else { return }
        p.imagesUSD += r.cost
        if let problem = r.problem, let fix = r.fix { p.checks[picture] = [problem, fix] } else { p.checks[picture] = nil }
    }
    static let castSheetRole = "the cast sheet of this video: draw every recurring animal, object and place feature exactly as it looks on it (the same shapes, colours and markings); do not redesign them; do not copy the sheet's layout or plain background"
    static func castSheetJPEG(_ p: LoopProject, dir: URL) -> Data? {
        p.castSheet.flatMap { loadImage(dir.appendingPathComponent($0), maxPixel: 1024) }.flatMap { PictureFit.jpegData($0, quality: 0.85) }
    }
    static func castWords(_ p: LoopProject) -> String {
        let c = p.cast.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? "" : " Recurring cast (wherever they appear, draw them exactly like this; do not redesign them): \(c)"
    }
    static func rolesText(_ roles: [String]) -> String {
        roles.isEmpty ? "" : roles.count == 1 ? " The attached picture is \(roles[0])." : " Reference pictures are attached, in this order: " + roles.enumerated().map { "(\($0.offset + 1)) \($0.element)" }.joined(separator: "; ") + "."
    }

    /// "Fix it": redraws the picture changing only the fault the check found. The new picture is used; the old one stays in the list.
    @discardableResult
    public static func fixPicture(_ p: inout LoopProject, dir: URL, picture: String, config: Config = .load()) async throws -> Double {
        guard let fix = p.checks[picture]?.last else { throw MVError("There is nothing to fix in this picture.") }
        return try await redraw(&p, dir: dir, picture: picture, prompt: PictureCheck.fixPrompt(fix), enhance: false, useEditor: true, config: config)
    }
    /// "Make highest quality": redraws the picture from itself at the picture maker's very highest level (more detail, sharper), then sharpens it.
    @discardableResult
    public static func highestQuality(_ p: inout LoopProject, dir: URL, picture: String, config: Config = .load()) async throws -> Double {
        let idea = p.picture == picture ? (p.sceneDrawn ?? p.scene) : p.scene
        return try await redraw(&p, dir: dir, picture: picture, prompt: Pipeline.highestQualityPrompt(idea: idea, style: p.style), enhance: true, config: config)
    }
    static func redraw(_ p: inout LoopProject, dir: URL, picture: String, prompt: String, enhance: Bool, useEditor: Bool = false, config: Config) async throws -> Double {
        let taskBase = p
        guard let img = loadImage(dir.appendingPathComponent(picture), maxPixel: 1536), let jpeg = PictureFit.jpegData(img, quality: 0.92) else { throw MVError("The picture couldn't be read.") }
        let gen: OpenRouter.GeneratedImage
        if useEditor {
            gen = try await OpenRouter.editImage(prompt: prompt, referenceJPEG: jpeg, apiKey: config.openRouterKey)
        } else {
            gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, fallbackCostEstimate: enhance ? PictureQuality.enhanceEstimate : p.pictureQuality.estimate,
                                                     referenceJPEGs: [jpeg], quality: p.pictureQuality, enhance: enhance)
        }
        let stored = try await storePicture(gen, dir: dir)
        let name = stored.file; if stored.enlarged { p.enlarged.append(name) }
        p.versionCosts[name] = gen.costUSD; p.versionQualities[name] = p.pictureQuality.name
        _ = PictureLibrary.save(dir.appendingPathComponent(name), title: p.title, config: config)
        if let k = p.pictures.firstIndex(of: picture) { p.pictures.insert(name, at: k + 1) } else { p.pictures.append(name) }
        p.picture = name; p.imagesUSD += gen.costUSD; p.pictureCount += 1
        if enhance { p.enhanced.append(name); p.versionQualities[name] = "Highest quality" }
        if p.source == picture { p.source = name }            // the picture next scenes are based on follows its better version
        await checkPicture(&p, dir: dir, picture: name, idea: p.sceneDrawn ?? p.scene, config: config)       // a fix can bring a new fault
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
        return gen.costUSD
    }
    /// The cast sheet: one picture of the recurring animals, objects and places, made once; every picture is drawn to match it.
    @discardableResult
    public static func makeCastSheet(_ p: inout LoopProject, dir: URL, config: Config = .load()) async throws -> Double {
        let taskBase = p
        let cast = p.cast.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cast.isEmpty else { return 0 }
        let prompt = "A clean reference sheet for an illustrator: each recurring animal, object and landmark of this video shown once, side by side, on a plain light background, evenly and brightly lit, clearly separated. \(cast)\(StylePreset.styleClause(p.style)) No text, no labels, no lettering, no watermark."
        let gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, quality: p.pictureQuality)
        let name = "castsheet-\(Int(Date().timeIntervalSince1970)).\(gen.fileExtension)"
        try gen.data.write(to: dir.appendingPathComponent(name))
        p.castSheet = name; p.imagesUSD += gen.costUSD; try saveMediaResult(p, startedFrom: taskBase, dir: dir)
        return gen.costUSD
    }

    /// The chosen weather and time of day, in words for the picture maker ("" when both are left to the scene).
    public static func conditions(_ p: LoopProject) -> String { conditions(weather: p.weather, time: p.timeOfDay, shot: p.shot) }
    public static func conditions(weather: LoopWeather, time: LoopTimeOfDay, shot: ShotType = .any) -> String {
        let parts = [weather.words, time.words].filter { !$0.isEmpty }
        return (parts.isEmpty ? "" : " Weather and time (these decide the light and the sky): " + parts.joined(separator: ", ") + ".")
            + (shot == .any ? "" : " Type of shot: \(shot.words).")
    }

    /// True when the scene words say something about the sky or the weather (then "Cloudless sky" is not added).
    static func mentionsSky(_ scene: String) -> Bool {
        scene.range(of: #"\b(storm\w*|rain\w*|cloud\w*|overcast|thunder\w*|lightning|snow\w*|mist\w*|fog\w*|haz[ey]|sky|skies|sunset|sunrise|dawn|dusk|night|moon\w*|stars?|aurora|wind\w*|gale|blizzard|drizzl\w*|sleet|grey|gray)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Uses a picture of your own as the source image for next scenes (copied in; it is not the picture in use).
    public static func setSource(_ p: inout LoopProject, dir: URL, file: URL) throws {
        let taskBase = p
        let name = "source-\(Int(Date().timeIntervalSince1970)).\(file.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: file, to: dir.appendingPathComponent(name))
        p.source = name; try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    /// Uses a picture of your own.
    public static func addPicture(_ p: inout LoopProject, dir: URL, file: URL, config: Config = .load()) throws {
        let taskBase = p
        let name = "picture-own-\(Int(Date().timeIntervalSince1970)).\(file.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: file, to: dir.appendingPathComponent(name))
        _ = PictureLibrary.save(dir.appendingPathComponent(name), title: p.title, config: config)
        p.pictures.append(name); p.picture = name; try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    /// Uses a video clip of your own as the loop.
    public static func addClip(_ p: inout LoopProject, dir: URL, file: URL, config: Config = .load()) throws {
        let taskBase = p
        let name = "clip-own-\(Int(Date().timeIntervalSince1970)).\(file.pathExtension.lowercased())"
        try FileManager.default.copyItem(at: file, to: dir.appendingPathComponent(name))
        _ = PictureLibrary.save(dir.appendingPathComponent(name), title: p.title, config: config)
        p.clips.append(name); p.clip = name
        applyCheck(&p, clip: name, dir: dir)
        autoFlow(&p, clip: name, dir: dir)
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    /// The loop clip's instruction, in the video model's own layout (alignment line, description, soundscape, music). Your "what moves" words go inside it
    /// exactly as typed; only the app's own sentences are adapted to them, or shortened to stay within the limit. `flow`: the scene's words.
    public static func clipPrompt(scene: String, motion: String = "", style: String = "", seconds: Int = 15, stillClouds: Bool = false, effects: [ClipEffect] = [], flow: String = "") -> String {
        let words = motion.trimmingCharacters(in: .whitespacesAndNewlines)
        let moving = words.isEmpty ? "The parts of the scene that would naturally stir move very gently." : "What moves: " + words + (".!?".contains(words.last!) ? "" : ".")
        let camera = ClipWords.movesCamera(words)
        let kind = camera ? nil : WordTriggers.flowWord(in: flow + ". " + words)
        let light = effects.isEmpty && words.range(of: ClipWords.lightChange, options: [.regularExpression, .caseInsensitive]) == nil
        let align = "How the reference pictures align with the target video — Picture 1 (from Shot 1) aligns with the 0.00-second mark of the target video; Picture 2 (from Shot 1) aligns with the "
            + String(format: "%.2f", Double(seconds)) + "-second mark of the target video."
        let view = camera ? "The camera moves as described and returns to the exact framing of Picture 1 by the last frame."
                          : "Static Shot. The camera position and lens remain still."
        let keep = "Everything visible in Picture 1 stays in view, in the same number and place."
        let pace: String
        if let kind {
            let what = kind.range(of: "fire|flame", options: .regularExpression) != nil ? "The flames flicker at a steady rate"
                : kind.contains("smoke") ? "Smoke rises at a constant speed" : kind.contains("rain") ? "Rain falls at a constant speed"
                : kind.range(of: "fog|mist", options: .regularExpression) != nil ? "The mist drifts at a constant speed"
                : (flow + " " + words).range(of: #"\b(rocks?|stones?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil ? "Water flows at a constant speed over the rocks" : "Water flows at a constant speed"
            pace = what + " in continuous, unbroken motion" + (light ? "; the surroundings, light and exposure stay unchanged." : ".")
        } else {
            pace = "Movement is smooth, natural and unhurried for all \(seconds) seconds, and the last frame matches Picture 1." + (light ? " The light and colours stay unchanged." : "")
        }
        let clouds = stillClouds ? "The sky and clouds are completely still." : ""
        let added = ClipEffect.ordered(effects).map(\.sentence).joined(separator: " ")
        func build(_ parts: [String], sound: String) -> String {
            [align, "", "integrated_multimodal_description: [Shot 1] In the art style, framing and composition of Picture 1. " + parts.filter { !$0.isEmpty }.joined(separator: " "),
             "overall_soundscape: " + sound, "non_diegetic_music: N/A"].joined(separator: "\n")
        }
        let sound = "Quiet natural ambient sound of the place continues evenly."
        // the whole of the app's wording; then less of it when your words are long
        for prompt in [build([view, keep, moving, pace, clouds, added], sound: sound), build([view, moving, pace, clouds, added], sound: "Quiet ambient sound."),
                       build([view, moving, added], sound: "Quiet ambient sound.")] where OpenRouterVideo.promptLength(prompt) <= OpenRouterVideo.promptLimit {
            return prompt
        }
        return OpenRouterVideo.promptLength(words) > 0 ? words : build([view, moving], sound: "Quiet.")
    }

    /// The instruction for listing what moves in the picture (a separate wording for frozen clouds).
    static func motionInstructions(stillClouds: Bool = false) -> String {
        let sky = stillClouds
            ? "the clouds and the sky never move at all (do not say the clouds or the sky move in any way); "
            : "clouds and mist only billow softly where they are, very slowly, never drifting across; "
        let example = stillClouds
            ? "\"snow falling gently, smoke curling from the chimney, firelight flickering in the window; the cabin, the clouds and the pines stay still\""
            : "\"snow falling gently, smoke curling from the chimney, firelight flickering in the window, clouds billowing softly in place; the cabin and the pines stay still\""
        return "This picture becomes a short looping video with a completely still camera. Look carefully at THIS picture and list what in it should move, and how, " +
            "so it looks real. Name only things you can actually see in it, in the order of how much they matter. Never mention anything that is not in the picture, " +
            "not even to say that it stays still or is absent, and never copy things from the example. Moving water, waves, rain, snow, fire, smoke and flames move " +
            "naturally (for water, say how it moves near the shore or edge too), and everything moves slowly, at roughly a quarter of its natural speed (except water, fire, smoke and rain, which flow steadily at their natural speed); " + sky + "anything that turns or flows " +
            "(a water wheel, a waterfall, a stream) keeps the same direction the whole time (say which way); any person or animal you can see only makes small movements in place (never walking, riding or travelling across the picture, which would jump back when the clip repeats); if you see none, do not mention people or animals. Then say which large things stay still. The form, for a quite different picture " +
            "(a snowy cabin): " + example + ". " +
            "Write only what does happen, without the words no, not or without. One line, 15–40 words. Reply with ONLY that line."
    }

    /// Looks at the picture once (a cheap cloud vision call, a fraction of a cent) and lists what should move in the loop clip. Returns the text and its cost.
    public static func describeMotion(file: URL, config: Config = .load(), stillClouds: Bool = false) async -> (text: String, cost: Double)? {
        guard let img = loadImage(file, maxPixel: 768) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary); CGImageDestinationFinalize(dest)
        let text = motionInstructions(stillClouds: stillClouds)
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!); req.httpMethod = "POST"; req.timeoutInterval = 60
        req.setValue("Bearer \(config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [[String: Any]] = [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + (data as Data).base64EncodedString()]]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["model": "meta/muse-ember-1.1", "temperature": 0.2, "usage": ["include": true], "messages": [["role": "user", "content": content]]] as [String: Any])
        guard let (d, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ch = (j["choices"] as? [[String: Any]])?.first,
              let msg = (ch["message"] as? [String: Any])?["content"] as? String else { return nil }
        let line = msg.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"“”.")).replacingOccurrences(of: "\n", with: " ")
        guard line.count > 10 else { return nil }
        return (line, ((j["usage"] as? [String: Any])?["cost"] as? NSNumber)?.doubleValue ?? 0)
    }

    /// Fills in "what moves" for the picture in use (replacing the description of an earlier picture). Never throws: without it the clip uses the general wording.
    public static func refreshMotion(_ p: inout LoopProject, dir: URL, config: Config = .load()) async {
        let taskBase = p
        guard let pic = p.picture else { return }
        if let cached = p.motionByPicture[pic] { p.motion = cached; return }
        guard let r = await describeMotion(file: dir.appendingPathComponent(pic), config: config, stillClouds: p.stillClouds) else { return }
        p.motion = r.text; p.motionByPicture[pic] = r.text; p.imagesUSD += r.cost; _ = try? saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }
    public static func clipPrice(perSecond768: Double, seconds: Int? = nil) -> Double { ClipOptions(seconds: seconds).price(perSecond768: perSecond768) }

    /// Makes the selected loop clip from the picture in use. The order is recorded the moment it is placed, so a paid clip is never lost.
    public static func makeClip(_ p: inout LoopProject, dir: URL, config: Config = .load(), onPhase: ((String) -> Void)? = nil, words: String? = nil) async throws {
        guard pendingLoopJobs(dir).allSatisfy({ p.ownedClipFiles.contains(clipFile(job: $0.id)) }), p.pendingJob == nil else { throw MVError("A paid clip is still pending. Reopen this project to recover it before ordering another clip.") }
        guard let pic = p.picture, let frame = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(pic)) else { throw MVError("Make or add the picture first. The clip starts from it.") }
        let scene = p.scene.trimmingCharacters(in: .whitespacesAndNewlines)
        var options = ClipOptions(seconds: p.clipLength)
        let effects = p.activeEffects              // asked for by the words, or ticked in an older version
        options.effects = effects
        // Always a loop; "Plays once" is bought only by makeOnceClip, so nothing automatic ever sends your description.
        let brief = clipPrompt(scene: scene, motion: words ?? p.motion, style: p.style, seconds: options.generatedSeconds(), stillClouds: p.stillClouds, effects: effects, flow: p.sceneWords)
        // Anchor both first_frame and last_frame to the same hero picture for a native seamless loop!
        let clip = try await OpenRouterVideo.generate(prompt: brief, firstFrameJPEG: frame, lastFrameJPEG: frame, seconds: options.generatedSeconds(), apiKey: config.openRouterKey,
                                                      resolution: OpenRouterVideo.resolution, exactPrompt: true,
                                                      onJob: { id in try recordLoopJob(PendingLoopJob(id: id, options: options), dir: dir) }, onPhase: onPhase)
        p.pendingOptions = options
        try await keepClip(&p, dir: dir, data: clip.data, cost: clip.costUSD ?? options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: clip.jobID)
        if config.videoRealismCheck, let c = p.clip {
            let checkBase = p
            onPhase?("Checking the clip looks physically believable…")
            let check = await Pipeline.realismWarning(clipFile: dir.appendingPathComponent(c), idea: p.scene, config: config)
            p.videoUSD += check.costUSD
            if let warning = check.warning { p.clipWarning = [p.clipWarning, warning].compactMap { $0 }.joined(separator: " ") }
            try saveMediaResult(p, startedFrom: checkBase, dir: dir)
        }
    }

    /// Generates a smooth 5-second morph transition clip between two scene pictures using TBC Mischief 2 (`first_frame` → `last_frame`, $0.10).
    /// The order is recorded like any paid clip, so it can be collected later; the clip joins the ones the long video changes between.
    public static func makeMorphTransition(_ p: inout LoopProject, from startPic: String, to endPic: String, dir: URL, config: Config = .load(), onPhase: ((String) -> Void)? = nil) async throws {
        guard pendingLoopJobs(dir).allSatisfy({ p.ownedClipFiles.contains(clipFile(job: $0.id)) }), p.pendingJob == nil else { throw MVError("A paid clip is still pending. Reopen this project to recover it before ordering another clip.") }
        guard let f1 = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(startPic)),
              let f2 = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(endPic)) else {
            throw MVError("Both scene pictures must be readable to create a morph transition.")
        }
        let prompt = "Smooth, seamless cinematic transition morphing naturally from the opening scene into the ending scene. Gentle camera drift, continuous lighting and colors, physically plausible motion, no cuts, no text."
        let options = ClipOptions(seconds: 5)
        let clip = try await OpenRouterVideo.generate(prompt: prompt, firstFrameJPEG: f1, lastFrameJPEG: f2, seconds: 5, apiKey: config.openRouterKey,
                                                      resolution: OpenRouterVideo.resolution,
                                                      onJob: { id in try recordLoopJob(PendingLoopJob(id: id, options: options, morph: true), dir: dir) }, onPhase: onPhase)
        p.pendingOptions = options
        try await keepClip(&p, dir: dir, data: clip.data, cost: clip.costUSD ?? options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: clip.jobID)
    }

    /// The clip in use was made with another kind, description or effects than the ones chosen now.
    public static func clipIsOutOfDate(_ p: LoopProject) -> Bool {
        guard let c = p.clip else { return false }
        let plan = p.clipPlan
        if plan.once { return OpenRouterVideo.onceProblem(plan.words) == nil && p.openings[c]?.text != plan.words }
        if p.openings[c]?.text != nil { return true }
        return p.activeEffects != ClipEffect.ordered(p.clipEffects[c] ?? [])
    }

    static func keepClip(_ p: inout LoopProject, dir: URL, data: Data, cost: Double, config: Config, jobID: String? = nil) async throws {
        let taskBase = p
        let name = "clip-" + (jobID.map { String(stableSeed($0)) } ?? UUID().uuidString) + ".mp4"
        if p.ownedClipFiles.contains(name) { p.pendingJob = nil; p.pendingOptions = nil; try saveMediaResult(p, startedFrom: taskBase, dir: dir); return }
        try data.write(to: dir.appendingPathComponent(name))
        let job = pendingLoopJobs(dir).first { $0.id == jobID }
        // the held picture is made first: if it fails, nothing is recorded and the paid job is collected again later
        let hold = job?.role == "once" ? try await holdClip(dir: dir, after: name) : nil
        _ = PictureLibrary.saveClip(dir.appendingPathComponent(name), pictureName: nil, title: p.title, config: config)
        p.versionCosts[name] = cost; p.versionQualities[name] = OpenRouterVideo.resolution
        p.videoUSD += cost; p.pendingJob = nil
        if let hold {
            useOnce(&p, bought: name, hold: hold, text: job?.options.onceText ?? "")
            p.pendingOptions = nil; try saveMediaResult(p, startedFrom: taskBase, dir: dir); return
        }
        if job?.role == "flight" {          // ordered by an older version: not a scene until you choose to use it (free)
            p.flights.append(name)
            p.flightDraft = FlightDraft(file: name, words: job?.options.flyTo ?? "", end: clipEnd(dir.appendingPathComponent(name)), effects: job?.options.effects)
            p.pendingOptions = nil; try saveMediaResult(p, startedFrom: taskBase, dir: dir); return
        }
        if job?.role == "rest", let opening = job?.opening {
            p.clips.append(name); p.clip = name
            p.openings[name] = opening; p.clipWarning = nil
            p.clipEffects[name] = job?.options.effects ?? []
            if let f = p.flightDraft, f.file == opening.file { p.flightDraft = nil }
            p.trims[name] = nativeJoin(dir.appendingPathComponent(name)) ?? ClipTrim(blend: 0.25)
            p.loopScores[name] = 0; p.loopDrift[name] = 0
            var list = p.sceneClips.filter { p.clips.contains($0) }
            if !list.isEmpty, !list.contains(name) { list.append(name); p.sceneClips = list }
            p.pendingOptions = nil; try saveMediaResult(p, startedFrom: taskBase, dir: dir); return
        }
        if pendingLoopJobs(dir).contains(where: { $0.id == jobID && $0.morph == true }) {
            // added to the clips the video changes between; the clip in use stays the one in use
            var list = sceneClips(p); p.clips.append(name); list.append(name)
            p.versionQualities[name] = "Morph transition"; p.trims[name] = ClipTrim(); p.sceneClips = list
            if p.clip == nil { p.clip = name }
            if list.count > 1 && p.sceneChange == .never { p.sceneChange = p.tracks.count > 1 ? .songs : .time }
            p.pendingOptions = nil; try saveMediaResult(p, startedFrom: taskBase, dir: dir); return
        }
        p.clips.append(name); p.clip = name
        p.clipEffects[name] = p.pendingOptions?.effects ?? []
        if p.pendingOptions?.flyTo != nil {
            // a one-way-and-back clip ordered by an older version: kept whole, never cut to a "best loop" (that would cut the movement out)
            p.clipWarning = nil
            p.trims[name] = nativeJoin(dir.appendingPathComponent(name)) ?? ClipTrim(blend: 0.25)
        } else { applyCheck(&p, clip: name, dir: dir); autoFlow(&p, clip: name, dir: dir) }
        p.pendingOptions = nil
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    /// A clip that was ordered (and paid for) but not collected because the app was closed: fetch it now. Returns a sentence for the user, or nil.
    public static func recoverClip(_ p: inout LoopProject, dir: URL, config: Config = .load(), fetch: ((String, String) async -> OpenRouterVideo.JobResult)? = nil) async -> String? {
        var jobs = pendingLoopJobs(dir)
        if let legacy = p.pendingJob, !jobs.contains(where: { $0.id == legacy }) {
            let record = PendingLoopJob(id: legacy, options: p.pendingOptions ?? ClipOptions())
            do { try recordLoopJob(record, dir: dir); jobs.append(record) } catch { return "Could not preserve paid clip recovery: " + error.localizedDescription }
        }
        guard !jobs.isEmpty else { return nil }
        var notes: [String] = []
        for job in jobs {
            let status: OpenRouterVideo.JobResult
            if let fetch { status = await fetch(job.id, config.openRouterKey) } else { status = await OpenRouterVideo.fetchFinished(jobID: job.id, apiKey: config.openRouterKey) }
            switch status {
            case .finished(let data, let cost):
                do {
                    p.pendingOptions = job.options
                    try await keepClip(&p, dir: dir, data: data, cost: cost ?? job.options.price(perSecond768: OpenRouterVideo.fallbackPricePerSecond), config: config, jobID: job.id)
                    // Live-state acknowledgement clears the ledger after the UI has retained this original.
                    notes.append(job.role == "flight" ? "A paid one-way clip has been collected. Choose “Use it” on the loop clip card (free)." : job.role == "once" ? "The paid clip that plays once has been collected and is now in use." : "The paid loop clip has been collected and is now in use.")
                } catch { notes.append("The paid job is kept for recovery: " + error.localizedDescription) }
            case .failed:
                do { try removeLoopJob(job.id, dir: dir); notes.append("A pending loop clip failed at TBC Mischief 2. Check OpenRouter activity before ordering again.") } catch { notes.append(error.localizedDescription) }
            case .running: notes.append("A paid loop clip is still being made. Open this project again to collect it.")
            case .unknown: notes.append("A paid loop clip could not be checked yet. Its recovery record is kept.")
            }
        }
        p.pendingJob = nil; p.pendingOptions = nil
        do { var latest = try load(dir); latest.pendingJob = nil; latest.pendingOptions = nil; try saveChecked(latest, dir) } catch { notes.append("Could not save recovery status: " + error.localizedDescription) }
        return notes.joined(separator: "\n")
    }

    /// A free clip made on this Mac (a camera move or a still): nothing in it moves by itself, so there is nothing to check for ghosts.
    static func isCameraClip(_ p: LoopProject, _ clip: String) -> Bool { let q = p.versionQualities[clip] ?? ""; return q.hasPrefix("Ken Burns") || q.hasPrefix("Still") || q.hasPrefix("Plays once") }

    /// Checks a clip that has not been checked yet (projects made before the check existed). Returns true when something changed.
    @discardableResult
    public static func checkIfNeeded(_ p: inout LoopProject, dir: URL) -> Bool {
        guard let c = p.clip, FileManager.default.fileExists(atPath: dir.appendingPathComponent(c).path) else { return false }
        var changed = checkLoop(&p, clip: c, dir: dir)
        // the flow smoothing follows the words, for clips you already have too (free; the original clip is kept)
        for clip in Set(sceneClips(p) + [c]) where autoFlow(&p, clip: clip, dir: dir) { changed = true }
        return changed
    }

    private static func checkLoop(_ p: inout LoopProject, clip c: String, dir: URL) -> Bool {
        if p.trims[c] == nil { applyCheck(&p, clip: c, dir: dir, turning: false); return true }
        // clips from before the best-loop search: find it, unless you moved the markers yourself
        if p.loopScores[c] == nil, p.clipWarning == nil, p.trims[c] == ClipTrim() { applyBestLoop(&p, clip: c, dir: dir); return true }
        // loops from before the ghost check (a moving animal or object that shows twice at the join): checked now, once
        if p.trims[c]?.ghostRisk == nil, p.loopScores[c] != nil, !isCameraClip(p, c) { rateLoop(&p, clip: c, dir: dir); return true }
        // loops rated before the slow dissolve and the colour lock: rated again as they now look (the markers stay where they are)
        if p.loopScores[c] != nil, p.loopDrift[c] == nil { rateLoop(&p, clip: c, dir: dir); return true }
        return false
    }

    // MARK: checking a clip
    /// What a clip check found: moments where the picture turns into its mirror image, cuts to a different shot, or something turning (a wheel)
    /// starts turning the other way, and the longest clean stretch.
    public struct ClipCheck { public var mirrors: [Double]; public var cuts: [Double]; public var turns: [Double] = []; public var best: ClipTrim?; public var length: Double }

    /// Looks through the whole clip (12 pictures a second, small): a sudden change between two pictures is a cut; if the new picture matches the
    /// previous one turned left to right (or upside down), it is a mirror flip. Generated video sometimes does this halfway through.
    public static func checkClip(_ url: URL, turning: Bool = true) -> ClipCheck {
        let asset = AVURLAsset(url: url)
        let length = CMTimeGetSeconds(asset.duration)
        guard let track = asset.tracks(withMediaType: .video).first, let r = try? AVAssetReader(asset: asset) else { return ClipCheck(mirrors: [], cuts: [], best: nil, length: length) }
        let W = 96, H = 54
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        r.add(out); r.startReading()
        var frames: [(t: Double, px: [Float])] = []
        var lastT = -1.0
        while let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
            let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            if t - lastT < 1.0 / 12 - 0.001 { continue }
            lastT = t
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self), bpr = CVPixelBufferGetBytesPerRow(pb)
            var g = [Float](repeating: 0, count: W * H)
            for y in 0..<H { for x in 0..<W { let p = base + y * bpr + x * 4; g[y * W + x] = (Float(p[0]) + 2 * Float(p[1]) + Float(p[2])) / 4 } }
            CVPixelBufferUnlockBaseAddress(pb, .readOnly)
            frames.append((t, g))
        }
        guard frames.count > 4 else { return ClipCheck(mirrors: [], cuts: [], best: nil, length: length) }
        func diff(_ a: [Float], _ b: [Float], mirrorX: Bool = false, mirrorY: Bool = false) -> Float {
            var s: Float = 0
            for y in 0..<H { for x in 0..<W {
                let bx = mirrorX ? W - 1 - x : x, by = mirrorY ? H - 1 - y : y
                s += abs(a[y * W + x] - b[by * W + bx])
            } }
            return s / Float(W * H)
        }
        let d = (1..<frames.count).map { diff(frames[$0].px, frames[$0 - 1].px) }
        let median = d.sorted()[d.count / 2]
        var mirrors: [Double] = [], cuts: [Double] = []
        for i in d.indices where d[i] > max(4 * median, median + 10) {
            let a = frames[i + 1].px, b = frames[i].px
            let flipped = min(diff(a, b, mirrorX: true), diff(a, b, mirrorY: true), diff(a, b, mirrorX: true, mirrorY: true))
            if flipped < d[i] * 0.5 { mirrors.append(frames[i + 1].t) } else { cuts.append(frames[i + 1].t) }
        }
        let turns = turning ? turnReversals(url) : []
        let events = (mirrors + cuts + turns).sorted()
        guard !events.isEmpty else { return ClipCheck(mirrors: [], cuts: [], best: nil, length: length) }
        // the longest stretch without a flip, a cut or a change of turning direction that faces the same way as the picture the clip started from
        // (after an odd number of flips it is mirrored); either turning direction may be the right one, so only the length counts there
        let bounds = [0.0] + events + [length]
        var best = ClipTrim(start: 0, end: events[0] - 0.1, clean: [0, events[0] - 0.1]), bestLen = 0.0
        var flips = 0
        for k in 0..<(bounds.count - 1) {
            if k > 0, mirrors.contains(bounds[k]) { flips += 1 }
            guard flips % 2 == 0 else { continue }
            let s = k == 0 ? 0 : bounds[k] + (turns.contains(bounds[k]) ? 0.5 : 0.1), e = k == bounds.count - 2 ? length : bounds[k + 1] - (turns.contains(bounds[k + 1]) ? 0.5 : 0.1)
            if e - s > bestLen { bestLen = e - s; best = ClipTrim(start: s, end: e >= length - 0.05 ? nil : e, clean: [s, e]) }
        }
        return ClipCheck(mirrors: mirrors, cuts: cuts, turns: turns, best: best, length: length)
    }

    /// The best loop inside `within` (seconds into the clip): the start and end where the picture AND the motion match most closely, so the
    /// dissolve from the end back to the start joins two nearly identical moments. Loops are kept at least 8 seconds long (shorter ones repeat
    /// too visibly). Parts that drift one way (clouds sliding across) can never match and get their own slow dissolve, so a second search leaves
    /// them out and matches the rest as closely as possible. Returns the trim (its end includes the dissolve) and a score: 1 ≈ as close as two
    /// neighbouring frames, higher is worse.
    public static func bestLoop(_ url: URL, within: ClipTrim = ClipTrim(), minLoop: Double = 8) -> (trim: ClipTrim, score: Double, share: Double)? {
        let fr = SmallFrames(url)
        guard fr.t.count > 24 else { return nil }
        let grey = fr.t.indices.map(fr.grey)
        let length = fr.length
        let lo = fr.t.firstIndex { $0 >= within.start - 0.001 } ?? 0
        let hi = fr.t.lastIndex { $0 <= (within.end ?? length) + 0.001 } ?? (fr.t.count - 1)
        let fps = 12.0
        let usable = max(0, fr.t[hi] - fr.t[lo])
        let baseBlend = min(clipBlend, max(0.15, usable * 0.16))
        let blend = max(1, Int((baseBlend * fps).rounded()))
        let minGap = max(2, Int(min(minLoop, max(0.25, usable - baseBlend - 0.25)) * fps))
        let clean: [Double]? = within == ClipTrim() ? nil : [within.start, within.end ?? length]
        func d(_ a: Int, _ b: Int, _ w: [Float]?) -> Float {
            var s: Float = 0, n: Float = 0; let x = grey[a], y = grey[b]
            if let w { for k in 0..<x.count { s += abs(x[k] - y[k]) * w[k]; n += w[k] } } else { for k in 0..<x.count { s += abs(x[k] - y[k]) }; n = Float(x.count) }
            return s / max(n, 1)
        }
        // how much the scene changes by itself in one second (the yardstick: a join like half a second of natural change is invisible)
        let oneSecond = stride(from: lo, to: max(lo, hi - 12), by: 3).map { d($0, $0 + 12, nil) }.sorted()
        let typical = max(0.25, oneSecond.isEmpty ? 1 : oneSecond[oneSecond.count / 2])
        let iMax = min(hi - minGap - blend, lo + Int(4 * fps))                   // the loop starts within the first 4 seconds of the usable part
        guard iMax >= lo else { return nil }
        // a moving animal or object anywhere in the clip: differences there count more, so the join falls where it is out of the way or still
        let subjectW = LoopGhost.subjectWeights(url, from: fr.t[lo], to: fr.t[hi]).map { m in m.map { 1 + 3 * $0 } }
        func search(_ w0: [Float]?) -> (trim: ClipTrim, raw: Float)? {
            let w: [Float]? = subjectW == nil ? w0 : (w0 == nil ? subjectW : zip(w0!, subjectW!).map { $0 * $1 })
            var best: (i: Int, j: Int, cost: Float)? = nil
            for i in lo...iMax {
                for j in (i + minGap)...(hi - blend) {
                    // both sides are on screen during the dissolve: compare the whole stretch, picture and motion
                    var c: Float = 0
                    for k in stride(from: 0, through: blend, by: 2) { c += d(i + k, j + k, w) }
                    c /= Float(blend / 2 + 1)
                    let cost = c - Float(j - i) * 0.002 * typical                     // a slight preference for longer loops
                    if best == nil || cost < best!.cost { best = (i, j, cost) }
                }
            }
            guard let b = best else { return nil }
            var raw: Float = 0
            for k in stride(from: 0, through: blend, by: 2) { raw += d(b.i + k, b.j + k, w) }
            raw /= Float(blend / 2 + 1)
            // the more the join differs, the longer (and so softer) the dissolve, as far as the clip allows
            let score = Double(raw / typical)
            // a worse join gets a longer, softer dissolve, except with a moving subject: a longer dissolve only makes it show twice for longer
            let want = subjectW != nil ? baseBlend : (score <= 1.5 ? baseBlend : (score <= 3 ? baseBlend * 1.5 : baseBlend * 2))
            let room = min((clean?.last ?? length) - fr.t[b.j], (fr.t[b.j] - fr.t[b.i]) / 3)
            let blendUsed = max(0.1, min(want, room))
            let start = fr.t[b.i], end = min(length, fr.t[b.j] + blendUsed)
            return (ClipTrim(start: start, end: end >= length - 0.05 ? nil : end, blend: blendUsed, clean: clean), raw)
        }
        guard let first = search(nil) else { return nil }
        /// The result with the ghost check's answer kept in its trim.
        func finish(_ trim: ClipTrim, _ score: Double, _ share: Double) -> (trim: ClipTrim, score: Double, share: Double) {
            var t = trim
            if let g = LoopGhost.check(url, trim: t) { t.subject = g.subject; t.ghostRisk = g.risk; t.ghostLeft = g.left }
            // the share and score as the blend now draws it (the subject has left the slow dissolve)
            if t.subject != nil, let b = loopBlend(fr, trim: t), b.score.isFinite, b.share.isFinite { return (t, b.score, b.share) }
            return (t, score, share)
        }
        guard let b1 = loopBlend(fr, trim: first.trim) else { return finish(first.trim, Double(first.raw / typical), 0) }
        // the parts with the slow dissolve hardly matter at the join: search again, matching the rest
        if b1.share > 0.02 {
            let slow = Float(clipBlend / max(clipBlend, b1.slowSeconds))
            let w = b1.mask.map { 1 - $0 * (1 - slow) }
            if let second = search(w), let b2 = loopBlend(fr, trim: second.trim), b2.score < b1.score { return finish(second.trim, b2.score, b2.share) }
        }
        return finish(first.trim, b1.score, b1.share)
    }

    /// A clip whose last picture already matches its first (the video model was pinned to it) needs no dissolve: the whole clip, joined straight.
    /// Nil when the two ends differ by more than neighbouring pictures do, everywhere or in any one place.
    public static func nativeJoin(_ url: URL) -> ClipTrim? {
        let fr = SmallFrames(url)
        guard fr.t.count > 24 else { return nil }
        func diff(_ a: Int, _ b: Int) -> (mean: Float, worst: Float) {
            let x = fr.grey(a), y = fr.grey(b); let d = x.indices.map { abs(x[$0] - y[$0]) }
            return (d.reduce(0, +) / Float(d.count), d.sorted()[d.count * 99 / 100])
        }
        let steps = stride(from: 1, to: fr.t.count, by: 3).map { diff($0 - 1, $0) }
        let mean = steps.map(\.mean).sorted()[steps.count / 2], worst = steps.map(\.worst).sorted()[steps.count / 2]
        let end = diff(fr.t.count - 1, 0)
        // (the small floors allow for the picture's own compression noise; anything more must be in keeping with how much the clip changes by itself)
        guard end.mean <= max(0.8, mean * 1.5), end.worst <= max(6, worst * 1.5) else { return nil }
        return ClipTrim(hardCut: true)
    }

    /// A score in words: how seamless the loop will look.
    public static func loopQuality(_ score: Double) -> String {
        score <= 1.5 ? "excellent — the end matches the start almost exactly" : (score <= 3 ? "good — the join is a soft dissolve that is hard to spot" : (score <= 5 ? "fair — a gentle dissolve may be noticeable" : "weak — the end and the start look quite different; try making another clip"))
    }

    /// Sets the clip's loop to its best stretch (inside the part without flips, cuts or a change of turning direction).
    public static func applyBestLoop(_ p: inout LoopProject, clip: String, dir: URL) {
        let cur = p.trims[clip] ?? ClipTrim()
        let clean = p.clipWarning != nil ? ClipTrim(start: cur.clean?.first ?? cur.start, end: cur.clean?.last ?? cur.end) : ClipTrim()
        guard let r = bestLoop(dir.appendingPathComponent(clip), within: clean) else { p.loopScores[clip] = 99; return }
        p.trims[clip] = r.trim; p.trims[clip]?.flow = cur.flow; p.trims[clip]?.flowRefused = cur.flowRefused; p.trims[clip]?.flowOff = cur.flowOff; p.trims[clip]?.flowWord = cur.flowWord; p.loopScores[clip] = r.score; p.loopDrift[clip] = r.share
    }

    /// The rating and the slowly dissolving share for the loop as it is now (after you move the markers, or for loops rated before the slow dissolve).
    public static func rateLoop(_ p: inout LoopProject, clip: String, dir: URL) {
        if !isCameraClip(p, clip) { LoopGhost.refresh(&p, clip: clip, dir: dir) }          // a moving animal near the join, so it is kept out of the slow dissolve
        guard let b = loopBlend(dir.appendingPathComponent(clip), trim: p.trims[clip] ?? ClipTrim()) else { return }
        // a project must always be savable: a measurement that is not a number (it cannot be written to the project file) is left out
        if b.score.isFinite { p.loopScores[clip] = b.score }
        if b.share.isFinite { p.loopDrift[clip] = b.share }
    }

    /// Checks a new clip; if it flips, cuts or something in it starts turning the other way, the loop is set to the longest clean stretch and a warning is kept.
    static func applyCheck(_ p: inout LoopProject, clip: String, dir: URL, turning: Bool = true) {
        let c = checkClip(dir.appendingPathComponent(clip), turning: turning)
        guard let best = c.best else {
            p.clipWarning = nil
            // a clip that already ends where it starts is repeated as it is, with no dissolve; anything else gets the best-loop search
            if var join = nativeJoin(dir.appendingPathComponent(clip)) { join.ghostRisk = 0; join.ghostLeft = 0; p.trims[clip] = join; p.loopScores[clip] = 0; p.loopDrift[clip] = 0; return }
            p.trims[clip] = ClipTrim(); applyBestLoop(&p, clip: clip, dir: dir); return
        }
        func clock(_ s: Double) -> String { String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60)) }
        var what: [String] = []
        if !c.mirrors.isEmpty { what.append("turns into its mirror image at \(c.mirrors.map(clock).joined(separator: ", "))") }
        if !c.cuts.isEmpty { what.append("cuts to a different shot at \(c.cuts.map(clock).joined(separator: ", "))") }
        if !c.turns.isEmpty { what.append("has something turning (like a wheel) that starts turning the other way at \(c.turns.map(clock).joined(separator: ", "))") }
        let end = best.end ?? c.length
        p.trims[clip] = best
        p.clipWarning = "This clip " + what.joined(separator: " and ") + ". The loop now uses only \(clock(best.start))–\(clock(end)) (\(String(format: "%.1f", end - best.start)) s, the longest part without it). Move the markers below to change it, or make another clip."
        applyBestLoop(&p, clip: clip, dir: dir)                              // the best loop inside that part
    }

    // MARK: YouTube
    /// The thumbnail and description for the long video `video` (it does not have to exist yet: they go where it is saved).
    /// The thumbnail uses the picture; with only your own clip, its first frame.
    public static func makeYouTubeFiles(_ p: inout LoopProject, dir: URL, video: URL, config: Config = .load()) async throws {
        let taskBase = p
        var source = p.picture.map { dir.appendingPathComponent($0) }
        if source == nil, let c = p.clip {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: dir.appendingPathComponent(c))); g.appliesPreferredTrackTransform = true
            if let img = try? g.copyCGImage(at: .zero, actualTime: nil), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent("thumbnail-source.jpg") as CFURL, "public.jpeg" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary); CGImageDestinationFinalize(dest)
                source = dir.appendingPathComponent("thumbnail-source.jpg")
            }
        }
        guard let pic = source else { throw MVError("Add the picture or the loop clip first: the thumbnail is made from it.") }
        try? ensureAnalysis(&p, dir: dir)
        let listing = await YouTubeKit.loopListing(p, plan: plan(p), config: config)
        let t = thumbWords(p)
        let f = try YouTubeKit.writeFiles(beside: video, picture: pic, thumbTitle: t.title, badge: t.badge, line: t.line, listing: listing, design: ThumbnailLooks.effective(p.thumbDesign), assetsDir: dir)
        p.thumbnail = f.thumbnail.path; p.listing = f.description.path
        try saveMediaResult(p, startedFrom: taskBase, dir: dir)
    }

    /// The picture the thumbnail is made from when you have not chosen another: the loop's picture, else the clip's first frame (kept as thumbnail-source.jpg).
    public static func thumbnailSourceFile(_ p: LoopProject, dir: URL) -> URL? {
        if let pic = p.picture { let u = dir.appendingPathComponent(pic); if FileManager.default.fileExists(atPath: u.path) { return u } }
        let src = dir.appendingPathComponent("thumbnail-source.jpg")
        if FileManager.default.fileExists(atPath: src.path) { return src }
        guard let c = p.clip else { return nil }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: dir.appendingPathComponent(c))); g.appliesPreferredTrackTransform = true
        guard let img = try? g.copyCGImage(at: .zero, actualTime: nil), let dest = CGImageDestinationCreateWithURL(src as CFURL, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? src : nil
    }

    /// The automatic words for the thumbnail: the video's title, its length ("8 HOURS", "FULL ALBUM") and "Study · Focus · Relax".
    public static func thumbAuto(_ p: LoopProject) -> (title: String, badge: String, line: String) {
        (p.shownTitle, YouTubeKit.lengthBadge(p, total: plan(p)?.total), "Study · Focus · Relax")
    }
    static func thumbWords(_ p: LoopProject) -> (title: String?, badge: String?, line: String?) {
        let a = thumbAuto(p); return p.thumbText.resolved(title: a.title, badge: a.badge, line: a.line)
    }
    /// Draws the thumbnail again with the words chosen now (the description is not touched).
    public static func redrawThumbnail(_ p: LoopProject, dir: URL) throws {
        guard let path = p.thumbnail else { return }
        let pic = p.picture.map { dir.appendingPathComponent($0) } ?? dir.appendingPathComponent("thumbnail-source.jpg")
        let t = thumbWords(p)
        try YouTubeKit.thumbnail(picture: pic, title: t.title, badge: t.badge, line: t.line, output: URL(fileURLWithPath: path), design: ThumbnailLooks.effective(p.thumbDesign), assetsDir: dir)
    }

    // MARK: making the long video
    /// Recommended bitrate scaled by resolution and codec (1080p H.264: 3.5M, 1080p HEVC: 2.5M, 4K H.264: 16M, 4K HEVC: 10M).
    public static func targetBitrate(height: Int, hevc: Bool) -> Int {
        if height >= 2160 { return hevc ? 10_000_000 : 16_000_000 }
        if height >= 1440 { return hevc ? 6_000_000 : 9_000_000 }
        return hevc ? 2_500_000 : videoBitrate
    }
    /// The size of the finished file, in bytes.
    public static func estimatedBytes(hours: Double, height: Int = 1080, hevc: Bool = false) -> Int64 {
        estimatedBytes(seconds: hours * 3600, height: height, hevc: hevc)
    }

    /// Free space on the disk that holds `folder`.
    public static func freeBytes(at folder: URL) -> Int64? {
        (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    /// Encodes pictures with the Mac's hardware encoder (H.264 or HEVC `hvc1`), a keyframe at the start of each piece, and keeps the encoded pictures in memory.
    final class PieceEncoder {
        private var session: VTCompressionSession?
        private var out: [CMSampleBuffer] = []
        private let lock = NSLock()
        private var next = 0                    // timestamps keep rising across pieces (the encoder needs that); they are set again when written
        let W: Int, H: Int, fps: Int
        init(W: Int, H: Int, bitrate: Int, hevc: Bool = false, fps: Int = LoopVideo.fps) throws {
            self.W = W; self.H = H; self.fps = fps
            var s: VTCompressionSession?
            let codec: CMVideoCodecType = hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
            let spec = [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary
            guard VTCompressionSessionCreate(allocator: nil, width: Int32(W), height: Int32(H), codecType: codec, encoderSpecification: spec, imageBufferAttributes: nil,
                                             compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &s) == noErr, let s else { throw MVError("The video encoder could not start.") }
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanFalse)
            if !hevc {
                VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
            }
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)   // every picture depends only on earlier ones: a piece can follow any piece
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: (fps * 4) as CFNumber)
            // Match the main renderer's SDR Rec.709 contract, including compressed pieces and previews.
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ColorPrimaries, value: kCMFormatDescriptionColorPrimaries_ITU_R_709_2)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_TransferFunction, value: kCMFormatDescriptionTransferFunction_ITU_R_709_2)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_YCbCrMatrix, value: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
            VTCompressionSessionPrepareToEncodeFrames(s)
            session = s
        }
        deinit { if let s = session { VTCompressionSessionInvalidate(s) } }
        func encode(_ pb: CVPixelBuffer, index _: Int, keyframe: Bool) {
            guard let s = session else { return }
            let index = next; next += 1
            let props = keyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
            VTCompressionSessionEncodeFrame(s, imageBuffer: pb, presentationTimeStamp: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)),
                                            duration: CMTime(value: 1, timescale: CMTimeScale(fps)), frameProperties: props, infoFlagsOut: nil) { [weak self] status, _, sb in
                guard status == noErr, let sb, let self else { return }
                self.lock.lock(); self.out.append(sb); self.lock.unlock()
            }
        }
        /// Everything encoded since the last call, in order.
        func finishPiece() -> [CMSampleBuffer] {
            if let s = session { VTCompressionSessionCompleteFrames(s, untilPresentationTimeStamp: .invalid) }
            lock.lock(); let o = out; out = []; lock.unlock()
            return o.sorted { CMSampleBufferGetPresentationTimeStamp($0) < CMSampleBufferGetPresentationTimeStamp($1) }
        }
    }

    /// Draws one picture of the loop: the clip (repeating, its end dissolving into its start), plus the title screen or the final fade.
    /// Parts that drift one way dissolve slowly (over several seconds around the join) while the rest has the short dissolve, and the colour lock
    /// spreads any slow change of colour over the whole period.
    final class LoopPainter {
        let late: VideoClipSource, early: VideoClipSource       // the end of the loop and its beginning, each read in order
        let origin: Double                                       // clip time where both sources start
        let start: Double, period: Double, fade: Double          // the loop's start point in the clip, its length and the short dissolve
        let blend: LoopBlend?
        let W: Int, H: Int
        let intro: IntroLayer?
        /// A one-way flight played once, straight through, before the loop (nil = none). `openingFrames` is its length at the video's frame rate.
        let opening: VideoClipSource?
        let openingEnd: Double
        var openingFrames: Int { opening == nil ? 0 : max(1, Int((openingEnd * Double(fps)).rounded())) }
        static let handover = 0.25
        /// The video's frame rate: 24 for 24 fps clips, so no picture is shown twice.
        var fps: Int
        init(clip: URL, W: Int, H: Int, title: String?, trim: ClipTrim = ClipTrim(), sharpen: Bool = true, opening flight: (file: URL, end: Double)? = nil) {
            // "Flowing water, fire or smoke": the made flow loop is played instead of the clip, straight round. Every preview, video and Short comes through here.
            var clip = clip, trim = trim
            if trim.flow == true, flight == nil, let made = FlowLoop.file(for: clip, within: FlowLoop.range(trim)) {
                clip = made; trim = ClipTrim(blend: 0, hardCut: true); trim.steady = true
            }
            fps = FrameRate.of([flight?.file ?? clip])
            let length = CMTimeGetSeconds(AVURLAsset(url: clip).duration)
            let (s, P, f) = LoopVideo.loopTimes(trim, length: length.isFinite && length > 0 ? length : 15)
            let b = LoopVideo.loopBlend(clip, trim: trim)
            let before = b?.before ?? 0, after = b?.after ?? 0
            origin = max(0, s - before)
            let end = s + P + max(f, after) + 1.0 / 30
            let target: Int? = sharpen ? ClipUpscale.targetLong(renderWidth: W, renderHeight: H) : nil
            late = VideoClipSource(url: clip, maxPixel: min(4096, max(W, H)), start: origin, end: end, sharpenFor: target)
            early = VideoClipSource(url: clip, maxPixel: min(4096, max(W, H)), start: origin, end: end, sharpenFor: target)
            if let d = b?.drift, d != SIMD3(repeating: 1) {
                let g: (Double) -> SIMD3<Float> = { t in LoopVideo.colourGain(d, at: t, start: s, period: P) }
                late.gain = g; early.gain = g
            }
            start = s; period = P; fade = f; blend = b
            opening = flight.map { VideoClipSource(url: $0.file, maxPixel: min(4096, max(W, H)), sharpenFor: target) }
            openingEnd = flight?.end ?? 0
            self.W = W; self.H = H
            intro = title.map { IntroLayer(title: $0, subject: "", W: W, H: H, end: 8) }
        }
        /// The picture `clipTime` seconds into the clip file.
        private func picture(_ src: VideoClipSource, _ clipTime: Double) -> CGImage? { src.frame(at: max(0, min(clipTime - origin, src.playSeconds - 0.02))) }
        /// One frame of the loop: the end side, the beginning side, and how much of the beginning shows (one number, or a map when parts dissolve slowly).
        func shot(_ t: Double) -> (late: CGImage?, early: CGImage?, alpha: Double, map: CGImage?) {
            let u0 = max(0, t.isFinite ? t : 0).truncatingRemainder(dividingBy: period)
            let u = u0 < period / 2 ? u0 : u0 - period                     // time from the loop's start point (negative: just before it comes round)
            func S(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
            let quick = u < 0 ? 0 : (u >= fade ? 1 : S(u / fade))
            guard let b = blend, b.slowSeconds > 0 || b.subject != nil else {
                if quick <= 0 { return (picture(late, start + period + u), nil, 0, nil) }
                if quick >= 1 { return (nil, picture(early, start + u), 1, nil) }
                return (picture(late, start + period + u), picture(early, start + u), quick, nil)
            }
            let a = b.alphas(at: u), slow = a.slow, subjectSame = b.subject == nil || a.subject == quick
            if quick == slow, subjectSame, quick <= 0 { return (picture(late, start + period + u), nil, 0, nil) }
            if quick == slow, subjectSame, quick >= 1 { return (nil, picture(early, start + u), 1, nil) }
            var px = (0..<b.mask.count).map { x -> UInt8 in UInt8(max(0, min(255, (b.alpha(cell: x, at: u) * 255).rounded()))) }
            let map = px.withUnsafeMutableBytes { raw -> CGImage? in
                guard let data = CFDataCreate(nil, raw.bindMemory(to: UInt8.self).baseAddress, raw.count), let prov = CGDataProvider(data: data) else { return nil }
                return CGImage(width: LoopBlend.gw, height: LoopBlend.gh, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: LoopBlend.gw, space: CGColorSpaceCreateDeviceGray(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            }
            return (picture(late, start + period + u), picture(early, start + u), quick, map)
        }
        /// `t` is loop time (0 = the start of a period); the clip is always taken from its repeating part, so every period is identical.
        private var cardLayers: [String: IntroLayer] = [:]
        /// A song's title card: the same look as the title screen, drawn on top of the loop (the loop underneath is never changed).
        func card(_ text: String) -> IntroLayer {
            if let l = cardLayers[text] { return l }
            let l = IntroLayer(title: text, subject: "", W: W, H: H, end: 5); cardLayers[text] = l; return l
        }
        /// `also`: another scene's loop dissolving in over this one (scene changes), `alpha` 0…1.
        func draw(loopTime t: Double, ctx: CGContext, titleTime: Double? = nil, fadeToBlack: Double = 0, fadeFromBlack: Double = 0, cards: [(text: String, t: Double)] = [],
                  also: (painter: LoopPainter, t: Double, alpha: Double)? = nil) {
            drawLoop(t, ctx: ctx)
            if let o = also, o.alpha > 0 {
                ctx.saveGState(); ctx.setAlpha(CGFloat(min(1, o.alpha))); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                o.painter.drawLoop(o.t, ctx: ctx)
                ctx.endTransparencyLayer(); ctx.restoreGState()
            }
            drawOverlays(ctx: ctx, titleTime: titleTime, fadeToBlack: fadeToBlack, fadeFromBlack: fadeFromBlack, cards: cards)
        }
        /// The opening clip's picture at `t`. Never past its last picture: asking for its very end would give the first picture again.
        private func openingPicture(_ t: Double) -> CGImage? { opening.flatMap { $0.frame(at: max(0, min(t, openingEnd, $0.playSeconds - 0.02))) } }
        /// The flight `t` seconds in (held on its first and on its landed picture outside that).
        func drawOpening(_ t: Double, ctx: CGContext) {
            ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            guard let img = openingPicture(t) else { return }
            let iw = Double(img.width), ih = Double(img.height), target = Double(W) / Double(H)
            let rw = iw / ih > target ? ih * target : iw, rh = rw / target, s = Double(W) / rw
            ctx.draw(img, in: CGRect(x: -(iw - rw) / 2 * s, y: -(ih - rh) / 2 * s, width: iw * s, height: ih * s))
        }
        /// One moment of "flight, then the resting loop": `frame` counts from the start of the flight.
        func drawSinceOpening(_ frame: Int, period: Int, ctx: CGContext) {
            let n = openingFrames
            if frame < n { drawOpening(Double(frame) / Double(fps), ctx: ctx); return }
            drawLoop(Double((frame - n) % max(1, period)) / Double(fps), ctx: ctx)
            drawHandover(Double(frame - n) / Double(fps), ctx: ctx)
        }
        /// A quarter-second dissolve from the landed picture into the resting loop, so a slight difference in colour never jumps.
        func drawHandover(_ since: Double, ctx: CGContext) {
            guard opening != nil, since >= 0, since < Self.handover, let img = openingPicture(openingEnd) else { return }
            ctx.saveGState(); ctx.setAlpha(CGFloat(1 - since / Self.handover))
            let iw = Double(img.width), ih = Double(img.height), target = Double(W) / Double(H)
            let rw = iw / ih > target ? ih * target : iw, rh = rw / target, s = Double(W) / rw
            ctx.draw(img, in: CGRect(x: -(iw - rw) / 2 * s, y: -(ih - rh) / 2 * s, width: iw * s, height: ih * s))
            ctx.restoreGState()
        }
        /// The loop picture alone at loop time `t`.
        func drawLoop(_ t: Double, ctx: CGContext) {
            ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            let shot = shot(t)
            func frame(_ img: CGImage) -> CGRect {                   // filled to the frame, centred
                let iw = Double(img.width), ih = Double(img.height), target = Double(W) / Double(H)
                let rw = iw / ih > target ? ih * target : iw, rh = rw / target, s = Double(W) / rw
                return CGRect(x: -(iw - rw) / 2 * s, y: -(ih - rh) / 2 * s, width: iw * s, height: ih * s)
            }
            if let a = shot.late { ctx.draw(a, in: frame(a)) }
            if let b = shot.early {
                ctx.saveGState()
                if shot.late != nil {
                    if let map = shot.map { ctx.clip(to: frame(b), mask: map) } else { ctx.setAlpha(CGFloat(shot.alpha)) }
                }
                ctx.draw(b, in: frame(b)); ctx.restoreGState()
            }
        }
        /// The title screen, song cards and fades, on top of the loop.
        func drawOverlays(ctx: CGContext, titleTime: Double?, fadeToBlack: Double, fadeFromBlack: Double, cards: [(text: String, t: Double)]) {
            if let tt = titleTime, let intro, tt < 9 {                    // the title screen: holds, then fades into the loop
                let vis = tt < 6 ? 1.0 : max(0, 1 - (tt - 6) / 2.5)
                ctx.saveGState(); ctx.setAlpha(CGFloat(vis)); intro.draw(t: tt, ctx: ctx); ctx.restoreGState()
            }
            for c in cards where c.t >= 0 && c.t < LoopVideo.cardSeconds {     // fade in 1 s, hold 3 s, fade out 1 s
                let vis = c.t < 1 ? c.t : (c.t > LoopVideo.cardSeconds - 1 ? LoopVideo.cardSeconds - c.t : 1.0)
                ctx.saveGState(); ctx.setAlpha(CGFloat(max(0, min(1, vis)))); card(c.text).draw(t: c.t + 2.0, ctx: ctx); ctx.restoreGState()
            }
            let black = max(fadeToBlack, fadeFromBlack)
            if black > 0 { ctx.setFillColor(CGColor(gray: 0, alpha: min(1, black))); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
        }
    }

    /// The loop on its own (one period, no title, no sound), for watching in the app: it repeats exactly like it will in the long video.
    /// Full size, so it can be watched full screen and zoomed into.
    public static func makePreview(clip: URL, output: URL, trim: ClipTrim = ClipTrim(), width: Int = 1920, height: Int = 1080, sharpen: Bool = true, opening: (file: URL, end: Double)? = nil) async throws {
        let painter = LoopPainter(clip: clip, W: width, H: height, title: nil, trim: trim, sharpen: sharpen, opening: opening)
        let period = Int((painter.period * Double(painter.fps)).rounded())
        try await writePreview(frames: painter.openingFrames + period, fps: painter.fps, width: width, height: height, output: output) { painter.drawSinceOpening($0, period: period, ctx: $1) }
    }

    /// Just the join: the last seconds of the loop and the first seconds again, drawn by the same painter as the loop preview, the long video and the
    /// Shorts, so what you see here is what is made. Smaller than the full preview so it is ready in a few seconds.
    public static func makeJoinPreview(clip: URL, output: URL, trim: ClipTrim = ClipTrim(), width: Int = 960, height: Int = 540) async throws {
        let painter = LoopPainter(clip: clip, W: width, H: height, title: nil, trim: trim, sharpen: false)
        let lead = min(2.5, painter.period / 2 - 0.1), after = min(2.5 + painter.fade, painter.period / 2 - 0.1)
        let frames = max(2, Int(((lead + after) * Double(painter.fps)).rounded()))
        try await writePreview(frames: frames, fps: painter.fps, width: width, height: height, output: output) { painter.draw(loopTime: painter.period - lead + Double($0) / Double(fps), ctx: $1) }
    }

    private static func writePreview(frames: Int, fps: Int, width: Int, height: Int, output: URL, draw: (Int, CGContext) -> Void) async throws {
        let enc = try PieceEncoder(W: width, H: height, bitrate: width >= 1920 ? 10_000_000 : 2_500_000, fps: fps)
        for f in 0..<frames {
            try Task.checkCancellation()
            guard let pb = pixelBuffer(width, height) else { continue }
            paint(pb) { draw(f, $0) }
            enc.encode(pb, index: f, keyframe: f == 0)
        }
        let samples = enc.finishPiece()
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        guard let first = samples.first else { throw MVError("The preview could not be made.") }
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: CMSampleBufferGetFormatDescription(first))
        writer.add(vIn); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for sb in samples { while !vIn.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }; vIn.append(sb) }
        vIn.markAsFinished(); await writer.finishWriting()
        if writer.status != .completed { throw MVError("The preview could not be saved: \(writer.error?.localizedDescription ?? "unknown")") }
    }

    /// The size of the finished file for a video of `seconds`.
    public static func estimatedBytes(seconds: Double, height: Int = 1080, hevc: Bool = false) -> Int64 {
        Int64(seconds * Double(targetBitrate(height: height, hevc: hevc) + audioBitrate) / 8 * 1.03)
    }

    /// When each song's title card shows (only when cards are on for every song): as the song becomes the main sound, the first one after the video's title.
    /// When the scene changes at each song change, the card waits until the cross-fade to the song's own scene has finished, so it is never over the
    /// previous scene. Songs that keep the same scene (or scenes that change by time) show their card as before.
    public static func cardTimes(_ p: LoopProject, plan: LoopAudio.Plan) -> [(start: Double, text: String)] {
        guard p.cards == .everySong else { return [] }
        let changes = Dictionary(uniqueKeysWithValues: songSceneChanges(p, plan: plan).map { ($0.play, $0.t) })
        var out: [(Double, String)] = []
        for (k, play) in plan.plays.enumerated() where play.rep == 0 && p.tracks.indices.contains(play.track) && p.tracks[play.track].cardOn {      // once per turn, not on its repeats
            var s = max(play.start + play.fadeIn / 2, titleScreenEnd + 0.5)
            if let t = changes[k] { s = max(s, t + sceneFade / 2) }                      // after the cross-fade, never over the previous scene
            if s + cardSeconds > plan.songsEnd { continue }                              // never after the song's useful time
            if let last = out.last, s < last.0 + cardSeconds + 0.5 { continue }          // a very short song: never two cards on top of each other
            let t = p.tracks[play.track].title.trimmingCharacters(in: .whitespacesAndNewlines)
            out.append((s, t.isEmpty ? (p.tracks[play.track].file as NSString).deletingPathExtension.components(separatedBy: "/").last ?? "" : t))
        }
        return out
    }

    /// Builds the audio mixer for previews and full renders: replacement audio if set, else input songs when `includeMusic` is on,
    /// else ambient-only if active, or nil for a clean video-only silent export.
    static func exportAudioMixer(_ p: LoopProject, plan: LoopAudio.Plan, dir: URL) -> LoopAudio.Mixer? {
        if p.hasReplacementAudio {
            let repURL = dir.appendingPathComponent(p.exportAudioFile)
            if FileManager.default.fileExists(atPath: repURL.path) {
                let dur = max(1, CMTimeGetSeconds(AVURLAsset(url: repURL).duration))
                var a = p.analysis[p.exportAudioFile] ?? (try? LoopAudio.analyze(repURL)) ?? TrackAnalysis()
                if a.length <= 0.1 { a.start = 0; a.end = dur }
                let repPlan = LoopAudio.plan(analyses: [a], transition: p.transition ?? .crossfade, crossfade: p.crossfade, gap: p.gap,
                                             evenVolume: false, shuffle: false, minimum: plan.total, seed: stableSeed(p.id), tail: 3, onePass: false)
                return LoopAudio.Mixer(urls: [repURL], plan: repPlan, ambient: p.ambient, seed: stableSeed(p.id))
            }
        }
        if p.includeMusic && !p.tracks.isEmpty {
            return LoopAudio.Mixer(urls: p.tracks.map { dir.appendingPathComponent($0.file) }, plan: plan, ambient: p.ambient, seed: stableSeed(p.id))
        }
        if p.ambient?.isActive == true {
            let emptyPlan = LoopAudio.Plan(plays: [], total: plan.total, songsEnd: plan.songsEnd)
            return LoopAudio.Mixer(urls: [], plan: emptyPlan, ambient: p.ambient, seed: stableSeed(p.id))
        }
        return nil
    }

    /// A short sample of the long video, with sound, exactly as it will be (scene, music, joins, title cards), small enough to make in seconds.
    /// `from` and `seconds` are in the long video's own time.
    public static func renderPreview(_ p0: LoopProject, dir: URL, output: URL, from: Double, seconds: Double, W: Int = 1280, H: Int = 720, progress: ((Double) -> Void)? = nil) async throws {
        guard p0.clip != nil else { throw MVError("Make or add the loop clip first.") }
        var p = p0
        try ensureAnalysis(&p, dir: dir)
        guard let plan = plan(p), plan.total > 0 else { throw MVError("Add a song or choose a video length first.") }
        let start = max(0, min(from, plan.total - 1)), end = min(plan.total, start + seconds)
        let scenes = SceneTimeline(p, plan: plan, dir: dir, W: W, H: H, title: p.cards == .none ? nil : p.shownTitle)
        let cards = cardTimes(p, plan: plan), showTitle = p.cards != .none
        let fps = scenes.fps
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                         AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
                                                                         AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        let mixer = exportAudioMixer(p, plan: plan, dir: dir)
        var aIn: AVAssetWriterInput? = nil
        vIn.expectsMediaDataInRealTime = false
        writer.add(vIn)
        if mixer != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            aIn = input
        }
        guard writer.startWriting() else { throw MVError("The preview could not be started.") }
        writer.startSession(atSourceTime: .zero)
        var asbd = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var afmt: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &afmt)
        let a0 = Int(start * 48000), aN = mixer != nil ? Int((end - start) * 48000) : 0
        var chunk = [Float](repeating: 0, count: 4800 * 2)
        let frames = Int(((end - start) * Double(fps)).rounded())
        var vi = 0, ai = 0
        while vi < frames || ai < aN {
            try Task.checkCancellation()
            var did = false
            if let mixer, let aIn, ai < aN, aIn.isReadyForMoreMediaData, Double(ai) / 48000 <= Double(vi) / Double(fps) + 1 {
                let n = min(4800, aN - ai)
                try mixer.fill(&chunk, start: a0 + ai, count: n)
                var block: CMBlockBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 8, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 8, flags: 0, blockBufferOut: &block)
                if let block {
                    chunk.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: n * 8) }
                    var sb: CMSampleBuffer?
                    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: afmt!, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(ai), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sb)
                    if let sb { aIn.append(sb) }
                }
                ai += n; did = true
                if ai >= aN { aIn.markAsFinished() }
            } else if vi < frames, vIn.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool {
                var pb: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
                if let pb {
                    let s = start + Double(vi) / Double(fps)
                    let f = Int((s * Double(fps)).rounded())
                    let active = cards.compactMap { c in s >= c.start && s < c.start + cardSeconds ? (text: c.text, t: s - c.start) : nil }
                    paint(pb) { scenes.draw(f, ctx: $0, titleTime: showTitle && s < 9 ? s : nil,
                                            fadeToBlack: plan.endingFade(at: s), fadeFromBlack: max(0, 1 - s / 1.5), cards: active) }
                    adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(vi), timescale: CMTimeScale(fps)))
                }
                vi += 1; did = true
                if vi >= frames { vIn.markAsFinished() }
                if vi % 30 == 0 { progress?(Double(vi) / Double(max(1, frames))) }
            }
            if writer.status == .failed { throw MVError("The preview could not be made: \(writer.error?.localizedDescription ?? "unknown")") }
            if !did { try await Task.sleep(nanoseconds: 1_000_000) }
        }
        await writer.finishWriting()
        if writer.status != .completed { throw MVError("The preview could not be saved: \(writer.error?.localizedDescription ?? "unknown")") }
    }

    /// Where the previews start: the beginning, around the first song change (or the first time a single song starts again), and the end.
    public static func previewStarts(_ p: LoopProject) -> (start: Double, change: Double?, end: Double)? {
        guard let plan = plan(p), plan.total > 0 else { return nil }
        let change = plan.plays.count > 1 ? max(0, plan.plays[1].start - 20) : nil
        return (0, change, max(0, plan.total - 40))
    }

    /// Makes the long video: the loop for the exact chosen duration, title cards on top if chosen, and a final fade within that duration.
    ///
    /// Only a few short pieces are drawn and encoded: the opening, one loop, a few seconds around each title card, and the ending. Everything else is the
    /// same encoded loop written again and again (it has a keyframe every two seconds, so a piece can start and stop on any of them without a seam).
    public static func render(_ p0: LoopProject, dir: URL, output: URL, W: Int = width, H: Int = height, hevc: Bool = false, progress: @escaping (String, Double) -> Void) async throws {
        defer { ClipUpscaler.releaseShared() }
        try ExportHealth.loop(p0, work: dir).requireReady()
        guard p0.clip != nil else { throw MVError("Make or add the loop clip first.") }
        var p = p0
        try ensureAnalysis(&p, dir: dir) { ph, f in progress(ph, 0.01 * f) }
        guard let plan = plan(p), plan.total > 0 else { throw MVError("The songs could not be read.") }
        let need = estimatedBytes(seconds: plan.total, height: H, hevc: hevc)
        if let free = freeBytes(at: output.deletingLastPathComponent()), free < need + 2_000_000_000 {
            throw MVError("This video needs about \(ByteCountFormatter.string(fromByteCount: need, countStyle: .file)) of free disk space, but only \(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) is free. Free some space or choose a shorter length.")
        }
        let scenes = SceneTimeline(p, plan: plan, dir: dir, W: W, H: H, title: p.cards == .none ? nil : p.shownTitle)
        let fps = scenes.fps                                                              // 24 for 24 fps clips
        let K = fps * 2                                                                   // a keyframe every two seconds of the loop
        let totalFrames = Int(ceil(plan.total * Double(fps)))
        let cards = cardTimes(p, plan: plan)
        let showTitle = p.cards != .none

        func onGrid(_ f: Int) -> Bool { scenes.phase(f, scenes.scene(f)) % K == 0 }
        func floorGrid(_ f: Int) -> Int { var g = max(0, min(f, totalFrames)); while g > 0 && !onGrid(g) { g -= 1 }; return g }
        func ceilGrid(_ f: Int) -> Int { var g = max(0, min(f, totalFrames)); while g < totalFrames && !onGrid(g) { g += 1 }; return g }
        // the drawn pieces: the opening (rising from black, with the title), each title card, the ending (fading to black)
        var ranges: [(Int, Int)] = [(0, ceilGrid(Int(((showTitle ? titleScreenEnd : 0) + 1.6) * Double(fps))))]
        for c in cards { ranges.append((floorGrid(Int(c.start * Double(fps))), ceilGrid(Int(ceil((c.start + cardSeconds) * Double(fps))) + 1))) }
        for c in scenes.changes { ranges.append((floorGrid(c.0), ceilGrid(c.1))) }          // the cross-fades between scenes
        for c in scenes.openingRanges { ranges.append((floorGrid(c.0), ceilGrid(c.1))) }     // the one-time flights
        ranges.append((floorGrid(Int(plan.fadeStart * Double(fps)) - fps / 5), totalFrames))
        ranges.sort { $0.0 < $1.0 }
        var merged: [(Int, Int)] = []
        for r in ranges { if let l = merged.last, r.0 <= l.1 { merged[merged.count - 1].1 = max(l.1, r.1) } else { merged.append(r) } }

        let bitrate = targetBitrate(height: H, hevc: hevc)
        let enc = try PieceEncoder(W: W, H: H, bitrate: bitrate, hevc: hevc, fps: fps)
        func drawFrame(_ f: Int, _ ctx: CGContext) {
            let s = Double(f) / Double(fps)
            let active = cards.compactMap { c in s >= c.start && s < c.start + cardSeconds ? (text: c.text, t: s - c.start) : nil }
            scenes.draw(f, ctx: ctx, titleTime: showTitle && s < 9 ? s : nil,
                        fadeToBlack: plan.endingFade(at: s), fadeFromBlack: max(0, 1 - s / 1.5), cards: active)
        }
        func encodePiece(_ r: (Int, Int)) throws -> [CMSampleBuffer] {
            for f in r.0..<r.1 {
                try Task.checkCancellation()
                guard let pb = pixelBuffer(W, H) else { continue }
                paint(pb) { drawFrame(f, $0) }
                enc.encode(pb, index: f, keyframe: f == r.0)
            }
            return enc.finishPiece()
        }
        let sharpenNote = scenes.painters.map { $0.late.upscalePath.sentence }.first { !$0.isEmpty } ?? ""        // shown while the clips are enlarged picture by picture
        progress((scenes.painters.count > 1 ? "Drawing the \(scenes.painters.count) scenes…" : "Drawing the loop…") + (sharpenNote.isEmpty ? "" : " " + sharpenNote + "…"), 0.02)
        var middles: [[CMSampleBuffer]] = []
        for (k, painter) in scenes.painters.enumerated() {                                // each scene's loop once, a keyframe every two seconds
            for f in 0..<scenes.periods[k] {
                try Task.checkCancellation()
                guard let pb = pixelBuffer(W, H) else { continue }
                paint(pb) { painter.draw(loopTime: Double(f) / Double(fps), ctx: $0) }
                enc.encode(pb, index: f, keyframe: f % K == 0)
            }
            let m = enc.finishPiece()
            guard m.count == scenes.periods[k] else { throw MVError("The video encoder gave no pictures.") }
            middles.append(m)
        }
        guard let fmt = CMSampleBufferGetFormatDescription(middles[0][0]) else { throw MVError("The video encoder gave no pictures.") }
        for m in middles.dropFirst() where !CMFormatDescriptionEqual(CMSampleBufferGetFormatDescription(m[0]), otherFormatDescription: fmt) {
            throw MVError("The video encoder changed its settings between the scenes. Please report this problem.")
        }

        // Pre-encode all transition/card pieces up front so the writer queues never stall on drawing/upscaling.
        var encodedMerged: [[CMSampleBuffer]] = []
        encodedMerged.reserveCapacity(merged.count)
        for (ri, r) in merged.enumerated() {
            try Task.checkCancellation()
            progress("Preparing transitions (\(ri + 1)/\(merged.count))…", 0.02 + 0.03 * Double(ri) / Double(max(1, merged.count)))
            let piece = try encodePiece(r)
            if let f = piece.first.flatMap(CMSampleBufferGetFormatDescription), !CMFormatDescriptionEqual(f, otherFormatDescription: fmt) {
                throw MVError("The video encoder changed its settings between the pieces of the loop. Please report this problem.")
            }
            encodedMerged.append(piece)
        }

        // writing: decoupled dedicated queues with 1-second (48,000-frame) audio buffers — zero 1 ms sleep polling stalls!
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = false
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: fmt)
        vIn.expectsMediaDataInRealTime = false
        writer.add(vIn)
        if p.ambient?.isActive == true && plan.total > 360 {
            progress("Building seamless 5-minute ambient audio loop…", 0.05)
        }
        let mixer = exportAudioMixer(p, plan: plan, dir: dir)
        var aIn: AVAssetWriterInput? = nil
        if mixer != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: audioBitrate])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            aIn = input
        }
        guard writer.startWriting() else { throw MVError("The video file could not be started: \(writer.error?.localizedDescription ?? "unknown")") }
        writer.startSession(atSourceTime: .zero)

        var asbd = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var afmt: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &afmt)
        let totalAudio = mixer != nil ? Int((Double(totalFrames) / Double(fps) * 48000).rounded()) : 0
        let audioChunkFrames = 48_000   // 1 second per buffer (10x fewer allocations & AVAssetWriter calls)

        let vq = DispatchQueue(label: "mv.loop.video", qos: .userInitiated)
        let aq = DispatchQueue(label: "mv.loop.audio", qos: .userInitiated)
        let ends = ExportWait(tracks: aIn == nil ? ["video"] : ["video", "audio"])
        let started = Date()

        nonisolated(unsafe) var cancelled = false
        nonisolated(unsafe) var streamErr: Error? = nil
        nonisolated(unsafe) var vi = 0
        nonisolated(unsafe) var rangeIndex = 0
        nonisolated(unsafe) var vDone = false

        vIn.requestMediaDataWhenReady(on: vq) {
            guard !vDone else { return }
            while vIn.isReadyForMoreMediaData {
                if cancelled { vDone = true; vIn.markAsFinished(); ends.finish("video"); return }
                if vi >= totalFrames { vDone = true; vIn.markAsFinished(); ends.finish("video"); return }
                while rangeIndex < merged.count && merged[rangeIndex].1 <= vi { rangeIndex += 1 }
                let src: CMSampleBuffer
                if rangeIndex < merged.count, vi >= merged[rangeIndex].0 {
                    let piece = encodedMerged[rangeIndex]
                    if piece.isEmpty { vi += 1; continue }
                    src = piece[min(vi - merged[rangeIndex].0, piece.count - 1)]
                } else {
                    let k = scenes.scene(vi)
                    src = middles[scenes.starts[k].painter][scenes.phase(vi, k)]
                }
                var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
                                                presentationTimeStamp: CMTime(value: CMTimeValue(vi), timescale: CMTimeScale(fps)),
                                                decodeTimeStamp: CMTime(value: CMTimeValue(vi), timescale: CMTimeScale(fps)))
                var copy: CMSampleBuffer?
                CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: src, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy)
                if let copy, !vIn.append(copy) { vDone = true; ends.alive(); return }       // the writer failed: the wait below reports it
                ends.alive(); vi += 1
                if vi % (fps * 60) == 0 {
                    let vt = Double(vi) / Double(fps)
                    let el = Date().timeIntervalSince(started), frac = Double(vi) / Double(totalFrames)
                    let left = frac > 0.01 ? el / frac * (1 - frac) : 0
                    progress("Writing the video: \(clock(vt)) of \(clock(Double(totalFrames) / Double(fps)))" + (left > 30 ? " · about \(Int(left / 60) + 1) min left" : ""), 0.06 + 0.94 * frac)
                }
            }
        }

        if let aIn, let mixer, let afmt {
            nonisolated(unsafe) var ai = 0
            nonisolated(unsafe) var aDone = false
            nonisolated(unsafe) var chunk = [Float](repeating: 0, count: audioChunkFrames * 2)
            aIn.requestMediaDataWhenReady(on: aq) {
                guard !aDone else { return }
                while aIn.isReadyForMoreMediaData {
                    if cancelled { aDone = true; aIn.markAsFinished(); ends.finish("audio"); return }
                    if ai >= totalAudio { aDone = true; aIn.markAsFinished(); ends.finish("audio"); return }
                    let n = min(audioChunkFrames, totalAudio - ai)
                    do {
                        try mixer.fill(&chunk, start: ai, count: n)
                    } catch {
                        streamErr = error; cancelled = true; aDone = true; aIn.markAsFinished(); ends.finish("audio"); ends.finish("video"); return
                    }
                    var block: CMBlockBuffer?
                    let bytes = n * 8
                    if CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block) == noErr, let block {
                        chunk.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
                        var sb: CMSampleBuffer?
                        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: afmt, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(ai), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &sb)
                        if let sb, !aIn.append(sb) { aDone = true; return }
                    }
                    ai += n; ends.alive()
                }
            }
        }

        do {
            try await withTaskCancellationHandler { try await ends.wait(writer: writer, output: output) } onCancel: { cancelled = true }
        } catch {
            cancelled = true; writer.cancelWriting(); try? FileManager.default.removeItem(at: output); throw streamErr ?? error
        }
        if let err = streamErr {
            writer.cancelWriting(); try? FileManager.default.removeItem(at: output); throw err
        }
        if cancelled || Task.isCancelled {
            writer.cancelWriting(); try? FileManager.default.removeItem(at: output); throw CancellationError()
        }
        await writer.finishWriting()
        if writer.status != .completed { throw MVError("The video could not be finished: \(writer.error?.localizedDescription ?? "unknown")") }
        progress("Done", 1)
    }

    public static func clock(_ s: Double) -> String { String(format: "%d:%02d:%02d", Int(s) / 3600, (Int(s) / 60) % 60, Int(s) % 60) }

    static func pixelBuffer(_ W: Int, _ H: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        return pb
    }
    static func paint(_ pb: CVPixelBuffer, _ draw: (CGContext) -> Void) {
        CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: exportColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.interpolationQuality = .high
        draw(ctx)
    }
}
