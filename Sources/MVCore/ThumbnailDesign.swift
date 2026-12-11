// The thumbnail editor's data: ONE small description of how a thumbnail looks (layout, picture crop, light, every piece of text, the logo and the extras).
// `nil` (what every project made before the editor has) means "the app's own design", which draws exactly what version 2.0.15 drew.
// Everything here is plain data with no drawing: the drawing is `ThumbnailRenderer`, shared by the live preview and the saved JPEG.
import Foundation
import CoreGraphics
import AppKit

// MARK: pieces

/// How one piece of text looks. Every field is optional: nil = "the normal one for this piece", so only what you changed is stored.
public struct ThumbTextStyle: Codable, Equatable {
    public var font: String?          // a ThumbFonts id
    public var size: Double?          // 1 = normal; 1.5 = half as big again
    public var color: String?         // "#RRGGBB"
    public var look: String?          // plain, shadow, outline, glow
    public var strength: Double?      // how strong the look is (0...2, normal 1)
    public var effectColor: String?   // the outline's or glow's colour
    public var align: String?         // auto (follows the layout), left, center, right
    public var caps: Bool?            // ALL CAPITALS
    public var backing: String?       // a coloured label behind the words ("none" = no label)
    public var opacity: Double?
    public var dx: Double?, dy: Double?   // moved from where the layout puts it, as a share of the picture's width / height
    public init() {}
}

/// Picture light. nil = the app's normal.
public struct ThumbLook: Codable, Equatable {
    public var brightness: Double?    // -0.4...0.4, normal 0
    public var contrast: Double?      // 0.6...1.6, normal 1
    public var saturation: Double?    // 0...2, normal 1
    public var vignette: Double?      // darker edges 0...0.8, normal 0.35
    public var shade: Double?         // darker behind the words 0...1, normal 0.72
    public var blur: Double?          // soften everything but the main thing 0...1, normal 0
    public init() {}
    public var isNeutralForPicture: Bool { (brightness ?? 0) == 0 && (contrast ?? 1) == 1 && (saturation ?? 1) == 1 && (blur ?? 0) == 0 }
}

public struct ThumbLogoStyle: Codable, Equatable {
    public var show: Bool?            // nil = shown
    public var size: Double?          // 1 = normal
    public var opacity: Double?       // normal 0.9
    public var dx: Double?, dy: Double?
    public init() {}
}

/// Extra words (a "NEW", a place name…), placed by their centre.
public struct ThumbExtraText: Codable, Equatable, Identifiable {
    public var id: String
    public var text: String
    public var style: ThumbTextStyle
    public var x: Double, y: Double   // centre, 0...1 from the top left
    public var width: Double          // widest the words may be, as a share of the picture's width
    public init(id: String = UUID().uuidString, text: String = "Your words", style: ThumbTextStyle = ThumbTextStyle(), x: Double = 0.5, y: Double = 0.5, width: Double = 0.4) {
        self.id = id; self.text = text; self.style = style; self.x = x; self.y = y; self.width = width
    }
    enum CodingKeys: String, CodingKey { case id, text, style, x, y, width }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        style = try c.decodeIfPresent(ThumbTextStyle.self, forKey: .style) ?? ThumbTextStyle()
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0.5; y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0.5
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 0.4
    }
}

/// A shape or a picture laid on the thumbnail.
public struct ThumbSticker: Codable, Equatable, Identifiable {
    public static let kinds = ["arrow", "ring", "box", "star", "picture"]
    public var id: String
    public var kind: String           // arrow, ring, box, star, picture
    public var file: String?          // for a picture: its file name in the project's "thumbnail-extras" folder
    public var color: String
    public var x: Double, y: Double   // centre
    public var width: Double          // share of the picture's width
    public var opacity: Double
    public init(id: String = UUID().uuidString, kind: String = "arrow", file: String? = nil, color: String = "#FFD633", x: Double = 0.5, y: Double = 0.5, width: Double = 0.18, opacity: Double = 1) {
        self.id = id; self.kind = kind; self.file = file; self.color = color; self.x = x; self.y = y; self.width = width; self.opacity = opacity
    }
    enum CodingKeys: String, CodingKey { case id, kind, file, color, x, y, width, opacity }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "arrow"
        file = try c.decodeIfPresent(String.self, forKey: .file)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#FFD633"
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0.5; y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0.5
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 0.18; opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
    }
}

// MARK: the design

public struct ThumbnailDesign: Codable, Equatable {
    public var version = 1
    public var layout: String?        // nil/"auto", left, right, center, bottom, band
    public var pictureFile: String?   // nil = the automatic picture; else a file name in the project (or a full path)
    public var zoom: Double?          // 1...4
    public var panX: Double?, panY: Double?   // the part of the picture that sits in the middle, 0...1 from the top left
    public var flipped: Bool?
    public var bandColor: String?     // the coloured band's colour (layout "band")
    public var look = ThumbLook()
    public var title = ThumbTextStyle(), badge = ThumbTextStyle(), line = ThumbTextStyle()
    public var logo = ThumbLogoStyle()
    public var extras: [ThumbExtraText] = []
    public var stickers: [ThumbSticker] = []
    public init() {}

    enum CodingKeys: String, CodingKey { case version, layout, pictureFile, zoom, panX, panY, flipped, bandColor, look, title, badge, line, logo, extras, stickers }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        layout = try c.decodeIfPresent(String.self, forKey: .layout); pictureFile = try c.decodeIfPresent(String.self, forKey: .pictureFile)
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom); panX = try c.decodeIfPresent(Double.self, forKey: .panX); panY = try c.decodeIfPresent(Double.self, forKey: .panY)
        flipped = try c.decodeIfPresent(Bool.self, forKey: .flipped); bandColor = try c.decodeIfPresent(String.self, forKey: .bandColor)
        look = try c.decodeIfPresent(ThumbLook.self, forKey: .look) ?? ThumbLook()
        title = try c.decodeIfPresent(ThumbTextStyle.self, forKey: .title) ?? ThumbTextStyle()
        badge = try c.decodeIfPresent(ThumbTextStyle.self, forKey: .badge) ?? ThumbTextStyle()
        line = try c.decodeIfPresent(ThumbTextStyle.self, forKey: .line) ?? ThumbTextStyle()
        logo = try c.decodeIfPresent(ThumbLogoStyle.self, forKey: .logo) ?? ThumbLogoStyle()
        extras = try c.decodeIfPresent([ThumbExtraText].self, forKey: .extras) ?? []
        stickers = try c.decodeIfPresent([ThumbSticker].self, forKey: .stickers) ?? []
    }

    public var layoutID: String { ThumbLayout.ids.contains(layout ?? "") ? layout! : "auto" }
    /// This design with the picture choice and crop forgotten (used for each song's own video, whose picture is its own).
    public var withoutPicture: ThumbnailDesign { var d = self; d.pictureFile = nil; d.zoom = nil; d.panX = nil; d.panY = nil; d.flipped = nil; return d }
    /// The design as a reusable "look": no picture, no extra words, no pictures laid on it.
    public var asReusableLook: ThumbnailDesign {
        var d = withoutPicture; d.extras = []; d.stickers.removeAll { $0.kind == "picture" }
        return d
    }
    /// The part of the design that is movable/changeable per element: has the user changed anything at all?
    public var isDefault: Bool { self == ThumbnailDesign() }

    public func style(for element: String) -> ThumbTextStyle? {
        switch element { case "title": return title; case "badge": return badge; case "line": return line
        default: if element.hasPrefix("text:") { return extras.first { "text:" + $0.id == element }?.style }; return nil }
    }
    public mutating func setStyle(_ s: ThumbTextStyle, for element: String) {
        switch element { case "title": title = s; case "badge": badge = s; case "line": line = s
        default: if element.hasPrefix("text:"), let i = extras.firstIndex(where: { "text:" + $0.id == element }) { extras[i].style = s } }
    }

    /// Puts an element back where the layout puts it and how it normally looks ("Reset this").
    public mutating func reset(_ element: String) {
        switch element {
        case "title": title = ThumbTextStyle(); case "badge": badge = ThumbTextStyle(); case "line": line = ThumbTextStyle()
        case "logo": logo = ThumbLogoStyle()
        case "picture": zoom = nil; panX = nil; panY = nil; flipped = nil
        default:
            if element.hasPrefix("text:"), let i = extras.firstIndex(where: { "text:" + $0.id == element }) { extras[i].style = ThumbTextStyle(); extras[i].x = 0.5; extras[i].y = 0.5; extras[i].width = 0.4 }
            if element.hasPrefix("sticker:"), let i = stickers.firstIndex(where: { "sticker:" + $0.id == element }) { stickers[i].x = 0.5; stickers[i].y = 0.5; stickers[i].width = 0.18 }
        }
    }
}

/// The words drawn on the thumbnail (after "automatic" has been filled in). nil or empty = not drawn.
public struct ThumbnailWords: Equatable {
    public var title: String?, badge: String?, line: String?
    public init(title: String? = nil, badge: String? = nil, line: String? = nil) { self.title = title; self.badge = badge; self.line = line }
    public init(_ r: (title: String?, badge: String?, line: String?)) { title = r.title; badge = r.badge; line = r.line }
}

// MARK: layouts, fonts, colours

public enum ThumbLayout {
    public static let ids = ["auto", "left", "right", "center", "bottom", "band"]
}

public enum ThumbPalette {
    public static let colors: [(name: String, hex: String)] = [
        ("White", "#FFFFFF"), ("Cream", "#FFF1C9"), ("Yellow", "#FFD633"), ("Orange", "#FF9A2E"), ("Red", "#F2455B"),
        ("Pink", "#FF7BAC"), ("Sky blue", "#5CC8FF"), ("Green", "#5EDB8A"), ("Black", "#141414"), ("Navy", "#16213E"),
    ]
    public static func rgb(_ hex: String, fallback: (Double, Double, Double) = (1, 1, 1)) -> (r: Double, g: Double, b: Double) {
        var s = hex.trimmingCharacters(in: .whitespaces); if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
        return (Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
    public static func cg(_ hex: String, alpha: Double = 1) -> CGColor { let c = rgb(hex); return CGColor(red: c.r, green: c.g, blue: c.b, alpha: alpha) }
    public static func ns(_ hex: String, alpha: Double = 1) -> NSColor { let c = rgb(hex); return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha) }
    public static func hex(r: Double, g: Double, b: Double) -> String { String(format: "#%02X%02X%02X", Int((clamp01(r) * 255).rounded()), Int((clamp01(g) * 255).rounded()), Int((clamp01(b) * 255).rounded())) }
}

/// A short, friendly list of fonts that every Mac has. A missing one quietly falls back to the rounded font.
public enum ThumbFonts {
    public struct Face { public let id: String, name: String; let heavy: String?, regular: String?, design: NSFontDescriptor.SystemDesign? }
    public static let all: [Face] = [
        Face(id: "rounded", name: "Rounded", heavy: nil, regular: nil, design: .rounded),
        Face(id: "clean", name: "Clean", heavy: "AvenirNext-Heavy", regular: "AvenirNext-DemiBold", design: nil),
        Face(id: "serif", name: "Storybook", heavy: nil, regular: nil, design: .serif),
        Face(id: "classic", name: "Classic", heavy: "Georgia-Bold", regular: "Georgia", design: nil),
        Face(id: "poster", name: "Poster", heavy: "Impact", regular: "Impact", design: nil),
        Face(id: "tall", name: "Tall", heavy: "AvenirNextCondensed-Heavy", regular: "AvenirNextCondensed-DemiBold", design: nil),
        Face(id: "marker", name: "Marker", heavy: "MarkerFelt-Wide", regular: "MarkerFelt-Thin", design: nil),
        Face(id: "typewriter", name: "Typewriter", heavy: "AmericanTypewriter-Bold", regular: "AmericanTypewriter", design: nil),
        Face(id: "elegant", name: "Elegant", heavy: "Didot-Bold", regular: "Didot", design: nil),
    ]
    public static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? "Rounded" }
    /// The font for a picker button that shows the name in its own typeface.
    public static func preview(_ id: String, size: CGFloat) -> NSFont { font(id, size: size, weight: .bold) }
    static func font(_ id: String, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        guard let f = all.first(where: { $0.id == id }) else { return roundedFont(size: size, weight: weight) }
        if let d = f.design { return d == .serif ? serifFont(size: size, weight: weight) : roundedFont(size: size, weight: weight) }
        let ps = weight.rawValue >= NSFont.Weight.bold.rawValue ? f.heavy : f.regular
        return ps.flatMap { NSFont(name: $0, size: size) } ?? roundedFont(size: size, weight: weight)
    }
}

// MARK: picture crop

public enum ThumbnailCrop {
    public static let maxZoom = 4.0
    /// Where the whole picture is drawn inside the frame (top-left origin): it always covers the frame, so no empty edge ever shows.
    /// zoom 1 = just filling the frame; (panX, panY) = the part of the picture that sits in the middle.
    public static func rect(imageW iw: Double, imageH ih: Double, frameW W: Double, frameH H: Double, zoom: Double, panX: Double, panY: Double) -> CGRect {
        let z = min(maxZoom, max(1, zoom.isFinite ? zoom : 1)), s = max(W / iw, H / ih) * z
        let w = iw * s, h = ih * s
        let px = clamp01(panX.isFinite ? panX : 0.5), py = clamp01(panY.isFinite ? panY : 0.5)
        let x = min(0, max(W - w, W / 2 - px * w)), y = min(0, max(H - h, H / 2 - py * h))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: guides for the preview (never drawn into the saved thumbnail)

public enum ThumbnailGuides {
    /// Approximate (YouTube changes these): the part of the picture the length label covers, and the edge phones and TVs may crop.
    public static let durationBadge = CGRect(x: 0.84, y: 0.875, width: 0.15, height: 0.105)   // normalised, top-left origin
    public static let safeInset = 0.05
    public static var safeArea: CGRect { CGRect(x: safeInset, y: safeInset, width: 1 - 2 * safeInset, height: 1 - 2 * safeInset) }
    /// The smallest size words should have, in pixels of the smallest place the thumbnail is shown (the search result, about 168 px wide).
    public static let smallestWidth = 168.0, smallestLegibleText = 9.0
}

// MARK: snapping while dragging

public enum ThumbnailSnap {
    public struct Result: Equatable { public var dx = 0.0, dy = 0.0; public var xGuide: Double?, yGuide: Double? }
    /// How far to nudge a dragged box (normalised rect) so that its left/middle/right (top/middle/bottom) meets a guide that is closer than `threshold`.
    /// Guides: the middle, the thirds, the safe-area edges, and (`otherX`/`otherY`) the edges and middles of the other pieces.
    public static func snap(_ r: CGRect, threshold: Double, otherX: [Double] = [], otherY: [Double] = []) -> Result {
        let gx = [0.5, 1.0 / 3, 2.0 / 3, ThumbnailGuides.safeInset, 1 - ThumbnailGuides.safeInset] + otherX
        let gy = [0.5, 1.0 / 3, 2.0 / 3, ThumbnailGuides.safeInset, 1 - ThumbnailGuides.safeInset] + otherY
        func best(_ points: [Double], _ guides: [Double]) -> (shift: Double, guide: Double)? {
            var out: (Double, Double)?
            for p in points { for g in guides { let d = g - p; if abs(d) <= threshold && (out == nil || abs(d) < abs(out!.0)) { out = (d, g) } } }
            return out
        }
        var res = Result()
        if let b = best([r.minX, r.midX, r.maxX], gx) { res.dx = b.shift; res.xGuide = b.guide }
        if let b = best([r.minY, r.midY, r.maxY], gy) { res.dy = b.shift; res.yGuide = b.guide }
        return res
    }
    /// Keeps a box inside the picture (so a piece can never be lost off the edge).
    public static func clamped(_ r: CGRect) -> CGRect {
        var o = r; o.origin.x = min(max(0, o.origin.x), max(0, 1 - o.width)); o.origin.y = min(max(0, o.origin.y), max(0, 1 - o.height)); return o
    }
    /// The smallest piece under the point, so a small word on top of a big one can still be picked. `frames` are normalised; nil = nothing there.
    public static func hit(_ p: CGPoint, frames: [String: CGRect], among ids: [String]) -> String? {
        ids.compactMap { id -> (String, Double)? in
            guard let f = frames[id], f.insetBy(dx: -0.006, dy: -0.006).contains(p) else { return nil }
            return (id, Double(f.width * f.height))
        }.min { $0.1 < $1.1 }?.0
    }
}

// MARK: undo / redo

/// An undo list for any small value. Quick changes of the same kind (a slider being dragged) count as one step.
public struct ThumbnailHistory<T: Equatable> {
    public private(set) var current: T
    private var past: [T] = [], future: [T] = []
    private var lastGroup: String?, lastTime = Date.distantPast
    public let original: T
    public init(_ value: T) { current = value; original = value }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public mutating func set(_ v: T, group: String? = nil, now: Date = Date()) {
        guard v != current else { return }
        if let g = group, g == lastGroup, now.timeIntervalSince(lastTime) < 1.2, !past.isEmpty {
            current = v                                   // the same drag, still going: one step
        } else {
            past.append(current); if past.count > 100 { past.removeFirst() }
            current = v
        }
        future.removeAll(); lastGroup = group; lastTime = now
    }
    public mutating func undo() { guard let p = past.popLast() else { return }; future.append(current); current = p; lastGroup = nil }
    public mutating func redo() { guard let f = future.popLast() else { return }; past.append(current); current = f; lastGroup = nil }
    public mutating func reset(to v: T) { current = v; past = []; future = []; lastGroup = nil }
}
