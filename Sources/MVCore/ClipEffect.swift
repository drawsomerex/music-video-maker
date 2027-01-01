// Things that move where they are: falling snow, glitter and rays of sun. Switched on by the scene's words for a clip that loops, in a looping video
// and under a music-video picture (see WordTriggers.swift).
import Foundation

public enum ClipEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case snow, glitter, sunRays
    public var id: String { rawValue }
    public var label: String {
        switch self { case .snow: "Falling snow"; case .glitter: "Glitter and sparkles"; case .sunRays: "Rays of sun" }
    }
    var sentence: String {
        switch self {
        case .snow: "Snow falls softly and steadily across the picture, the same amount for the whole clip; single flakes drift in at the top edge and out at the bottom."
        case .glitter: "Small glitter sparkles twinkle slowly and gently, the same amount for the whole clip; each glint fades softly in and out at its own moment."
        case .sunRays: "Soft rays of sun shine through the scene, slowly and gently brightening and dimming a little while the overall brightness of the picture stays the same."
        }
    }

    /// In the fixed order, each once.
    static func ordered(_ effects: [ClipEffect]) -> [ClipEffect] { allCases.filter(effects.contains) }
}
