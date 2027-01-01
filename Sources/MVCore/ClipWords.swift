// The app never changes your words. It reads them (free, on this Mac, as you type), says in one line what will not work as set up and why, and makes it
// work anyway by changing everything else: the kind of clip (with a button to keep yours) and its own sentences around your words.
import Foundation

public struct ClipPlan: Equatable {
    public var once: Bool              // the kind of clip that will be made
    public var words: String           // your words, exactly as typed
    public var prompt: String          // exactly what will be sent
    public var note: String? = nil     // nil = ready
    public var button: String? = nil   // keeps your own kind of clip, or takes the suggested one again
}

public enum ClipWords {
    private static func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// Something that goes one way, or changes for good: a loop cannot do it, because it must end where it began.
    static let oneWay = #"\b((fl(y|ies|ying)|walk(s|ing)?|run(s|ning)?|drive(s)?|driving|swim(s|ming)?|sail(s|ing)?|float(s|ing)?) (away|off (into|screen)|out of (the )?(frame|picture|shot|view|sight))|enters? (the )?(frame|picture|shot)|arriv(es?|ing)|disappear(s|ing)?|vanish(es|ing)?|(turns?|turning|changes?|changing|fades?|fading) (in)?to (night|day|dawn|dusk|evening|morning|dark)|day (turns|changes) (in)?to|sun (sets|rises|goes down|comes up)|(gets?|getting|grows?|growing) dark(er)?|melts away|burns out)\b"#
    static let camera = #"\b(camera (slowly |gently )?(pans?|zooms?|moves?|flies|tilts?|tracks?|circles?|pushes|pulls|follows?)|(pan|zoom|dolly)(s|ning|ing)? (in|out|across|over|around|toward)|fly[- ]?through|drone (flies|moves|shot moving))\b"#
    static let asksForLoop = #"\b(loop|loops|looping|seamless(ly)?)\b"#
    static let negative = #"(\b(no|without|never)\b|\bdo(es)? not\b|\bdon['’]t\b|\bdoesn['’]t\b)"#
    static let lightChange = #"\b(lightning|flash\w*|flicker\w*|pulsing|brighten\w*|dim(s|ming)?)\b"#

    /// Whether the words ask the camera to move (the flow smoothing cannot be used then).
    public static func movesCamera(_ words: String) -> Bool { has(camera, words) && !has(#"\b(no|without)\b[^,.;]*camera"#, words) }

    /// `keep`: you asked to keep your own kind of clip.
    public static func plan(playsOnce: Bool, onceText: String, motion: String, keep: Bool, seconds: Int = 15, stillClouds: Bool = false,
                            effects: [ClipEffect] = [], flowWords: String = "") -> ClipPlan {
        let limit = OpenRouterVideo.promptLimit
        let typed = playsOnce ? onceText : motion
        // what the other kind of clip would be better for (only when the words fit it)
        let wantsOnce = !playsOnce && has(oneWay, motion) && OpenRouterVideo.onceProblem(motion) == nil
        let wantsLoop = playsOnce && has(asksForLoop, onceText)
        let switched = !keep && (wantsOnce || wantsLoop)
        let once = switched ? !playsOnce : playsOnce
        let prompt = once ? typed : LoopVideo.clipPrompt(scene: "", motion: typed, seconds: seconds, stillClouds: stillClouds, effects: effects, flow: flowWords)
        var plan = ClipPlan(once: once, words: typed, prompt: prompt)
        if switched {
            plan.note = once ? "This will be made as “Plays once”: what you describe goes one way, and a loop has to end where it began."
                             : "This will be made as a loop: you ask for it to repeat, and “Plays once” does not."
            plan.button = once ? "Keep it looping" : "Keep “Plays once”"
        } else if wantsOnce {
            plan.note = "This goes one way, but a loop ends where it began, so it may jump back."; plan.button = "Make it play once"
        } else if wantsLoop {
            plan.note = "“Plays once” does not repeat."; plan.button = "Make it a loop"
        }
        let n = OpenRouterVideo.promptLength(typed)
        if n > limit {
            plan.note = "Too long: your words are \(n) characters and the video maker reads \(limit). " +
                (once ? "Shorten them by \(n - limit) to make the clip." : "Shorten them by \(n - limit), or it may be refused or lose the end.")
            plan.button = nil
        } else if once && typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            plan.note = "Type what should happen first."
        } else if plan.note == nil && !once && movesCamera(typed) {
            plan.note = "You ask the camera to move. A loop ends where it began, so the camera is also asked to come back to the start."
        } else if plan.note == nil && has(negative, typed) {
            plan.note = "Naming something after “no” or “without” can make the video maker draw it. Your words are sent as typed."
        }
        return plan
    }
}

extension LoopProject {
    /// The next clip: its kind, your words and what will be sent.
    public var clipPlan: ClipPlan {
        ClipWords.plan(playsOnce: clipPlaysOnce, onceText: onceText, motion: motion, keep: keepClipKind,
                       seconds: ClipOptions(seconds: clipLength).generatedSeconds(), stillClouds: stillClouds, effects: activeEffects, flowWords: sceneWords)
    }
}

extension ClipOptions {
    /// The next clip for a music-video picture.
    public func plan(prompt: String) -> ClipPlan {
        ClipWords.plan(playsOnce: once == true, onceText: onceText ?? "", motion: motion ?? "", keep: keepKind == true, seconds: generatedSeconds(),
                       effects: activeEffects(prompt: prompt), flowWords: ClipOptions.words(prompt: prompt, motion: motion))
    }
}
