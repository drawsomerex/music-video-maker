// Things switched on by your own words instead of tick boxes: the flow smoothing (water, fire, smoke, rain, fog) and the added effects (falling snow,
// glitter, rays of sun). "No snow" or "without glitter" switches nothing on, and neither do words that only look alike (snow-capped, sunflower, sunset).
import Foundation

public enum WordTriggers {
    /// The first place the words really ask for `pattern` (a regular expression), as written; nil when they don't, or say there is none.
    static func mention(_ pattern: String, in text: String) -> String? {
        let clauses = text.replacingOccurrences(of: #"[.,;:!?()\n]|\bbut\b"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive]).split(separator: "\u{1}")
        // "no …" up to three words back, unless those words point somewhere else ("no people by the river" is still a river)
        let negated = #"(\b(no|not|without|never|nor|none|zero|stop|stops|stopped)\b|n['’]t\b)(\s+(?!(by|near|on|in|at|beside|over|under|with|from|to)\b)[\w'’]+){0,3}\s*$"#
        let after = #"^\s*((is|are|has|have|was)\s+)?(not\b|isn['’]t|stopped|ended|over\b|gone)"#
        for c in clauses {
            let clause = String(c)
            var from = clause.startIndex
            while let r = clause.range(of: #"(?<![\w-])("# + pattern + #")(?![\w-])"#, options: [.regularExpression, .caseInsensitive], range: from..<clause.endIndex) {
                let before = String(clause[..<r.lowerBound]), rest = String(clause[r.upperBound...])
                if before.range(of: negated, options: [.regularExpression, .caseInsensitive]) == nil, rest.range(of: after, options: [.regularExpression, .caseInsensitive]) == nil {
                    return clause[r].lowercased()
                }
                from = r.upperBound
            }
        }
        return nil
    }

    // "the flag waves" and a "fire truck" are not flowing things
    static let flowing = #"water|waters|waterfalls?|streams?|creeks?|rivers?|cascades?|cascading|brooks?|fountains?|(ocean|sea|lake|crashing|breaking|rolling|gentle|small|the) waves|waves (crash\w*|break\w*|lap\w*|roll\w*|on|onto|against|upon)|fire(?!\s+(hydrant|truck|engine|station|escape))|fireplace|campfire|flames?|smoke|rain|raining|rainfall|rainy|fog|foggy|mist|misty"#
    /// The word that switches the flow smoothing on.
    public static func flowWord(in text: String) -> String? { mention(flowing, in: text) }

    static func pattern(_ e: ClipEffect) -> String {
        switch e {
        // falling snow, not snow that lies there
        case .snow: #"snowfall|snowing|snowflakes?|snowstorm|blizzard|(falling|drifting|fluttering) snow|snow(\s+(is|keeps))?(\s+\w+ly)?\s+(falls?|falling|drifting down|coming down)|snow flurr(y|ies)"#
        case .glitter: #"glitter|glitters|glittering|sparkle|sparkles|sparkling (lights?|stars?|snow|dust)"#
        case .sunRays: #"sun ?rays?|rays of( the)? (sun|sunlight|sunshine)|sunbeams?|(beams|shafts) of( the)? (sun|sunlight|sunshine|light)|god ?rays|sunlight streaming|streaming sunlight"#
        }
    }

    /// The effects the words ask for, each with the word that did it.
    public static func effects(in text: String) -> [(effect: ClipEffect, word: String)] {
        ClipEffect.allCases.compactMap { e in mention(pattern(e), in: text).map { (e, $0) } }
    }
}

extension ClipEffect {
    /// What goes into the next looping clip: what the words ask for and what was ticked in an older version, less what you turned off.
    public static func active(words: String, ticked: [ClipEffect], off: [ClipEffect]) -> [ClipEffect] {
        let asked = WordTriggers.effects(in: words).map(\.effect)
        return ordered(ticked + asked).filter { !off.contains($0) }
    }
}

extension ClipOptions {
    /// The words of a music-video picture that can switch things on.
    public static func words(prompt: String, motion: String?) -> String { prompt + ". " + (motion ?? "") }
    /// The effects for this picture's next looping clip.
    public func activeEffects(prompt: String) -> [ClipEffect] {
        ClipEffect.active(words: Self.words(prompt: prompt, motion: motion), ticked: effects ?? [], off: effectsOff ?? [])
    }
}

extension LoopProject {
    /// The words of the scene being worked on.
    public var sceneWords: String { [scene, motion, picture.flatMap { motionByPicture[$0] } ?? ""].joined(separator: ". ") }
    /// The effects for the next looping clip.
    public var activeEffects: [ClipEffect] { ClipEffect.active(words: sceneWords, ticked: effects, off: effectsOff) }
}
