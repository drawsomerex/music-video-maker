// The one choice on a clip, the same under a music-video picture and in a looping video: "Loops (repeats smoothly)" or "Plays once (does what you describe)".
import SwiftUI
import MVCore

struct ClipKindControls: View {
    @Binding var playsOnce: Bool
    @Binding var text: String
    var words = ""                       // the scene's words: they switch the added effects on
    let effects: [ClipEffect]             // ticked in an older version
    @Binding var off: [ClipEffect]        // turned off by you
    let plan: ClipPlan                    // the clip that will be made, and anything that will not work as typed
    @Binding var keep: Bool               // keep the kind of clip picked here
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
                // falling snow, glitter and rays of sun are switched on by your words
                let asked = WordTriggers.effects(in: words)
                let active = ClipEffect.active(words: words, ticked: effects, off: off)
                ForEach(ClipEffect.allCases.filter { e in active.contains(e) || (off.contains(e) && (effects.contains(e) || asked.contains { $0.effect == e })) }) { e in
                    AutoLine(name: e.label, on: active.contains(e), word: asked.first { $0.effect == e }?.word, next: true, busy: busy,
                             help: "Goes into the next clip you make. A clip you already have does not change, and nothing is ordered for you.") { on in
                        off = ClipEffect.allCases.filter { $0 == e ? !on : off.contains($0) }
                    }
                }
            }
            ClipCheckLine(plan: plan, keep: $keep, busy: busy)
        }
    }
}
