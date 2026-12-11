// "Looks": ready-made thumbnail designs the user clicks (each shown as a live miniature of their own picture and words),
// and "My saved looks" kept in the app's support folder, so a favourite look can be used again on any video.
import Foundation
import CoreGraphics

public struct ThumbPreset: Identifiable {
    public let id: String, name: String, blurb: String
    let make: (inout ThumbnailDesign) -> Void
    /// The design with this look applied. The words, the picture and its crop, the logo and anything laid on are kept; placement, fonts, colours and shade follow the look.
    public func applied(to d: ThumbnailDesign) -> ThumbnailDesign {
        var o = ThumbnailDesign()
        o.pictureFile = d.pictureFile; o.zoom = d.zoom; o.panX = d.panX; o.panY = d.panY; o.flipped = d.flipped
        o.logo = d.logo; o.extras = d.extras; o.stickers = d.stickers
        o.look.brightness = d.look.brightness; o.look.contrast = d.look.contrast; o.look.saturation = d.look.saturation; o.look.blur = d.look.blur
        make(&o)
        return o
    }
}

public enum ThumbnailPresets {
    public static let all: [ThumbPreset] = [
        ThumbPreset(id: "auto", name: "The app's choice", blurb: "Puts the words where the picture is quietest.") { _ in },
        ThumbPreset(id: "left", name: "Words on the left", blurb: "The words sit on the left side.") { $0.layout = "left" },
        ThumbPreset(id: "right", name: "Words on the right", blurb: "The words sit on the right side.") { $0.layout = "right" },
        ThumbPreset(id: "middle", name: "Big words in the middle", blurb: "Large words across the middle, with an outline.") {
            $0.layout = "center"; $0.title.size = 1.1; $0.title.look = "outline"; $0.title.strength = 1; $0.line.look = "outline"; $0.look.shade = 0.6
        },
        ThumbPreset(id: "bottom", name: "Words along the bottom", blurb: "The words sit low, leaving the picture clear.") { $0.layout = "bottom" },
        ThumbPreset(id: "band", name: "Words on a coloured band", blurb: "A solid band across the bottom holds the words.") { $0.layout = "band"; $0.bandColor = "#16213E" },
        ThumbPreset(id: "yellow", name: "Bold yellow", blurb: "Big yellow words with a dark outline: easy to read when small.") {
            $0.layout = "left"; $0.title.font = "poster"; $0.title.color = "#FFD633"; $0.title.look = "outline"; $0.title.strength = 1.2; $0.title.size = 1.05
            $0.badge.backing = "#F2455B"; $0.badge.color = "#FFFFFF"; $0.line.font = "tall"; $0.line.look = "outline"; $0.look.shade = 0.55
        },
        ThumbPreset(id: "soft", name: "Soft and calm", blurb: "Gentle storybook letters and a light shade.") {
            $0.layout = "left"; $0.title.font = "serif"; $0.title.look = "shadow"; $0.title.strength = 0.6; $0.line.font = "serif"; $0.badge.font = "serif"
            $0.badge.backing = "#FFF1C9"; $0.look.shade = 0.45; $0.look.vignette = 0.2
        },
        ThumbPreset(id: "poster", name: "Poster", blurb: "Centred capital letters, like a film or concert poster.") {
            $0.layout = "center"; $0.title.font = "classic"; $0.title.caps = true; $0.title.color = "#FFF1C9"; $0.title.size = 0.9; $0.line.font = "classic"; $0.line.caps = true; $0.line.size = 0.8
            $0.badge.backing = "none"; $0.badge.color = "#FFF1C9"; $0.badge.font = "classic"; $0.look.shade = 0.7
        },
        ThumbPreset(id: "glow", name: "Glowing", blurb: "Clean letters with a soft blue glow.") {
            $0.layout = "left"; $0.title.font = "clean"; $0.title.look = "glow"; $0.title.effectColor = "#5CC8FF"; $0.title.strength = 1; $0.line.font = "clean"; $0.badge.backing = "#5CC8FF"; $0.look.shade = 0.5
        },
    ]
    public static func preset(_ id: String) -> ThumbPreset? { all.first { $0.id == id } }
}

// MARK: My saved looks

public struct SavedThumbLook: Codable, Equatable, Identifiable {
    public var id: String, name: String, design: ThumbnailDesign
    public var date: Date
}

/// The looks you saved, kept as one small file (no secrets, nothing about any project). `url` is a parameter so tests never touch the real one.
public struct ThumbnailLooks: Codable, Equatable {
    public var looks: [SavedThumbLook] = []
    public var defaultID: String?             // "Use for all my videos"
    public init() {}
    enum CodingKeys: String, CodingKey { case looks, defaultID }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        looks = try c.decodeIfPresent([SavedThumbLook].self, forKey: .looks) ?? []; defaultID = try c.decodeIfPresent(String.self, forKey: .defaultID)
    }
    public static var standardURL: URL {
        if let t = ProcessInfo.processInfo.environment["MV_TEST_PREFS"] { return FileManager.default.temporaryDirectory.appendingPathComponent("mv-test-thumbnail-looks-\(t).json") }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MusicVideo/thumbnail-looks.json")
    }
    public static func load(from url: URL = standardURL) -> ThumbnailLooks {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        guard let d = try? Data(contentsOf: url), let v = try? dec.decode(ThumbnailLooks.self, from: d) else { return ThumbnailLooks() }
        return v
    }
    public func save(to url: URL = standardURL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601
        if let d = try? e.encode(self) { try? d.write(to: url, options: .atomic) }
    }
    @discardableResult public mutating func add(name: String, design: ThumbnailDesign, now: Date = Date()) -> SavedThumbLook {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let l = SavedThumbLook(id: UUID().uuidString, name: n.isEmpty ? "My look \(looks.count + 1)" : n, design: design.asReusableLook, date: now)
        looks.append(l); return l
    }
    public mutating func delete(_ id: String) { looks.removeAll { $0.id == id }; if defaultID == id { defaultID = nil } }
    public var defaultDesign: ThumbnailDesign? { defaultID.flatMap { id in looks.first { $0.id == id }?.design } }
    /// The design to draw for a project: its own, or (when it has none) the look you chose for all your videos, or nil = the app's own.
    public static func effective(_ own: ThumbnailDesign?) -> ThumbnailDesign? { own ?? load().defaultDesign }
    /// Applies a saved look to a design: its style, with this video's picture, words and extra words kept.
    public static func apply(_ look: SavedThumbLook, to d: ThumbnailDesign) -> ThumbnailDesign {
        var o = look.design
        o.pictureFile = d.pictureFile; o.zoom = d.zoom; o.panX = d.panX; o.panY = d.panY; o.flipped = d.flipped
        o.extras = d.extras
        return o
    }
}

// MARK: readability

public enum ThumbnailChecks {
    /// WCAG-style contrast ratio between two colours (1...21).
    public static func contrast(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
        func lum(_ c: (r: Double, g: Double, b: Double)) -> Double {
            func f(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b)
        }
        let l1 = lum(a), l2 = lum(b); return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
    /// The average colour of a part (normalised rect, top-left) of a picture.
    public static func averageColor(_ img: CGImage, in r: CGRect) -> (r: Double, g: Double, b: Double) {
        let box = CGRect(x: r.minX * Double(img.width), y: r.minY * Double(img.height), width: r.width * Double(img.width), height: r.height * Double(img.height)).integral.intersection(CGRect(x: 0, y: 0, width: img.width, height: img.height))
        guard !box.isNull, box.width >= 1, let crop = img.cropping(to: box) else { return (0.5, 0.5, 0.5) }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return (0.5, 0.5, 0.5) }
        ctx.interpolationQuality = .medium; ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(px[0]) / 255, Double(px[1]) / 255, Double(px[2]) / 255)
    }
    public struct Problem: Equatable { public var element: String, message: String }
    /// What would be hard to read, or in the way, in the smallest places the thumbnail is shown.
    public static func problems(_ out: ThumbnailRenderer.Output, design: ThumbnailDesign?) -> [Problem] {
        var found: [Problem] = []
        let d = design ?? ThumbnailDesign()
        for id in ["title", "line", "badge"] {
            guard let f = out.frames[id], let px = out.textPx[id] else { continue }
            if id == "line" && px >= Double(out.image.height) * 0.03 { continue }          // the line under the title is meant to be small
            let small = px * ThumbnailGuides.smallestWidth / Double(out.width)
            let isMain = id == "title"
            if small < ThumbnailGuides.smallestLegibleText * (isMain ? 1 : 0.8) { found.append(Problem(element: id, message: isMain ? "At the small search size the title is hard to read: try Bigger." : "This is very small in a search result.")); continue }
            let r = ThumbnailRenderer.resolve(d.style(for: id) ?? ThumbTextStyle(), role: id)
            if r.backing != nil { continue }
            let bg = averageColor(out.base, in: f), fg = ThumbPalette.rgb(r.color)
            if contrast(fg, bg) < 3 && r.look != "outline" { found.append(Problem(element: id, message: "These words blend into the picture: try a darker shade, an outline, or another colour.")) }
        }
        for id in out.frames.keys.sorted() where id == "title" || id == "line" || id == "badge" || id.hasPrefix("text:") {
            if let f = out.frames[id], f.intersects(ThumbnailGuides.durationBadge) { found.append(Problem(element: id, message: "This is under the length label YouTube puts in the bottom right corner.")) }
        }
        return found
    }
    /// "Make words easier to read": a stronger shade, an outline, and one step bigger title.
    public static func easierToRead(_ d: ThumbnailDesign) -> ThumbnailDesign {
        var o = d
        o.look.shade = min(1, (d.look.shade ?? 0.72) + 0.2)
        for id in ["title", "line"] { var s = o.style(for: id) ?? ThumbTextStyle(); if (s.look ?? "shadow") != "outline" { s.look = "outline"; s.strength = 1 }; if id == "title" { s.size = min(2, (s.size ?? 1) * 1.15) }; o.setStyle(s, for: id) }
        return o
    }
    /// Moves every piece of text that sits under the length label up and left until it clears it.
    public static func clearOfDurationBadge(_ d: ThumbnailDesign, frames: [String: CGRect]) -> ThumbnailDesign {
        var o = d
        for id in ["title", "line", "badge"] {
            guard let f = frames[id], f.intersects(ThumbnailGuides.durationBadge) else { continue }
            var s = o.style(for: id) ?? ThumbTextStyle(); s.dy = (s.dy ?? 0) - (f.maxY - ThumbnailGuides.durationBadge.minY + 0.01); o.setStyle(s, for: id)
        }
        return o
    }
}
