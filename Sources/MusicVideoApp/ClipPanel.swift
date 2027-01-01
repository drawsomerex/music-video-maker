// Under a picture: choose Ken Burns (the default) or a TBC Mischief 2 video clip, make clips (one, or the whole section back to back), and watch each one.
import SwiftUI
import AVKit
import MVCore

struct ClipPlayer: View {
    let url: URL
    var autoplay = false
    var aspect: Double = 16.0 / 9
    @State private var player: AVPlayer?
    var body: some View {
        Group { if let player { PlayerView(player: player) } else { Color.black } }
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onAppear { player = AVPlayer(url: url); if autoplay { player?.play() } }
            .onChange(of: url) { _, u in player = AVPlayer(url: u) }
            .onDisappear { player?.pause() }
            .overlay(alignment: .topTrailing) { Button("View larger") { FullScreenPlayer.show(url, title: "Video clip", loop: false, muted: true) }.buttonStyle(.bordered).padding(5).help("Inspect this clip full screen and zoom in. Esc closes.") }
    }
}

/// The exact center crop and upload size, shared by both clip-order cards. Never calls a cloud service.
struct ClipFirstFrameView: View {
    let file: URL?
    var isLoop: Bool = false
    @State private var image: NSImage?
    var body: some View {
        DisclosureGroup(isLoop ? "First & last frame sent to TBC Mischief 2" : "First frame sent to TBC Mischief 2") {
            if let image { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 360).accessibilityLabel(isLoop ? "Exact first and last frame crop" : "Exact first-frame crop") }
            Text(isLoop ? "Both the opening and closing frames are anchored to this exact crop so TBC Mischief 2 returns to the start for a seamless loop."
                        : "The clip starts with this crop. No closing frame is sent, so it can end wherever your description leads.").font(.caption).foregroundStyle(.secondary)
        }
        .help("Inspect the actual cropped picture before placing a paid order.")
        .task(id: file?.path ?? "") {
            guard let file else { image = nil; return }
            let data = await Task.detached(priority: .utility) { Pipeline.firstFrameJPEG(file: file) }.value
            if !Task.isCancelled { image = data.flatMap(NSImage.init(data:)) }
        }
    }
}

struct ClipPanel: View {
    @EnvironmentObject var model: AppModel
    let section: Int
    @State private var confirmClip = false
    @State private var confirmDelete = false
    @State private var toggled: Set<String> = []       // clips whose trim panel was flipped from its default (open for one clip, closed for several)

    var sec: PhotoSection { (section < 0 ? model.plan?.intro : (model.plan?.sections.indices.contains(section) == true ? model.plan?.sections[section] : nil)) ?? PhotoSection(id: 0, start: 0, end: 1, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 0) }
    var work: URL? { model.workDir }
    var coveredSeconds: Double { sec.clips.reduce(0) { $0 + $1.playSeconds } }
    var once: Bool { sec.clipOptions.once == true }
    var problem: String? { let plan = sec.clipOptions.plan(prompt: sec.prompt); return plan.once ? OpenRouterVideo.onceProblem(plan.words) : nil }
    var outOfDate: Bool {
        guard let first = sec.clips.first else { return false }
        let plan = sec.clipOptions.plan(prompt: sec.prompt)
        if plan.once { return problem == nil && (first.once != true || first.prompt != plan.words) }
        let motion = (sec.clipOptions.motion ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        return first.once == true || Set(first.effects ?? []) != Set(sec.clipOptions.activeEffects(prompt: sec.prompt)) || (first.once == false && !motion.isEmpty && !first.prompt.contains(motion))
    }
    var job: ClipJob? { model.clipJob?.section == section ? model.clipJob : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Motion", systemImage: "film").font(.headline)
                Spacer()
                Picker("", selection: Binding(get: { sec.useClips && !sec.clips.isEmpty }, set: { model.setClipMode(section: section, use: $0) })) {
                    Text("Ken Burns").tag(false); Text("Video clip").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 230).disabled(sec.clips.isEmpty || model.clipJob != nil)
                    .help("Ken Burns slowly pans and zooms the picture (the default and it is free). “Video clip” plays the generated video instead. Make a clip first to switch.")
            }
            clipOptions
            ClipKindControls(playsOnce: Binding(get: { once }, set: { v in model.editClipOptions(section: section) { $0.once = v ? true : nil } }),
                             text: Binding(get: { sec.clipOptions.onceText ?? "" }, set: { v in model.editClipOptions(section: section, coalesce: true) { $0.onceText = v } }),
                             words: ClipOptions.words(prompt: sec.prompt, motion: sec.clipOptions.motion), effects: sec.clipOptions.effects ?? [],
                             off: Binding(get: { sec.clipOptions.effectsOff ?? [] }, set: { v in model.editClipOptions(section: section) { $0.effectsOff = v.isEmpty ? nil : v } }),
                             plan: sec.clipOptions.plan(prompt: sec.prompt),
                             keep: Binding(get: { sec.clipOptions.keepKind == true }, set: { v in model.editClipOptions(section: section) { $0.keepKind = v ? true : nil } }),
                             motion: Binding(get: { sec.clipOptions.motion ?? "" }, set: { v in model.editClipOptions(section: section, coalesce: true) { $0.motion = v.isEmpty ? nil : v } }),
                             busy: job != nil || model.busy)
            if sec.useClips && sec.repeatClips && sec.clips.count == 1 && sec.clips.first?.once != true { SectionFlowLine(section: section) }
            if outOfDate {
                Label("The clip you have was made with different settings. Make a new clip to see the change.", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            ClipFirstFrameView(file: sec.selectedCandidate?.fullFile.flatMap { name in work?.appendingPathComponent(name) }, isLoop: !once)
            if let work, !Pipeline.pendingClipJobs(work: work).isEmpty {
                HStack { Label("A paid clip is pending.", systemImage: "clock"); Button("Recover paid clips") { model.recoverClips() }.disabled(model.recoveringClips) }.font(.callout)
                    .help("Checks existing accepted jobs without ordering or paying again.")
            }
            if let j = job { jobView(j) }
            else { makeButtons; if !sec.clips.isEmpty { clipList } }
            if !sec.retainedClips.isEmpty && job == nil { savedClips }
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
        .task { model.refreshVideoPrice() }
        .confirmationDialog("Make a video clip?", isPresented: $confirmClip, titleVisibility: .visible) {
            Button("Make the clip (≈ \(OpenRouter.formatUSD(price)))") { model.startClips(section: section) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(confirmMessage) }
        .confirmationDialog("Delete the video clips for this picture?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete the clips", role: .destructive) { model.deleteClips(section: section) }
            Button("Keep them", role: .cancel) {}
        } message: { Text("The picture stays. Earlier clips keeps the paid originals; Undo restores this assignment.") }
    }

    var price: Double { model.clipPriceUSD([model.clipSeconds(section: section)].compactMap { $0 }) }
    var confirmMessage: String {
        let cr = model.openRouterCredits.map { " Your OpenRouter credit: \(OpenRouter.formatCredits($0))." } ?? ""
        let what = once ? "from this picture that does what you typed. It plays once, then the picture holds still." : "that starts and ends on this picture, and repeats until this part of the song ends."
        return "A \(model.clipSeconds(section: section) ?? 0)-second clip \(what) TBC Mischief 2's list price is \(OpenRouter.formatUSD(model.videoPricePerSecond)) per second.\(cr) The real billed cost is shown after it finishes." + (once ? "" : model.clipAdviceNote)
    }

    var clipOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Clip length", selection: Binding(get: { sec.clipOptions.seconds.map { OpenRouterVideo.clipSeconds(forSectionSeconds: Double($0)) } ?? 0 }, set: { v in model.editClipOptions(section: section) { $0.seconds = v == 0 ? nil : v } })) {
                Text("Match section").tag(0); ForEach(OpenRouterVideo.supportedDurations, id: \.self) { Text("\($0) s ≈ \(OpenRouter.formatUSD(model.clipPriceUSD([$0])))").tag($0) }
            }.pickerStyle(.segmented).disabled(job != nil)
                .help("The video maker makes 5, 10 or 15 second clips, and you pay for the whole clip. Match section picks the nearest to this part of the song.")
            SharpenClipsRow(isOn: Binding(get: { model.plan?.sharpenClips ?? true }, set: { v in model.editSong { $0.sharpenClips = v } }), disabled: job != nil)
        }
    }
    var savedClips: some View {
        DisclosureGroup("Earlier clips (free to reuse)") {
            ForEach(sec.retainedClips) { c in
                HStack {
                    if let w = work { ClipPlayer(url: w.appendingPathComponent(c.file)).frame(width: 170) }
                    VStack(alignment: .leading) {
                        Text(String(format: "%.1f seconds · %@", c.playSeconds, OpenRouter.formatUSD(c.costUSD)))
                        Text(c.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Button("Use this clip") { model.useSavedClip(section: section, clip: c) }
                            .help("Uses this saved original without another paid order. Undo restores the previous assignment.")
                    }
                }.padding(.vertical, 4)
            }
        }
    }

    var makeButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            let seconds = model.clipSeconds(section: section)
            Button {
                if once { confirmClip = true } else { model.checkClipsThen(model.clipRiskItems([section]), kind: .video) { confirmClip = true } }
            } label: { Label("\(sec.clips.isEmpty ? "Make this a video clip" : "Make another clip") (\(seconds ?? 0) s ≈ \(OpenRouter.formatUSD(price)))", systemImage: "sparkles.tv") }
                .buttonStyle(.borderedProminent).disabled(seconds == nil || model.busy || problem != nil)
                .help(problem ?? "Makes a video clip that starts from this picture. You see the price first and watch the clip before it is used.")
            Text("Ken Burns stays unless you choose video. Prices are TBC Mischief 2's list price; the real cost is shown afterwards.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    var clipList: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sec.clips) { c in
                HStack(alignment: .top, spacing: 12) {
                    if let w = work { ClipPlayer(url: w.appendingPathComponent(c.file)).frame(width: 240) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int(c.seconds.rounded())) s clip · \(OpenRouter.formatUSD(c.costUSD))").font(.callout.weight(.semibold))
                        Text(c.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        if let n = c.libraryName {
                            Button { model.showPicturesFolder(select: n) } label: { Label(n, systemImage: "photo.on.rectangle.angled").font(.caption).lineLimit(1).truncationMode(.middle) }.buttonStyle(.plain).foregroundStyle(.secondary)
                                .help("This clip is also saved in your Pictures folder under this name. Click to show it in Finder.")
                        }
                        if let w = c.warning { Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    }
                }
                DisclosureGroup(isExpanded: Binding(get: { (sec.clips.count == 1) != toggled.contains(c.id) }, set: { open in
                    if open == (sec.clips.count == 1) { toggled.remove(c.id) } else { toggled.insert(c.id) } })) {
                    VideoTrimView(section: section, clip: c, partLength: sec.duration).padding(.top, 6)
                } label: { Label("Choose the part that plays" + (sec.clips.count == 1 ? " · repeat" : ""), systemImage: "scissors").font(.callout.weight(.semibold)) }
            }
            if coveredSeconds + 0.5 < sec.duration {
                Text(sec.useClips ? (sec.repeatClips && sec.clips.count == 1 ? "The clip repeats, blending into its own beginning, until this part of the song ends." : sec.clips.last?.once == true ? "The clip plays once for \(Int(coveredSeconds.rounded())) s, then its last picture holds still for the remaining \(Int((sec.duration - coveredSeconds).rounded())) s." : "The clip plays once for \(Int(coveredSeconds.rounded())) s, then the last frame holds and the camera moves between its main features for the remaining \(Int((sec.duration - coveredSeconds).rounded())) s.") : "Switch to “Video clip” above to use it.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete clips", systemImage: "trash") }
                    .help("Removes the video clips and goes back to Ken Burns. The picture stays.")
            }
        }
    }

    @ViewBuilder func jobView(_ j: ClipJob) -> some View {
        if let err = j.failed {
            VStack(alignment: .leading, spacing: 6) {
                Label(err, systemImage: "xmark.octagon.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Button("OK") { model.dismissClipError() }
            }
        } else if j.waiting, let c = j.preview, let w = work {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your clip is ready — watch it").font(.callout.weight(.semibold))
                ClipPlayer(url: w.appendingPathComponent(c.file)).frame(maxWidth: 420)
                Text("Watch it, then choose Use to put it in the video. Redo and Discard keep this paid original under Earlier clips.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let warn = c.warning { Label("Realism check: \(warn)", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Text("Cost: \(OpenRouter.formatUSD(c.costUSD))").font(.caption).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) { HStack(spacing: 8) { decisionButtons(j) }; VStack(alignment: .leading, spacing: 8) { decisionButtons(j) } }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(j.phase).font(.callout)
                Spacer()
                Button("Stop") { model.cancelClipJob() }.help("Stops. A clip that is already being made is still charged by TBC Mischief 2; finished clips are kept.")
            }
        }
    }

    @ViewBuilder func decisionButtons(_ j: ClipJob) -> some View {
        Button { model.decideClip(.use) } label: { Label("Use this clip", systemImage: "checkmark") }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        Button { model.decideClip(.redo) } label: { Label("Redo (≈ \(OpenRouter.formatUSD(model.clipPriceUSD([j.seconds]))))", systemImage: "arrow.counterclockwise") }
        Button { model.decideClip(.discard) } label: { Label("Discard", systemImage: "trash") }
    }
}
