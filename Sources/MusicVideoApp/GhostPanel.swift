// The loop clip's join: a plain note when something that moves (a bird, an animal) may show twice where the clip repeats, with one-click fixes,
// a blend-length choice, a way to leave out bad seconds, and a short preview of just the join. It sits on the loop clip card, which both the
// original design and the New Design show, so the wording and the buttons are the same in both.
import SwiftUI
import AVFoundation
import MVCore

struct GhostPanel: View {
    @EnvironmentObject var model: AppModel
    let p: LoopProject
    let clip: String
    let fileURL: URL
    let working: Bool
    @State private var showFix = false
    @State private var joinURL: URL?
    @State private var joinBusy = false

    private var trim: ClipTrim { p.trims[clip] ?? ClipTrim() }
    private var risk: Double { trim.ghostRisk ?? 0 }
    private var left: Double { trim.ghostLeft ?? 0 }

    /// The blend lengths offered, in plain words. 0 = a hard cut.
    static let lengths: [(seconds: Double, name: String)] = [(0, "Hard cut (no blend)"), (0.4, "Very short (0.4 s)"), (0.8, "Short (0.8 s)"), (1.6, "Normal (1.6 s)"), (3.0, "Long (3 s)")]
    private var chosenLength: Double {
        if trim.hardCut == true { return 0 }
        let b = trim.blend ?? LoopVideo.clipBlend
        return Self.lengths.min { abs($0.seconds - b) < abs($1.seconds - b) }!.seconds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if LoopVideo.flowEligible(p, clip: clip) {
                FlowLine(on: trim.flow == true, word: trim.flowWord, off: trim.flowOff == true, refused: trim.flowRefused == true, short: trim.flowShort == true, busy: working) { model.loopSetFlow($0) }
            }
            if trim.flow != true {                       // the blend fixes are for the ordinary join
            note
            DisclosureGroup(isExpanded: $showFix) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text("Blend length").font(.callout.weight(.semibold))
                        Picker("Blend length", selection: Binding(get: { chosenLength }, set: { v in model.loopSetBlend(seconds: v == 0 ? nil : v, hardCut: v == 0) })) {
                            ForEach(Self.lengths, id: \.seconds) { Text($0.name).tag($0.seconds) }
                            if !Self.lengths.contains(where: { abs($0.seconds - (trim.blend ?? 1.6)) < 0.2 }) && trim.hardCut != true { Text(String(format: "Chosen by the app (%.1f s)", trim.blend ?? 1.6)).tag(trim.blend ?? 1.6) }
                        }.labelsHidden().fixedSize().disabled(working)
                            .help("How long the end of the clip melts into its start where it repeats. Shorter means anything that moves shows twice for less time. A hard cut jumps straight from the end to the start, with no blend at all: best when a moving bird or animal is out of the way at that moment.")
                    }
                    Text("Shorter is better for a bird or animal that moves; longer is smoother for water, leaves and clouds. A hard cut jumps with no blend.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    CutOutView(fileURL: fileURL, working: working) { from, to in model.loopCutOut(from: from, to: to) }
                    Divider()
                    HStack(spacing: 10) {
                        Button { Task { joinBusy = true; joinURL = await model.loopJoinPreview(); joinBusy = false } } label: { Label(joinBusy ? "Making it…" : "Play the join", systemImage: "repeat") }
                            .disabled(working || joinBusy).help("Plays just the moment where the end of the clip runs into its start, over and over, exactly as it will look in the long video and the Shorts (without sound).")
                        if joinBusy { ProgressView().controlSize(.small) }
                    }
                    if let u = joinURL {
                        LoopingPlayer(url: u).frame(maxWidth: 480).aspectRatio(16.0 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10))
                            .onTapGesture { FullScreenPlayer.show(u, title: "The join – \(p.title)", loop: true, muted: true) }
                            .help("Click to watch the join full screen.")
                            .id(u.path + "\(trim.start)-\(trim.end ?? 0)-\(trim.blend ?? 0)-\(trim.hardCut == true)")
                    }
                }.padding(.top, 6)
            } label: { Label("Fix the join (blend length, cut out bad seconds, play the join)", systemImage: "wand.and.rays").font(.callout.weight(.semibold)) }
            }
        }
        .task(id: LoopVideo.flowWords(p, clip: clip)) {               // the words changed: the smoothing follows them
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled, LoopVideo.flowEligible(p, clip: clip), (LoopVideo.wantedWord(LoopVideo.flowWords(p, clip: clip)) != trim.flowWord) { model.loopAutoFlow() }
        }
        .onChange(of: left >= LoopGhost.noticeable) { _, bad in if bad { showFix = true } }
        .onAppear { if left >= LoopGhost.noticeable { showFix = true } }
    }

    @ViewBuilder private var note: some View {
        if left >= LoopGhost.noticeable {
            VStack(alignment: .leading, spacing: 6) {
                Label("Something that moves (a bird or an animal) may show twice where this clip repeats. Try one of these:", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button { model.loopSetBlend(seconds: nil, hardCut: true) } label: { Label("Hard cut at the join", systemImage: "scissors") }.disabled(working)
                        .help("Jumps from the end of the clip straight to its start, with no blend, so nothing can show twice.")
                    Button { model.loopSetBlend(seconds: 0.4, hardCut: false) } label: { Label("Shorter blend", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }.disabled(working)
                        .help("Makes the blend only 0.4 seconds long, so anything that moves is see-through for much less time.")
                    Button { model.loopFindBestLoop() } label: { Label("Find a better join", systemImage: "wand.and.stars") }.disabled(working)
                        .help("Searches the clip again for a join where the moving bird or animal is out of the way or still.")
                }.controlSize(.small)
            }
        } else if risk >= LoopGhost.noticeable {
            Label("Something that moves (a bird or an animal) was found near the join. It is kept out of the slow blend, so it should not look see-through.", systemImage: "checkmark.seal")
                .font(.callout).foregroundStyle(.green).fixedSize(horizontal: false, vertical: true)
                .help("The app found something that moves near the place where the clip repeats and gives it its own very short blend, so it does not show twice. Clouds and water are blended as before.")
        }
    }
}

/// Choosing seconds to leave out: a scrubber over the clip with "start here" and "stop here" marks.
struct CutOutView: View {
    let fileURL: URL
    let working: Bool
    let apply: (Double, Double) -> Void
    @State private var length = 0.0
    @State private var look = 0.0
    @State private var from: Double?
    @State private var to: Double?
    @State private var image: NSImage?

    private func clock(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60)) }
    private var valid: Bool { if let f = from, let t = to { return t > f + 0.05 } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Leave out bad seconds").font(.callout.weight(.semibold))
            Text("Drag the slider to find the moment a bird, an animal or something odd appears. Mark where to start and stop leaving out, then press Cut it out. The loop is made again from the longer good part.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(.black)
                    if let image { Image(nsImage: image).resizable().scaledToFit() } else { ProgressView().controlSize(.small) }
                }.aspectRatio(16.0 / 9, contentMode: .fit).frame(width: 220).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 8) {
                    Slider(value: $look, in: 0...max(0.1, length)).disabled(length <= 0)
                        .help("Drag to look at any moment of the clip.")
                        .accessibilityLabel("Moment in the clip").accessibilityValue(clock(look))
                    Text("Looking at \(clock(look)) of \(clock(length))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    HStack {
                        Button("Start leaving out here") { from = look; if let t = to, t <= look { to = nil } }.help("Marks where the part to leave out begins.")
                        Button("Stop leaving out here") { to = look; if let f = from, f >= look { from = nil } }.help("Marks where the part to leave out ends.")
                    }.controlSize(.small)
                    Text(from == nil && to == nil ? "Nothing marked yet." : "Leaving out \(from.map(clock) ?? "…") to \(to.map(clock) ?? "…")").font(.callout)
                    HStack {
                        Button { if let f = from, let t = to { apply(f, t); from = nil; to = nil } } label: { Label("Cut it out", systemImage: "scissors") }
                            .disabled(!valid || working).help("Leaves the marked seconds out. The loop is made from the longer good part either side of them, and its best join is found again.")
                        if from != nil || to != nil { Button("Clear marks") { from = nil; to = nil } }
                    }
                }
            }
        }
        .task(id: fileURL) {
            let a = AVURLAsset(url: fileURL)
            if let d = try? await a.load(.duration) { let s = CMTimeGetSeconds(d); length = s.isFinite ? s : 0 }
            await show(look)
        }
        .task(id: look) { try? await Task.sleep(nanoseconds: 120_000_000); if !Task.isCancelled { await show(look) } }
    }

    private func show(_ t: Double) async {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: fileURL)); g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 440, height: 440)
        if let r = try? await g.image(at: CMTime(seconds: min(max(0, t), max(0, length - 0.05)), preferredTimescale: 600)) { image = NSImage(cgImage: r.image, size: .zero) }
    }
}
