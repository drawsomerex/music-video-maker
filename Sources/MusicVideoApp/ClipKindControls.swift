// The one choice on a clip, the same under a music-video picture and in a looping video: "Loops (repeats smoothly)" or "Plays once (does what you describe)".
import SwiftUI
import MVCore

struct ClipKindControls: View {
    @Binding var playsOnce: Bool
    @Binding var text: String
    @Binding var effects: [ClipEffect]
    var motion: Binding<String>? = nil          // "What moves", where the screen has no other box for it (music videos)
    let busy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("This clip", selection: $playsOnce) {
                Text("Loops (repeats smoothly)").tag(false)
                Text("Plays once (does what you describe)").tag(true)
            }.pickerStyle(.radioGroup).disabled(busy)
                .help("Loops: the clip starts and ends on your picture, so it can repeat. Plays once: the video maker does what you type, then the picture holds still.")
            if playsOnce {
                Text("It plays once, then the picture holds still.").font(.callout).foregroundStyle(.secondary)
                Text("Describe what should happen").font(.callout.weight(.semibold))
                TextEditor(text: $text).font(.body).frame(minHeight: 90, maxHeight: 180).disabled(busy)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                    .accessibilityLabel("Describe what should happen")
                    .help("Sent to the video maker exactly as you type it. Nothing is added or changed.")
                let n = OpenRouterVideo.promptLength(text), limit = OpenRouterVideo.promptLimit
                Text("\(n) of \(limit) characters. Your words are sent exactly as typed.").font(.caption).foregroundStyle(n > limit ? Color.red : .secondary)
                if n > limit, let problem = OpenRouterVideo.onceProblem(text) {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if let motion {
                    Text("What moves (you can leave this empty)").font(.callout.weight(.semibold))
                    TextField("e.g. grass swaying, the flag stirring", text: motion, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder).disabled(busy)
                        .help("Goes into the clip's instructions word for word. Left empty, what would naturally stir moves gently.")
                }
                Text("Also add:").font(.callout.weight(.semibold))
                ForEach(ClipEffect.allCases) { e in
                    Toggle(e.label, isOn: Binding(get: { effects.contains(e) },
                                                  set: { v in effects = ClipEffect.allCases.filter { $0 == e ? v : effects.contains($0) } }))
                        .toggleStyle(.checkbox).disabled(busy)
                        .help("Goes into the next clip you make. A clip you already have does not change.")
                }
            }
        }
    }
}
