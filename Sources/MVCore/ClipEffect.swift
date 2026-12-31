// Things that move where they are (not from one spot to another): falling snow, glitter and rays of sun. Ticked beside "Something moves
// from one spot to another", in a looping video and under a music-video picture. Their sentence is added after the prompt check, so the check
// cannot take it out, and the rules in the clip instruction that would forbid them are lifted for the ticked effects only.
import Foundation

public enum ClipEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case snow, glitter, sunRays
    public var id: String { rawValue }
    public var label: String {
        switch self { case .snow: "Falling snow"; case .glitter: "Glitter and sparkles"; case .sunRays: "Rays of sun" }
    }
    var subject: String {
        switch self { case .snow: "the falling snow"; case .glitter: "the glitter sparkles"; case .sunRays: "the rays of sun" }
    }
    var sentence: String {
        switch self {
        case .snow: "Snow is falling from the very first frame and keeps falling softly and steadily across the picture, the same amount for the whole clip; single flakes may drift in at the top edge and out at the bottom."
        case .glitter: "Small glitter sparkles are twinkling from the very first frame and keep twinkling slowly and gently, the same amount for the whole clip; each glint fades softly in and out, never all at once and never as a flash."
        case .sunRays: "Soft rays of sun are shining from the very first frame; they slowly and gently brighten and dim a little and back again, never flashing, while the overall brightness of the picture stays the same."
        }
    }

    /// In the fixed order, each once.
    static func ordered(_ effects: [ClipEffect]) -> [ClipEffect] { allCases.filter(effects.contains) }

    /// "the falling snow and the rays of sun"
    static func names(_ effects: [ClipEffect]) -> String {
        let n = ordered(effects).map(\.subject)
        return n.count < 2 ? n.first ?? "" : n.dropLast().joined(separator: ", ") + " and " + n[n.count - 1]
    }

    /// The prompt with the ticked effects asked for at the end (unchanged when none is ticked).
    public static func add(to prompt: String, _ effects: [ClipEffect]) -> String {
        guard !effects.isEmpty else { return prompt }
        return prompt + "\nAlso wanted, as an exception to anything above that asks for stillness or says nothing new may appear: " +
            ordered(effects).map(\.sentence).joined(separator: " ")
    }
}
