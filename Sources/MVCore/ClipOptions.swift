// One duration/quality contract for both music-picture clips and looping scenes.
import Foundation

public struct ClipOptions: Codable, Equatable, Sendable {
    /// nil matches the picture's section (music) or uses 15 seconds (loop projects).
    public var seconds: Int?
    public var sharp = false
    /// "Something moves from one spot to another": where to (nil = off); for a music video, your own landing picture and the picture it belongs to.
    public var flyTo: String? = nil, landing: String? = nil, landingFrom: String? = nil
    public var mover: String? = nil             // what moves (nil or empty = a bird)
    public var effects: [ClipEffect]? = nil     // falling snow, glitter, rays of sun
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
