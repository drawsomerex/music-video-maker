// "Something moves from one spot to another": a bird from one branch to another, a deer across a meadow, a butterfly between flowers.
//
// A looping video sends the picture as both the first and the last frame, with a short instruction that says where the bird goes and that it comes
// back. In a paid test (10 s) that flew well. Drawing a second picture with the bird moved and patching it onto the first did not: the patch
// erased part of a branch, so it is not done. A music video sends the picture as the first frame and asks for a one-way flight (not yet tested),
// with an optional landing picture of your own as the last frame, used exactly as it is.
import Foundation

public enum Flight {
    /// The shortest looping flight clip: there, a short rest, and back.
    public static let loopSeconds = 10

    // What moves. Nothing typed (and every older project) means a bird.
    public static let quickMovers = ["bird", "butterfly", "dragonfly", "deer", "antelope", "squirrel"]

    private static let determiners = ["a", "an", "the", "one", "some", "several", "many", "few"]
    private static func words(_ mover: String?) -> [String] {
        (mover ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \n.,!?")).split(separator: " ").map(String.init)
    }

    /// The words for what moves, ready to follow "the": "A deer" → "deer", "" → "bird".
    public static func noun(_ mover: String?) -> String {
        var w = words(mover)
        while let first = w.first, determiners.contains(first.lowercased()) { w.removeFirst() }
        let t = w.joined(separator: " ")
        return t.isEmpty ? "bird" : t.prefix(1).lowercased() + t.dropFirst()
    }

    /// More than one of them ("butterflies", "two deer").
    public static func isPlural(_ mover: String?) -> Bool {
        let all = words(mover).map { $0.lowercased() }
        if let first = all.first, ["some", "several", "many", "few", "two", "three", "four", "five", "six"].contains(first) || Int(first).map({ $0 > 1 }) == true { return true }
        if all.count > 1, all[0] == "a", all[1] == "few" { return true }
        guard let last = noun(mover).lowercased().split(separator: " ").last.map(String.init) else { return false }
        if ["geese", "mice"].contains(last) { return true }
        return last.hasSuffix("s") && !["ss", "us", "is"].contains(where: last.hasSuffix)
    }

    /// "it" or "them".
    public static func pronoun(_ mover: String?) -> String { isPlural(mover) ? "them" : "it" }

    private enum Gait { case bird, flutter, dart, walk, run, hop, other }
    private static func gait(_ mover: String?) -> Gait {
        var last = noun(mover).lowercased().split(separator: " ").last.map(String.init) ?? "bird"
        if last == "geese" { last = "goose" } else if last.hasSuffix("ies") { last = String(last.dropLast(3)) + "y" }
        let kinds: [(Gait, [String])] = [
            (.bird, ["bird", "eagle", "hawk", "owl", "cardinal", "robin", "duck", "goose", "swan", "heron", "dove", "crow", "hummingbird", "gull", "seagull", "jay", "bluejay", "bluebird", "finch", "sparrow", "parrot", "pelican", "crane", "egret", "falcon"]),
            (.flutter, ["butterfly", "moth"]),
            (.dart, ["dragonfly", "damselfly", "bee", "bumblebee", "firefly"]),
            (.walk, ["deer", "doe", "buck", "fawn", "stag", "elk", "moose", "horse", "pony", "cow", "sheep", "lamb", "goat", "dog", "puppy", "cat", "kitten", "fox", "bear", "wolf", "bison", "buffalo", "elephant", "giraffe", "turtle"]),
            (.run, ["antelope", "gazelle", "pronghorn"]),
            (.hop, ["squirrel", "chipmunk", "rabbit", "bunny", "frog", "toad", "kangaroo"]),
        ]
        return kinds.first { $0.1.contains(last) || (last.hasSuffix("s") && $0.1.contains(String(last.dropLast()))) }?.0 ?? .other
    }

    /// Animals that go on the ground: for them "go once and stay there" is the usual choice (there and back needs two turnarounds).
    public static func isWalker(_ mover: String?) -> Bool { [.walk, .run, .hop].contains(gait(mover)) }

    private static func surroundings(_ effects: [ClipEffect]) -> String {
        (effects.isEmpty ? "The background, light and colours stay as in the picture" : "The background and colours stay as in the picture") + "; leaves or water may stir gently."
    }

    private static func solid(_ mover: String?) -> String {
        let n = noun(mover)
        return isPlural(mover)
            ? "The same \(n) the whole way, each one whole and solid"
            : "Exactly one \(n), whole and solid"
    }

    /// The clip instruction. No "stay in place", "slow motion" or "repeat" wording of any kind. A bird's wording is the paid-tested one.
    public static func clipPrompt(to: String, returning: Bool, mover: String = "", effects: [ClipEffect] = []) -> String {
        let route = spot(to, mover: mover)
        let routed = route.lowercased().hasPrefix("from ")
        let flight: String
        if noun(mover).lowercased() == "bird" {
            let from = routed ? route : "from its perch " + route
            flight = returning
                ? "The bird flies \(from), rests there a moment, then flies back to its perch. It takes off within the first second, with real wingbeats at natural speed, and ends exactly as in the first frame."
                : "The bird flies \(from) and lands there. It takes off within the first second, with real wingbeats at natural speed, and stays where it lands."
        } else {
            let n = noun(mover), many = isPlural(mover)
            func verb(_ one: String, _ more: String) -> String { many ? more : one }
            let (go, manner): (String, String) = switch gait(mover) {
            case .bird: (verb("flies", "fly"), "with real wingbeats at natural speed")
            case .flutter: (verb("flutters", "flutter"), "with light, uneven fluttering at natural speed")
            case .dart: (verb("darts", "dart"), "with quick wings, in short darts and brief pauses")
            case .walk: (verb("walks", "walk"), "on the ground, stepping naturally")
            case .run: (verb("runs", "run"), "on the ground, with a natural running stride")
            case .hop: (verb("hops", "hop"), "on the ground or along branches, in quick natural hops")
            case .other: (verb("moves", "move"), "at a natural speed")
            }
            let it = many ? "they" : "it"
            let from = routed ? route : "from where \(it) \(verb("is", "are")) " + route
            let setsOff = "\(many ? "They set" : "It sets") off within the first second, \(manner), in \(many ? "their" : "its") own natural way, facing where \(it) \(verb("goes", "go"))"
            flight = returning
                ? "The \(n) \(go) \(from), \(verb("pauses", "pause")) there a moment, then \(verb("turns", "turn")) and \(go) back to where \(it) started. \(setsOff), and \(verb("ends", "end")) exactly as in the first frame."
                : "The \(n) \(go) \(from) and \(verb("stops", "stop")) there. \(setsOff), and \(verb("stays", "stay")) there."
        }
        return ClipEffect.add(to: flight + " " + solid(mover) + ", visible the whole way: no copies, no ghosting, no fading out and reappearing. " +
            "Static locked camera: no pan, no tilt, no zoom, no cuts. " + surroundings(effects) + " No text.", effects)
    }

    static func spot(_ to: String, mover: String = "") -> String {
        let t = to.trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        if t.isEmpty { return "to another clearly visible \(noun(mover).lowercased() == "bird" ? "perch" : "spot") across the picture" }
        let low = t.lowercased()
        return ["to ", "from ", "onto ", "into ", "across ", "over ", "up ", "down "].contains(where: low.hasPrefix) ? t : "to " + t
    }

    /// The calm loop after a one-way flight. It never mentions the scene or where the bird came from: the landed picture itself says where it is.
    public static let restingPrompt = "The bird rests quietly exactly where it is in the picture: it breathes, turns its head a little and settles its feathers, and stays on the same spot for the whole clip. " +
        "It does not take off or move to another place. Exactly one bird, whole and solid: no copies, no ghosting. " +
        "Static locked camera: no pan, no tilt, no zoom, no cuts. The background, light and colours stay as in the picture; leaves or water may stir gently. The clip ends exactly as in the first frame. No text."

    /// The same for whatever moved, with any ticked effects.
    public static func resting(mover: String = "", effects: [ClipEffect] = []) -> String {
        if noun(mover).lowercased() == "bird" && effects.isEmpty { return restingPrompt }
        let many = isPlural(mover)
        let rests = many
            ? "The \(noun(mover)) rest quietly exactly where they are in the picture: they breathe and make only small natural movements, and stay on the same spot for the whole clip. They do not move to another place. "
            : "The \(noun(mover)) rests quietly exactly where it is in the picture: it breathes and makes only small natural movements, and stays on the same spot for the whole clip. It does not move to another place. "
        return ClipEffect.add(to: rests + solid(mover) + ": no copies, no ghosting. Static locked camera: no pan, no tilt, no zoom, no cuts. " +
            surroundings(effects) + " The clip ends exactly as in the first frame. No text.", effects)
    }

    /// The looping video's clip length with a flight: your choice, but at least 10 s (10 when you haven't chosen).
    public static func loopLength(_ chosen: Int?) -> Int { max(loopSeconds, OpenRouterVideo.clipSeconds(forSectionSeconds: Double(chosen ?? loopSeconds))) }
}
