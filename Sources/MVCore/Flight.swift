// "Fly from one spot to another" (a bird from one branch to another).
//
// A looping video sends the picture as both the first and the last frame, with a short instruction that says where the bird goes and that it comes
// back. In a paid test (10 s) that flew well. Drawing a second picture with the bird moved and patching it onto the first did not: the patch
// erased part of a branch, so it is not done. A music video sends the picture as the first frame and asks for a one-way flight (not yet tested),
// with an optional landing picture of your own as the last frame, used exactly as it is.
import Foundation

public enum Flight {
    /// The shortest looping flight clip: there, a short rest, and back.
    public static let loopSeconds = 10

    /// The clip instruction. No "stay in place", "slow motion" or "repeat" wording of any kind.
    public static func clipPrompt(to: String, returning: Bool) -> String {
        let route = spot(to)
        let from = route.lowercased().hasPrefix("from ") ? route : "from its perch " + route
        let flight = returning
            ? "The bird flies \(from), rests there a moment, then flies back to its perch. It takes off within the first second, with real wingbeats at natural speed, and ends exactly as in the first frame."
            : "The bird flies \(from) and lands there. It takes off within the first second, with real wingbeats at natural speed, and stays where it lands."
        return flight + " Exactly one bird, whole and solid, visible the whole way: no copies, no ghosting, no fading out and reappearing. " +
            "Static locked camera: no pan, no tilt, no zoom, no cuts. The background, light and colours stay as in the picture; leaves or water may stir gently. No text."
    }

    static func spot(_ to: String) -> String {
        let t = to.trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        if t.isEmpty { return "to another clearly visible perch across the picture" }
        let low = t.lowercased()
        return ["to ", "from ", "onto ", "into ", "across ", "over ", "up ", "down "].contains(where: low.hasPrefix) ? t : "to " + t
    }

    /// The calm loop after a one-way flight. It never mentions the scene or where the bird came from: the landed picture itself says where it is.
    public static let restingPrompt = "The bird rests quietly exactly where it is in the picture: it breathes, turns its head a little and settles its feathers, and stays on the same spot for the whole clip. " +
        "It does not take off or move to another place. Exactly one bird, whole and solid: no copies, no ghosting. " +
        "Static locked camera: no pan, no tilt, no zoom, no cuts. The background, light and colours stay as in the picture; leaves or water may stir gently. The clip ends exactly as in the first frame. No text."

    /// The looping video's clip length with a flight: your choice, but at least 10 s (10 when you haven't chosen).
    public static func loopLength(_ chosen: Int?) -> Int { max(loopSeconds, OpenRouterVideo.clipSeconds(forSectionSeconds: Double(chosen ?? loopSeconds))) }
}
