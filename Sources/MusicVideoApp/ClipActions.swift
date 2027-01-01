// Video clips for a section: one that loops or one that plays once, watched before it is used.
import SwiftUI
import MVCore

enum ClipDecision { case redo, stop, use, discard }

struct ClipJob {
    var id = UUID()
    var preview: SectionClip? = nil
    var section: Int
    var seconds: Int                  // the clip length being made
    var phase = "Starting…"
    var waiting = false               // a clip has just arrived: watch it, then choose
    var failed: String?
    var noWait = false                // bulk run: use each clip as soon as it arrives
    var bulk: (n: Int, of: Int)? = nil
    var started = Date()              // when the clip being made now was ordered
    /// TBC Mischief 2 does not report progress, so the bar is an estimate: it fills toward about 95 % over the typical time for this clip length, then jumps to 100 % when the clip arrives.
    func estimatedFraction(now: Date) -> Double {
        let typical = 60 + 12 * Double(seconds)
        return 0.95 * (1 - exp(-1.8 * max(0, now.timeIntervalSince(started)) / typical))
    }
}

@MainActor
extension AppModel {
    /// The clip length for a section: your choice, or the section's own length snapped to 5, 10 or 15 s. nil when there is no such section.
    func clipSeconds(section: Int) -> Int? {
        guard let p = plan else { return nil }
        let dur = section < 0 ? p.introDuration : (p.sections.indices.contains(section) ? p.sections[section].duration : 0)
        guard dur > 0 else { return nil }
        return (section < 0 ? p.intro : p.sections[section]).clipOptions.generatedSeconds(section: dur)
    }
    func clipPriceUSD(_ seconds: [Int]) -> Double { Double(seconds.reduce(0, +)) * videoPricePerSecond }
    func editClipOptions(section: Int, coalesce: Bool = false, _ f: (inout ClipOptions) -> Void) {
        checkpoint("Change clip settings", coalesce: coalesce); edit(section) { f(&$0.clipOptions) }
    }
    func useSavedClip(section: Int, clip: SectionClip) {
        checkpoint("Use saved clip"); edit(section) { $0.clips = [clip]; $0.useClips = true; if let once = clip.once { $0.repeatClips = !once }; $0.mediaParts = nil; $0.playbackOffset = 0 }
    }
    func refreshVideoPrice() { Task { videoPricePerSecond = await OpenRouterVideo.pricePerSecond() } }

    private func sectionRef(_ i: Int) -> PhotoSection? { guard let p = plan else { return nil }; return i < 0 ? p.intro : (p.sections.indices.contains(i) ? p.sections[i] : nil) }
    private func edit(_ i: Int, _ f: (inout PhotoSection) -> Void) {
        guard var p = plan else { return }
        if i < 0 { f(&p.intro) } else if p.sections.indices.contains(i) { f(&p.sections[i]) }
        plan = p; persist(); live.invalidate()
    }

    /// Chooses which part of one generated clip plays; the clips after it slide up so there is no gap.
    func setClipTrim(section: Int, clip id: String, start: Double, end: Double?) {
        checkpoint("Trim video", coalesce: true)
        edit(section) { section in
            TimelineEditor.editMedia(&section) { s in
            guard let i = s.clips.firstIndex(where: { $0.id == id }) else { return }
            let len = max(0.5, s.clips[i].seconds), from = min(max(0, start), max(0, len - 0.5))
            s.clips[i].trimStart = from
            s.clips[i].trimEnd = end.map { min(len, max(from + 0.5, $0)) }
            var t = s.clips.first?.offset ?? 0
            for k in s.clips.indices { s.clips[k].offset = t; t += s.clips[k].playSeconds }
            }
        }
    }

    /// Repeat the clip (with a crossfade) instead of holding its last frame. Generated: only a single clip repeats; imported: the picture slot's clip.
    func setClipRepeat(section: Int, on: Bool) {
        checkpoint("Change repeat")
        guard let s = sectionRef(section) else { return }
        if s.useClips && !s.clips.isEmpty { edit(section) { section in TimelineEditor.editMedia(&section) { $0.repeatClips = on && $0.clips.count == 1 } } }
        else { updateCandidate(section: section) { $0.videoRepeat = on } }
    }

    /// "Turn off" and "Turn on" on a music video's flow smoothing line.
    func setSectionFlow(section: Int, off: Bool) {
        guard sectionRef(section) != nil else { return }
        checkpoint(off ? "Turn off smoothing" : "Turn on smoothing")
        edit(section) { sec in TimelineEditor.editMedia(&sec) { $0.flowOff = off ? true : nil; if off { $0.smoothFlow = false } } }
        if !off { autoSectionFlow(section: section) }
    }

    /// Switches a repeating clip's flow smoothing by the picture's words (free, made on this Mac). It stays off when a moving animal is found.
    func autoSectionFlow(section: Int) {
        guard !smoothing, let w = workDir, let s = sectionRef(section) else { return }
        let clip = s.useClips ? s.clips.first : nil
        let own = s.useClips ? nil : s.selectedCandidate
        let repeats = s.useClips ? s.repeatClips && s.clips.count == 1 && clip?.once != true : own?.videoRepeat == true
        guard repeats, let file = clip?.file ?? own?.videoFile else { return }
        let want = s.flowOff != true && LoopVideo.wantedWord(ClipOptions.words(prompt: s.prompt, motion: s.clipOptions.motion)) != nil
        if !want { if s.smoothFlow == true { edit(section) { sec in TimelineEditor.editMedia(&sec) { $0.smoothFlow = false } } }; return }
        guard s.smoothFlow != true, s.flowRefused != true else { return }
        let url = w.appendingPathComponent(file), start = clip?.trimStart ?? own?.videoStart ?? 0, end = clip?.trimEnd ?? own?.videoEnd
        smoothing = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (on: Bool, refused: Bool) in
                var t = ClipTrim(start: start, end: end); t.chosen = true
                if LoopVideo.flowWouldGhost(url, trim: t) { return (false, true) }
                return (FlowLoop.file(for: url, within: (start, end)) != nil, false)
            }.value
            guard let self else { return }
            self.smoothing = false
            // a clip too short for it is left as it was
            guard self.workDir == w, result.on || result.refused, self.sectionRef(section)?.flowOff != true else { return }
            self.edit(section) { sec in TimelineEditor.editMedia(&sec) { $0.smoothFlow = result.on; $0.flowRefused = result.refused ? true : nil } }
        }
    }

    /// Clips you already have follow their words too, when the project is opened.
    func autoFlowAll() {
        guard let id = plan?.projectID, let count = plan?.sections.count else { return }
        Task { [weak self] in
            for i in -1..<count {
                while self?.smoothing == true { try? await Task.sleep(nanoseconds: 300_000_000) }
                guard let self, self.plan?.projectID == id else { return }
                self.autoSectionFlow(section: i)
            }
        }
    }

    func setClipMode(section: Int, use: Bool) { checkpoint("Change motion"); edit(section) { $0.mediaParts = nil; $0.playbackOffset = 0; $0.useClips = use && !$0.clips.isEmpty } }

    func deleteClips(section: Int) {
        guard workDir != nil, sectionRef(section) != nil else { return }
        checkpoint("Delete video clips")
        // Remove the assignment, not the paid media. Undo/history and other sections may still reference these files.
        edit(section) { $0.retainedClips = TimelineEditor.uniqueClips($0.retainedClips + $0.clips); $0.clips = []; $0.mediaParts = nil; $0.useClips = false }
    }

    /// Makes one clip from the section's picture, of the kind chosen for it.
    func startClips(section: Int) {
        guard clipJob == nil, plan != nil, let w = workDir, let sec = sectionRef(section) else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        guard !Pipeline.pendingClipJobs(work: w).contains(where: { $0.section == section }) else { notice = "A paid clip for this picture is pending. Choose Recover paid clips before ordering another."; return }
        guard sec.selectedCandidate?.fullFile != nil else { errorMessage = "Make or add this picture first. The clip starts from it."; return }
        let planned = sec.clipOptions.plan(prompt: sec.prompt)
        if planned.once, let problem = OpenRouterVideo.onceProblem(planned.words) { errorMessage = problem; return }
        guard let secs = clipSeconds(section: section) else { return }
        config = Config.load()
        let spentBefore = plan?.totalVideoCostUSD ?? 0
        clipTaskID = UUID(); let owner = clipTaskID
        clipJob = ClipJob(section: section, seconds: secs)
        clipTask = Task { [weak self] in
            guard let self else { return }
            do { try await self.runClips(section: section, work: w) }
            catch is CancellationError { }
            catch { if self.clipTaskID == owner { self.clipJob?.failed = error.localizedDescription } }
            guard self.clipTaskID == owner else { return }
            if self.clipJob?.failed == nil {
                self.clipJob = nil
                let spent = (self.plan?.totalVideoCostUSD ?? 0) - spentBefore
                if spent > 0.0001 { self.doneNote = DoneNote(text: "Done — the video clip is ready · cost \(OpenRouter.formatUSD(spent))") }
            }
            self.clipTask = nil
        }
    }

    private func runClips(section: Int, work w: URL) async throws {
        guard let job = clipJob, let sec0 = sectionRef(section) else { return }
        let price = clipPriceUSD([job.seconds])
        if let rem = try? await OpenRouter.fetchCredits(apiKey: config.openRouterKey).remaining {
            openRouterCredits = rem
            if rem < price { throw MVError("This needs about \(OpenRouter.formatUSD(price)) of OpenRouter credit but only \(OpenRouter.formatCredits(rem)) is left. Add credit and try again.") }
        }
        let options = sec0.clipOptions, planned = options.plan(prompt: sec0.prompt), once = planned.once
        let effects = once ? [] : options.activeEffects(prompt: sec0.prompt)
        // "Plays once": your words exactly. "Loops": the loop instructions with your words inside, exactly.
        let prompt = planned.once ? planned.words
            : LoopVideo.clipPrompt(scene: "", motion: planned.words, seconds: job.seconds, effects: effects, flow: ClipOptions.words(prompt: sec0.prompt, motion: options.motion))
        guard let firstFrame = sec0.selectedCandidate?.fullFile else { return }
        checkpoint("Make video clip")
        while true {
            try Task.checkCancellation()
            clipJob?.waiting = false; clipJob?.started = Date()
            guard var p = plan else { return }
            let before = p
            var clip = try await Pipeline.makeClip(plan: &p, section: section, seconds: job.seconds, prompt: prompt, firstFrame: firstFrame, once: once, work: w, config: config,
                                                   onPhase: { ph in Task { @MainActor in if self.clipJob?.id == job.id { self.clipJob?.phase = ph } } }, effects: effects.isEmpty ? nil : effects)
            if config.videoRealismCheck && !Task.isCancelled {
                clipJob?.phase = "Checking the clip looks physically believable…"
                let r = await Pipeline.realismWarning(clipFile: w.appendingPathComponent(clip.file), idea: once ? prompt : sec0.prompt, config: config)
                clip.warning = r.warning; p.totalVideoCostUSD += r.costUSD
            }
            // The paid original is already durable in retainedClips. Approval controls the visible assignment.
            if clipJob?.id == job.id { clipJob?.preview = clip }
            mergeTaskResult(p, startedFrom: before, work: w, section: section)
            if workDir == w && plan?.projectID == before.projectID { try Pipeline.acknowledgeClip(clip.jobID ?? "", work: w) }          // edits you made while it was being made are kept
            refreshOpenRouterCredits(silent: true)
            try Task.checkCancellation()
            func accept() {
                edit(section) { $0.repeatClips = !once; $0.clips = [clip]; $0.useClips = true; $0.mediaParts = nil; $0.playbackOffset = 0; $0.smoothFlow = nil; $0.flowRefused = nil }
                if !once { autoSectionFlow(section: section) }
            }
            if clipJob?.noWait == true { accept(); return }
            // watch it, then decide
            clipJob?.waiting = true; clipJob?.phase = ""
            let decision = await withCheckedContinuation { (c: CheckedContinuation<ClipDecision, Never>) in clipDecision = c }
            clipDecision = nil
            try Task.checkCancellation()
            switch decision {
            case .redo: continue          // Redo leaves this paid original in Earlier clips; it never changes the current assignment.
            case .discard: return
            case .stop, .use: accept(); return
            }
        }
    }

    /// Collects clips that were ordered (and paid for) but not saved because the app was closed while they were being made.
    func recoverClips() {
        guard !recoveringClips, hasOpenRouterKey, plan != nil, let w = workDir, !Pipeline.pendingClipJobs(work: w).isEmpty else { return }
        config = Config.load(); recoveringClips = true
        Task {
            defer { recoveringClips = false }
            var p = plan!
            let before = p
            let notes = await Pipeline.recoverPendingClips(plan: &p, work: w, config: config)
            guard !notes.isEmpty, var cur = plan, workDir == w, cur.projectID == p.projectID else { return }
            let videoDelta = Pipeline.videoCostDelta(p, startedFrom: before, mergingInto: cur)
            cur.intro.retainedClips = TimelineEditor.uniqueClips(cur.intro.retainedClips + p.intro.retainedClips)
            for i in p.sections.indices where cur.sections.indices.contains(i) { cur.sections[i].retainedClips = TimelineEditor.uniqueClips(cur.sections[i].retainedClips + p.sections[i].retainedClips) }
            cur.totalVideoCostUSD += videoDelta
            plan = cur; persist(); live.invalidate(); notice = notes.joined(separator: "\n")
            for c in TimelineEditor.allMediaSections([cur.intro] + cur.sections).flatMap({ $0.retainedClips }) { if let job = c.jobID { try? Pipeline.acknowledgeClip(job, work: w) } }
        }
    }

    /// Sections (the opening included) that have a picture but no video clip yet and no imported video.
    var clipTargets: [Int] {
        guard let p = plan else { return [] }
        var out: [Int] = []
        if p.intro.selectedCandidate?.fullFile != nil, p.intro.selectedCandidate?.videoFile == nil, p.intro.clips.isEmpty, p.introDuration > 0 { out.append(-1) }
        for (i, s) in p.sections.enumerated() where s.selectedCandidate?.fullFile != nil && s.selectedCandidate?.videoFile == nil && s.clips.isEmpty && s.duration > 0 { out.append(i) }
        // a picture set to "Plays once" with nothing typed (or too much) is left out
        return out.filter { i in let o = (i < 0 ? p.intro : p.sections[i]).clipOptions; let plan = o.plan(prompt: (i < 0 ? p.intro : p.sections[i]).prompt); return !plan.once || OpenRouterVideo.onceProblem(plan.words) == nil }
    }
    var allClipsPriceUSD: Double { clipTargets.reduce(0) { $0 + clipPriceUSD([clipSeconds(section: $1)].compactMap { $0 }) } }

    /// One clip per picture that has none, one after the other, each used as soon as it arrives (you can still redo or trim any of them afterwards).
    func startAllClips() {
        guard clipJob == nil, plan != nil, let w = workDir else { return }
        guard hasOpenRouterKey else { showOpenRouterKeySheet = true; return }
        guard Pipeline.pendingClipJobs(work: w).isEmpty else { notice = "Recover the existing paid clips before placing another bulk order."; return }
        let targets = clipTargets
        guard !targets.isEmpty else { return }
        config = Config.load()
        clipTaskID = UUID(); let owner = clipTaskID
        let spentBefore = plan?.totalVideoCostUSD ?? 0, price = allClipsPriceUSD
        clipTask = Task { [weak self] in
            guard let self else { return }
            if let rem = try? await OpenRouter.fetchCredits(apiKey: self.config.openRouterKey).remaining {
                self.openRouterCredits = rem
                if rem < price { self.errorMessage = "Making every clip needs about \(OpenRouter.formatUSD(price)) of OpenRouter credit but only \(OpenRouter.formatCredits(rem)) is left. Add credit and try again."; self.clipTask = nil; return }
            }
            guard self.clipTaskID == owner, !Task.isCancelled else { return }
            var made = 0
            for (n, s) in targets.enumerated() {
                if Task.isCancelled { break }
                guard let secs = self.clipSeconds(section: s) else { continue }
                var j = ClipJob(section: s, seconds: secs); j.noWait = true; j.bulk = (n + 1, targets.count)
                self.clipJob = j
                do { try await self.runClips(section: s, work: w); made += 1 }
                catch is CancellationError { break }
                catch { if self.clipTaskID == owner { self.clipJob?.failed = error.localizedDescription; self.clipTask = nil }; return }
            }
            guard self.clipTaskID == owner else { return }
            self.clipJob = nil; self.clipTask = nil
            let spent = (self.plan?.totalVideoCostUSD ?? 0) - spentBefore
            if made > 0 { self.doneNote = DoneNote(text: "Done — \(made) video clip\(made == 1 ? "" : "s") made · cost \(OpenRouter.formatUSD(spent))") }
        }
    }

    func decideClip(_ d: ClipDecision) { clipDecision?.resume(returning: d); clipDecision = nil }
    func cancelClipJob() { clipTaskID = UUID(); clipDecision?.resume(returning: .stop); clipDecision = nil; clipTask?.cancel(); clipJob = nil }
    func dismissClipError() { clipJob = nil }
}
