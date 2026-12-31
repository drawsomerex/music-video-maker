// Ghosts at the join of a looping clip.
//
// Where a clip repeats, its end dissolves into its start. Anything that moves (a bird flying from rock to rock, an animal walking) is in one place
// at the end and another at the start, so during a dissolve it shows twice, see-through. Here the app looks for such a moving subject near the join
// (Apple Vision finds what stands out from the background; a quick comparison of neighbouring pictures finds what moved), says how much it would show
// twice, and keeps it out of the slow dissolve: the subject gets its own very short fade, and the rest of the picture is blended as before.
import Foundation
import AVFoundation
import CoreGraphics

public enum LoopGhost {
    static let gw = LoopBlend.gw, gh = LoopBlend.gh, G = LoopBlend.gw * LoopBlend.gh
    /// Working size of the check (twice the size of the blend's squares).
    static let dw = 96, dh = 54
    /// Cell-seconds of "shown twice" that count as a full risk (6 squares for one second ≈ a bird crossing the join).
    static let fullRiskCellSeconds = 6.0
    /// From this risk on the card says so.
    public static let noticeable = 0.35

    // MARK: the subject's squares, as stored
    public static func encode(_ cells: [Bool]) -> String? {
        guard cells.count == G, cells.contains(true) else { return nil }
        return Data(cells.map { $0 ? UInt8(255) : 0 }).base64EncodedString()
    }
    public static func cells(_ s: String?) -> [Float]? {
        guard let s, let d = Data(base64Encoded: s), d.count == G else { return nil }
        return d.map { $0 >= 128 ? 1 : 0 }
    }
    /// The subject's squares and one square around them, with a soft edge (so the quick fade covers the whole animal).
    static func widen(_ m: [Float]) -> [Float] {
        var out = m
        for y in 0..<gh { for x in 0..<gw where m[y * gw + x] > 0.5 {
            for dy in -1...1 { for dx in -1...1 { let xx = x + dx, yy = y + dy; if xx >= 0, xx < gw, yy >= 0, yy < gh { out[yy * gw + xx] = 1 } } }
        } }
        return out
    }

    // MARK: finding the subject in one picture
    /// The squares (96 × 54) of one picture that hold something that moved: what differs from the other two pictures around it (the median of three
    /// ignores whatever sits in the same place in two of them), as compact patches (large areas are weather or water, tiny specks are noise), and,
    /// when Vision found what stands out, only where it stands out. `others` are the neighbouring pictures (grey, 96 × 54).
    static func movers(_ g: [Float], others: [[Float]], vision: [Float]?) -> [Bool] {
        let n = dw * dh
        var diff = [Float](repeating: 0, count: n)
        if others.count >= 2 {
            let a = others[0], b = others[1]
            for i in 0..<n { let lo = min(a[i], b[i]), hi = max(a[i], b[i]); diff[i] = abs(g[i] - min(max(g[i], lo), hi)) }      // how far outside the other two
        } else if let a = others.first {
            for i in 0..<n { diff[i] = abs(g[i] - a[i]) * 0.5 }
        } else { return [Bool](repeating: false, count: n) }
        var on = [Bool](repeating: false, count: n)
        for y in 1..<(dh - 1) { for x in 1..<(dw - 1) {                       // a 3 × 3 average, so a speck of noise does not count
            var s: Float = 0
            for dy in -1...1 { for dx in -1...1 { s += diff[(y + dy) * dw + x + dx] } }
            on[y * dw + x] = s / 9 > 12 && (vision == nil || vision![y * dw + x] > 0.4)
        } }
        return compact(on)
    }
    /// The squares (96 × 54) where the end of the loop and its beginning differ strongly in a compact patch. This also finds a bird that rests at one end
    /// of the join and is somewhere else at the other. When Vision found what stands out, the patch must be on it (and may be fainter); without it the
    /// difference must be strong. Large areas (weather, water) and specks are not patches.
    static func differences(_ a: Picture, _ b: Picture) -> [Bool] {
        let n = dw * dh
        let v: [Float]? = (a.vision != nil || b.vision != nil) ? (0..<n).map { max(a.vision?[$0] ?? 0, b.vision?[$0] ?? 0) } : nil
        var on = [Bool](repeating: false, count: n)
        for y in 1..<(dh - 1) { for x in 1..<(dw - 1) {
            var s: Float = 0
            for dy in -1...1 { for dx in -1...1 { let i = (y + dy) * dw + x + dx; s += abs(a.grey[i] - b.grey[i]) } }
            let d = s / 9; on[y * dw + x] = d > 60 || (d > 40 && v != nil && v![y * dw + x] > 0.4)         // a strong difference always counts; a weaker one only where Vision sees a subject
        } }
        return compact(on)
    }
    /// Keeps only patches of connected squares that are the size of a subject.
    static func compact(_ on: [Bool]) -> [Bool] {
        let n = dw * dh
        var seen = [Bool](repeating: false, count: n), keep = [Bool](repeating: false, count: n)
        for start in 0..<n where on[start] && !seen[start] {
            var stack = [start], patch: [Int] = [], minX = dw, maxX = 0
            seen[start] = true
            while let c = stack.popLast() {
                patch.append(c); let x = c % dw, y = c / dw; minX = min(minX, x); maxX = max(maxX, x)
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let xx = x + dx, yy = y + dy
                    if xx >= 0, xx < dw, yy >= 0, yy < dh, on[yy * dw + xx], !seen[yy * dw + xx] { seen[yy * dw + xx] = true; stack.append(yy * dw + xx) }
                }
            }
            if patch.count >= 6, Double(patch.count) / Double(n) <= 0.12, Double(maxX - minX + 1) / Double(dw) <= 0.45 { for c in patch { keep[c] = true } }
        }
        return keep
    }
    /// 96 × 54 → 48 × 27 (a square holds the subject if any of its four does).
    static func halve(_ m: [Bool]) -> [Bool] {
        var out = [Bool](repeating: false, count: G)
        for y in 0..<dh { for x in 0..<dw where m[y * dw + x] { out[(y / 2) * gw + x / 2] = true } }
        return out
    }

    // MARK: reading pictures
    struct Picture { var t: Double; var grey: [Float]; var vision: [Float]? }
    /// Small pictures of the clip at the given times (seconds), with what Vision finds standing out. Small and one at a time, so it needs little memory.
    static func pictures(_ url: URL, at times: [Double], useVision: Bool = true) -> [Picture] {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset); gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 256, height: 256)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.04, preferredTimescale: 600); gen.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600)
        var out: [Picture] = []
        for t in times {
            guard let img = try? gen.copyCGImage(at: CMTime(seconds: max(0, t), preferredTimescale: 600), actualTime: nil) else { continue }
            var px = [UInt8](repeating: 0, count: dw * dh)
            guard let ctx = CGContext(data: &px, width: dw, height: dh, bitsPerComponent: 8, bytesPerRow: dw, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { continue }
            ctx.interpolationQuality = .medium
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: dw, height: dh))
            out.append(Picture(t: t, grey: px.map { Float($0) }, vision: useVision ? DepthEstimator.foregroundMask(img, width: dw, height: dh) : nil))
        }
        return out
    }
    /// The subject's squares (48 × 27) in each picture of a row of neighbouring pictures.
    static func subjects(_ row: [Picture]) -> [[Bool]] {
        row.indices.map { i in
            let others = [i - 1, i + 1].filter { row.indices.contains($0) }.map { row[$0].grey }
            return halve(movers(row[i].grey, others: others, vision: row[i].vision))
        }
    }

    // MARK: how much shows twice
    /// One moment of the join: the squares where the end of the loop and its beginning differ by a compact patch (a bird at one place in one and elsewhere
    /// in the other, or only in one), `u` seconds from the start point.
    struct Moment { var u: Double; var differ: [Bool] }
    /// "Cell-seconds shown twice": for every such square, how much both pictures are on screen (4·a·(1−a), most when half and half), added up over the moments.
    static func exposure(_ moments: [Moment], blend: LoopBlend, step: Double) -> Double {
        var total = 0.0
        for m in moments {
            for x in 0..<G where m.differ[x] { let a = blend.alpha(cell: x, at: m.u); total += 4 * a * (1 - a) * step }
        }
        return total
    }
    static func risk(_ cellSeconds: Double) -> Double { cellSeconds.isFinite ? min(1, max(0, cellSeconds / fullRiskCellSeconds)) : 0 }

    public struct Report: Equatable {
        public var subject: String?          // the squares of the moving subject (nil = none found)
        public var risk: Double              // with the plain dissolve
        public var left: Double              // with the subject kept to its quick fade
    }

    /// Looks at the join of a loop: finds a moving subject in the pictures around it and says how much it would show twice. Nil if the clip can't be read.
    public static func check(_ url: URL, trim: ClipTrim, useVision: Bool = true) -> Report? {
        let asset = AVURLAsset(url: url)
        let length = CMTimeGetSeconds(asset.duration)
        guard length.isFinite, length > 1 else { return nil }
        var plain = trim; plain.subject = nil; plain.ghostRisk = nil; plain.ghostLeft = nil
        let (s, P, f) = LoopVideo.loopTimes(plain, length: length)
        let step = 0.25
        // the pictures around the join: from up to 3 s before the start point to 3 s after the dissolve, on both sides
        let cs = max(0, trim.clean?.first ?? 0), ce = min(length - 0.05, trim.clean?.last ?? length)
        var us: [Double] = []
        var u = -3.0
        while u <= f + 3 + 1e-9 { if s + u >= cs, s + P + u <= ce { us.append(u) }; u += step }
        guard us.count >= 2 else { return Report(subject: nil, risk: 0, left: 0) }
        let early = pictures(url, at: us.map { s + $0 }, useVision: useVision)
        let late = pictures(url, at: us.map { s + P + $0 }, useVision: useVision)
        guard early.count == us.count, late.count == us.count else { return nil }
        let moments = us.indices.map { Moment(u: us[$0], differ: halve(differences(late[$0], early[$0]))) }
        var union = [Bool](repeating: false, count: G)
        for m in moments { for x in 0..<G where m.differ[x] && m.u > -1.5 && m.u < f + 1.5 { union[x] = true } }
        let seen = union
        union = closeGaps(union)             // a subject that crosses the picture leaves gaps between the places it was seen: fill them
        // weather and water are not a subject: anything covering a quarter of the picture is left alone
        if union.filter({ $0 }).count > G / 4 { union = seen }
        if union.filter({ $0 }).count > G / 4 {
            // too big to keep out of the slow blend: still say so (up to half the picture; beyond that it is weather or light), never a silent "all clear"
            union = [Bool](repeating: false, count: G)
            if seen.filter({ $0 }).count <= G / 2, let blend = LoopVideo.loopBlend(url, trim: plain) {
                let r = risk(exposure(moments, blend: blend, step: step))
                return Report(subject: nil, risk: r, left: r)
            }
        }
        guard let code = encode(union) else { return Report(subject: nil, risk: 0, left: 0) }
        guard let before = LoopVideo.loopBlend(url, trim: plain) else { return Report(subject: code, risk: 0, left: 0) }
        var fixed = plain; fixed.subject = code
        let after = LoopVideo.loopBlend(url, trim: fixed) ?? before
        let r = risk(exposure(moments, blend: before, step: step)), l = risk(exposure(moments, blend: after, step: step))
        return Report(subject: code, risk: r, left: l)
    }

    /// Fills short gaps (up to 8 squares) between marked squares along each row and column, so the path of a fast subject is one piece.
    static func closeGaps(_ m: [Bool], maxGap: Int = 8) -> [Bool] {
        var out = m
        func fill(_ idx: [Int]) {
            var last: Int?
            for (k, i) in idx.enumerated() where m[i] {
                if let l = last, k - l > 1, k - l - 1 <= maxGap { for j in (l + 1)..<k { out[idx[j]] = true } }
                last = k
            }
        }
        for y in 0..<gh { fill((0..<gw).map { y * gw + $0 }) }
        for x in 0..<gw { fill((0..<gh).map { $0 * gw + x }) }
        return out
    }

    /// Squares where a moving subject appears anywhere in the clip (checked about once a second): the best-loop search counts differences there more,
    /// so it prefers a join where the subject is out of the way or still.
    static func subjectWeights(_ url: URL, from: Double, to: Double, useVision: Bool = true) -> [Float]? {
        var times: [Double] = [], t = from
        while t <= to { times.append(t); t += 1.0 }
        guard times.count >= 3 else { return nil }
        var union = [Float](repeating: 0, count: G)
        let row = pictures(url, at: times, useVision: useVision)
        for s in subjects(row) { for x in 0..<G where s[x] { union[x] = 1 } }
        let n = union.reduce(0, +)
        guard n > 0, Int(n) <= G / 2 else { return nil }
        return widen(union)
    }

    /// Checks a clip's join and keeps the answer in its trim (the picture check's numbers are finite, so the project can always be saved).
    public static func refresh(_ p: inout LoopProject, clip: String, dir: URL) {
        guard let r = check(dir.appendingPathComponent(clip), trim: p.trims[clip] ?? ClipTrim()) else { return }
        var t = p.trims[clip] ?? ClipTrim()
        t.subject = r.subject; t.ghostRisk = r.risk.isFinite ? r.risk : 0; t.ghostLeft = r.left.isFinite ? r.left : 0
        p.trims[clip] = t
    }
}
