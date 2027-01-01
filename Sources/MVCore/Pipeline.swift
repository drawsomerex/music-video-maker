// The workflow: plan (transcribe, sync, split, write prompts), attach pictures, render videos and Shorts, project folders.
import Foundation
import ImageIO
import AVFoundation

public enum Pipeline {
    public static func workDir(output: URL, title: String) -> URL {
        let safe = title.replacingOccurrences(of: "/", with: "-")
        let d = output.appendingPathComponent("\(safe) – project")
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("thumbs"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("full"), withIntermediateDirectories: true)
        return d
    }

    public static let projectFileName = "project.mvproj"
    /// The save file. Older projects used plan.json; reading falls back to it.
    /// What you have spent across all songs (pictures and video clips): the permanent record, topped up from every song found under `root`
    /// (songs made before the record existed are picked up here; a song whose folder is later deleted still counts).
    public static func totalSpent(in root: URL) -> (usd: Double, pictures: Int, songs: Int) {
        let fm = FileManager.default
        for dir in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            for sub in ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []) + [dir] {
                let f = sub.appendingPathComponent(projectFileName)
                guard let d = try? Data(contentsOf: f), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                let id = (o["projectID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "path:" + sub.path
                SpendLedger.record(id, SpendLedger.Entry(title: (o["title"] as? String) ?? "", path: sub.path, imagesUSD: (o["totalGenerationCostUSD"] as? Double) ?? 0,
                                                         videoUSD: (o["totalVideoCostUSD"] as? Double) ?? 0, pictures: (o["imagesGeneratedCount"] as? Int) ?? 0))
            }
        }
        return SpendLedger.total()
    }

    public static func planURL(_ work: URL) -> URL { work.appendingPathComponent(projectFileName) }
    public static func transcriptURL(_ work: URL) -> URL { work.appendingPathComponent("transcript.txt") }
    public static func syncedLyricsURL(_ work: URL) -> URL { work.appendingPathComponent("lyrics_synced.txt") }

    /// The project's own copy of the song (so the folder is self-contained), falling back to the original path.
    public static func audioURL(_ plan: Plan, work: URL) -> URL {
        let own = work.appendingPathComponent(plan.audioFile)
        if !plan.audioFile.isEmpty, FileManager.default.fileExists(atPath: own.path) { return own }
        return URL(fileURLWithPath: plan.audioPath)
    }

    /// The music track actually used for live previews, full export, and Shorts:
    /// replacement audio if set, otherwise the input song when `includeMusic` is on, otherwise nil (silent / ambient-only).
    public static func exportAudioURL(_ plan: Plan, work: URL) -> URL? {
        if !plan.exportAudioFile.isEmpty {
            let rep = work.appendingPathComponent(plan.exportAudioFile)
            if FileManager.default.fileExists(atPath: rep.path) { return rep }
        }
        guard plan.includeMusic, plan.hasAudioFile else { return nil }
        let orig = audioURL(plan, work: work)
        return FileManager.default.fileExists(atPath: orig.path) ? orig : nil
    }

    /// True if `folder` is a project (has a save file).
    public static func isProject(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(projectFileName).path) || FileManager.default.fileExists(atPath: folder.appendingPathComponent("plan.json").path)
    }
    public static func promptsURL(_ work: URL) -> URL { work.appendingPathComponent("prompts.md") }

    public static func loadPlan(_ work: URL) throws -> Plan {
        projectWriteLock.lock(); defer { projectWriteLock.unlock() }
        let legacy = work.appendingPathComponent("plan.json")
        let url = FileManager.default.fileExists(atPath: planURL(work).path) ? planURL(work) : legacy
        var plan = try JSONDecoder().decode(Plan.self, from: Data(contentsOf: url))
        var cleanLines: [LyricLine] = [], lineMap: [Int: Int] = [:]
        for (oldIndex, line) in plan.lines.enumerated() {
            let text = LyricText.clean(line.text)
            guard !text.isEmpty else { continue }
            lineMap[oldIndex] = cleanLines.count
            cleanLines.append(LyricLine(id: cleanLines.count, text: text, words: LyricText.cleanWords(line.words)))
        }
        plan.lines = cleanLines
        plan.partStarts = plan.partStarts.compactMap { lineMap[$0] }
        for i in plan.sections.indices { plan.sections[i].lineIDs = plan.sections[i].lineIDs.compactMap { lineMap[$0] } }
        guard plan.songDuration.isFinite, plan.songDuration > 0 else { throw MVError("This project has an invalid song length.") }
        for i in plan.sections.indices { plan.sections[i].lineIDs = plan.sections[i].lineIDs.filter { plan.lines.indices.contains($0) } }
        // Make older projects self-contained: copy the song in.
        if plan.audioFile.isEmpty, FileManager.default.fileExists(atPath: plan.audioPath) {
            let src = URL(fileURLWithPath: plan.audioPath); let name = "audio." + (src.pathExtension.isEmpty ? "mp3" : src.pathExtension.lowercased())
            if (try? FileManager.default.copyItem(at: src, to: work.appendingPathComponent(name))) != nil || FileManager.default.fileExists(atPath: work.appendingPathComponent(name).path) { plan.audioFile = name }
        }
        if plan.projectID.isEmpty { plan.projectID = UUID().uuidString; try savePlan(plan, work) }
        return plan
    }
    public static func savePlan(_ planIn: Plan, _ work: URL) throws {
        projectWriteLock.lock(); defer { projectWriteLock.unlock() }
        var plan = planIn
        if plan.projectID.isEmpty {                                  // older song: keep the identity it already has on disk, or give it one now
            let onDisk = (try? Data(contentsOf: planURL(work))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["projectID"] as? String
            plan.projectID = (onDisk?.isEmpty == false ? onDisk : nil) ?? UUID().uuidString
        }
        SpendLedger.record(plan.projectID, SpendLedger.Entry(title: plan.title, path: work.path, imagesUSD: plan.totalGenerationCostUSD, videoUSD: plan.totalVideoCostUSD, pictures: plan.imagesGeneratedCount))
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(plan).write(to: planURL(work), options: .atomic)
        try? promptsMarkdown(plan).write(to: promptsURL(work), atomically: true, encoding: .utf8)
        try? syncedLyricsText(plan).write(to: syncedLyricsURL(work), atomically: true, encoding: .utf8)
    }

    // MARK: Step 1 — plan

    /// Transcribes (Parakeet via oMLX), syncs your lyrics, splits the song into image sections and writes a prompt for each.
    /// What listening to the song gives: the lyric lines with the time each is sung, how well they matched, and the song's length.
    public struct Heard { public var lines: [LyricLine]; public var coverage: Double; public var timing: String; public var duration: Double; public var parsed: LyricAligner.Parsed; public var omlx: OMLX; public var savedAudioPath: String; public var captionNote: String? = nil }

    /// Step 1a — listen to the song and match the lyrics to it (no picture ideas yet). Used by "Listen to the song first" and by `plan`.
    public static func listen(audioPath: String, title: String = "", lyrics: String, work: URL, config: Config = .load(), progress: ProgressHandler? = nil) async throws -> Heard {
        let duration = try await audioDuration(path: audioPath)
        guard duration > 5 else { throw MVError("Couldn't read the audio file (or it's shorter than 5 seconds).") }

        // Keep a copy of the song with the project so it can be reopened and edited anywhere.
        let srcURL = URL(fileURLWithPath: audioPath)
        let audioName = "audio." + (srcURL.pathExtension.isEmpty ? "mp3" : srcURL.pathExtension.lowercased())
        let ownAudio = work.appendingPathComponent(audioName)
        if srcURL.standardizedFileURL != ownAudio.standardizedFileURL {
            if FileManager.default.fileExists(atPath: ownAudio.path) { try FileManager.default.removeItem(at: ownAudio) }
            try FileManager.default.copyItem(at: srcURL, to: ownAudio)
        }

        let omlx = OMLX(config: config)
        progress?("Connecting to AI engine", 0)
        try await omlx.ensureReady()
        try Task.checkCancellation()
        let parsed = LyricAligner.parse(lyrics)
        guard !parsed.lines.isEmpty else { throw MVError("Paste the lyrics first.") }

        // 1) Exact word timestamps from the user's Parakeet model, run on oMLX's own runtime (cached per audio file).
        //    2) If that runtime isn't available, fall back to timing inferred from short overlapping HTTP windows (less precise).
        let attrs = try? FileManager.default.attributesOfItem(atPath: audioPath)
        let stamp = "\(attrs?[.size] ?? 0)|\(attrs?[.modificationDate] ?? Date())"
        var aligned: (lines: [LyricLine], coverage: Double)
        var timing = "exact"
        let wordsCache = work.appendingPathComponent("transcript_words.json")
        struct WordCache: Codable { var key: String; var words: [TimedWord] }
        var heard: [TimedWord]? = nil
        if let c = try? JSONDecoder().decode(WordCache.self, from: Data(contentsOf: wordsCache)), c.key == "\(omlx.stt)|\(stamp)" { heard = c.words; progress?("Using saved word timings", 0.5) }
        else {
            progress?("Listening with Parakeet (exact word timing)", 0.1)
            if let w = try? await OMLXRuntime.wordTimes(audioPath: audioPath, modelID: omlx.stt), w.count > 5 {
                heard = w; try? JSONEncoder().encode(WordCache(key: "\(omlx.stt)|\(stamp)", words: w)).write(to: wordsCache)
            }
        }
        try Task.checkCancellation()
        if let words = heard {
            progress?("Syncing lyrics", 0.55)
            aligned = LyricAligner.align(lines: parsed.lines, words: words, songDuration: duration)
            let readable = words.map(\.text).joined(separator: " ").replacingOccurrences(of: #"([.!?])\s+(?=[A-Z])"#, with: "$1\n", options: .regularExpression)
            try? ("\(title) — transcript (speech recognition, unedited)\n\n" + readable + "\n").write(to: transcriptURL(work), atomically: true, encoding: .utf8)
        } else {
            timing = "windows"
            let cacheURL = work.appendingPathComponent("timing_windows.json")
            struct Cache: Codable { var key: String; var windows: [TranscriptWindow] }
            var windows: [TranscriptWindow]
            let key = "\(omlx.stt)|\(Transcriber.windowLength)|\(Transcriber.hop)|\(stamp)"
            if let c = try? JSONDecoder().decode(Cache.self, from: Data(contentsOf: cacheURL)), c.key == key { windows = c.windows }
            else {
                windows = try await Transcriber.transcribe(audioPath: audioPath, omlx: omlx) { progress?($0, $1) }
                try? JSONEncoder().encode(Cache(key: key, windows: windows)).write(to: cacheURL)
            }
            if !FileManager.default.fileExists(atPath: transcriptURL(work).path), let text = try? await Transcriber.fullText(audioPath: audioPath, omlx: omlx), !text.isEmpty {
                let readable = text.replacingOccurrences(of: #"([.!?])\s+(?=[A-Z])"#, with: "$1\n", options: .regularExpression)
                try? ("\(title) — transcript (speech recognition, unedited)\n\n" + readable + "\n").write(to: transcriptURL(work), atomically: true, encoding: .utf8)
            }
            progress?("Syncing lyrics", 0.58)
            aligned = LyricAligner.align(lines: parsed.lines, windows: windows, windowLength: Transcriber.windowLength, songDuration: duration)
        }
        try Task.checkCancellation()
        var lines = aligned.lines
        // A second look from the sound itself: a caption that starts in silence (typically the last lines) was timed wrongly and is moved onto the music.
        var captionNote: String? = nil
        if let pcm = try? await Transcriber.loadMono16k(path: audioPath), !pcm.isEmpty {
            let r = CaptionCheck.run(lines: lines, env: CaptionCheck.envelope(pcm), songDuration: duration)
            if r.checked > 0 { lines = r.lines }
            captionNote = r.summary + (timing == "exact" ? "" : " Timing is approximate (exact word timing was not available).")
        }

        // Pre-compute and cache waveform peaks and beat timestamps while the 16kHz PCM is already in memory.
        let savedAudioPath = FileManager.default.fileExists(atPath: ownAudio.path) ? ownAudio.path : audioPath
        _ = try? await Transcriber.waveform(audioPath: savedAudioPath, work: work)
        _ = await BeatDetector.beats(audioPath: savedAudioPath, start: 0, end: duration, work: work)
        return Heard(lines: lines, coverage: aligned.coverage, timing: timing, duration: duration, parsed: parsed, omlx: omlx, savedAudioPath: savedAudioPath, captionNote: captionNote)
    }

    public static func plan(audioPath: String, title: String, subject: String, lyrics: String, work: URL, imageInterval: Double = 15,
                            preferredStyle: String = "", setting: String = "", notes: String = "", pictureBoundaries: [Double]? = nil, shorts: [ShortClip] = [],
                            showCaptions: Bool = true, showTitleCard: Bool = false, ambient: AmbientMix? = nil, customDuration: Double? = nil,
                            config: Config = .load(), progress: ProgressHandler? = nil) async throws -> Plan {
        let cleanLyrics = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAudio = !audioPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && FileManager.default.fileExists(atPath: audioPath)

        // Instrumental / No-captions OR No-music (ambient-only) path: skip speech recognition and build clean timed picture sections.
        if cleanLyrics.isEmpty || !hasAudio {
            let duration: Double
            var audioName = ""
            if hasAudio {
                duration = try await audioDuration(path: audioPath)
                guard duration > 5 else { throw MVError("Couldn't read the audio file (or it's shorter than 5 seconds).") }
                let srcURL = URL(fileURLWithPath: audioPath)
                audioName = "audio." + (srcURL.pathExtension.isEmpty ? "mp3" : srcURL.pathExtension.lowercased())
                let ownAudio = work.appendingPathComponent(audioName)
                if srcURL.standardizedFileURL != ownAudio.standardizedFileURL {
                    try? FileManager.default.removeItem(at: ownAudio)
                    try FileManager.default.copyItem(at: srcURL, to: ownAudio)
                }
                let savedPath = FileManager.default.fileExists(atPath: ownAudio.path) ? ownAudio.path : audioPath
                _ = try? await Transcriber.waveform(audioPath: savedPath, work: work)
            } else {
                duration = max(15, customDuration ?? 180)
            }

            let step = max(10, imageInterval)
            let count = max(3, min(36, Int((duration / step).rounded())))
            let seg = duration / Double(count)
            var sections: [PhotoSection] = []
            for i in 0..<count {
                let st = Double(i) * seg
                let en = i == count - 1 ? duration : Double(i + 1) * seg
                sections.append(PhotoSection(id: i, start: st, end: en, lineIDs: [], queries: [], candidates: [], selected: -1, seed: UInt64(100 + i * 37)))
            }
            if let boundaries = pictureBoundaries {
                sections = TimelineEditor.applying(boundaries, to: sections, lines: [], duration: duration)
            }
            let introDur = min(5.0, max(2.5, duration * 0.08))
            var intro = PhotoSection(id: -1, start: 0, end: introDur, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 42)
            let settingNote = setting.trimmingCharacters(in: .whitespacesAndNewlines)
            let ambientDesc = (ambient?.isActive == true) ? "Ambient soundscape: \(ambient!.summary)." : ""
            let combinedNotes = [notes.trimmingCharacters(in: .whitespacesAndNewlines), ambientDesc].filter { !$0.isEmpty }.joined(separator: " ")

            let omlx = OMLX(config: config)
            var description = combinedNotes.isEmpty ? "An instrumental ambient piece titled “\(title)”." : combinedNotes
            var style = preferredStyle
            if (try? await omlx.ensureReady()) != nil {
                try Task.checkCancellation()
                let writer = PromptWriter(omlx: omlx)
                progress?("Writing picture ideas for the instrumental video", 0.45)
                if let desc = try? await writer.describe(title: title, lyrics: [combinedNotes.isEmpty ? title : combinedNotes], hint: hint(notes: combinedNotes, subject: subject, setting: settingNote)), !desc.isEmpty {
                    description = desc
                }
                if let written = try? await writer.write(sections: [intro] + sections, lines: [], title: title, subject: description, preferredStyle: preferredStyle, setting: settingNote, progress: { ph, f in
                    progress?(ph, 0.50 + 0.44 * f)
                }) {
                    style = written.style
                    intro.prompt = written.prompts[-1] ?? "A calm wide establishing view for “\(title)”."
                    intro.focal = written.focal[-1] ?? []
                    for i in sections.indices {
                        sections[i].prompt = written.prompts[sections[i].id] ?? "A serene atmospheric scene for “\(title)”, part \(i + 1)."
                        sections[i].focal = written.focal[sections[i].id] ?? []
                    }
                }
            }
            if intro.prompt.isEmpty { intro.prompt = "A calm wide establishing view for “\(title)”." + (settingNote.isEmpty ? "" : " Setting: \(settingNote).") }
            for i in sections.indices where sections[i].prompt.isEmpty {
                sections[i].prompt = "A serene atmospheric scene for “\(title)”, moment \(i + 1) of \(sections.count)." + (settingNote.isEmpty ? "" : " Setting: \(settingNote).")
            }

            var plan = Plan(title: title, subject: subject, audioPath: hasAudio ? audioPath : "",
                            audioFile: hasAudio ? audioName : "", songDuration: duration, lines: [], intro: intro, sections: sections,
                            description: description, style: style, introDuration: introDur, audioOffset: 0, alignmentCoverage: 1)
            plan.timing = "instrumental"
            plan.setting = settingNote
            plan.songNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            plan.showCaptions = false
            plan.showTitleCard = showTitleCard
            plan.ambient = ambient
            plan.sourceLyrics = lyrics
            plan.pictureBoundaries = pictureBoundaries
            plan.shorts = shorts
            try savePlan(plan, work)
            progress?("Done", 1)
            return plan
        }

        let heard = try await listen(audioPath: audioPath, title: title, lyrics: lyrics, work: work, config: config, progress: progress)
        let duration = heard.duration, parsed = heard.parsed, omlx = heard.omlx, lines = heard.lines, timing = heard.timing
        let ownAudio = work.appendingPathComponent("audio." + (URL(fileURLWithPath: audioPath).pathExtension.isEmpty ? "mp3" : URL(fileURLWithPath: audioPath).pathExtension.lowercased()))
        let audioName = ownAudio.lastPathComponent
        let aligned = (lines: lines, coverage: heard.coverage)
        // Sections
        // Your own parts (`---`) win; otherwise your verse marks (blank lines, [Chorus] tags) cut the lyrics, unless that would make absurdly short pictures.
        let explicitParts = !parsed.partBreaks.isEmpty
        let verseOK = parsed.stanzaBreaks.count + 1 <= max(2, Int(duration / 6))
        let cuts = explicitParts ? parsed.partBreaks : (verseOK ? parsed.stanzaBreaks : [])
        var sections = Planner.structure(lines: lines, stanzaBreaks: parsed.stanzaBreaks, partBreaks: parsed.partBreaks, songDuration: duration)
        if let boundaries = pictureBoundaries { sections = TimelineEditor.applying(boundaries, to: sections, lines: lines, duration: duration) }
        let first = lines.first?.start ?? duration
        // Title card plays over the song's instrumental intro when there's room; otherwise a short silent pre-roll.
        let introDur = first >= 3.3 ? min(6.0, first - 0.6) : 4.5
        let offset = first >= 3.3 ? 0.0 : introDur
        var intro = PhotoSection(id: -1, start: 0, end: introDur, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 42)

        // Repeated lyrics (choruses) → point at the first occurrence so the same picture can be reused.
        func words(_ s: PhotoSection) -> Set<String> { Set(s.lineIDs.flatMap { lines[$0].text.lowercased().split { !$0.isLetter }.map(String.init) }) }
        for i in sections.indices where !sections[i].lineIDs.isEmpty {
            let a = words(sections[i])
            for j in 0..<i where sections[j].repeatOf == nil && !sections[j].lineIDs.isEmpty {
                let b = words(sections[j])
                if Double(a.intersection(b).count) / Double(max(1, a.union(b).count)) >= 0.85 { sections[i].repeatOf = j; break }
            }
        }

        // Description of the song (from the lyrics), then prompts driven by it
        let writer = PromptWriter(omlx: omlx)
        progress?("Local AI is reading the lyrics", 0.62)
        let settingNote = setting.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = try await writer.describe(title: title, lyrics: lines.map(\.text), hint: hint(notes: notes, subject: subject, setting: settingNote))
        try Task.checkCancellation()
        progress?("Local AI is writing the image prompts", 0.75)
        let written = try await writer.write(sections: [intro] + sections, lines: lines, title: title, subject: description, preferredStyle: preferredStyle, setting: settingNote) { phase, f in
            progress?(phase, 0.75 + 0.22 * f)
        }
        try Task.checkCancellation()
        intro.prompt = written.prompts[-1] ?? "A wide establishing scene that captures the setting of \"\(title)\"."
        for i in sections.indices { sections[i].prompt = written.prompts[sections[i].id] ?? "A scene illustrating: " + sections[i].lineIDs.map { lines[$0].text }.joined(separator: " / "); sections[i].focal = written.focal[sections[i].id] ?? [] }
        intro.focal = written.focal[-1] ?? []

        var plan = Plan(title: title, subject: subject, audioPath: audioPath,
                        audioFile: FileManager.default.fileExists(atPath: ownAudio.path) ? audioName : "", songDuration: duration, lines: lines, intro: intro, sections: sections, description: description, style: written.style, introDuration: introDur, audioOffset: offset,
                        alignmentCoverage: aligned.coverage)
        plan.timing = timing
        plan.captionCheck = heard.captionNote
        plan.partStarts = cuts.sorted()
        plan.partsFromVerses = !explicitParts && !cuts.isEmpty
        plan.setting = settingNote
        plan.songNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        plan.showCaptions = showCaptions
        plan.showTitleCard = showTitleCard
        plan.ambient = ambient
        progress?("Checking that the story flows from picture to picture", 0.98)
        await logicPass(plan: &plan, omlx: omlx)
        progress?("Choosing two focal points for every picture", 0.99)
        await fillFocal(plan: &plan, omlx: omlx)
        plan.sourceLyrics = lyrics
        plan.pictureBoundaries = pictureBoundaries
        plan.shorts = shorts
        try savePlan(plan, work)
        progress?("Done", 1)
        return plan
    }

    /// Plain-text lyrics with the time each line is sung — easy to read, edit or paste elsewhere.
    public static func syncedLyricsText(_ plan: Plan) -> String {
        func ts(_ x: Double) -> String { String(format: "%d:%04.1f", Int(x) / 60, x - Double(Int(x) / 60 * 60)) }
        return "\(plan.title)\n\n" + plan.lines.map { "[\(ts($0.start))] \($0.text)" }.joined(separator: "\n") + "\n"
    }

    /// Re-times an existing project with exact word timestamps, keeping its pictures, prompts and Shorts.
    /// Explicit manual boundaries stay fixed; automatic section edges follow the re-timed lyric gaps.
    public static func resync(plan: inout Plan, work: URL, config: Config = .load(), progress: ProgressHandler? = nil) async throws -> Double {
        let omlx = OMLX(config: config)
        progress?("Listening with Parakeet (exact word timing)", 0.1)
        let audio = audioURL(plan, work: work).path
        let words = try await OMLXRuntime.wordTimes(audioPath: audio, modelID: omlx.stt)
        guard words.count > 5 else { throw MVError("The speech model heard almost nothing.") }
        progress?("Syncing lyrics", 0.7)
        let res = LyricAligner.align(lines: plan.lines.map(\.text), words: words, songDuration: plan.songDuration)
        plan.lines = res.lines; plan.alignmentCoverage = res.coverage; plan.timing = "exact"
        plan.sections = plan.pictureBoundaries == nil ? Planner.rebound(plan.sections, lines: plan.lines, duration: plan.songDuration) : TimelineEditor.assignLines(plan.sections, lines: plan.lines)
        _ = await checkCaptions(plan: &plan, work: work)
        try? JSONEncoder().encode(WordCacheFile(key: "", words: words)).write(to: work.appendingPathComponent("transcript_words.json"))
        try Task.checkCancellation()
        try savePlan(plan, work)
        progress?("Done", 1)
        return res.coverage
    }
    struct WordCacheFile: Codable { var key: String; var words: [TimedWord] }

    /// Shifts a single lyric line's timing by `delta` seconds (clamped safely against song edges and neighbouring lines) and updates section bounds.
    public static func shiftLine(plan: inout Plan, lineIndex: Int, delta: Double, work: URL) {
        guard plan.lines.indices.contains(lineIndex), !plan.lines[lineIndex].words.isEmpty else { return }
        let line = plan.lines[lineIndex]
        let dur = max(0.15, line.end - line.start)
        let minStart = lineIndex > 0 ? max(0, plan.lines[lineIndex - 1].start + 0.15) : 0
        let maxStart = lineIndex + 1 < plan.lines.count ? max(minStart, plan.lines[lineIndex + 1].end - dur - 0.15) : max(0, plan.songDuration - dur)
        let newStart = min(maxStart, max(minStart, line.start + delta))
        let actualDelta = newStart - line.start
        guard abs(actualDelta) > 0.001 else { return }
        for k in plan.lines[lineIndex].words.indices {
            plan.lines[lineIndex].words[k].start = max(0, min(plan.songDuration, plan.lines[lineIndex].words[k].start + actualDelta))
            plan.lines[lineIndex].words[k].end = max(plan.lines[lineIndex].words[k].start + 0.08, min(plan.songDuration, plan.lines[lineIndex].words[k].end + actualDelta))
        }
        // Trim any slight overlap with the previous or next line
        if lineIndex > 0, !plan.lines[lineIndex - 1].words.isEmpty {
            let cap = max(plan.lines[lineIndex - 1].start + 0.12, newStart - 0.02)
            for k in plan.lines[lineIndex - 1].words.indices {
                if plan.lines[lineIndex - 1].words[k].end > cap { plan.lines[lineIndex - 1].words[k].end = cap }
                if plan.lines[lineIndex - 1].words[k].start > cap - 0.05 { plan.lines[lineIndex - 1].words[k].start = max(0, cap - 0.05) }
            }
        }
        if lineIndex + 1 < plan.lines.count, !plan.lines[lineIndex + 1].words.isEmpty {
            let floor = min(plan.lines[lineIndex + 1].end - 0.12, plan.lines[lineIndex].end + 0.02)
            for k in plan.lines[lineIndex + 1].words.indices {
                if plan.lines[lineIndex + 1].words[k].start < floor { plan.lines[lineIndex + 1].words[k].start = floor }
                if plan.lines[lineIndex + 1].words[k].end < plan.lines[lineIndex + 1].words[k].start + 0.08 {
                    plan.lines[lineIndex + 1].words[k].end = plan.lines[lineIndex + 1].words[k].start + 0.08
                }
            }
        }
        plan.sections = plan.pictureBoundaries == nil ? Planner.rebound(plan.sections, lines: plan.lines, duration: plan.songDuration) : TimelineEditor.assignLines(plan.sections, lines: plan.lines)
        try? savePlan(plan, work)
    }

    // MARK: Prompts

    /// What to paste into the image generator for one section (section index −1 = title card).
    public static func fullPrompt(_ plan: Plan, section index: Int) -> String {
        let s = index < 0 ? plan.intro : plan.sections[index]
        let style = StylePreset.styleClause(plan.style)
        let setting = plan.setting.trimmingCharacters(in: .whitespacesAndNewlines)
        let stated = setting.isEmpty || s.prompt.lowercased().contains(setting.lowercased())
        // a labelled layout: the intended use, the scene, the cast, the composition for the camera move, the style, then a few firm rules
        var t = "A still picture for a music video; it will be slowly panned and zoomed, so keep the important things well inside the frame."
        t += "\nScene: \(stated ? "" : "\(setting). ")\(s.prompt)"
        let cast = plan.cast.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cast.isEmpty { t += "\nRecurring cast (wherever they appear, draw them exactly like this; do not redesign them): \(cast)" }
        if s.focal.count >= 2 { t += "\nComposition: two distinct focal points placed apart in the frame, both clearly visible, so the camera can travel from one to the other: \(s.focal[0]) and \(s.focal[1])." }
        if !style.isEmpty { t += "\n" + style.trimmingCharacters(in: .whitespaces) }
        t += "\nLight: \(plan.brightness.words)"
        t += "\nRules: widescreen 16:9 landscape composition; no text, letters, signatures or watermarks; natural hands and faces."
        return t
    }

    public static func promptsMarkdown(_ plan: Plan) -> String {
        func t(_ x: Double) -> String { String(format: "%d:%02d", Int(x) / 60, Int(x) % 60) }
        var md = "# \(plan.title) — image prompts\n\n"
        if !plan.setting.isEmpty { md += "**Setting and theme (in every prompt):** \(plan.setting)\n\n" }
        if !plan.description.isEmpty { md += "**Song description (written from the lyrics):** \(plan.description)\n\n" }
        md += "**Shared style (used in every prompt):** \(plan.style)\n\n"
        md += "Generate each picture at 16:9 (1920×1080 or larger is best), then load it into the matching slot. File names that start with the number (`00.png`, `01.png`, …) are matched automatically.\n\n---\n\n"
        for idx in -1..<plan.sections.count {
            let s = idx < 0 ? plan.intro : plan.sections[idx]
            let name = idx < 0 ? "00 · Title card" : String(format: "%02d", idx + 1) + " · " + (s.lineIDs.isEmpty ? "Instrumental (music only)" : "Section")
            let when = idx < 0 ? "opening" : "\(t(s.start + plan.audioOffset))–\(t(s.end + plan.audioOffset)) (\(Int(s.duration)) s)"
            md += "## \(name) — \(when)\n"
            if !s.lineIDs.isEmpty { md += "\n> " + s.lineIDs.map { plan.lines[$0].text }.joined(separator: "\n> ") + "\n" }
            if let r = s.repeatOf { md += "\n*Same lyrics as section \(String(format: "%02d", r + 1)) — you can reuse that picture, or make a fresh take with the prompt below.*\n" }
            md += "\n**Prompt:**\n\n\(fullPrompt(plan, section: idx))\n\n"
        }
        return md
    }

    /// What steers the song description: your own words about the song (first and strongest), the subtitle, and the setting.
    static func hint(notes: String, subject: String, setting: String) -> String {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines), s = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        return [n.isEmpty ? "" : "The songwriter describes the song like this (follow it closely; it outranks your own reading of the lyrics): \(n)",
                s.isEmpty ? "" : "Subtitle: \(s)", setting.isEmpty ? "" : "The video is set in: \(setting)"].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    /// Rewrites the song description from the lyrics (optionally steered by a hint) and, if asked, all prompts from it.
    public static func redescribe(plan: inout Plan, hint: String = "", config: Config = .load(), progress: ProgressHandler? = nil) async throws {
        progress?("Connecting to AI engine", 0.05)
        let omlx = OMLX(config: config); try await omlx.ensureReady()
        progress?("Reading lyrics & rewriting song description", 0.25)
        let note = [hint, Pipeline.hint(notes: plan.songNotes, subject: plan.subject, setting: plan.setting)].filter { !$0.isEmpty }.joined(separator: ". ")
        plan.description = try await PromptWriter(omlx: omlx).describe(title: plan.title, lyrics: plan.lines.map(\.text), hint: note)
        progress?("Done", 1.0)
    }

    /// The story logic pass (local model): fixes picture ideas that are physically impossible, do not follow on from the idea before, or do not fit the song.
    /// Ideas you edited yourself are never changed. `only` restricts the fixing to some sections.
    static func logicPass(plan: inout Plan, omlx: OMLX, only: Set<Int>? = nil) async {
        let all = [plan.intro] + plan.sections
        let items = all.map { s in (id: s.id, prompt: s.prompt, lyrics: s.lineIDs.prefix(4).compactMap { plan.lines.indices.contains($0) ? plan.lines[$0].text : nil }.joined(separator: " / "), manual: s.promptManual) }
        let r = await ideaWriter(plan, omlx).logicPass(items: items, only: only, title: plan.title, subject: plan.description, setting: plan.setting)
        for (i, p) in r.prompts {
            if i == -1 { plan.intro.prompt = p; plan.intro.logicNote = r.notes[i]; plan.intro.focal = [] }
            else if let k = plan.sections.firstIndex(where: { $0.id == i }) { plan.sections[k].prompt = p; plan.sections[k].logicNote = r.notes[i]; plan.sections[k].focal = [] }
        }
    }

    /// Makes sure every picture idea has two named focal points (asks the local model for any that are missing).
    static func fillFocal(plan: inout Plan, omlx: OMLX) async {
        let writer = PromptWriter(omlx: omlx)
        if plan.intro.focal.count < 2, !plan.intro.prompt.isEmpty { plan.intro.focal = await writer.focalPoints(of: plan.intro.prompt) }
        for i in plan.sections.indices where plan.sections[i].focal.count < 2 && !plan.sections[i].prompt.isEmpty { plan.sections[i].focal = await writer.focalPoints(of: plan.sections[i].prompt) }
    }

    /// The idea writer for a song, told what its source picture shows and how every idea must use it.
    static func ideaWriter(_ plan: Plan, _ omlx: OMLX) -> PromptWriter {
        var w = PromptWriter(omlx: omlx)
        if plan.source != nil, let note = plan.sourceNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            switch plan.sourceNoteFocus ?? .place {
            case .place: w.source = "SOURCE PICTURE (chosen by the author) shows THE PLACE of this video: \(note). EVERY picture takes place in this same place (its landmarks, buildings and landscape), seen from different angles and at the moments, times and weather the lyrics suggest. Name the place's features in every prompt."
            case .building: w.source = "SOURCE PICTURE (chosen by the author) shows THE BUILDING of this video: \(note). This same building, true to life, appears in EVERY picture, seen from different viewpoints and distances and at the moments, times and weather the lyrics suggest. Name the building in every prompt."
            case .subject: w.source = "SOURCE PICTURE (chosen by the author) shows THE SUBJECT of this video: \(note). This same subject, with exactly the same look, appears in EVERY picture, in the places and moments the lyrics suggest (different places are fine). Name the subject in every prompt."
            }
        }
        return w
    }

    /// Does this picture idea show what the picture to base it on shows (its place, building or subject)? A tiny language-model question
    /// (a hundredth of a cent); when unsure or offline the answer is yes (the old behaviour).
    public static func ideaUsesSource(idea: String, note: String, focus: NextFocus, config: Config = .load()) async -> (uses: Bool, cost: Double) {
        let what = focus == .subject ? "subject" : (focus == .building ? "building" : "place")
        let q = "A reference photo shows this \(what): \(note)\nA picture is to be drawn of: \(idea)\nDoes the picture show that same \(what) (so the photo should guide it)? Answer only yes or no."
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!); req.httpMethod = "POST"; req.timeoutInterval = 30
        req.setValue("Bearer \(config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONSerialization.data(withJSONObject: ["model": "meta/muse-ember-1.1", "temperature": 0, "max_tokens": 5, "usage": ["include": true],
                                                                      "messages": [["role": "user", "content": q]]] as [String: Any]) else { return (true, 0) }
        req.httpBody = body
        guard let (d, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ch = (j["choices"] as? [[String: Any]])?.first,
              let msg = (ch["message"] as? [String: Any])?["content"] as? String else { return (true, 0) }
        return (!msg.lowercased().hasPrefix("no"), ((j["usage"] as? [String: Any])?["cost"] as? NSNumber)?.doubleValue ?? 0)
    }

    /// Reads the source picture: one sentence about its place, its main building or its main subject (whichever every picture keeps). Returns it and the cost.
    public static func describeSource(_ file: URL, focus: NextFocus, config: Config = .load()) async throws -> (text: String, cost: Double) {
        guard let img = loadImage(file, maxPixel: 768), let jpeg = PictureFit.jpegData(img, quality: 0.8) else { throw MVError("The source picture couldn't be read.") }
        let what: String
        switch focus {
        case .place: what = "the PLACE it shows (the kind of place, landscape, landmarks, buildings, water, vegetation, era, season)"
        case .building: what = "the main BUILDING or structure it shows (what it is, its shape, materials, towers, windows, roof, distinctive features, its surroundings)"
        case .subject: what = "the main SUBJECT it shows (the person, animal or object: what it is, its colours, markings, clothing or distinctive features)"
        }
        let text = """
        First say what the photo is mainly of: "place" (a landscape, street, town or scene), "building" (one main building or structure filling much of the photo) or "subject" (one person, animal or thing that fills a good part of the photo; a small statue, sign or car in a street scene does NOT make it a subject).
        Then describe \(what) in one sentence of 15–35 words, for an illustrator who will draw it again in many pictures. Only what is visible, no art style, no lighting, no camera words.
        Reply with ONLY JSON: {"mainly":"place","sentence":"..."}
        """
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!); req.httpMethod = "POST"; req.timeoutInterval = 60
        req.setValue("Bearer \(config.openRouterKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization"); req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content: [[String: Any]] = [["type": "text", "text": text], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]]]
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": "meta/muse-ember-1.1", "temperature": 0.2, "response_format": ["type": "json_object"], "usage": ["include": true], "messages": [["role": "user", "content": content]]] as [String: Any])
        var got: (r: (mainly: NextFocus, sentence: String), j: [String: Any])? = nil
        for _ in 0..<2 where got == nil {                    // one more try when the answer can't be read
            let (d, resp) = try await OpenRouterRetry.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ch = (j["choices"] as? [[String: Any]])?.first,
               let msg = (ch["message"] as? [String: Any])?["content"] as? String, let r = readSourceReply(msg) { got = (r, j) }
        }
        guard let (r, j) = got else { throw MVError("The source picture couldn't be read. Try again.") }
        // a street or landscape photo has no "subject" to keep (a small statue on the pavement must never become the star of every picture)
        if focus == .subject && r.mainly != .subject {
            throw MVError("This picture is mainly of a \(r.mainly == .building ? "building" : "place"), with no clear subject (a person, animal or thing it is plainly of), so nothing was changed. Choose “\(r.mainly.name)”, or a picture of the subject itself.")
        }
        if focus == .building && r.mainly == .place {
            throw MVError("This picture is mainly of a place, with no one main building, so nothing was changed. Choose “The place”, or a picture of the building itself.")
        }
        return (r.sentence, ((j["usage"] as? [String: Any])?["cost"] as? NSNumber)?.doubleValue ?? 0)
    }
    /// Reads the photo description's answer: what the photo is mainly of, and the sentence.
    static func readSourceReply(_ msg: String) -> (mainly: NextFocus, sentence: String)? {
        guard let a = msg.firstIndex(of: "{"), let b = msg.lastIndex(of: "}"), let data = String(msg[a...b]).data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sentence = (o["sentence"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"“”")), sentence.count > 10 else { return nil }
        return (NextFocus(rawValue: (o["mainly"] as? String ?? "").lowercased()) ?? .place, sentence)
    }

    /// Regenerates the style and every prompt from the (possibly edited) song description. Pictures already loaded are kept.
    /// `keepWritten`: ideas you wrote yourself stay as they are.
    public static func regeneratePrompts(plan: inout Plan, keepStyle: Bool = false, keepWritten: Bool = false, config: Config = .load(), progress: ProgressHandler? = nil) async throws {
        progress?("Connecting to AI engine", 0.05)
        let omlx = OMLX(config: config); try await omlx.ensureReady()
        progress?("Writing image prompts for \(plan.sections.count + 1) sections", 0.20)
        let w = try await ideaWriter(plan, omlx).write(sections: [plan.intro] + plan.sections, lines: plan.lines, title: plan.title, subject: plan.description, preferredStyle: keepStyle ? plan.style : "", setting: plan.setting) { p, f in
            progress?(p, 0.25 + 0.70 * f)
        }
        if !keepStyle || plan.style.isEmpty { plan.style = w.style }
        if let p = w.prompts[-1], !(keepWritten && plan.intro.promptManual) { plan.intro.prompt = p; plan.intro.focal = w.focal[-1] ?? []; plan.intro.promptManual = false; plan.intro.logicNote = nil }
        for i in plan.sections.indices where !(keepWritten && plan.sections[i].promptManual) {
            if let p = w.prompts[plan.sections[i].id] { plan.sections[i].prompt = p; plan.sections[i].focal = w.focal[plan.sections[i].id] ?? [] }
            plan.sections[i].promptManual = false; plan.sections[i].logicNote = nil
        }
        progress?("Checking that the story flows from picture to picture", 0.96)
        await logicPass(plan: &plan, omlx: omlx)
        await fillFocal(plan: &plan, omlx: omlx)
        progress?("Done", 1.0)
    }

    /// True when the song starts with music that has no picture of its own (older projects): the first words begin ≥ 3 s after the title card ends.
    public static func needsInstrumentalIntro(_ plan: Plan) -> Bool {
        guard plan.audioOffset == 0, let first = plan.lines.first?.start, first >= 3.3, let sec = plan.sections.first, !sec.lineIDs.isEmpty else { return false }
        return first - plan.introDuration >= 3.0
    }

    /// Adds a section (and its own unique prompt) for the music before the first words. Existing pictures stay with their sections.
    public static func addInstrumentalIntro(plan: inout Plan, config: Config = .load(), progress: ProgressHandler? = nil) async throws {
        guard needsInstrumentalIntro(plan), let first = plan.lines.first?.start else { return }
        progress?("Connecting to AI engine", 0.1)
        let omlx = OMLX(config: config); try await omlx.ensureReady()
        var intro = PhotoSection(id: 0, start: 0, end: first, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 0xA11CE)
        plan.sections[0].start = first
        for i in plan.sections.indices { plan.sections[i].id += 1; if let r = plan.sections[i].repeatOf { plan.sections[i].repeatOf = r + 1 } }
        progress?("Writing a picture idea for the music before the words", 0.4)
        let others = [plan.intro.prompt] + plan.sections.map(\.prompt)
        intro.prompt = try await ideaWriter(plan, omlx).rewriteDistinct(section: intro, lines: plan.lines, title: plan.title, subject: plan.description, style: plan.style, current: "", others: others, setting: plan.setting)
        plan.sections.insert(intro, at: 0)
        progress?("Done", 1.0)
    }

    public static func rewritePrompt(plan: inout Plan, section index: Int, config: Config = .load(), progress: ProgressHandler? = nil) async throws {
        progress?("Connecting to AI engine", 0.1)
        let omlx = OMLX(config: config); try await omlx.ensureReady()
        let s = index < 0 ? plan.intro : plan.sections[index]
        progress?("Writing a fresh take for \(index < 0 ? "Title card" : "Section \(index + 1)")", 0.35)
        let others = ([plan.intro.prompt] + plan.sections.map(\.prompt)).filter { $0 != s.prompt }
        let prev = index <= 0 ? (index < 0 ? "" : plan.intro.prompt) : plan.sections[index - 1].prompt
        let next = index + 1 < plan.sections.count ? plan.sections[index + 1].prompt : ""
        let p = try await ideaWriter(plan, omlx).rewriteDistinct(section: s, lines: plan.lines, title: plan.title, subject: plan.description, style: plan.style, current: s.prompt, others: others, salt: index + 2, setting: plan.setting, previous: prev, next: next)
        if index < 0 { plan.intro.prompt = p; plan.intro.promptManual = false; plan.intro.logicNote = nil } else { plan.sections[index].prompt = p; plan.sections[index].promptManual = false; plan.sections[index].logicNote = nil }
        if index < 0 { plan.intro.focal = [] } else { plan.sections[index].focal = [] }
        progress?("Checking that it follows the story", 0.8)
        await logicPass(plan: &plan, omlx: omlx, only: [s.id])
        await fillFocal(plan: &plan, omlx: omlx)
        progress?("Done", 1.0)
    }

    // MARK: Step 2 — load your pictures

    public static let videoExtensions = ["mp4", "mov", "m4v"]

    /// Loads a video clip into a section. The clip is copied into the project; a still frame from it serves as the thumbnail and poster.
    /// While the section is on screen the clip plays (looping if it is shorter than the section); the song's own sound is kept, the clip's sound is not used.
    static func attachVideo(_ url: URL, section index: Int, plan: inout Plan, work: URL) throws -> String? {
        guard index == -1 || plan.sections.indices.contains(index) else { throw MVError("Choose an existing picture section first.") }
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { throw MVError("“\(url.lastPathComponent)” isn't a video I can read. Try an MP4 or MOV file.") }
        let size = track.naturalSize.applying(track.preferredTransform)
        let w = Int(abs(size.width)), h = Int(abs(size.height))
        let secs = CMTimeGetSeconds(asset.duration)
        guard secs.isFinite, secs > 0 else { throw MVError("This video has no readable duration.") }
        let n = index + 1, stamp = Int(Date().timeIntervalSince1970 * 1000)
        let vid = "full/section_\(n)_\(stamp).\(url.pathExtension.lowercased())", poster = "full/section_\(n)_\(stamp).jpg", thumb = "thumbs/section_\(n)_\(stamp).jpg"
        let gen = AVAssetImageGenerator(asset: asset); gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: 1920, height: 1920)
        let at = CMTime(seconds: min(0.5, max(0, secs / 2)), preferredTimescale: 600)
        guard let frame = try? gen.copyCGImage(at: at, actualTime: nil) else { throw MVError("Couldn't read a picture from “\(url.lastPathComponent)”.") }
        func writeJPEG(_ img: CGImage, _ rel: String, _ q: Double) {
            if let d = CGImageDestinationCreateWithURL(work.appendingPathComponent(rel) as CFURL, "public.jpeg" as CFString, 1, nil) {
                CGImageDestinationAddImage(d, img, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary); CGImageDestinationFinalize(d) }
        }
        try? FileManager.default.createDirectory(at: work.appendingPathComponent("full"), withIntermediateDirectories: true)
        let dst = work.appendingPathComponent(vid); try? FileManager.default.removeItem(at: dst)
        try FileManager.default.copyItem(at: url, to: dst)
        writeJPEG(frame, poster, 0.92); writeJPEG(frame, thumb, 0.8)
        var c = ImageCandidate(id: "video:\(UUID().uuidString)", provider: "Video", thumbURL: "", fullURL: "", pageURL: "", width: w, height: h, credit: url.lastPathComponent, query: "", rank: 0)
        c.thumbFile = thumb; c.fullFile = poster; c.videoFile = vid; c.videoLength = secs
        c.libraryName = PictureLibrary.save(dst, title: plan.title)
        if index < 0 { plan.intro.candidates.append(c); plan.intro.selected = plan.intro.candidates.count - 1; plan.intro.mediaParts = nil; plan.intro.playbackOffset = 0; plan.intro.useClips = false } else { plan.sections[index].candidates.append(c); plan.sections[index].selected = plan.sections[index].candidates.count - 1; plan.sections[index].mediaParts = nil; plan.sections[index].playbackOffset = 0; plan.sections[index].useClips = false }
        cleanupUnreferencedImages(plan: plan, work: work)
        try? savePlan(plan, work)
        var notes: [String] = []
        if w > 0, h > 0, Double(w) / Double(h) < 1.5 { notes.append("isn't widescreen (\(w)×\(h)); the video will crop it to 16:9") }
        if secs > 0, let s = (index < 0 ? plan.intro : plan.sections[index]) as PhotoSection?, secs + 0.5 < s.duration, index >= 0 { notes.append("is only \(Int(secs)) s long, so it will repeat to fill the \(Int(s.duration)) s part") }
        return notes.isEmpty ? nil : "“\(url.lastPathComponent)” " + notes.joined(separator: " and ") + "."
    }

    /// Deletes orphaned `section_*` files (pictures, thumbnails, clips, last frames) no longer referenced by any section in `plan`.
    /// Files made in the last ten minutes are never touched: another task may be making them right now with its own copy of the plan.
    public static func cleanupUnreferencedImages(plan: Plan, work: URL, minAge: TimeInterval = 600) {
        let allSecs = TimelineEditor.allMediaSections([plan.intro] + plan.sections)
        let history = Set((try? Data(contentsOf: work.appendingPathComponent("history_media.json"))).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
        let usedClips = Set(allSecs.flatMap { $0.clips + $0.retainedClips }.flatMap { [$0.file, $0.lastFrame] }).union(history)
        let usedFull = Set(allSecs.flatMap(\.candidates).flatMap { [$0.fullFile, $0.videoFile].compactMap { $0 } }).union(history)
        let usedThumb = Set(allSecs.flatMap(\.candidates).compactMap(\.thumbFile)).union(history)
        let fm = FileManager.default
        // a smooth loop goes with its clip: removed once the clip is no longer used anywhere
        let clipsDir = work.appendingPathComponent("clips")
        for f in (try? fm.contentsOfDirectory(at: clipsDir, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("flow-section_") {
            let stem = String(f.deletingPathExtension().lastPathComponent.dropFirst(5))
            let used = usedClips.union(usedFull).contains { name in let b = ((name as NSString).lastPathComponent as NSString).deletingPathExtension; return !b.isEmpty && (stem == b || stem.hasPrefix(b + "_")) }
            if !used, Date().timeIntervalSince((try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date ?? .distantPast) > minAge { try? fm.removeItem(at: f) }
        }
        for (sub, used) in [("full", usedFull), ("thumbs", usedThumb), ("clips", usedClips), ("frames", usedClips)] {
            let dir = work.appendingPathComponent(sub)
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for f in files where f.lastPathComponent.hasPrefix("section_") {
                let rel = "\(sub)/\(f.lastPathComponent)"
                let made = (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date ?? .distantPast
                if !used.contains(rel), Date().timeIntervalSince(made) > minAge { try? fm.removeItem(at: f) }
            }
        }
    }

    /// Loads a picture into a section (−1 = title card). Copies it into the work folder, makes a thumbnail and finds its focal point for the Ken Burns move.
    @discardableResult
    public static func attach(imageAt url: URL, section index: Int, plan: inout Plan, work: URL, persist: Bool = true) throws -> String? {
        guard index == -1 || plan.sections.indices.contains(index) else { throw MVError("Choose an existing picture section first.") }
        if videoExtensions.contains(url.pathExtension.lowercased()) { return try attachVideo(url, section: index, plan: &plan, work: work) }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { throw MVError("“\(url.lastPathComponent)” isn't an image I can read.") }
        let n = index + 1
        let ext = url.pathExtension.lowercased().isEmpty ? "png" : url.pathExtension.lowercased()
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let full = "full/section_\(n)_\(stamp).\(ext)", thumb = "thumbs/section_\(n)_\(stamp).jpg"
        let dst = work.appendingPathComponent(full)
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.copyItem(at: url, to: dst)
        guard let t = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary),
              let dest = CGImageDestinationCreateWithURL(work.appendingPathComponent(thumb) as CFURL, "public.jpeg" as CFString, 1, nil) else { throw MVError("Couldn't make a thumbnail of “\(url.lastPathComponent)”.") }
        CGImageDestinationAddImage(dest, t, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary); CGImageDestinationFinalize(dest)
        var c = ImageCandidate(id: "manual:\(UUID().uuidString)", provider: "Manual", thumbURL: "", fullURL: "", pageURL: "", width: w, height: h, credit: url.lastPathComponent, query: "", rank: 0)
        c.thumbFile = thumb; c.fullFile = full
        c.libraryName = PictureLibrary.save(dst, title: plan.title)
        if let a = ImageScorer.analyze(fileURL: work.appendingPathComponent(thumb)) { c.focusX = Double(a.focus.x); c.focusY = Double(a.focus.y) }
        if index < 0 { plan.intro.candidates.append(c); plan.intro.selected = plan.intro.candidates.count - 1; plan.intro.mediaParts = nil; plan.intro.playbackOffset = 0; plan.intro.useClips = false } else { plan.sections[index].candidates.append(c); plan.sections[index].selected = plan.sections[index].candidates.count - 1; plan.sections[index].mediaParts = nil; plan.sections[index].playbackOffset = 0; plan.sections[index].useClips = false }
        if persist { cleanupUnreferencedImages(plan: plan, work: work); try savePlan(plan, work) }
        let aspect = Double(w) / Double(h)
        if aspect < 1.5 { return "“\(url.lastPathComponent)” isn't widescreen (\(w)×\(h)); the video will crop it to 16:9." }
        if w < 1200 { return "“\(url.lastPathComponent)” is only \(w) px wide; it may look soft at 1080p." }
        return nil
    }

    public static func removeImage(section index: Int, plan: inout Plan, work: URL) {
        if index < 0 { plan.intro.selected = -1 } else if plan.sections.indices.contains(index) { plan.sections[index].selected = -1 }
        cleanupUnreferencedImages(plan: plan, work: work)
        try? savePlan(plan, work)
    }

    /// Loads every image in a folder whose file name starts with a section number (00 / intro = title card, 01 = first section, …).
    public static func attachFolder(_ folder: URL, plan: inout Plan, work: URL, progress: ProgressHandler? = nil) -> (loaded: [Int], warnings: [String]) {
        let allFiles = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        let files = allFiles.filter { ["png", "jpg", "jpeg", "webp", "heic", "tiff", "mp4", "mov", "m4v"].contains($0.pathExtension.lowercased()) }
        var loaded: [Int] = []; var warnings: [String] = []
        for (k, f) in files.enumerated() {
            progress?("Loading & analyzing \(f.lastPathComponent) (\(k + 1) of \(files.count))", Double(k) / Double(max(1, files.count)))
            let name = f.deletingPathExtension().lastPathComponent.lowercased()
            let digits = name.prefix(while: { $0.isNumber })
            let idx: Int
            if name.hasPrefix("intro") || name.hasPrefix("title") { idx = -1 }
            else if let n = Int(digits) { idx = n - 1 }                // "01" → first section, "00" → title card (−1)
            else { warnings.append("Skipped “\(f.lastPathComponent)” (name should start with a section number)."); continue }
            guard idx >= -1 && idx < plan.sections.count else { warnings.append("Skipped “\(f.lastPathComponent)” (no section \(idx + 1))."); continue }
            do { if let w = try attach(imageAt: f, section: idx, plan: &plan, work: work) { warnings.append(w) }; loaded.append(idx) }
            catch { warnings.append(error.localizedDescription) }
        }
        progress?("Done", 1.0)
        return (loaded, warnings)
    }

    /// Section indices (−1 = title card) that still have no picture.
    public static func missing(_ plan: Plan) -> [Int] {
        var m: [Int] = []
        if plan.showTitleCard, plan.intro.selectedCandidate?.fullFile == nil { m.append(-1) }
        for (i, s) in plan.sections.enumerated() where s.selectedCandidate?.fullFile == nil { m.append(i) }
        return m
    }

    /// The style guide picture (the title card unless you chose another) as a small JPEG, or nil when this IS the guide or it has no picture yet.
    public static func styleGuideJPEG(plan: Plan, for index: Int, work: URL, skippingPrevious: Bool = false) -> Data? {
        let g = plan.styleGuideSection ?? -1
        guard g != index, !(skippingPrevious && g == index - 1) else { return nil }
        let sec = g < 0 ? plan.intro : (plan.sections.indices.contains(g) ? plan.sections[g] : nil)
        guard let file = sec?.selectedCandidate?.fullFile, let img = loadImage(work.appendingPathComponent(file), maxPixel: 1024) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// The file of the picture before this one (the title card for the first section), if it has one.
    public static func previousPictureFile(plan: Plan, for index: Int) -> String? {
        guard index >= 0 else { return nil }
        return (index == 0 ? plan.intro : plan.sections[index - 1]).selectedCandidate?.fullFile
    }

    /// Named camera views. A named view works far better than "a different angle"; the one used is never the one the neighbouring pictures used.
    static let cameraViews: [(key: String, text: String)] = [
        ("low", "a low angle from ground level, looking up at the scene"),
        ("aerial", "an aerial view from high above, looking down on the scene"),
        ("wide", "a wide establishing view from far away, the subjects small in the frame"),
        ("framed", "seen through a foreground frame such as a doorway, a window or branches"),
        ("behind", "over the shoulder of a person in the foreground, looking at the scene"),
        ("profile", "a side-on view, with the subjects crossing the frame from one side to the other"),
        ("medium", "a medium shot, close to the subjects, from a different side than before")]
    /// The camera view for a picture drawn after `prev`: the idea's own shot type when it names one, otherwise a random named view that differs from the pictures on either side and from this picture's last try.
    static func chooseCameraView(plan: Plan, for index: Int) -> (key: String, text: String?) {
        let sec = index < 0 ? plan.intro : plan.sections[index]
        let ideaKey = PromptWriter.shotType(sec.prompt)
        if ideaKey != "other" { return (ideaKey, nil) }
        let prev = index == 0 ? plan.intro : (index > 0 ? plan.sections[index - 1] : nil)
        let next = index >= 0 && index + 1 < plan.sections.count ? plan.sections[index + 1] : nil
        let avoid = Set([prev?.selectedCandidate?.cameraView, next?.selectedCandidate?.cameraView, sec.selectedCandidate?.cameraView].compactMap { $0 })
        let pool = cameraViews.filter { !avoid.contains($0.key) }
        let pick = (pool.isEmpty ? cameraViews : pool).randomElement()!
        return (pick.key, pick.text)
    }

    /// The picture before this one (the title card for the first section), as a small JPEG, or nil when there is none yet.
    public static func previousPictureJPEG(plan: Plan, for index: Int, work: URL) -> Data? {
        guard index >= 0 else { return nil }
        guard let file = previousPictureFile(plan: plan, for: index), let img = loadImage(work.appendingPathComponent(file), maxPixel: 1024) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Generates a 16:9 Medium image for `section` (−1 = title card) via OpenRouter (`openai/gpt-image-2.5-sunburst`),
    /// attaches it to the project, and records the cost in `plan.totalGenerationCostUSD` (saved to `project.mvproj`).
    @discardableResult
    public static func generateSectionImage(section index: Int, plan: inout Plan, work: URL, config: Config = .load()) async throws -> OpenRouter.GeneratedImage {
        let taskBase = plan
        var prompt = fullPrompt(plan, section: index)
        let est = plan.lastImageCostUSD ?? OpenRouter.defaultEstimatedCostPerImage
        // References: the picture this one starts from (the fixed source image, or else the picture before it), the subject photo, and the style guide.
        var fromSource = plan.source.flatMap { f -> Data? in loadImage(work.appendingPathComponent(f), maxPixel: 1024).flatMap { PictureFit.jpegData($0, quality: 0.85) } }
        // only when this picture's idea is about what that picture shows; an idea about something else is drawn from its own words
        var skipPrevious = false
        if fromSource != nil {
            let sec = index < 0 ? plan.intro : plan.sections[index]
            var uses = sec.usesSourceFor == sec.prompt ? sec.usesSource : nil
            if uses == nil, let note = plan.sourceNote, !note.isEmpty {
                let r = await ideaUsesSource(idea: sec.prompt, note: note, focus: plan.sourceNoteFocus ?? .place, config: config)
                uses = r.uses; plan.totalGenerationCostUSD += r.cost
                if index < 0 { plan.intro.usesSource = r.uses; plan.intro.usesSourceFor = sec.prompt } else { plan.sections[index].usesSource = r.uses; plan.sections[index].usesSourceFor = sec.prompt }
            }
            if uses == false { fromSource = nil; skipPrevious = true }
        }
        let castRef = plan.castSheet.flatMap { f -> Data? in loadImage(work.appendingPathComponent(f), maxPixel: 1024).flatMap { PictureFit.jpegData($0, quality: 0.85) } }
        let base = fromSource ?? (skipPrevious ? nil : previousPictureJPEG(plan: plan, for: index, work: work))
        let guide = styleGuideJPEG(plan: plan, for: index, work: work, skippingPrevious: base != nil)
        let refs = [base, castRef, guide].compactMap { $0 }
        let view = base != nil && plan.shot == .any ? chooseCameraView(plan: plan, for: index) : nil      // a chosen type of shot replaces the varied views
        if let t = view?.text { prompt += " Camera for this picture: \(t)." }
        prompt += LoopVideo.conditions(weather: plan.weather, time: plan.timeOfDay, shot: plan.shot)
        let focus = NextFocus.resolve(plan.nextFocus, reference: plan.source.map { work.appendingPathComponent($0) })
        var roles: [String] = []
        if base != nil {
            if fromSource != nil { roles.append(SubjectPicture.referenceRole(focus) + "; show it in the scene described above") }
            else {
                switch focus {
                case .place: roles.append("the previous picture of the same video: keep the same world (location, landmarks, people, objects, art style) but show it from a DRAMATICALLY DIFFERENT camera perspective (a different angle, distance and framing, not a copy of that composition)")
                case .building: roles.append("the previous picture of the same video: keep the SAME main building exactly as it is (its true architecture) and the art style, seen from another natural viewpoint")
                case .subject: roles.append("the previous picture of the same video: keep the SAME main subject (exactly the same look) and the art style, but put it in the place described above, seen from another angle, in another pose; do not reuse that picture's background or composition")
                }
            }
        }
        if castRef != nil { roles.append("the cast sheet of this video: draw every recurring person, animal and object exactly as they look on it (the same faces, hair, clothing, colours and shapes); do not redesign them; do not copy the sheet's layout or plain background") }
        if guide != nil { roles.append("only sets the overall art style (technique, brushwork, rendering); do not copy its subject or composition") }
        if !roles.isEmpty {
            prompt += roles.count == 1 ? " The attached reference picture is \(roles[0]). Show what is described above."
                                       : " \(roles.count) reference pictures are attached, in this order: " + roles.enumerated().map { "(\($0.offset + 1)) \($0.element)" }.joined(separator: "; ") + ". Show what is described above."
        }
        let gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, fallbackCostEstimate: est, referenceJPEGs: refs,
                                                     scene: (index < 0 ? plan.intro : plan.sections[index]).prompt, quality: plan.pictureQuality, rule: plan.brightness.words)
        let tmpName = String(format: "%02d_sunburst.%@", index + 1, gen.fileExtension)
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("mv_\(UUID().uuidString)_\(tmpName)")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        try gen.data.write(to: tmpURL)
        // 4× sharper on this Mac (free, Apple's super resolution) when it can; otherwise the picture as drawn
        let sharp = FileManager.default.temporaryDirectory.appendingPathComponent("mv_\(UUID().uuidString)_sharp.jpg")
        defer { try? FileManager.default.removeItem(at: sharp) }
        let enlarged = await SuperRes.enlarge(tmpURL, to: sharp)
        _ = try attach(imageAt: enlarged ? sharp : tmpURL, section: index, plan: &plan, work: work, persist: false)
        if index < 0 { plan.intro.candidates[plan.intro.selected].enlarged = enlarged } else { plan.sections[index].candidates[plan.sections[index].selected].enlarged = enlarged }
        // the automatic picture check (about a tenth of a cent): a fault gets a note and a one-click fix
        let drawn = index < 0 ? plan.intro : plan.sections[index]
        if let file = drawn.selectedCandidate?.fullFile,
           let r = await PictureCheck.check(work.appendingPathComponent(file), idea: drawn.prompt, focal: drawn.focal, cast: plan.cast, config: config) {
            func note(_ x: inout PhotoSection) { guard x.candidates.indices.contains(x.selected) else { return }; x.candidates[x.selected].checkNote = r.problem; x.candidates[x.selected].checkFix = r.fix }
            if index < 0 { note(&plan.intro) } else { note(&plan.sections[index]) }
            plan.totalGenerationCostUSD += r.cost
        }
        // drawn from the reference picture: is it too close to it (a near copy)? Only a warning.
        if let s = plan.source, fromSource != nil, let file = (index < 0 ? plan.intro : plan.sections[index]).selectedCandidate?.fullFile,
           let d = SubjectPicture.distance(work.appendingPathComponent(s), work.appendingPathComponent(file)) {
            let limit = Double(SubjectPicture.tooClose(focus))
            if index < 0 { if plan.intro.candidates.indices.contains(plan.intro.selected) { plan.intro.candidates[plan.intro.selected].subjectDistance = Double(d); plan.intro.candidates[plan.intro.selected].subjectLimit = limit } }
            else if plan.sections[index].candidates.indices.contains(plan.sections[index].selected) { plan.sections[index].candidates[plan.sections[index].selected].subjectDistance = Double(d); plan.sections[index].candidates[plan.sections[index].selected].subjectLimit = limit }
        }
        // where are the two focal points in the finished picture? The automatic camera travels from the first to the second.
        let secNow = index < 0 ? plan.intro : plan.sections[index]
        if let file = secNow.selectedCandidate?.fullFile, let loc = await locateFocalPoints(file: work.appendingPathComponent(file), names: secNow.focal, config: config) {
            func apply(_ s: inout PhotoSection) {
                guard s.candidates.indices.contains(s.selected) else { return }
                s.candidates[s.selected].focalAX = Double(loc.points[0].x); s.candidates[s.selected].focalAY = Double(loc.points[0].y)
                s.candidates[s.selected].focalBX = Double(loc.points[1].x); s.candidates[s.selected].focalBY = Double(loc.points[1].y)
                s.candidates[s.selected].focalNames = secNow.focal.count >= 2 ? secNow.focal : loc.names
            }
            if index < 0 { apply(&plan.intro) } else { apply(&plan.sections[index]) }
            plan.totalGenerationCostUSD += loc.cost
        }

        let label = "seedream-5-5 (\(OpenRouter.formatUSD(gen.costUSD)))"
        if index < 0 {
            if !plan.intro.candidates.isEmpty {
                plan.intro.candidates[plan.intro.selected].provider = "OpenRouter"
                plan.intro.candidates[plan.intro.selected].credit = label
            }
        } else if plan.sections.indices.contains(index), !plan.sections[index].candidates.isEmpty {
            plan.sections[index].candidates[plan.sections[index].selected].provider = "OpenRouter"
            plan.sections[index].candidates[plan.sections[index].selected].credit = label
        }

        // does it repeat the framing of the picture before it? (free check; only a warning is shown, nothing is redrawn)
        if let prevFile = previousPictureFile(plan: plan, for: index) {
            let secNow = index < 0 ? plan.intro : plan.sections[index]
            if let file = secNow.selectedCandidate?.fullFile, let a = loadImage(work.appendingPathComponent(prevFile), maxPixel: 256), let b = loadImage(work.appendingPathComponent(file), maxPixel: 256) {
                let s = FramingCheck.score(a, b)
                func apply(_ x: inout PhotoSection) {
                    guard x.candidates.indices.contains(x.selected) else { return }
                    x.candidates[x.selected].framingLuma = s.luma; x.candidates[x.selected].framingEdge = s.edge
                    x.candidates[x.selected].framingAgainst = prevFile; x.candidates[x.selected].cameraView = view?.key
                }
                if index < 0 { apply(&plan.intro) } else { apply(&plan.sections[index]) }
            }
        }
        plan.totalGenerationCostUSD += gen.costUSD
        plan.imagesGeneratedCount += 1
        plan.lastImageCostUSD = gen.costUSD
        try saveMediaResult(plan, startedFrom: taskBase, section: index, work: work, artwork: true)
        return gen
    }

    /// "Fix it": redraws the picture with only the one change the picture check suggested (the picture itself is the reference).
    /// It becomes a new choice for that part, so the old one can still be picked.
    @discardableResult
    public static func fixSectionImage(section index: Int, plan: inout Plan, work: URL, config: Config = .load()) async throws -> OpenRouter.GeneratedImage {
        let s = index < 0 ? plan.intro : plan.sections[index]
        guard let fix = s.selectedCandidate?.checkFix else { throw MVError("There is nothing to fix in this picture.") }
        return try await redrawFromPicture(section: index, plan: &plan, work: work, prompt: PictureCheck.fixPrompt(fix), quality: plan.pictureQuality, useEditor: true, label: "Fixed: \(fix)", config: config)
    }

    /// The prompt for "Make highest quality": the same picture, redrawn at the best quality with finer detail and sharper edges.
    public static func highestQualityPrompt(idea: String, style: String) -> String {
        "Redraw the attached picture at the highest possible quality. Keep EXACTLY the same picture: the same composition and framing, the same people, animals and objects in the same places and poses, the same faces and clothing, the same colours, light and art style. Only make it better: much finer detail, crisp clean edges, sharp textures, refined faces and hands, no blur, no noise, no smudges. The picture shows: \(idea)\(StylePreset.styleClause(style)) Widescreen 16:9, no text, no lettering, no watermark."
    }
    /// "Make highest quality": redraws the picture at xhigh quality from itself (more detail and sharpness, the same picture), then the free 4× sharpening.
    /// It becomes a new choice for that part; the earlier one stays.
    @discardableResult
    public static func highestQualitySectionImage(section index: Int, plan: inout Plan, work: URL, config: Config = .load()) async throws -> OpenRouter.GeneratedImage {
        let s = index < 0 ? plan.intro : plan.sections[index]
        return try await redrawFromPicture(section: index, plan: &plan, work: work, prompt: highestQualityPrompt(idea: s.prompt, style: plan.style), quality: .high, enhance: true, label: "Highest quality", config: config)
    }

    /// Redraws a part's picture with the picture itself attached as the guide; the camera move and focal points carry over.
    static func redrawFromPicture(section index: Int, plan: inout Plan, work: URL, prompt: String, quality: PictureQuality, enhance: Bool = false, useEditor: Bool = false, label: String, config: Config) async throws -> OpenRouter.GeneratedImage {
        let taskBase = plan
        let s = index < 0 ? plan.intro : plan.sections[index]
        guard let c = s.selectedCandidate, c.videoFile == nil, let file = c.fullFile,
              let img = loadImage(work.appendingPathComponent(file), maxPixel: 1536), let jpeg = PictureFit.jpegData(img, quality: 0.92) else { throw MVError("This part has no picture to redraw.") }
        let gen: OpenRouter.GeneratedImage
        if useEditor {
            gen = try await OpenRouter.editImage(prompt: prompt, referenceJPEG: jpeg, apiKey: config.openRouterKey)
        } else {
            gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, fallbackCostEstimate: enhance ? PictureQuality.enhanceEstimate : quality.estimate,
                                                     referenceJPEGs: [jpeg], quality: quality, enhance: enhance)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mv_\(UUID().uuidString)_fix.\(gen.fileExtension)")
        let sharp = FileManager.default.temporaryDirectory.appendingPathComponent("mv_\(UUID().uuidString)_sharp.jpg")
        defer { try? FileManager.default.removeItem(at: tmp); try? FileManager.default.removeItem(at: sharp) }
        try gen.data.write(to: tmp)
        let enlarged = await SuperRes.enlarge(tmp, to: sharp)
        _ = try attach(imageAt: enlarged ? sharp : tmp, section: index, plan: &plan, work: work, persist: false)
        func carry(_ x: inout PhotoSection) {           // the camera and focal points stay as they were
            guard x.candidates.indices.contains(x.selected) else { return }
            var n = x.candidates[x.selected]
            n.focalAX = c.focalAX; n.focalAY = c.focalAY; n.focalBX = c.focalBX; n.focalBY = c.focalBY; n.focalNames = c.focalNames
            n.camStartX = c.camStartX; n.camStartY = c.camStartY; n.camEndX = c.camEndX; n.camEndY = c.camEndY; n.camZoom = c.camZoom; n.cameraShot = c.cameraShot
            n.enlarged = enlarged
            n.provider = "OpenRouter"; n.credit = "\(label) (\(OpenRouter.formatUSD(gen.costUSD)))"
            x.candidates[x.selected] = n
        }
        if index < 0 { carry(&plan.intro) } else { carry(&plan.sections[index]) }
        // the redrawn picture is checked like any new one (a fix can bring a new fault)
        let now = index < 0 ? plan.intro : plan.sections[index]
        if let f = now.selectedCandidate?.fullFile, let r = await PictureCheck.check(work.appendingPathComponent(f), idea: now.prompt, focal: now.focal, cast: plan.cast, config: config) {
            func note(_ x: inout PhotoSection) { guard x.candidates.indices.contains(x.selected) else { return }; x.candidates[x.selected].checkNote = r.problem; x.candidates[x.selected].checkFix = r.fix }
            if index < 0 { note(&plan.intro) } else { note(&plan.sections[index]) }
            plan.totalGenerationCostUSD += r.cost
        }
        plan.totalGenerationCostUSD += gen.costUSD; plan.imagesGeneratedCount += 1
        if !enhance { plan.lastImageCostUSD = gen.costUSD }        // an enhancement's price is not what a new picture costs
        try saveMediaResult(plan, startedFrom: taskBase, section: index, work: work, artwork: true)
        return gen
    }

    /// The cast sheet: one picture of the recurring people, animals and objects (made once from the director's plan); every picture is drawn to match it.
    @discardableResult
    public static func makeCastSheet(plan: inout Plan, work: URL, config: Config = .load()) async throws -> Double {
        let taskBase = plan
        let cast = plan.cast.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cast.isEmpty else { return 0 }
        let prompt = "A clean reference sheet (character and prop sheet) for an illustrator: each recurring person, animal and object of this video shown once, side by side, full figure, facing the viewer, on a plain light background, evenly and brightly lit, clearly separated. \(cast)\(StylePreset.styleClause(plan.style)) No text, no labels, no lettering, no watermark."
        let gen = try await OpenRouter.generateImage(prompt: prompt, apiKey: config.openRouterKey, quality: plan.pictureQuality)
        let name = "castsheet-\(Int(Date().timeIntervalSince1970)).\(gen.fileExtension)"
        try gen.data.write(to: work.appendingPathComponent(name))
        plan.castSheet = name; plan.totalGenerationCostUSD += gen.costUSD; plan.imagesGeneratedCount += 1
        try saveMediaResult(plan, startedFrom: taskBase, section: -1, work: work, artwork: false)
        return gen.costUSD
    }

    // MARK: YouTube Shorts

    /// Where finished videos go: the chosen output folder, or beside the project folder.
    public static func outputFolder(for work: URL, config: Config = .load()) -> URL {
        let d = config.outputFolder.isEmpty ? work.deletingLastPathComponent() : URL(fileURLWithPath: (config.outputFolder as NSString).expandingTildeInPath)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d
    }
    public static func videoURL(plan: Plan, work: URL, config: Config = .load()) -> URL {
        outputFolder(for: work, config: config).appendingPathComponent("\(plan.title.replacingOccurrences(of: "/", with: "-")).mp4")
    }

    /// Shorts are saved in the same folder as the main video, named "<Song title> – <clip name>.mp4" so several songs can share one folder.
    public static func shortsFolder(_ work: URL, config: Config = .load()) -> URL { outputFolder(for: work, config: config) }

    public static func shortURL(plan: Plan, work: URL, name: String, config: Config = .load()) -> URL {
        func clean(_ t: String) -> String { t.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }
        let title = clean(plan.title), n = clean(name)
        let file = n.lowercased().hasPrefix(title.lowercased()) ? n : "\(title) – \(n)"
        return shortsFolder(work, config: config).appendingPathComponent("\(file).mp4")
    }

    /// Automatically creates 4–7 ~30-second Shorts that break cleanly at stanza / section boundaries and vocal pauses between lyric lines.
    /// Shorts built from the parts the user divided by hand: whole parts are grouped to about `target` seconds, and a Short never cuts through a part
    /// unless that single part is far longer than a Short (then it is split at the pauses nearest the target length).
    static func shortsFromParts(plan: Plan, target: Double = 30.0) -> [ShortClip] {
        let L = plan.lines
        let starts = ([0] + plan.partStarts.filter { $0 > 0 && $0 < L.count }).sorted()
        var parts: [(Int, Int)] = []
        for (k, a) in starts.enumerated() { parts.append((a, (k + 1 < starts.count ? starts[k + 1] : L.count) - 1)) }
        func span(_ a: Int, _ b: Int) -> Double { L[b].end - L[a].start }
        var groups: [(Int, Int)] = []
        var cur: (Int, Int)? = nil
        for p in parts {
            guard let c = cur else { cur = p; continue }
            let now = span(c.0, c.1), joined = span(c.0, p.1)
            if now < target * 0.7 || (abs(joined - target) < abs(now - target) && joined <= target * 1.5) { cur = (c.0, p.1) } else { groups.append(c); cur = p }
        }
        if let c = cur { groups.append(c) }
        // a part that is much longer than a Short: split at the pauses nearest the ideal piece length
        var pieces: [(Int, Int)] = []
        for g in groups {
            let dur = span(g.0, g.1)
            if dur <= target * 1.6 || g.1 == g.0 { pieces.append(g); continue }
            let k = Int((dur / target).rounded()), ideal = dur / Double(max(2, k))
            var a = g.0
            for m in 1..<max(2, k) {
                let want = L[g.0].start + ideal * Double(m)
                var best = a, bestScore = Double.infinity
                for j in a..<g.1 { let s = abs(L[j].end - want) - min(2.0, max(0, L[j + 1].start - L[j].end)) * 1.5; if s < bestScore { bestScore = s; best = j } }
                pieces.append((a, best)); a = best + 1
            }
            pieces.append((a, g.1))
        }
        return pieces.enumerated().map { (idx, r) in
            let snippet = String(L[r.0].text.prefix(26)).trimmingCharacters(in: .whitespacesAndNewlines)
            var c = clip(plan: plan, lines: r.0, to: r.1, name: "Short \(idx + 1) — \(snippet)", lead: 1.8, tail: 2.0)
            c.end = min(c.end, c.start + ShortClip.maxDuration)
            c.styleSeed = UInt64(101 + idx * 37); c.loop = true
            return c
        }
    }

    public static func autoShorts(plan: Plan, targetSeconds: Double = 30.0, minCount: Int = 4, maxCount: Int = 7) -> [ShortClip] {
        if !plan.partStarts.isEmpty, plan.lines.count >= 2 { return shortsFromParts(plan: plan, target: targetSeconds) }
        let L = plan.lines
        let total = max(1.0, plan.songDuration)
        let maxPossible = max(1, Int(total / 14.0))
        let rawCount = Int((total / targetSeconds).rounded())
        let count = min(maxCount, max(min(minCount, maxPossible), rawCount))

        guard L.count >= count else {
            let step = min(targetSeconds, total / Double(max(1, count)))
            return (0..<count).map { i in
                let s = Double(i) * (total - step) / Double(max(1, count - 1))
                let e = min(total, s + step)
                var c = ShortClip(name: "Short \(i + 1) — \(plan.title)", start: s, end: e)
                c.styleSeed = UInt64(101 + i * 37)
                return c
            }
        }

        let sectionEnds = Set(plan.sections.compactMap { $0.lineIDs.last })
        func boundaryBonus(_ i: Int) -> Double {
            guard i >= 0 && i + 1 < L.count else { return 0 }
            let gap = max(0, L[i + 1].start - L[i].end)
            let sec = sectionEnds.contains(i) ? 2.2 : 0.0
            let punct = L[i].text.trimmingCharacters(in: .whitespacesAndNewlines).last.map { ".!?".contains($0) ? 0.6 : 0.0 } ?? 0.0
            return min(3.5, gap * 1.4) + sec + punct
        }

        // Partition lines 0..<L.count into `count` contiguous groups using DP to balance ~30s duration and natural stanza/breath breaks.
        let n = L.count
        let firstT = L.first?.start ?? 0
        let lastT = L.last?.end ?? total
        let idealSpan = min(targetSeconds, max(16.0, (lastT - firstT) / Double(count)))
        let negInf = -1e9
        var dp = Array(repeating: Array(repeating: negInf, count: n), count: count)
        var parent = Array(repeating: Array(repeating: 0, count: n), count: count)

        for i in 0..<n {
            let span = L[i].end - L[0].start
            let diff = (span - idealSpan) / 8.0
            dp[0][i] = -(diff * diff) * 1.5 + (i < n - 1 ? boundaryBonus(i) : 0)
        }
        if count > 1 {
            for k in 1..<count {
                for i in k..<n {
                    var bestScore = negInf
                    var bestPrev = k - 1
                    for prev in (k - 1)..<i {
                        let span = L[i].end - L[prev + 1].start
                        let diff = (span - idealSpan) / 8.0
                        let pen = -(diff * diff) * 1.5 - (span < 10.0 ? 6.0 : 0.0)
                        let bonus = (i < n - 1) ? boundaryBonus(i) : 0.0
                        let cand = dp[k - 1][prev] + pen + bonus
                        if cand > bestScore { bestScore = cand; bestPrev = prev }
                    }
                    dp[k][i] = bestScore
                    parent[k][i] = bestPrev
                }
            }
        }

        var ranges: [(Int, Int)] = []
        var curEnd = n - 1
        for k in stride(from: count - 1, through: 0, by: -1) {
            let startIdx = k == 0 ? 0 : parent[k][curEnd] + 1
            ranges.append((startIdx, curEnd))
            curEnd = parent[k][curEnd]
        }
        ranges.reverse()

        // Build each ~30s ShortClip from its line range, trimming to ~30s at the best internal stanza/pause break if a segment is longer than 34s.
        return ranges.enumerated().map { (idx, r) in
            var a = r.0, b = r.1
            if L[b].end - L[a].start > 34.0, b > a {
                var bestEnd = a
                var bestVal = negInf
                for j in a...b {
                    let dur = L[j].end - L[a].start
                    if dur > 35.0 && j > a { break }
                    let score = -abs(dur - targetSeconds) * 0.35 + boundaryBonus(j)
                    if score > bestVal { bestVal = score; bestEnd = j }
                }
                b = bestEnd
            }
            let snippet = String(L[a].text.prefix(26)).trimmingCharacters(in: .whitespacesAndNewlines)
            var c = clip(plan: plan, lines: a, to: b, name: "Short \(idx + 1) — \(snippet)", lead: 1.8, tail: 2.0)
            if c.duration > 35.0 {
                c.end = min(plan.songDuration, c.start + 32.0)
            }
            c.styleSeed = UInt64(101 + idx * 37)
            c.loop = true
            return c
        }
    }

    /// The whole song as Shorts: one clip if it fits in 3:00, otherwise the fewest equal-ish parts that each fit,
    /// with every cut placed in the biggest lyric gap near the ideal split point. Parts never loop; the last one fades out.
    public static func wholeSongClips(plan: Plan) -> [ShortClip] {
        let total = plan.songDuration, cap = ShortClip.maxDuration - 1.0
        let n = max(1, Int((total / cap).rounded(.up)))
        var cuts: [Double] = [0]
        if n > 1 {
            // Gaps between lines: midpoint of each gap, weighted by its length.
            let gaps: [(t: Double, len: Double)] = (0..<max(0, plan.lines.count - 1)).map { i in
                let a = plan.lines[i].end, b = plan.lines[i + 1].start; return ((a + b) / 2, max(0, b - a)) }
            for k in 1..<n {
                let ideal = total * Double(k) / Double(n), lo = max(cuts.last! + 30, ideal - 25), hi = min(ideal + 25, cuts.last! + cap)
                let pick = gaps.filter { $0.t >= lo && $0.t <= hi }.max { ($0.len, -abs($0.t - ideal)) < ($1.len, -abs($1.t - ideal)) }
                cuts.append(pick?.t ?? min(ideal, cuts.last! + cap))
            }
        }
        cuts.append(total)
        return (0..<n).map { i in
            var c = ShortClip(name: n == 1 ? "Whole song — \(plan.title)" : "Whole song — \(plan.title) (part \(i + 1) of \(n))", start: cuts[i], end: cuts[i + 1])
            c.loop = false; return c
        }
    }

    /// A clip covering exactly lyric lines `first...last`, with up to `lead` / `tail` seconds of music-only time around them.
    /// The edges never reach into a neighbouring line: with a real gap the cut sits just inside it; with no gap it sits on the line edge.
    public static func clip(plan: Plan, lines first: Int, to last: Int, name: String? = nil, lead: Double = 3.0, tail: Double = 3.0) -> ShortClip {
        let L = plan.lines
        let a = max(0, min(first, last)), b = min(L.count - 1, max(first, last))
        var start = L[a].start - lead
        if a > 0 {
            let prevEnd = L[a - 1].end, gap = L[a].start - prevEnd
            start = max(start, gap >= 0.5 ? prevEnd + 0.15 : (prevEnd + L[a].start) / 2)
        }
        var end = L[b].end + tail
        if b + 1 < L.count {
            let nextStart = L[b + 1].start, gap = nextStart - L[b].end
            end = min(end, gap >= 0.5 ? nextStart - 0.15 : (L[b].end + nextStart) / 2)
        }
        start = max(0, min(start, L[a].start - 0.05)); end = min(plan.songDuration, max(end, L[b].end + 0.05))
        return ShortClip(name: name ?? "Short — " + String(L[a].text.prefix(28)), start: start, end: end)
    }

    /// Last line index (≥ `first`) that still fits in `seconds` starting at line `first` — used to pick a sensible end when only a start was chosen.
    public static func lastLine(plan: Plan, from first: Int, within seconds: Double = 30) -> Int {
        var last = first
        while last + 1 < plan.lines.count, plan.lines[last + 1].end - plan.lines[first].start <= seconds { last += 1 }
        return last
    }
    public static func firstLine(plan: Plan, to last: Int, within seconds: Double = 30) -> Int {
        var first = last
        while first - 1 >= 0, plan.lines[last].end - plan.lines[first - 1].start <= seconds { first -= 1 }
        return first
    }

    /// Quiet moments between words (midpoints of gaps ≥ 60 ms) — good places to cut the music.
    public static func cutPoints(_ plan: Plan) -> [Double] {
        let words = plan.lines.flatMap(\.words)
        var pts: [Double] = [0, plan.songDuration]
        for i in 0..<max(0, words.count - 1) { let g = words[i + 1].start - words[i].end; if g >= 0.06 { pts.append(words[i].end + g / 2) } }
        return pts.sorted()
    }

    public static func snap(_ t: Double, plan: Plan, maxDistance: Double = 0.6) -> Double {
        guard let n = cutPoints(plan).min(by: { abs($0 - t) < abs($1 - t) }), abs(n - t) <= maxDistance else { return t }
        return n
    }

    /// Lines that are in the clip: those with more than half of their duration inside it.
    public static func lineRange(plan: Plan, clip c: ShortClip) -> ClosedRange<Int>? {
        let idx = plan.lines.indices.filter { i in
            let l = plan.lines[i], dur = max(0.01, l.end - l.start)
            return (min(l.end, c.end) - max(l.start, c.start)) / dur > 0.5
        }
        guard let f = idx.first, let l = idx.last else { return nil }; return f...l
    }

    /// Writes a hook for the clip with the local AI (falls back to nothing, so the first lyric words are used).
    public static func writeHook(plan: Plan, clip c: ShortClip, config: Config = .load()) async -> String? {
        guard let omlx = Optional(OMLX(config: config)), (try? await omlx.ensureReady()) != nil else { return nil }
        let lyr = plan.lines.filter { $0.end > c.start && $0.start < c.end }.map(\.text)
        return try? await PromptWriter(omlx: omlx).hook(title: plan.title, description: plan.description, lyrics: lyr)
    }

    /// Renders the Short and (best effort) saves upload metadata next to it as `<name>.txt`.
    public static func renderShort(plan: Plan, work: URL, clip c: ShortClip, suffix: String = "", config: Config = .load(), progress: ProgressHandler? = nil) async throws -> URL {
        let out = shortURL(plan: plan, work: work, name: c.name + suffix, config: config)
        try await VideoRenderer.render(plan: plan, work: work, output: out, settings: .short(), short: c, progress: progress)
        // ready for YouTube: the cover (the Short's own opening frame) and a search-friendly title, description, tags and hashtags
        progress?("Writing the YouTube title, description and cover…", 1)
        await YouTubeKit.writeShortFiles(plan, work: work, clip: c, video: out, config: config)
        // A plain range file next to the video: which part of the song it is and the exact word times, for other tools (e.g. ffmpeg).
        let words = plan.lines.flatMap(\.words).filter { $0.end > c.start && $0.start < c.end }.map { ["word": $0.text, "start": ($0.start * 1000).rounded() / 1000, "end": ($0.end * 1000).rounded() / 1000] as [String: Any] }
        let range: [String: Any] = ["clip_id": c.id.uuidString, "title": c.name, "source": plan.title, "start_time": (c.start * 1000).rounded() / 1000, "end_time": (c.end * 1000).rounded() / 1000,
                                    "duration": ((c.end - c.start) * 1000).rounded() / 1000, "lyrics_included": words]
        if let d = try? JSONSerialization.data(withJSONObject: range, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: out.deletingPathExtension().appendingPathExtension("json")) }
        return out
    }
}
