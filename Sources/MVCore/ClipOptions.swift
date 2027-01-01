// One duration/quality contract for both music-picture clips and looping scenes.
import Foundation

public struct ClipOptions: Codable, Equatable, Sendable {
    /// nil matches the picture's section (music) or uses 15 seconds (loop projects).
    public var seconds: Int?
    public var sharp = false
    /// The choice "Plays once (does what you describe)" instead of "Loops (repeats smoothly)" (nil = loops), and the words typed for it.
    public var once: Bool? = nil, onceText: String? = nil
    public var motion: String? = nil            // loops under a music-video picture: "What moves" (optional)
    public var flyTo: String? = nil             // only in paid orders placed by older versions: such a clip is kept whole
    public var effects: [ClipEffect]? = nil     // falling snow, glitter, rays of sun (loops only), ticked in an older version
    public var effectsOff: [ClipEffect]? = nil  // effects you turned off although the words ask for them
    public var keepKind: Bool? = nil            // keep "Loops" or "Plays once" as picked, whatever the words suggest
    public init(seconds: Int? = nil, sharp: Bool = false) { self.seconds = seconds; self.sharp = sharp }
    /// TBC Mischief 2 makes clips at 768p only. (`sharp` is kept so older projects still open; it changes nothing.)
    public var resolution: String { OpenRouterVideo.resolution }
    /// The length ordered, used and billed: one of the lengths the video maker offers (older 3 and 8 second choices become 5 and 10).
    public func generatedSeconds(section: Double = 15) -> Int {
        OpenRouterVideo.clipSeconds(forSectionSeconds: seconds.map(Double.init) ?? section)
    }
    public func usedSeconds(section: Double = 15) -> Int { generatedSeconds(section: section) }
    public func price(perSecond768: Double, section: Double = 15) -> Double { Double(generatedSeconds(section: section)) * perSecond768 }
    public static let durationExplanation = "You pay for the whole clip. In a looping video the end blends into the start unless they already match."
}
