// The two sharpening controls, shared by BOTH designs and BOTH kinds of video so they always look and read the same:
//  - UpscaleModelRow: whether Apple's picture sharpening is on this Mac, with a download button and a progress bar (next to "Picture quality").
//  - SharpenClipsRow: the "Sharpen video clips" switch (next to the clip choices).
import SwiftUI
import MVCore

struct UpscaleModelRow: View {
    @ObservedObject private var model = UpscaleModelManager.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("Picture sharpening").font(.callout.weight(.semibold))
                switch model.state {
                case .ready:
                    Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
                case .unsupported:
                    Label("Not available", systemImage: "minus.circle").foregroundStyle(.secondary).font(.callout)
                case .needsDownload:
                    Button { model.download() } label: { Label("Download now", systemImage: "arrow.down.circle") }
                        .help("Downloads Apple's free picture sharpening onto this Mac (about 130 MB, one time). Pictures then come out four times larger and crisper.")
                case .downloading:
                    Button("Stop") { model.cancel() }.help("Stops waiting for the download. You can start it again any time.")
                case .failed:
                    Button { model.download() } label: { Label("Try again", systemImage: "arrow.clockwise") }
                        .help("Tries the download again.")
                }
                Spacer(minLength: 0)
            }
            if case .downloading(let f) = model.state {
                if let f { ProgressView(value: f).frame(maxWidth: 320) } else { ProgressView().progressViewStyle(.linear).frame(maxWidth: 320) }
            }
            Text(model.state.sentence)
                .font(.caption).foregroundStyle(stateColor).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(model.state.sentence)
        }
        .help("Apple's own picture sharpening makes every new picture four times larger and crisper. It is free, works on this Mac only, and needs macOS 26. Until it is downloaded your pictures simply look as drawn.")
        .onAppear { model.refresh() }
    }
    var stateColor: Color { if case .failed = model.state { return .red }; return .secondary }
}

struct SharpenClipsRow: View {
    @Binding var isOn: Bool
    var disabled = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("Sharpen video clips", isOn: $isOn).disabled(disabled)
                .help("When the video is made, each picture of a moving clip is enlarged and sharpened on this Mac, so clips look crisper on a big screen. Your clips are never changed. It takes a little longer to make the video. Turn it off for the fastest result.")
            Text(isOn ? "On: " + SharpenClipsRow.how : "Off: clips are shown just as they were made (the video is made a little faster).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    /// What it will use on this Mac, in plain words.
    static var how: String {
        ClipUpscale.Capabilities.current.macOS26
            ? "while the video is made, each clip picture is sharpened with Apple's sharpening (free, on this Mac)."
            : "while the video is made, each clip picture is enlarged with a high-quality sharpening method. (Apple's sharper method needs macOS 26.)"
    }
}

/// One plain line saying what your words switched on, and why, with a way to turn it off and back on (the same in both designs).
struct AutoLine: View {
    let name: String
    let on: Bool
    var word: String? = nil             // the word in your text that asked for it
    var reason: String? = nil           // why it is off, when you did not turn it off
    var next = false                    // it changes only a clip made from now on
    var busy = false
    var help = ""
    let set: (Bool) -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(.callout).foregroundStyle(reason == nil ? Color.secondary : Color.orange).fixedSize(horizontal: false, vertical: true)
            if reason == nil { Button(on ? "Turn off" : "Turn on") { set(!on) }.buttonStyle(.link).disabled(busy) }
        }.help(help)
    }
    var text: String {
        if let reason { return "\(name): off, \(reason)" }
        if !on { return "\(name): off (you turned it off)" }
        let why = word.map { "your words mention “\($0)”" } ?? "you chose it earlier"
        return "\(name): on\(next ? " for the next clip" : "") (\(why))"
    }
}

/// The flow smoothing's line.
struct FlowLine: View {
    let on: Bool
    let word: String?
    var off = false, refused = false, short = false, busy = false
    let set: (Bool) -> Void
    var body: some View {
        if word != nil {
            AutoLine(name: "Flowing water smoothing", on: on && !off, word: word,
                     reason: off ? nil : refused ? "because an animal or something like it moves in this clip and would show twice." : short ? "because this clip is too short for it." : nil,
                     busy: busy, help: Self.how, set: set)
        }
    }
    static let how = "Where the clip repeats, the movement keeps going instead of slowing, stopping or jumping: the steady part of the clip is kept and its last moments are laid gently over its first. Made on this Mac from the clip you already have, free, and the original clip is kept. It is switched on when your words mention water, fire, smoke, rain, fog or mist."
}

/// "Ready", or what will not work and why. The app works around it without touching your words; the button keeps your own kind of clip.
struct ClipCheckLine: View {
    let plan: ClipPlan
    @Binding var keep: Bool
    var busy = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(plan.note ?? "Ready", systemImage: plan.note == nil ? "checkmark.circle" : "exclamationmark.circle")
                .font(.callout).foregroundStyle(plan.note == nil ? Color.green : Color.orange).fixedSize(horizontal: false, vertical: true)
            if let button = plan.button { Button(button) { keep.toggle() }.disabled(busy) }
        }
    }
}

/// Developer aid: `MV_UPSCALE_DEMO=1` shows both sharpening controls over the window and starts the download after two seconds, so the
/// progress can be watched without clicking anywhere (use with `MV_UPSCALE_SIM=slow|fail|old` to pretend the models are missing).
struct UpscaleDemoPanel: View {
    @State private var on = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sharpening (demo)").font(.headline)
            UpscaleModelRow()
            Divider()
            SharpenClipsRow(isOn: $on)
        }
        .padding(16).frame(width: 520).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding(20)
        .task { try? await Task.sleep(nanoseconds: 2_000_000_000); if ProcessInfo.processInfo.environment["MV_UPSCALE_DEMO"] == "auto" { UpscaleModelManager.shared.download() } }
    }
}
