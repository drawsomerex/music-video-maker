// Automatic mode and the director. Two ways in, for both kinds of video:
// - "Make it all automatically": one click. The director plans the video, the app draws everything (and, for a looping video, makes the
//   clips) and opens the preview. The price is on the button; pictures stay as bright as your Brightness setting (Bright unless you chose otherwise).
// - "Plan with the director": the director plans, then you see its choices in drop-downs (brightness, style, weather, time, quality, the picture
//   to base it on, the cast, the number of scenes) and approve or change them before anything is drawn. Darker moods only when you pick them.
import SwiftUI
import MVCore

/// The director's choices, as you approve them.
struct DirectorChoices {
    var style = ""
    var brightness: Brightness = .bright
    var suggested: Brightness = .bright           // what the director suggested (shown, never applied without you)
    var weather: LoopWeather = .any
    var time: LoopTimeOfDay = .any
    var shot: ShotType = .any
    var quality: PictureQuality = .high
    var reference = ""                            // words to search for a picture to base it on ("" = none)
    var keep: NextFocus = .place
    var cast = ""
    var scenes = 1
    var sceneTexts: [String] = []                 // a looping video's scenes, as you approve or rewrite them
    var redrawExisting = true                     // false: keep the pictures and clips you have and make only what's missing
}

/// The director at work: its steps, where it is, and whether you paused it.
struct DirectorRun: Equatable {
    var loop: Bool
    var steps: [String]
    var current = 0
    var detail = ""
    var paused = false                            // you pressed Pause: it stops at the next safe point
    var waiting = false                           // it has stopped there and waits for Continue
    var scenes: [String] = []                     // a looping video: the scenes it makes (the ones still to come can be rewritten while paused)
    var done = 0                                  // scenes finished
}

/// The director's plan waiting for your approval.
struct DirectorReview: Identifiable {
    let id = UUID()
    var logline: String
    var summary: String
    var song: Treatment?
    var loop: LoopTreatment?
    var choices: DirectorChoices
    var hasOwnSource: Bool                         // you already chose a picture to base it on (it is kept)
}

/// Optional nudge & image controls shown when you press "Direct for me" (you can skip everything and press Enter / Start immediately).
struct DirectForMePrompt: Identifiable {
    let id = UUID()
    var isLoop: Bool
    var direction: String = ""
    var redrawExisting: Bool = false
    var pauseForReview: Bool = false
}

extension AppModel {
    // MARK: music video
    /// The price of doing everything automatically: every picture, and the cast sheet.
    var autoSongPrice: Double { Double((plan?.sections.count ?? 0) + 2) * perImageCostUSD }
    static let songSteps = ["Plan the video", "Picture to base it on", "Cast sheet", "Draw the pictures", "Preview"]

    /// Opens the optional pre-run direction sheet (nudge, reference/subject image, MAI background removal, update existing images).
    func autoDirect() {
        guard plan != nil, workDir != nil else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        directForMe = DirectForMePrompt(isLoop: false)
    }
    /// Starts the music-video director immediately with an optional nudge and image update choice.
    func startAutoDirect(direction: String = "", redrawExisting: Bool = false, pauseForReview: Bool = false) {
        songDirector(review: pauseForReview, direction: direction, redrawExisting: redrawExisting)
    }
    /// The director plans, then you approve its choices.
    func directorPlan() { songDirector(review: true) }

    private func songDirector(review: Bool, direction: String = "", redrawExisting: Bool = true) {
        guard plan != nil, let w = workDir else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        let cfg = config
        directorRun = DirectorRun(loop: false, steps: review ? ["Plan the video", "Your approval"] : Self.songSteps)
        runBackground(initialPhase: "The director is planning the video…") { [weak self] in
            guard let self, let p0 = self.plan else { return }
            let bh = self.busyHandler
            try await self.directorStep(0, "Reading the song description and the lyrics")
            bh("The director is reading the song description and the lyrics, and planning the video…", 0.1)
            let (t, cost) = try await Director.musicVideo(p0, work: w, direction: direction, config: cfg)
            try Task.checkCancellation()
            self.editSong { $0.totalGenerationCostUSD += cost }
            var c = DirectorChoices(style: t.style.isEmpty ? p0.style : t.style, brightness: p0.brightness, suggested: t.mood, weather: t.weather, time: t.timeOfDay, shot: t.shot,
                                    quality: p0.pictureQuality, reference: t.reference ?? "", keep: t.keep, cast: t.cast, scenes: 1)
            c.redrawExisting = redrawExisting
            if p0.source != nil { c.reference = "" }
            if review {
                self.directorRun = nil
                self.directorReview = DirectorReview(logline: t.logline, summary: t.summary, song: t, choices: c, hasOwnSource: p0.source != nil)
            } else {
                try await self.songCarryOut(t, c, work: w, config: cfg)
            }
        }
    }

    /// Applies the director's plan with these choices, then draws every picture and opens the preview. Ideas you wrote yourself are kept.
    func carryOutSong(_ t: Treatment, _ c: DirectorChoices) {
        guard let w = workDir else { return }
        let cfg = config
        directorRun = DirectorRun(loop: false, steps: Self.songSteps, current: 1)
        runBackground(initialPhase: "Carrying out the director's plan…") { [weak self] in
            try await self?.songCarryOut(t, c, work: w, config: cfg)
        }
    }
    /// The director's ideas go into the parts you didn't write yourself (with whether each one shows the reference's place, building or subject).
    func applyIdeas(_ t: Treatment, to p: inout Plan, only: [Int]? = nil) {
        func put(_ s: inout PhotoSection, _ i: Int) {
            guard only?.contains(i) ?? true, !s.promptManual, let idea = t.pictures[i] else { return }
            s.prompt = idea; s.focal = []; s.logicNote = nil
            if let r = t.usesReference[i] { s.usesSource = r; s.usesSourceFor = idea } else { s.usesSource = nil; s.usesSourceFor = nil }
        }
        put(&p.intro, -1)
        for i in p.sections.indices { put(&p.sections[i], i) }
    }
    private func songCarryOut(_ t: Treatment, _ c: DirectorChoices, work w: URL, config cfg: Config) async throws {
        guard var p = plan else { return }
        let bh = busyHandler
        checkpoint("The director's plan")
        if !c.style.isEmpty { p.style = c.style }
        p.brightness = c.brightness; p.weather = c.weather; p.timeOfDay = c.time; p.shot = c.shot; p.pictureQuality = c.quality
        p.cast = c.cast.trimmingCharacters(in: .whitespacesAndNewlines)
        let targets = DirectorWork.songTargets(p, redraw: c.redrawExisting)
        if !targets.isEmpty { p.castSheet = nil }
        applyIdeas(t, to: &p, only: targets)          // a picture you keep also keeps its idea
        p.treatment = t.summary + (p.cast.isEmpty ? "" : "\nCast: \(p.cast)")
        plan = p; persist()
        let words = c.reference.trimmingCharacters(in: .whitespaces)
        try await directorStep(1, p.source != nil ? "Your own picture is kept" : (words.isEmpty ? "None needed" : "Searching for “\(words)”"))
        guard var p = plan else { return }
        if p.source == nil, !words.isEmpty {
            bh("Finding a picture of \(words)…", 0.1)
            if let r = await Director.findReference(words, keep: c.keep, into: w, config: cfg) {
                // what is kept is what the photo really shows (a street photo is a place, never a "subject")
                p.source = r.file; p.nextFocus = r.keep; p.sourceNote = r.note; p.sourceNoteFocus = r.keep; p.totalGenerationCostUSD += r.cost
            } else {
                directorRun?.detail = "No photo really showed “\(words)”; the pictures follow their own words"
            }
            try Task.checkCancellation()
            plan = p; persist()
        }
        try await directorStep(2, p.cast.isEmpty ? "Nothing recurs" : "Drawing the people and things that stay the same")
        guard var p = plan else { return }
        if !p.cast.isEmpty && !targets.isEmpty {
            bh("Drawing the cast sheet (the people and things every picture keeps the same)…", 0.15)
            _ = try? await Pipeline.makeCastSheet(plan: &p, work: w, config: cfg)
            try Task.checkCancellation()
            plan = p; persist()
        }
        try await directorStep(3, "")
        if !targets.isEmpty { try await drawLoop(targets, work: w) }
        try await directorStep(4, "Opening the preview")
        directorRun = nil
        showFullPreview = true
        notice = "Everything is drawn. This is the preview of your video: watch it, change any picture you like, then press “Make my video”."
    }
    func drawThenPreview(_ targets: [Int], work: URL) {
        drawSections(targets, work: work, titlePrefix: "Drawing \(targets.count) picture\(targets.count == 1 ? "" : "s")") { [weak self] in
            self?.showFullPreview = true
            self?.notice = "Everything is drawn. This is the preview of your video: watch it, change any picture you like, then press “Make my video”."
        }
    }

    // MARK: pause, continue, stop
    /// Marks the step the director is on, then goes on (or waits while paused).
    func directorStep(_ i: Int, _ detail: String) async throws {
        directorRun?.current = i
        try await directorCheckpoint(detail)
    }
    /// A safe place to stop or wait: between steps and between pictures or scenes. While paused you can change the ideas and the picture options; they are used when you continue.
    func directorCheckpoint(_ detail: String, fraction: Double? = nil) async throws {
        guard directorRun != nil else { return }
        directorRun?.detail = detail
        while directorRun?.paused == true {
            directorRun?.waiting = true
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        directorRun?.waiting = false
        try Task.checkCancellation()
    }
    func pauseDirector() { directorRun?.paused = true }
    func continueDirector() { directorRun?.paused = false }
    /// Stops the director. Everything made so far is kept.
    func stopDirector() {
        guard let r = directorRun else { return }
        directorRun = nil
        if r.loop { cancelLoopJob() } else { cancelBackgroundTask() }
        notice = r.loop ? "Stopped. Everything made so far is kept. Change what you like, then make the next scene yourself or press “Make it all automatically” again."
                        : "Stopped. Everything drawn so far is kept. Change any picture idea or the picture options, then press “Make all missing pictures” to carry on."
    }

    /// "Fix it": redraws the picture with only the fault the check found changed.
    func fixPicture(_ section: Int) {
        guard let w = workDir else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        let cfg = config
        runBackground(initialPhase: "Fixing the picture…") { [weak self] in
            guard let self, var p = self.plan else { return }
            let before = p
            self.workingSection = section
            defer { self.workingSection = nil }
            self.busyHandler("Fixing only that, keeping everything else…", 0.3)
            _ = try await Pipeline.fixSectionImage(section: section, plan: &p, work: w, config: cfg)
            self.mergeTaskResult(p, startedFrom: before, work: w, section: section, artwork: true)
            self.live.invalidate()
            self.notice = "Fixed. The earlier version is still there if you prefer it (the arrows under the picture)."
        }
    }

    /// "Make highest quality": redraws these pictures at xhigh from themselves (more detail, sharper), one after another. Each earlier picture stays as a choice.
    func makeHighestQuality(_ sections: [Int]) {
        guard let w = workDir, !sections.isEmpty else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        let cfg = config
        runBackground(initialPhase: "Making \(sections.count == 1 ? "the picture" : "\(sections.count) pictures") highest quality…") { [weak self] in
            guard let self else { return }
            let owner = self.backgroundID
            for (k, sec) in sections.enumerated() {
                try Task.checkCancellation()
                guard var p = self.plan else { break }
                let before = p
                self.workingSection = sec
                defer { if self.backgroundID == owner { self.workingSection = nil } }
                self.busyHandler("\(k + 1)/\(sections.count): \(sec < 0 ? "Title card" : "Picture \(sec + 1)") — redrawing at the highest quality, then sharpening…", Double(k) / Double(sections.count))
                _ = try await Pipeline.highestQualitySectionImage(section: sec, plan: &p, work: w, config: cfg)
                self.mergeTaskResult(p, startedFrom: before, work: w, section: sec, artwork: true)
                self.live.invalidate()
            }
            try Task.checkCancellation()
            self.workingSection = nil
            self.refreshOpenRouterCredits(silent: true)
            self.notice = (sections.count == 1 ? "Done: the picture is redrawn" : "Done: \(sections.count) pictures are redrawn") + " at the highest quality. The earlier version is still there if you prefer it (under the picture)."
        }
    }
    /// The parts whose picture can be made highest quality (a drawn or chosen picture, not a video clip, not done already).
    var highestQualityTargets: [Int] {
        guard let p = plan else { return [] }
        return (-1..<p.sections.count).filter { i in
            guard let c = (i < 0 ? p.intro : p.sections[i]).selectedCandidate else { return false }
            return c.videoFile == nil && c.fullFile != nil && !c.credit.hasPrefix("Highest quality")
        }
    }

    /// The director writes the picture ideas (the default for a new video when the OpenRouter key is set; about a cent). Nothing is drawn.
    /// Ideas you wrote yourself are kept; the style changes only when you left it on automatic.
    func directorIdeas(silent: Bool = false) {
        guard plan != nil, let w = workDir, hasOpenRouterKey else { return }
        let cfg = config, ownStyle = selectedStylePreset != StylePreset.autoID
        runBackground(initialPhase: "The director is writing the picture ideas…") { [weak self] in
            guard let self, let p0 = self.plan else { return }
            self.busyHandler("The director is reading the song description and the lyrics…", 0.2)
            let (t, cost) = try await Director.musicVideo(p0, work: w, config: cfg)
            guard var p = self.plan else { return }
            if !ownStyle, !t.style.isEmpty { p.style = t.style }
            self.applyIdeas(t, to: &p)
            if p.cast.isEmpty { p.cast = t.cast }
            p.treatment = t.summary + (p.cast.isEmpty ? "" : "\nCast: \(p.cast)")
            p.totalGenerationCostUSD += cost
            self.plan = p; self.persist()
            if !silent { self.notice = "The director wrote new picture ideas (ideas you wrote yourself were kept)." }
        }
    }

    // MARK: looping video
    /// What one scene costs (its picture and its clip).
    /// The automatic director's clips are the usual calm ones (it draws no landing pictures).
    var loopAutoClipPrice: Double { LoopVideo.clipPrice(sharp: false, perSecond768: videoPricePerSecond, seconds: loopProject?.clipLength) }
    func loopWorkPrice(scenes: Int, redraw: Bool, picture: Double) -> Double {
        guard let p = loopProject else { return 0 }
        return DirectorWork.loopJobs(p, scenes: scenes, redraw: redraw).reduce(0) { $0 + loopAutoClipPrice + ($1.draw ? picture : 0) }
    }
    /// How many scenes Automatic mode makes: the scene changes the long video has room for (up to three).
    var loopAutoScenes: Int {
        guard let p = loopProject else { return 1 }
        return max(1, min(3, loopPlan.map { LoopVideo.scenesWanted(p, plan: $0) } ?? 2))
    }
    var loopAutoPrice: Double { loopWorkPrice(scenes: loopAutoScenes, redraw: false, picture: perImageCostUSD) }

    /// Opens the optional pre-run direction sheet for a looping video (nudge, reference/subject image, MAI background removal, update existing scenes).
    func loopAutoAsk() {
        guard loopProject != nil else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        directForMe = DirectForMePrompt(isLoop: true)
    }
    /// Starts the looping-video director immediately with an optional nudge and review choice.
    func startLoopAuto(direction: String = "", redrawExisting: Bool = true, pauseForReview: Bool = false) {
        guard let p = loopProject else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        if pauseForReview {
            loopDirectorPlan(direction: direction, redrawExisting: redrawExisting)
        } else {
            var c = DirectorChoices(brightness: p.brightness, quality: p.pictureQuality, scenes: loopAutoScenes)
            c.redrawExisting = redrawExisting
            loopAuto(c, treatment: nil, direction: direction)
        }
    }
    static let loopSteps = ["Listen to the songs", "Plan the scenes", "Picture to base it on", "Make the scenes", "Preview"]
    /// The director plans the looping video, then you approve its choices.
    func loopDirectorPlan(direction: String = "", redrawExisting: Bool = true) {
        guard let p0 = loopProject, let d = loopDir else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        config = Config.load()
        let cfg = config, scenes = loopAutoScenes
        directorRun = DirectorRun(loop: true, steps: ["Listen to the songs", "Plan the scenes", "Your approval"])
        runLoop("The director is planning the video…") { [weak self] p, _ in
            var q = p
            try await self?.directorStep(0, "Hearing the words of the songs")
            await MainActor.run { self?.loopJob?.phase = "Listening to the words of the songs…" }
            await Director.listen(&q, dir: d, config: cfg)
            try await self?.directorStep(1, "Writing the scenes")
            await MainActor.run { self?.loopJob?.phase = "The director is planning the scenes…" }
            let (t, cost) = try await Director.looping(q, scenes: scenes, direction: direction, config: cfg)
            q.imagesUSD += cost
            var c = DirectorChoices(style: t.style.isEmpty ? q.style : t.style, brightness: p0.brightness, suggested: t.mood, weather: t.weather, time: t.timeOfDay, shot: t.shot,
                                    quality: p0.pictureQuality, reference: q.source == nil ? (t.reference ?? "") : "", keep: t.keep, cast: t.cast, scenes: max(1, min(t.scenes.count, scenes)), sceneTexts: t.scenes)
            c.redrawExisting = redrawExisting
            let choices = c
            await MainActor.run {
                self?.directorRun = nil
                self?.directorReview = DirectorReview(logline: t.logline, summary: t.logline, loop: t, choices: choices, hasOwnSource: q.source != nil)
            }
            return q
        }
    }

    /// Makes the looping video with these choices: the director plans (unless its plan is given), then each scene's picture and clip, then the preview.
    /// Pause waits after the step in progress (a clip TBC Mischief 2 is making is finished first); the scenes still to come can be rewritten while paused.
    func loopAuto(_ c: DirectorChoices, treatment: LoopTreatment?, direction: String = "") {
        guard let d = loopDir else { return }
        config = Config.load()
        let cfg = config, scenes = c.scenes
        directorRun = DirectorRun(loop: true, steps: Self.loopSteps, current: treatment == nil ? 0 : 2)
        runLoop("Automatic: the director is planning the video…", estimate: Double(scenes) * 300) { [weak self] p, _ in
            func phase(_ s: String) async { await MainActor.run { self?.loopJob?.phase = s } }
            var q = p
            var t: LoopTreatment
            if let given = treatment { t = given } else {
                try await self?.directorStep(0, "Hearing the words of the songs")
                await phase("Automatic: listening to the words of the songs…")
                await Director.listen(&q, dir: d, config: cfg)
                try await self?.directorStep(1, "Writing the scenes")
                await phase("Automatic: the director is planning the video…")
                let (made, cost) = try await Director.looping(q, scenes: scenes, direction: direction, config: cfg)
                t = made; q.imagesUSD += cost
            }
            let approved = DirectorScenes.approved(c.sceneTexts.isEmpty ? t.scenes : c.sceneTexts, scenes: scenes)
            let jobs = DirectorWork.loopJobs(q, scenes: approved.count, redraw: c.redrawExisting)
            let scenesToMake = Array(approved.suffix(jobs.count))
            let kept = c.redrawExisting || q.clips.isEmpty ? [] : LoopVideo.sceneClips(q)
            await MainActor.run { self?.directorRun?.scenes = scenesToMake }
            let style = treatment == nil ? t.style : c.style
            if !style.isEmpty { q.style = style }
            q.brightness = c.brightness; q.pictureQuality = c.quality
            q.weather = treatment == nil ? t.weather : c.weather; q.timeOfDay = treatment == nil ? t.timeOfDay : c.time; q.shot = treatment == nil ? t.shot : c.shot
            let words = treatment == nil ? (t.reference ?? "") : c.reference
            try await self?.directorStep(2, q.source != nil ? "Your own picture is kept" : (words.trimmingCharacters(in: .whitespaces).isEmpty ? "None needed" : "Searching for “\(words)”"))
            if q.source == nil, !words.trimmingCharacters(in: .whitespaces).isEmpty {
                await phase("Automatic: finding a picture of \(words)…")
                if let r = await Director.findReference(words, keep: treatment == nil ? t.keep : c.keep, into: d, config: cfg) { q.source = r.file; q.nextFocus = r.keep; q.imagesUSD += r.cost }
            }
            // the cast: the recurring animals, objects and landmarks, drawn once on a sheet every picture matches
            q.cast = (treatment == nil ? t.cast : c.cast).trimmingCharacters(in: .whitespacesAndNewlines)
            let draws = DirectorWork.loopJobs(q, scenes: scenes, redraw: c.redrawExisting).contains { $0.draw }
            if draws { q.castSheet = nil }
            if !q.cast.isEmpty && draws {
                await phase("Automatic: drawing the cast sheet…")
                _ = try? await LoopVideo.makeCastSheet(&q, dir: d, config: cfg)
            }
            var made: [String] = []
            for k in scenesToMake.indices {
                let n = "scene \(k + 1) of \(scenesToMake.count)"
                try await self?.directorStep(3, "Scene \(k + 1) of \(scenesToMake.count): the picture")
                // what you changed while paused: the scene's words and the picture options
                let now = await MainActor.run { (self?.directorRun?.scenes, self?.loopProject) }
                if jobs[k].draw { if let edited = now.0, edited.indices.contains(k) { q.scene = edited[k] } else { q.scene = scenesToMake[k] } }
                if let cur = now.1 { q.style = cur.style; q.brightness = cur.brightness; q.pictureQuality = cur.pictureQuality; q.weather = cur.weather; q.timeOfDay = cur.timeOfDay; q.shot = cur.shot }
                if jobs[k].draw { await phase("Automatic: drawing the picture for \(n)…") }
                if !jobs[k].draw { } else if k == 0 && kept.isEmpty { try await LoopVideo.makePicture(&q, dir: d, config: cfg) } else { q.sceneDrawn = nil; try await LoopVideo.makeNextPicture(&q, dir: d, config: cfg) }
                await phase("Automatic: looking at what should move in \(n)…")
                await LoopVideo.refreshMotion(&q, dir: d, config: cfg)
                try await self?.directorCheckpoint("Scene \(k + 1) of \(scenesToMake.count): the loop clip (TBC Mischief 2, a few minutes)")
                await phase("Automatic: TBC Mischief 2 is making the clip for \(n) (a few minutes)…")
                try await LoopVideo.makeClip(&q, dir: d, config: cfg) { ph in Task { @MainActor in self?.loopJob?.phase = "Automatic, \(n): " + ph } }
                if let c = q.clip { made.append(c) }
                LoopVideo.save(q, d)
                await MainActor.run { self?.directorRun?.done = k + 1 }
            }
            try await self?.directorStep(4, "Making the loop preview")
            if let first = made.first {
                q.clip = first; q.sceneClips = kept + made
                if q.sceneClips.count > 1 && q.sceneChange == .never { q.sceneChange = q.tracks.count > 1 ? .songs : .time }
                LoopVideo.save(q, d)
                await phase("Automatic: making the loop preview…")
                try await LoopVideo.makePreview(clip: d.appendingPathComponent(first), output: d.appendingPathComponent("preview-" + (first as NSString).deletingPathExtension + ".mp4"), trim: q.trims[first] ?? ClipTrim())
            }
            await MainActor.run { self?.directorRun = nil; self?.loopAutoFinished = true }
            return q
        }
    }

    /// You approved the director's choices: carry them out.
    func approveDirector(_ r: DirectorReview) {
        directorReview = nil
        if let t = r.song { carryOutSong(t, r.choices) }
        else if let t = r.loop { loopAuto(r.choices, treatment: t) }
    }
}

/// The director's choices in drop-downs, to approve or change before anything is drawn.
struct DirectorSheet: View {
    @EnvironmentObject var model: AppModel
    @State var review: DirectorReview
    private var c: Binding<DirectorChoices> { $review.choices }
    private var isLoop: Bool { review.loop != nil }
    private var price: Double {
        let draws = isLoop ? model.loopProject.map { DirectorWork.loopJobs($0, scenes: review.choices.scenes, redraw: review.choices.redrawExisting).contains { $0.draw } } ?? false
                           : model.plan.map { !DirectorWork.songTargets($0, redraw: review.choices.redrawExisting).isEmpty } ?? false
        let cast = !draws || review.choices.cast.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : review.choices.quality.estimate
        if isLoop { return model.loopWorkPrice(scenes: review.choices.scenes, redraw: review.choices.redrawExisting, picture: review.choices.quality.estimate) + cast }
        let count = model.plan.map { DirectorWork.songTargets($0, redraw: review.choices.redrawExisting).count } ?? 0
        return Double(count) * review.choices.quality.estimate + cast
    }
    /// Takes a proposed scene out of the plan; the scenes that stay (at least one) are exactly what gets made.
    private func removeScene(_ k: Int) {
        let left = DirectorScenes.remove(review.choices.sceneTexts, scenes: review.choices.scenes, at: k)
        review.choices.sceneTexts = left.texts
        review.choices.scenes = left.scenes
    }
    /// The words of one proposed scene, safe to edit while the list changes (removing a scene never reads a stale row).
    private func sceneText(_ k: Int) -> Binding<String> {
        Binding(get: { review.choices.sceneTexts.indices.contains(k) ? review.choices.sceneTexts[k] : "" },
                set: { v in if review.choices.sceneTexts.indices.contains(k) { review.choices.sceneTexts[k] = v } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The director's plan").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(review.logline).font(.title3).fixedSize(horizontal: false, vertical: true)
                    if let t = review.song { Text(t.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    if isLoop {
                        Text("These are the director's scenes. Change any words, or press the minus button to take a scene out (at least one stays). Nothing is drawn until you press the blue button.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        ForEach(DirectorScenes.approved(review.choices.sceneTexts, scenes: review.choices.scenes).indices, id: \.self) { k in
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Scene \(k + 1)").font(.callout.weight(.semibold))
                                    TextField("Scene \(k + 1)", text: sceneText(k), axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                                }
                                Button { removeScene(k) } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.borderless)
                                    .disabled(review.choices.scenes <= 1 || review.choices.sceneTexts.count <= 1)
                                    .help("Take this scene out of the plan. At least one scene stays; you can add more in the Scenes list later.")
                                    .accessibilityLabel("Remove scene \(k + 1)")
                            }
                        }
                        Text("“Make it all automatically” does it all in one click, with no questions. This screen is the “Plan with the director” way. Either way, you can always write your own idea for each scene in the Scenes list, make them one at a time, and remove any picture you do not like under Versions.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Check the choices below and change any of them. Nothing is drawn until you press the blue button.").font(.callout).foregroundStyle(.secondary)
                    }
                    Form {
                        Picker("Brightness", selection: c.brightness) { ForEach(Brightness.allCases, id: \.self) { Text($0.name).tag($0) } }
                        if review.choices.suggested != .bright && review.choices.suggested != review.choices.brightness {
                            Text("The director suggests “\(review.choices.suggested.name)”. Pictures stay \(review.choices.brightness.name.lowercased()) unless you choose it above.").font(.callout).foregroundStyle(.orange)
                        }
                        Picker("Style", selection: c.style) {
                            Text("The director's style").tag(review.song?.style ?? review.loop?.style ?? "")
                            ForEach(StylePreset.all.filter { !$0.prompt.isEmpty && $0.prompt != (review.song?.style ?? review.loop?.style) }) { Text($0.name).tag($0.prompt) }
                        }
                        TextField("The style in words", text: c.style, axis: .vertical).lineLimit(2...4)
                        Picker("Weather", selection: c.weather) { ForEach(LoopWeather.allCases, id: \.self) { Text($0.name).tag($0) } }
                        Picker("Time of day", selection: c.time) { ForEach(LoopTimeOfDay.allCases, id: \.self) { Text($0.name).tag($0) } }
                        Picker("Type of shot", selection: c.shot) { ForEach(ShotType.allCases, id: \.self) { Text($0.name).tag($0) } }
                        Picker("Picture quality", selection: c.quality) { ForEach(PictureQuality.allCases, id: \.self) { Text($0.name).tag($0) } }
                        if review.hasOwnSource {
                            Text("Picture to base it on: your own picture (kept).").foregroundStyle(.secondary)
                        } else {
                            TextField("Picture to base it on (search words, empty = none)", text: c.reference)
                            if !review.choices.reference.trimmingCharacters(in: .whitespaces).isEmpty {
                                Picker("Keep from that picture", selection: c.keep) { ForEach(NextFocus.allCases, id: \.self) { Text($0.name).tag($0) } }
                            }
                        }
                        TextField(isLoop ? "The animals, objects and landmarks that stay the same (empty = none)" : "The people and things that stay the same (empty = none)", text: c.cast, axis: .vertical).lineLimit(2...5)
                        if isLoop, review.choices.sceneTexts.count > 1 {
                            Picker("Scenes", selection: c.scenes) { ForEach(1...review.choices.sceneTexts.count, id: \.self) { Text("\($0)").tag($0) } }
                        }
                    }.formStyle(.grouped)
                }
            }
            HStack {
                Button("Not now", role: .cancel) { model.directorReview = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("About \(OpenRouter.formatUSD(price))\(model.openRouterCredits.map { " · your credit \(OpenRouter.formatCredits($0))" } ?? "")").foregroundStyle(.secondary)
                Button { model.approveDirector(review) } label: { Label(isLoop ? "Approve and make it" : "Approve and draw everything", systemImage: "checkmark.circle.fill").font(.headline) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(minWidth: 620, idealWidth: 720, minHeight: 560, idealHeight: 720)
    }
}

extension AppModel {
    /// Removes the background from a Music Video or Looping Video subject/reference image using MAI Image 2.7 Flash (~$0.013).
    func removeSourceBackgroundWithMAI(isLoop: Bool) async throws {
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        let key = config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if isLoop {
            guard var p = loopProject, let d = loopDir, let src = p.source else { return }
            let srcURL = d.appendingPathComponent(src)
            guard let jpeg = SubjectPicture.referenceJPEG(srcURL) else { throw MVError("Couldn't read that subject image.") }
            let res = try await OpenRouter.isolateSubjectWithMAI(imageJPEG: jpeg, apiKey: key)
            let name = "reference-nobg-\(Int(Date().timeIntervalSince1970)).\(res.fileExtension)"
            try res.data.write(to: d.appendingPathComponent(name))
            p.source = name; p.nextFocus = .subject; p.imagesUSD += res.costUSD
            LoopVideo.save(p, d); loopProject = p
        } else {
            guard var p = plan, let w = workDir, let src = p.source else { return }
            let srcURL = w.appendingPathComponent(src)
            guard let jpeg = SubjectPicture.referenceJPEG(srcURL) else { throw MVError("Couldn't read that subject image.") }
            let res = try await OpenRouter.isolateSubjectWithMAI(imageJPEG: jpeg, apiKey: key)
            let name = "reference-nobg-\(Int(Date().timeIntervalSince1970)).\(res.fileExtension)"
            try res.data.write(to: w.appendingPathComponent(name))
            checkpoint("Remove subject background (MAI)")
            p.source = name; p.nextFocus = .subject; p.totalGenerationCostUSD += res.costUSD
            plan = p; persist()
        }
    }
}

/// Optional pre-run direction sheet for "Direct for me": lets you nudge the director, update/choose/isolate a subject image with MAI, or redraw existing images.
/// Every field is optional — pressing Return or clicking the primary button immediately starts directing.
struct DirectForMeSheet: View {
    @EnvironmentObject var model: AppModel
    @State var prompt: DirectForMePrompt
    @State private var showFind = false
    @State private var removingBG = false
    @State private var bgError: String?

    private var sourceURL: URL? {
        if prompt.isLoop {
            guard let src = model.loopProject?.source, let d = model.loopDir else { return nil }
            let u = d.appendingPathComponent(src)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        } else {
            guard let src = model.plan?.source, let w = model.workDir else { return nil }
            let u = w.appendingPathComponent(src)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
    }
    private var existingDrawnCount: Int {
        if prompt.isLoop {
            return model.loopProject?.pictures.count ?? 0
        } else {
            guard let p = model.plan else { return 0 }
            let secs = p.sections.filter { $0.selectedCandidate?.fullFile != nil }.count
            let intro = (p.showTitleCard && p.intro.selectedCandidate?.fullFile != nil) ? 1 : 0
            return secs + intro
        }
    }
    private var keepFocus: Binding<NextFocus> {
        Binding(
            get: { prompt.isLoop ? (model.loopProject?.nextFocus ?? .place) : (model.plan?.nextFocus ?? .place) },
            set: { val in
                if prompt.isLoop { model.editLoop { $0.nextFocus = val } }
                else { model.editSong { $0.nextFocus = val } }
            }
        )
    }
    private var estimatedPrice: Double {
        if prompt.isLoop { return model.loopWorkPrice(scenes: model.loopAutoScenes, redraw: prompt.redrawExisting, picture: model.perImageCostUSD) }
        guard let p = model.plan else { return model.autoSongPrice }
        return Double(DirectorWork.songTargets(p, redraw: prompt.redrawExisting).count + 1) * model.perImageCostUSD
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(prompt.isLoop ? "Direct looping video (optional)" : "Direct it for me (optional)").font(.title2.bold())
                Text("Everything below is optional. Add a nudge, update your subject/reference image, or just press Start to let the director run right away.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Direction / nudge (optional)").font(.callout.weight(.semibold))
                        TextField("e.g. Cozy golden-hour watercolor, gentle mist over the wooden bridge, warm lantern glow…",
                                  text: $prompt.direction, axis: .vertical)
                            .lineLimit(2...5)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Subject or reference image (optional)").font(.callout.weight(.semibold))
                        HStack(alignment: .top, spacing: 12) {
                            if let u = sourceURL, let nsImg = NSImage(contentsOf: u) {
                                Image(nsImage: nsImg)
                                    .resizable().scaledToFill()
                                    .frame(width: 120, height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                            } else {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(width: 120, height: 68)
                                    .overlay(Text("None set").font(.caption).foregroundStyle(.secondary))
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Button("Choose image…") {
                                        if prompt.isLoop { model.loopChooseSource() } else { model.chooseSongReference() }
                                    }
                                    Button("Find online…") { showFind = true }
                                    if sourceURL != nil {
                                        Button("Clear", role: .destructive) {
                                            if prompt.isLoop { model.editLoop { $0.source = nil } }
                                            else { model.clearSongSource() }
                                        }
                                    }
                                }
                                if sourceURL != nil {
                                    HStack(spacing: 8) {
                                        Button {
                                            removingBG = true; bgError = nil
                                            Task {
                                                do { try await model.removeSourceBackgroundWithMAI(isLoop: prompt.isLoop) }
                                                catch { bgError = error.localizedDescription }
                                                removingBG = false
                                            }
                                        } label: {
                                            if removingBG {
                                                HStack(spacing: 5) { ProgressView().controlSize(.small); Text("Removing background…") }
                                            } else {
                                                Label("Remove background (MAI)", systemImage: "person.crop.rectangle")
                                            }
                                        }
                                        .disabled(removingBG)
                                        .help("Uses MAI Image 2.7 Flash (~$0.013) to isolate the main subject on a clean white background so scenes only pull the subject.")
                                        Picker("Keep", selection: keepFocus) {
                                            ForEach(NextFocus.allCases, id: \.self) { Text($0.name).tag($0) }
                                        }.labelsHidden().frame(maxWidth: 140)
                                    }
                                }
                                if let e = bgError { Text(e).font(.caption).foregroundStyle(.orange) }
                            }
                        }
                    }

                    if existingDrawnCount > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Existing images (\(existingDrawnCount) already made)").font(.callout.weight(.semibold))
                            Toggle(prompt.isLoop ? "Replace existing scenes with the new direction" : "Redraw existing images with my direction", isOn: $prompt.redrawExisting)
                                .help(prompt.redrawExisting ? "Redraws existing images using your new direction/subject (earlier versions are kept)." : "Keeps the pictures and clips you have and makes only the missing ones.")
                        }
                    }

                    Toggle("Pause to approve the plan before drawing", isOn: $prompt.pauseForReview)
                        .help("If checked, opens the director's plan review sheet before generating any images.")
                }
            }

            HStack {
                Button("Cancel", role: .cancel) { model.directForMe = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("About \(OpenRouter.formatUSD(estimatedPrice))\(model.openRouterCredits.map { " · credit \(OpenRouter.formatCredits($0))" } ?? "")")
                    .font(.callout).foregroundStyle(.secondary)
                Button {
                    let req = prompt
                    model.directForMe = nil
                    if req.isLoop {
                        model.startLoopAuto(direction: req.direction, redrawExisting: req.redrawExisting, pauseForReview: req.pauseForReview)
                    } else {
                        model.startAutoDirect(direction: req.direction, redrawExisting: req.redrawExisting, pauseForReview: req.pauseForReview)
                    }
                } label: {
                    Label("Start Directing", systemImage: "wand.and.stars").font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(removingBG)
            }
        }
        .padding(22).frame(minWidth: 560, idealWidth: 640, minHeight: 400, idealHeight: 480)
        .sheet(isPresented: $showFind) {
            FindPictureSheet { u in
                if prompt.isLoop { model.loopSetReference(u) } else { model.setSongReference(u) }
            }
        }
    }
}

/// Shows the director's optional pre-run direction sheet and post-plan approval sheet.
struct AutoAskModifier: ViewModifier {
    @EnvironmentObject var model: AppModel
    func body(content: Content) -> some View {
        content
            .sheet(item: $model.directForMe) { req in DirectForMeSheet(prompt: req).environmentObject(model) }
            .sheet(item: $model.directorReview) { r in DirectorSheet(review: r).environmentObject(model) }
    }
}
