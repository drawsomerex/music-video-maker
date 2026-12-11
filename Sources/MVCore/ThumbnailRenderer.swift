// The ONE function that draws a thumbnail. The live preview in the editor and the saved JPEG both come from `ThumbnailRenderer.render`,
// so what you see is exactly what is saved. With no design (nil) it draws what version 2.0.15 drew.
// Coordinates inside are top-left, like the screen; Core Graphics itself draws from the bottom, so rects are flipped when drawn.
import Foundation
import CoreGraphics
import CoreText
import CoreImage
import AppKit
import ImageIO

public enum ThumbnailRenderer {
    public struct Output {
        public var image: CGImage                  // the finished thumbnail
        public var base: CGImage                   // the picture with its light and shade, before any words (for the readability check)
        public var frames: [String: CGRect]        // where each piece is, 0...1 from the top left: title, badge, line, logo, text:<id>, sticker:<id>
        public var textPx: [String: Double]        // the size of each text, in pixels of `image`
        public var width: Int { image.width }
    }

    public static func loadSource(_ url: URL) -> CGImage? { loadImage(url, maxPixel: 2400) }
    public static func loadLogo(_ url: URL) -> CGImage? { loadImage(url, maxPixel: 600) }

    /// The folder (inside a project) that holds pictures laid on the thumbnail.
    public static let extrasFolder = "thumbnail-extras"
    public static func loadAssets(_ d: ThumbnailDesign?, dir: URL?) -> [String: CGImage] {
        var out: [String: CGImage] = [:]
        guard let d, let dir else { return out }
        for s in d.stickers where s.kind == "picture" { if let f = s.file, out[f] == nil, let im = loadImage(dir.appendingPathComponent(extrasFolder).appendingPathComponent(f), maxPixel: 1200) { out[f] = im } }
        return out
    }
    /// The picture file the design chooses (a name inside the project, or a full path), or `fallback` when there is no choice or it is gone.
    public static func pictureURL(_ d: ThumbnailDesign?, fallback: URL, dir: URL?) -> URL {
        guard let f = d?.pictureFile, !f.isEmpty else { return fallback }
        let u = f.hasPrefix("/") ? URL(fileURLWithPath: f) : dir?.appendingPathComponent(f)
        if let u, FileManager.default.fileExists(atPath: u.path) { return u }
        return fallback
    }

    // MARK: caches (so dragging a word does not redraw the picture or measure the words again)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var textCache: [String: CGImage] = [:]
    nonisolated(unsafe) private static var baseCache: [(key: String, image: CGImage, source: CGImage)] = []
    nonisolated(unsafe) private static var subjectCache: [(source: CGImage, points: [CGPoint])] = []

    /// The main people/objects of a picture (cached for as long as the picture is in use).
    public static func subjects(of img: CGImage) -> [CGPoint] {
        lock.lock(); if let c = subjectCache.first(where: { $0.source === img }) { lock.unlock(); return c.points }; lock.unlock()
        let pts = ImageScorer.subjects(image: img)
        lock.lock(); subjectCache.append((img, pts)); if subjectCache.count > 6 { subjectCache.removeFirst() }; lock.unlock()
        return pts
    }

    // MARK: resolved text style
    /// How a piece of text really looks once the normal choices have been filled in (what the editor's controls show).
    public struct RText {
        public var font = "rounded", size = 1.0, color = "#FFFFFF", look = "shadow", strength = 1.0, effect = "#000000", align = "auto"
        public var caps = false, backing: String? = nil, opacity = 1.0, dx = 0.0, dy = 0.0
    }
    public static func resolve(_ s: ThumbTextStyle, role: String) -> RText {
        var r = RText()
        switch role {
        case "badge": r.color = "#141414"; r.look = "plain"; r.caps = true; r.backing = "#FFD633"
        case "line": r.opacity = 0.92
        default: break
        }
        if let v = s.font, ThumbFonts.all.contains(where: { $0.id == v }) { r.font = v }
        if let v = s.size { r.size = min(4, max(0.2, v)) }
        if let v = s.color { r.color = v }
        if let v = s.look, ["plain", "shadow", "outline", "glow"].contains(v) { r.look = v }
        if let v = s.strength { r.strength = min(2, max(0, v)) }
        if let v = s.effectColor { r.effect = v }
        if let v = s.align, ["left", "center", "right"].contains(v) { r.align = v }
        if let v = s.caps { r.caps = v }
        if let v = s.backing { r.backing = v == "none" ? nil : v }
        if let v = s.opacity { r.opacity = min(1, max(0, v)) }
        r.dx = s.dx ?? 0; r.dy = s.dy ?? 0
        return r
    }

    // MARK: text pictures
    /// Words as a picture with their look (shadow, outline or glow) drawn in. The same words with the same look are only drawn once.
    static func textImage(_ text: String, r: RText, font: NSFont, para: NSParagraphStyle?, kern: CGFloat, maxW: CGFloat, pad basePad: CGFloat, shadowBlur: CGFloat, H: CGFloat) -> (image: CGImage, pad: CGFloat) {
        let glowBlur = r.look == "glow" ? H * 0.03 * r.strength : 0
        let pad = basePad + glowBlur * 1.4
        let key = [text, font.fontName, String(describing: font.pointSize), r.color, r.look, String(r.strength), r.effect, String(r.opacity), String(describing: maxW), String(describing: pad),
                   String(describing: shadowBlur), String(describing: para?.alignment.rawValue), String(describing: kern), String(describing: para?.lineHeightMultiple)].joined(separator: "|")
        lock.lock(); if let c = textCache[key] { lock.unlock(); return (c, pad) }; lock.unlock()

        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: PalettePrivate.ns(r.color, alpha: r.opacity), .kern: kern]
        if let para { attrs[.paragraphStyle] = para }
        if r.look == "outline" { attrs[.strokeWidth] = -(4.5 * max(0.2, r.strength)); attrs[.strokeColor] = PalettePrivate.ns(r.effect) }
        let attr = NSAttributedString(string: text, attributes: attrs)
        let fs = CTFramesetterCreateWithAttributedString(attr)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(fs, CFRange(), nil, CGSize(width: maxW, height: .greatestFiniteMagnitude), nil)
        let w = Int(ceil(size.width + pad * 2)), h = Int(ceil(size.height + pad * 2))
        let ctx = makeContext(max(1, w), max(1, h))
        let frame = CTFramesetterCreateFrame(fs, CFRange(), CGPath(rect: CGRect(x: pad, y: pad, width: size.width + 1, height: size.height + 1), transform: nil), nil)
        func shadowPass(offsetY: CGFloat, blur: CGFloat, color: CGColor) {
            ctx.saveGState(); ctx.translateBy(x: -20000, y: 0)
            ctx.setShadow(offset: CGSize(width: 20000, height: offsetY), blur: blur, color: color)
            CTFrameDraw(frame, ctx); ctx.restoreGState()
        }
        switch r.look {
        case "shadow": shadowPass(offsetY: -shadowBlur * r.strength * 0.35, blur: shadowBlur * max(0.3, r.strength), color: CGColor(gray: 0, alpha: min(1, 0.8 * max(0.2, r.strength))))
        case "outline": shadowPass(offsetY: -shadowBlur * 0.25, blur: shadowBlur * 0.8, color: CGColor(gray: 0, alpha: 0.55))
        case "glow": for _ in 0..<2 { shadowPass(offsetY: 0, blur: glowBlur, color: PalettePrivate.cg(r.effect, alpha: 1)) }
        default: break
        }
        CTFrameDraw(frame, ctx)
        let img = ctx.makeImage()!
        lock.lock(); if textCache.count > 120 { textCache.removeAll() }; textCache[key] = img; lock.unlock()
        return (img, pad)
    }

    // MARK: the picture (crop, flip, light), cached
    static func base(_ src: CGImage, d: ThumbnailDesign, W: Int, H: Int, focus: CGPoint) -> CGImage {
        let L = d.look
        let key = "\(Unmanaged.passUnretained(src).toOpaque())|\(W)|\(d.zoom ?? 1)|\(d.panX ?? 0.5)|\(d.panY ?? 0.5)|\(d.flipped ?? false)|\(L.brightness ?? 0)|\(L.contrast ?? 1)|\(L.saturation ?? 1)|\(L.blur ?? 0)|\(focus.x),\(focus.y)"
        lock.lock(); if let c = baseCache.first(where: { $0.key == key }) { lock.unlock(); return c.image }; lock.unlock()
        let Wd = Double(W), Hd = Double(H)
        let ctx = makeContext(W, H); ctx.interpolationQuality = .high
        let r = ThumbnailCrop.rect(imageW: Double(src.width), imageH: Double(src.height), frameW: Wd, frameH: Hd, zoom: d.zoom ?? 1, panX: d.panX ?? 0.5, panY: d.panY ?? 0.5)
        if d.flipped == true { ctx.translateBy(x: Wd, y: 0); ctx.scaleBy(x: -1, y: 1) }
        ctx.draw(src, in: CGRect(x: r.minX, y: Hd - r.maxY, width: r.width, height: r.height))
        var out = ctx.makeImage()!
        if !L.isNeutralForPicture {
            var ci = CIImage(cgImage: out).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: min(0.4, max(-0.4, L.brightness ?? 0)), kCIInputContrastKey: min(1.6, max(0.6, L.contrast ?? 1)), kCIInputSaturationKey: min(2, max(0, L.saturation ?? 1))])
            let extent = CGRect(x: 0, y: 0, width: Wd, height: Hd)
            if let b = L.blur, b > 0 {
                let blurred = ci.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: min(1, b) * Wd * 0.03]).cropped(to: extent)
                if let mask = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: focus.x * Wd, y: (1 - focus.y) * Hd), "inputRadius0": Hd * 0.28, "inputRadius1": Hd * 0.62,
                                                                               "inputColor0": CIColor(red: 1, green: 1, blue: 1), "inputColor1": CIColor(red: 0, green: 0, blue: 0)])?.outputImage?.cropped(to: extent) {
                    ci = ci.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: blurred, kCIInputMaskImageKey: mask])
                }
            }
            if let adjusted = ciContext.createCGImage(ci, from: extent, format: .BGRA8, colorSpace: sRGB) { out = adjusted }
        }
        lock.lock(); baseCache.append((key, out, src)); if baseCache.count > 3 { baseCache.removeFirst() }; lock.unlock()
        return out
    }

    // MARK: layouts
    enum Align { case left, center, right }
    struct Slots { var align: Align; var maxW: Double; var capH: Double; var centerY: Double?; var bottom: Double?; var shade: String }

    // MARK: render
    public static func render(source: CGImage, design: ThumbnailDesign?, words: ThumbnailWords, logo: CGImage? = nil, assets: [String: CGImage] = [:], subjects given: [CGPoint]? = nil, width: Int = YouTubeKit.thumbW) -> Output {
        let d = design ?? ThumbnailDesign()
        let W = width, H = Int((Double(width) * 9 / 16).rounded()), Wd = Double(W), Hd = Double(H)
        let crop = ThumbnailCrop.rect(imageW: Double(source.width), imageH: Double(source.height), frameW: Wd, frameH: Hd, zoom: d.zoom ?? 1, panX: d.panX ?? 0.5, panY: d.panY ?? 0.5)

        // the people and objects, as they sit in the (cropped, maybe flipped) frame
        let found = given ?? subjects(of: source)
        let pts = found.map { p -> CGPoint in
            var x = (crop.minX + Double(p.x) * crop.width) / Wd; let y = (crop.minY + Double(p.y) * crop.height) / Hd
            if d.flipped == true { x = 1 - x }
            return CGPoint(x: x, y: y)
        }
        let weight = pts.isEmpty ? 0.5 : pts.map { Double($0.x) }.reduce(0, +) / Double(pts.count)
        let left = weight >= 0.5
        let focus = pts.isEmpty ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: pts.map { Double($0.x) }.reduce(0, +) / Double(pts.count), y: pts.map { Double($0.y) }.reduce(0, +) / Double(pts.count))

        let ctx = makeContext(W, H); ctx.interpolationQuality = .high
        ctx.draw(base(source, d: d, W: W, H: H, focus: focus), in: CGRect(x: 0, y: 0, width: Wd, height: Hd))
        func cgRect(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: Hd - r.maxY, width: r.width, height: r.height) }

        let layout = d.layoutID
        var slots: Slots
        switch layout {
        case "center": slots = Slots(align: .center, maxW: 0.84, capH: 0.50, centerY: 0.47, bottom: nil, shade: "flat")
        case "bottom": slots = Slots(align: .left, maxW: 0.72, capH: 0.40, centerY: nil, bottom: 0.94, shade: "bottom")
        case "band": slots = Slots(align: .left, maxW: 0.70, capH: 0.36, centerY: nil, bottom: 0.94, shade: "band")
        case "left": slots = Slots(align: .left, maxW: 0.50, capH: 0.52, centerY: 0.47, bottom: nil, shade: "left")
        case "right": slots = Slots(align: .right, maxW: 0.50, capH: 0.52, centerY: 0.47, bottom: nil, shade: "right")
        default: slots = Slots(align: left ? .left : .right, maxW: 0.50, capH: 0.52, centerY: 0.47, bottom: nil, shade: left ? "left" : "right")
        }
        let anyText = [words.title, words.badge, words.line].contains { !($0 ?? "").isEmpty }

        // darker behind the words, then darker edges
        let shadeK = min(1, max(0, d.look.shade ?? 0.72)) / 0.72
        if anyText && shadeK > 0 {
            func g(_ a: [Double]) -> CGGradient { CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: a.map { CGColor(gray: 0, alpha: min(1, $0 * shadeK)) } as CFArray, locations: [0, 0.45, 1])! }
            switch slots.shade {
            case "left", "right":
                let isLeft = slots.shade == "left"
                ctx.drawLinearGradient(g([0.72, 0.35, 0]), start: CGPoint(x: isLeft ? 0 : Wd, y: 0), end: CGPoint(x: isLeft ? Wd * 0.68 : Wd * 0.32, y: 0), options: [])
            case "flat":
                ctx.setFillColor(CGColor(gray: 0, alpha: min(1, 0.42 * shadeK))); ctx.fill(CGRect(x: 0, y: 0, width: Wd, height: Hd))
            case "bottom":
                ctx.drawLinearGradient(g([0.8, 0.42, 0]), start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: Hd * 0.66), options: [])
            default: break
            }
        }
        let vig = min(0.8, max(0, d.look.vignette ?? 0.35))
        if vig > 0 {
            let vignette = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: vig)] as CFArray, locations: [0.55, 1])!
            ctx.drawRadialGradient(vignette, startCenter: CGPoint(x: Wd / 2, y: Hd / 2), startRadius: 0, endCenter: CGPoint(x: Wd / 2, y: Hd / 2), endRadius: Wd * 0.7, options: [.drawsAfterEndLocation])
        }
        if slots.shade == "band" && anyText {
            let top = Hd * 0.54
            ctx.setFillColor(PalettePrivate.cg(d.bandColor ?? "#16213E", alpha: 0.9)); ctx.fill(CGRect(x: 0, y: 0, width: Wd, height: Hd - top))
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.18)); ctx.fill(CGRect(x: 0, y: Hd - top - 2, width: Wd, height: 2))
        }

        var frames: [String: CGRect] = [:], textPx: [String: Double] = [:]
        func record(_ id: String, _ r: CGRect) { frames[id] = CGRect(x: r.minX / Wd, y: r.minY / Hd, width: r.width / Wd, height: r.height / Hd) }

        // pictures and shapes laid on, under the words
        for s in d.stickers {
            guard let r = drawSticker(s, ctx: ctx, W: Wd, H: Hd, assets: assets) else { continue }
            record("sticker:" + s.id, r)
        }

        // the three main pieces, stacked
        let margin = Wd * 0.06, maxW = Wd * slots.maxW
        func align(_ r: RText) -> Align { switch r.align { case "left": return .left; case "right": return .right; case "center": return .center; default: return slots.align } }
        func para(_ a: Align, multiple: CGFloat? = nil) -> NSMutableParagraphStyle {
            let p = NSMutableParagraphStyle(); p.alignment = a == .left ? .left : a == .right ? .right : .center
            if let m = multiple { p.lineSpacing = 0; p.lineHeightMultiple = m }
            return p
        }
        func caps(_ s: String, _ r: RText) -> String { r.caps ? s.uppercased() : s }

        let rt = resolve(d.title, role: "title"), rb = resolve(d.badge, role: "badge"), rl = resolve(d.line, role: "line")
        var titleImg: (image: CGImage, pad: CGFloat)? = nil, badgeImg: (image: CGImage, pad: CGFloat)? = nil, lineImg: (image: CGImage, pad: CGFloat)? = nil
        if let t = words.title, !t.isEmpty {
            var size = Hd * 0.16 * rt.size, img: (image: CGImage, pad: CGFloat)
            let cap = Hd * slots.capH * max(1, rt.size)
            repeat {
                img = textImage(caps(t, rt), r: rt, font: ThumbFonts.font(rt.font, size: size, weight: .heavy), para: para(align(rt), multiple: 0.92), kern: size * -0.01, maxW: maxW, pad: Hd * 0.02, shadowBlur: Hd * 0.02, H: Hd)
                size *= 0.92
            } while Double(img.image.height) > cap && size > Hd * 0.06 * rt.size
            titleImg = img; textPx["title"] = size / 0.92
        }
        if let b = words.badge, !b.isEmpty {
            let s = Hd * 0.055 * rb.size
            badgeImg = textImage(caps(b, rb), r: rb, font: ThumbFonts.font(rb.font, size: s, weight: .black), para: nil, kern: Hd * 0.004, maxW: maxW, pad: Hd * 0.012, shadowBlur: Hd * 0.012, H: Hd); textPx["badge"] = s
        }
        if let l = words.line, !l.isEmpty {
            let s = Hd * 0.05 * rl.size
            lineImg = textImage(caps(l, rl), r: rl, font: ThumbFonts.font(rl.font, size: s, weight: .semibold), para: para(align(rl), multiple: 0.92), kern: 0, maxW: maxW, pad: Hd * 0.012, shadowBlur: Hd * 0.012, H: Hd); textPx["line"] = s
        }
        let gap = Hd * 0.018
        let total = (titleImg.map { Double($0.image.height) } ?? 0) + (badgeImg.map { Double($0.image.height) + gap * 1.6 } ?? 0) + (lineImg.map { Double($0.image.height) + gap } ?? 0)
        var y: Double = slots.bottom.map { Hd * $0 - total } ?? ((Hd - total) / 2 - Hd * 0.03)          // top of the block
        let snapshotBeforeText = ctx.makeImage()

        func x(for a: Align, w: Double, inset: Double) -> Double {
            switch a { case .left: return margin - inset; case .right: return Wd - margin - w + inset; case .center: return (Wd - w) / 2 }
        }
        if let b = badgeImg {
            let w = Double(b.image.width), h = Double(b.image.height)
            let a = align(rb)
            var bx = a == .left ? margin + Hd * 0.01 : a == .right ? Wd - margin - w - Hd * 0.01 : (Wd - w) / 2
            bx += rb.dx * Wd; let by = y + rb.dy * Hd
            let r = CGRect(x: bx, y: by, width: w, height: h)
            if let back = rb.backing {
                ctx.setFillColor(PalettePrivate.cg(back)); ctx.addPath(CGPath(roundedRect: cgRect(r), cornerWidth: h * 0.25, cornerHeight: h * 0.25, transform: nil)); ctx.fillPath()
            }
            ctx.draw(b.image, in: cgRect(r)); record("badge", r)
            y += h + gap * 1.6
        }
        if let t = titleImg {
            let w = Double(t.image.width), h = Double(t.image.height)
            let r = CGRect(x: x(for: align(rt), w: w, inset: Double(t.pad)) + rt.dx * Wd, y: y + rt.dy * Hd, width: w, height: h)
            ctx.draw(t.image, in: cgRect(r)); record("title", r.insetBy(dx: Double(t.pad), dy: Double(t.pad)))
            y += h
        }
        if let l = lineImg {
            y += gap
            let w = Double(l.image.width), h = Double(l.image.height)
            let r = CGRect(x: x(for: align(rl), w: w, inset: Double(l.pad)) + rl.dx * Wd, y: y + rl.dy * Hd, width: w, height: h)
            ctx.draw(l.image, in: cgRect(r)); record("line", r.insetBy(dx: Double(l.pad), dy: Double(l.pad)))
            y += h
        }

        // your logo, small and quiet in the corner away from the words
        if let mark = logo, d.logo.show != false {
            let lw = Double(mark.width), lh = Double(mark.height)
            let k = min(Hd * 0.10 / lh, Wd * 0.18 / lw) * min(4, max(0.2, d.logo.size ?? 1))
            let w = lw * k, h = lh * k, pad = Hd * 0.045
            let onLeft = slots.align == .right
            var r = CGRect(x: onLeft ? pad : Wd - pad - w, y: pad, width: w, height: h)
            r.origin.x += (d.logo.dx ?? 0) * Wd; r.origin.y += (d.logo.dy ?? 0) * Hd
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: Hd * 0.012, color: CGColor(gray: 0, alpha: 0.45))
            ctx.setAlpha(min(1, max(0, d.logo.opacity ?? 0.9)))
            ctx.draw(mark, in: cgRect(r))
            ctx.restoreGState()
            record("logo", r)
        }

        // extra words, on top
        for e in d.extras where !e.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let r0 = resolve(e.style, role: "extra")
            let size = Hd * 0.07 * r0.size
            let a: Align = { switch r0.align { case "left": return .left; case "right": return .right; default: return .center } }()
            let img = textImage(caps(e.text, r0), r: r0, font: ThumbFonts.font(r0.font, size: size, weight: .heavy), para: para(a, multiple: 0.95), kern: 0, maxW: Wd * min(0.95, max(0.1, e.width)), pad: Hd * 0.02, shadowBlur: Hd * 0.02, H: Hd)
            let w = Double(img.image.width), h = Double(img.image.height)
            let r = CGRect(x: e.x * Wd - w / 2, y: e.y * Hd - h / 2, width: w, height: h)
            ctx.draw(img.image, in: cgRect(r)); record("text:" + e.id, r.insetBy(dx: Double(img.pad), dy: Double(img.pad))); textPx["text:" + e.id] = size
        }

        let out = ctx.makeImage()!
        return Output(image: out, base: snapshotBeforeText ?? out, frames: frames, textPx: textPx)
    }

    // MARK: shapes and pictures laid on
    static func drawSticker(_ s: ThumbSticker, ctx: CGContext, W: Double, H: Double, assets: [String: CGImage]) -> CGRect? {
        let w = W * min(1, max(0.03, s.width))
        var h: Double
        var picture: CGImage?
        switch s.kind {
        case "picture":
            guard let f = s.file, let im = assets[f] else { return nil }
            picture = im; h = w * Double(im.height) / Double(im.width)
        case "arrow": h = w * 0.5
        case "box": h = w * 0.5
        default: h = w
        }
        let r = CGRect(x: s.x * W - w / 2, y: s.y * H - h / 2, width: w, height: h)
        let c = CGRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height)
        ctx.saveGState()
        ctx.setAlpha(min(1, max(0, s.opacity)))
        ctx.setShadow(offset: CGSize(width: 0, height: -H * 0.006), blur: H * 0.012, color: CGColor(gray: 0, alpha: 0.45))
        let color = PalettePrivate.cg(s.color)
        switch s.kind {
        case "picture": if let p = picture { ctx.draw(p, in: c) }
        case "ring":
            let lw = w * 0.09; ctx.setStrokeColor(color); ctx.setLineWidth(lw); ctx.strokeEllipse(in: c.insetBy(dx: lw / 2, dy: lw / 2))
        case "box":
            ctx.setFillColor(color); ctx.addPath(CGPath(roundedRect: c, cornerWidth: c.height * 0.25, cornerHeight: c.height * 0.25, transform: nil)); ctx.fillPath()
        case "star":
            let p = CGMutablePath(), cx = c.midX, cy = c.midY, R = c.width / 2, rr = R * 0.45
            for i in 0..<10 { let ang = Double.pi / 2 + Double(i) * .pi / 5, rad = i % 2 == 0 ? R : rr; let pt = CGPoint(x: cx + rad * cos(ang), y: cy + rad * sin(ang)); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
            p.closeSubpath(); ctx.setFillColor(color); ctx.addPath(p); ctx.fillPath()
        default:    // an arrow pointing right
            let p = CGMutablePath(), hh = c.height, bodyH = hh * 0.42, headW = c.width * 0.38
            p.move(to: CGPoint(x: c.minX, y: c.midY - bodyH / 2)); p.addLine(to: CGPoint(x: c.maxX - headW, y: c.midY - bodyH / 2)); p.addLine(to: CGPoint(x: c.maxX - headW, y: c.minY))
            p.addLine(to: CGPoint(x: c.maxX, y: c.midY)); p.addLine(to: CGPoint(x: c.maxX - headW, y: c.maxY)); p.addLine(to: CGPoint(x: c.maxX - headW, y: c.midY + bodyH / 2)); p.addLine(to: CGPoint(x: c.minX, y: c.midY + bodyH / 2)); p.closeSubpath()
            ctx.setFillColor(color); ctx.addPath(p); ctx.fillPath()
        }
        ctx.restoreGState()
        return r
    }

    // MARK: saving
    /// JPEG under YouTube's 2 MB limit.
    public static func jpegData(_ img: CGImage) throws -> Data {
        var q = 0.92
        while true {
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { throw MVError("The thumbnail could not be saved.") }
            CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary); CGImageDestinationFinalize(dest)
            if data.length < 1_900_000 || q < 0.5 { return data as Data }
            q -= 0.08
        }
    }
    public static func writeJPEG(_ img: CGImage, to output: URL) throws { try jpegData(img).write(to: output) }
}

/// Colour helpers (ThumbPalette is public; these are the shorter in-module names).
enum PalettePrivate {
    static func ns(_ hex: String, alpha: Double = 1) -> NSColor { ThumbPalette.ns(hex, alpha: alpha) }
    static func cg(_ hex: String, alpha: Double = 1) -> CGColor { ThumbPalette.cg(hex, alpha: alpha) }
}
