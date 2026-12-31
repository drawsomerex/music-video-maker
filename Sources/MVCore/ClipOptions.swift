// One duration/quality contract for both music-picture clips and looping scenes.
import Foundation

public struct ClipOptions: Codable, Equatable, Sendable {
    /// nil matches the picture's section (music) or uses 15 seconds (loop projects).
    public var seconds: Int?
    public var sharp = false
    /// "Fly from one spot to another" for a music-video picture: where to (nil = off), the landing picture and the picture it was made from.
    public var flyTo: String? = nil, landing: String? = nil, landingFrom: String? = nil
    public init(seconds: Int? = nil, sharp: Bool = false) { self.seconds = seconds; self.sharp = sharp }
    public var resolution: String { sharp ? "2K" : "768p" }
    public func usedSeconds(section: Double = 15) -> Int { flyTo != nil ? Flight.legSeconds : [3, 5, 8, 15].contains(seconds ?? 0) ? seconds! : OpenRouterVideo.clipSeconds(forSectionSeconds: section) }
    /// TBC Mischief 2 supports 5, 10, or 15 seconds at 768p ($0.02/s).
    public func generatedSeconds(section: Double = 15) -> Int { OpenRouterVideo.clipSeconds(forSectionSeconds: Double(usedSeconds(section: section))) }
    public func price(perSecond768: Double, section: Double = 15) -> Double { Double(generatedSeconds(section: section)) * perSecond768 }
    public var durationExplanation: String { seconds == 3 ? "Use 3 seconds from a 5-second order; the price covers all 5 seconds." : "The price covers the generated clip. End-to-start blending overlaps part of the clip, shortening the repeat interval." }
}
