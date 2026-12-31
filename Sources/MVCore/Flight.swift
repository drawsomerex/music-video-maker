// "Fly from one spot to another" (a bird from one branch to another).
//
// Words alone cannot do this: when the video model is given one picture as both the first and the last frame, a bird that never leaves satisfies it.
// So a second picture is made first — the same scene with the bird already at the other spot — and the clip is told to start on picture A and end on
// picture B. A looping video orders two 5 s clips (there and back) and joins them; a music video orders one (there) and holds on the landing.
import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import simd

public enum Flight {
    public static let legSeconds = 5

    /// The instruction for drawing picture B from picture A.
    public static func landingPrompt(to: String) -> String {
        "Move the bird (or the animal) in this picture to a new spot: \(spot(to)). It is perched or standing there, at rest, the same size, colours and markings. " +
        "Where it was before, show what was behind it: that spot is now empty. There is exactly one of it. Keep everything else in the picture exactly the same: same framing, same background, same light and colours."
    }

    /// The clip instruction: short, locked camera, one flight at natural speed. No "stay in place" or "repeat" wording of any kind.
    public static func clipPrompt(to: String, returning: Bool) -> String {
        let route = returning ? "from its perch back to the spot shown in the last frame" : spot(to)
        return "The bird (or animal) flies or travels \(route). It starts exactly as in the first frame, takes off within the first second, " +
        "crosses the picture along a natural path with real wingbeats or steps at natural speed, and lands at the spot shown in the last frame, where it settles. " +
        "Exactly one bird or animal, whole and solid, visible the whole way: no copies, no ghosting, no fading out and reappearing. " +
        "Static locked camera: no pan, no tilt, no zoom, no cuts. The background, light and colours stay as in the pictures; leaves or water may stir gently. No text."
    }

    static func spot(_ to: String) -> String {
        let t = to.trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        if t.isEmpty { return "to another clearly visible spot across the picture" }
        let low = t.lowercased()
        return ["to ", "from ", "onto ", "into ", "across ", "over ", "up ", "down "].contains(where: low.hasPrefix) ? t : "to " + t
    }

    /// Draws picture B: the bird moved by the picture editor, then only the two places that changed (where it was, where it is) are put onto
    /// picture A, so the background is identical. Returns JPEG data and the cost.
    public static func drawLanding(start: URL, to: String, bird: CGPoint, spot: CGPoint? = nil, apiKey: String) async throws -> (data: Data, cost: Double) {
        guard let a = Pipeline.firstFrameJPEG(file: start) else { throw MVError("The picture couldn't be read.") }
        let where_ = spot.map { " (about \(Int($0.x * 100))% of the way across from the left and \(Int($0.y * 100))% of the way down)" } ?? ""
        let from = " The bird to move is the one about \(Int(bird.x * 100))% across and \(Int(bird.y * 100))% down."
        let gen = try await OpenRouter.editImage(prompt: landingPrompt(to: to + where_) + from, referenceJPEG: a, apiKey: apiKey)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("landing-" + UUID().uuidString)
        try gen.data.write(to: temp); defer { try? FileManager.default.removeItem(at: temp) }
        guard let b = Pipeline.firstFrameJPEG(file: temp) else { throw MVError("The landing picture came back unreadable.") }
        guard let out = composite(a: a, b: b, bird: bird, spot: spot) else {
            throw MVError("The new picture didn't come out right: it must show the bird only at its new spot. Try again (about 1 cent), check you clicked on the bird, or use your own landing picture.")
        }
        return (out, gen.costUSD)
    }

    /// Picture A with only two places taken from picture B: where the bird was (clicked: `bird`) and where it is now (found by its colour,
    /// near the clicked `spot`). `bird` and `spot` are fractions across and down. Nil when it cannot be sure there is exactly one bird: the old
    /// place still shows it, or the new place was not found. A two-bird picture is never returned.
    public static func composite(a: Data, b: Data, bird: CGPoint? = nil, spot: CGPoint? = nil) -> Data? {
        guard let bird else { return nil }
        let W = 1366, H = 768, gw = 96, gh = 54, cell = Float(W) / Float(gw)
        func pixels(_ d: Data) -> [UInt8]? {
            guard let src = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            var px = [UInt8](repeating: 0, count: W * H * 4)
            guard let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
            return px
        }
        guard var pa = pixels(a), let raw = pixels(b) else { return nil }
        let original = pa, pb = align(raw, to: pa, width: W, height: H)
        func rgb(_ p: [UInt8], _ x: Int, _ y: Int) -> SIMD3<Float> { let i = (y * W + x) * 4; return SIMD3(Float(p[i]), Float(p[i + 1]), Float(p[i + 2])) }
        func chroma(_ c: SIMD3<Float>) -> SIMD3<Float> { c - SIMD3(repeating: c.sum() / 3) }
        // the bird's own colour: the most colourful part of a small circle where it was clicked
        let bx = min(W - 1, max(0, Int(bird.x * Double(W)))), by = min(H - 1, max(0, Int(bird.y * Double(H))))
        var disc: [(x: Int, y: Int)] = []
        for y in max(0, by - 28)...min(H - 1, by + 28) { for x in max(0, bx - 28)...min(W - 1, bx + 28) where (x - bx) * (x - bx) + (y - by) * (y - by) <= 784 { disc.append((x, y)) } }
        let vivid = disc.sorted { simd_length(chroma(rgb(original, $0.x, $0.y))) > simd_length(chroma(rgb(original, $1.x, $1.y))) }.prefix(max(1, disc.count / 5))
        let own = vivid.reduce(SIMD3<Float>.zero) { $0 + chroma(rgb(original, $1.x, $1.y)) } / Float(vivid.count)
        // squares that changed, ignoring any overall colour change
        var sa = [SIMD3<Float>](repeating: .zero, count: gw * gh), sb = sa, count = [Float](repeating: 0, count: gw * gh)
        for y in 0..<H { for x in 0..<W {
            let c = (y * gh / H) * gw + x * gw / W
            sa[c] += rgb(original, x, y); sb[c] += rgb(pb, x, y); count[c] += 1
        } }
        let gain = sa.reduce(.zero, +) / simd_max(sb.reduce(.zero, +), SIMD3(repeating: 1))
        let diff = (0..<gw * gh).map { simd_reduce_max(simd_abs(sa[$0] - sb[$0] * gain)) / max(1, count[$0]) }
        func point(_ c: Int) -> SIMD2<Float> { SIMD2((Float(c % gw) + 0.5) * cell, (Float(c / gw) + 0.5) * cell) }
        let here = SIMD2(Float(bx), Float(by))
        var seen = [Bool](repeating: false, count: gw * gh), patches: [[Int]] = []
        for s in 0..<gw * gh where diff[s] > 45 && !seen[s] && simd_distance(point(s), here) > 110 {
            var stack = [s], patch: [Int] = []; seen[s] = true
            while let c = stack.popLast() {
                patch.append(c)
                for dy in -1...1 { for dx in -1...1 {
                    let x = c % gw + dx, y = c / gw + dy, n = y * gw + x
                    if x >= 0, x < gw, y >= 0, y < gh, diff[n] > 45, !seen[n], simd_distance(point(n), here) > 110 { seen[n] = true; stack.append(n) }
                } }
            }
            if patch.count >= 3 { patches.append(patch) }
        }
        // the new place: changed, coloured like the bird in picture B, and preferably near the spot that was clicked
        let wanted = spot.map { SIMD2(Float($0.x) * Float(W), Float($0.y) * Float(H)) }
        func score(_ p: [Int]) -> Float {
            let like = p.map { simd_distance(chroma(sb[$0] * gain / max(1, count[$0])), own) }.sorted()
            let best = like.prefix(3).reduce(0, +) / Float(min(3, like.count))
            let strength = p.reduce(Float(0)) { $0 + diff[$1] - 45 }
            let far = wanted.map { w in p.map { simd_distance(point($0), w) }.min() ?? 0 } ?? 0
            return min(strength, 600) / pow(20 + best, 2) / (1 + far / 100)
        }
        guard let found = patches.max(by: { score($0) < score($1) }), found.count < gw * gh / 8 else { return nil }
        var mask = [Float](repeating: 0, count: gw * gh)
        for c in found { for dy in -2...2 { for dx in -2...2 {
            let x = c % gw + dx, y = c / gw + dy
            if x >= 0, x < gw, y >= 0, y < gh { mask[y * gw + x] = 1 }
        } } }
        // the old place: a circle round the click, plus changed squares close to it (a tail or a wing)
        for c in 0..<gw * gh {
            let d = simd_distance(point(c), here)
            if d < 62 || (d < 105 && diff[c] > 30) { mask[c] = 1 }
        }
        for y in 0..<H { for x in 0..<W {
            // bilinear between squares: a soft edge
            let fx = max(0, min(Float(gw - 1), (Float(x) + 0.5) / cell - 0.5)), fy = max(0, min(Float(gh - 1), (Float(y) + 0.5) * Float(gh) / Float(H) - 0.5))
            let x0 = Int(fx), y0 = Int(fy), x1 = min(gw - 1, x0 + 1), y1 = min(gh - 1, y0 + 1), tx = fx - Float(x0), ty = fy - Float(y0)
            let top = mask[y0 * gw + x0] * (1 - tx) + mask[y0 * gw + x1] * tx, bottom = mask[y1 * gw + x0] * (1 - tx) + mask[y1 * gw + x1] * tx
            let m = top * (1 - ty) + bottom * ty
            guard m > 0 else { continue }
            let i = (y * W + x) * 4
            for k in 0..<3 { pa[i + k] = UInt8((Float(pa[i + k]) * (1 - m) + Float(pb[i + k]) * m).rounded()) }
        } }
        // the two-bird check: the bird must be gone from where it was clicked
        let colourful = simd_length(own) > 40
        if colourful {
            let was = disc.filter { simd_distance(chroma(rgb(original, $0.x, $0.y)), own) < 50 }
            let still = was.filter { simd_distance(chroma(rgb(pa, $0.x, $0.y)), own) < 50 }
            guard !was.isEmpty, still.count * 4 < was.count else { return nil }
        } else {
            let change = disc.map { simd_reduce_max(simd_abs(rgb(original, $0.x, $0.y) - rgb(pa, $0.x, $0.y))) }.sorted(by: >)
            guard change.prefix(change.count / 3).reduce(0, +) / Float(max(1, change.count / 3)) > 35 else { return nil }
        }
        let out = NSMutableData()
        guard let ctx = CGContext(data: &pa, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// The picture editor often returns the scene slightly zoomed or shifted. Finds the zoom and shift that lay it back over the original
    /// (the middle difference of many sample points, so the moved bird doesn't count) and redraws it that way. Points outside it take the original.
    static func align(_ b: [UInt8], to a: [UInt8], width W: Int, height H: Int) -> [UInt8] {
        var points: [(x: Int, y: Int)] = []
        for y in stride(from: 24, to: H - 24, by: 17) { for x in stride(from: 24, to: W - 24, by: 23) { points.append((x, y)) } }
        /// Grey pictures blurred over a square of side 2r+1, so a rough guess already scores better than a wrong one.
        func soft(_ p: [UInt8], _ r: Int) -> [Float] {
            var sum = [Int](repeating: 0, count: (W + 1) * (H + 1))
            for y in 0..<H { var row = 0; for x in 0..<W { let i = (y * W + x) * 4; row += Int(p[i]) + 2 * Int(p[i + 1]) + Int(p[i + 2]); sum[(y + 1) * (W + 1) + x + 1] = sum[y * (W + 1) + x + 1] + row } }
            var out = [Float](repeating: 0, count: W * H)
            for y in 0..<H { for x in 0..<W {
                let x0 = max(0, x - r), x1 = min(W, x + r + 1), y0 = max(0, y - r), y1 = min(H, y + r + 1)
                out[y * W + x] = Float(sum[y1 * (W + 1) + x1] - sum[y0 * (W + 1) + x1] - sum[y1 * (W + 1) + x0] + sum[y0 * (W + 1) + x0]) / Float((x1 - x0) * (y1 - y0))
            } }
            return out
        }
        var best = (s: 1.0, x: 0.0, y: 0.0, c: Float.infinity)
        // coarse to fine: zoom step, shift step, steps each way, blur
        for (ds, dt, ns, nt, r) in [(0.02, 12.0, 9, 14, 8), (0.005, 3.0, 4, 4, 3), (0.00125, 1.0, 4, 3, 1)] {
            let ga = soft(a, r), gb = soft(b, r), wanted = points.map { ga[$0.y * W + $0.x] }
            var d = [Float](repeating: 0, count: points.count)
            func cost(_ s: Double, _ tx: Double, _ ty: Double) -> Float {
                var n = 0
                for (k, p) in points.enumerated() {
                    let x = Int((Double(p.x - W / 2) * s + Double(W / 2) + tx).rounded()), y = Int((Double(p.y - H / 2) * s + Double(H / 2) + ty).rounded())
                    if x >= 0, x < W, y >= 0, y < H { d[n] = abs(gb[y * W + x] - wanted[k]); n += 1 }
                }
                guard n > points.count / 2 else { return .infinity }
                // only the closest half counts: the bird, and anything repainted, is ignored
                var near: Float = 0, count = 0
                var limit: Float = 0
                for v in d[0..<n] { limit += v }
                limit /= Float(n)
                for v in d[0..<n] where v <= limit { near += v; count += 1 }
                return near / Float(max(count, 1))
            }
            let centre = best
            best.c = cost(centre.s, centre.x, centre.y)
            for i in -ns...ns { for j in -nt...nt { for k in -nt...nt {
                let s = centre.s + Double(i) * ds, x = centre.x + Double(j) * dt, y = centre.y + Double(k) * dt
                let c = cost(s, x, y)
                if c < best.c { best = (s, x, y, c) }
            } } }
        }
        if ProcessInfo.processInfo.environment["MV_SHOW_PROMPT"] != nil { print("ALIGN \(best)") }
        if best.s == 1 && best.x == 0 && best.y == 0 { return b }
        var out = a
        for py in 0..<H { for px in 0..<W {
            let fx = Double(px - W / 2) * best.s + Double(W / 2) + best.x, fy = Double(py - H / 2) * best.s + Double(H / 2) + best.y
            guard fx >= 0, fy >= 0, fx < Double(W - 1), fy < Double(H - 1) else { continue }
            let x = Int(fx), y = Int(fy), tx = fx - Double(x), ty = fy - Double(y), i = (y * W + x) * 4, o = (py * W + px) * 4
            for c in 0..<3 {
                let top = Double(b[i + c]) * (1 - tx) + Double(b[i + 4 + c]) * tx, bottom = Double(b[i + W * 4 + c]) * (1 - tx) + Double(b[i + W * 4 + 4 + c]) * tx
                out[o + c] = UInt8((top * (1 - ty) + bottom * ty).rounded())
            }
        } }
        return out
    }

    /// Puts the clips one after another in one MP4 (no re-encoding).
    static func join(_ files: [URL], to output: URL) async throws {
        let mix = AVMutableComposition()
        guard let track = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw MVError("The two clips couldn't be joined.") }
        var at = CMTime.zero
        for f in files {
            let asset = AVURLAsset(url: f)
            guard let v = try await asset.loadTracks(withMediaType: .video).first else { throw MVError("One half of the flight couldn't be read.") }
            let range = try await v.load(.timeRange)
            try track.insertTimeRange(range, of: v, at: at); at = at + range.duration
        }
        try? FileManager.default.removeItem(at: output)
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough) else { throw MVError("The two clips couldn't be joined.") }
        export.outputURL = output; export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else { throw MVError("The two clips couldn't be joined: \(export.error?.localizedDescription ?? "unknown problem")") }
    }

    /// Where a half-finished there-and-back order stands. Written to disk before anything else can go wrong, so a paid half is never bought twice.
    struct Legs: Codable { var jobs: [String?] = [nil, nil]; var costs: [Double] = [0, 0] }
}

extension LoopVideo {
    /// The landing picture for the picture in use, if one has been made and is still on disk.
    public static func landing(_ p: LoopProject, dir: URL) -> String? {
        guard let pic = p.picture, let b = p.landings[pic], FileManager.default.fileExists(atPath: dir.appendingPathComponent(b).path) else { return nil }
        return b
    }

    /// Draws (or takes your own) landing picture for the picture in use.
    public static func makeLanding(_ p: inout LoopProject, dir: URL, own: URL? = nil, bird: CGPoint? = nil, spot: CGPoint? = nil, config: Config = .load()) async throws {
        let base = p
        guard let pic = p.picture else { throw MVError("Make or add the picture first.") }
        let name = "landing-\(UUID().uuidString.prefix(8)).jpg"
        if let own {
            guard let data = Pipeline.firstFrameJPEG(file: own) else { throw MVError("That picture couldn't be read.") }
            try data.write(to: dir.appendingPathComponent(name))
        } else {
            guard bird != nil else { throw MVError("Click on the bird in the picture first.") }
            let r = try await Flight.drawLanding(start: dir.appendingPathComponent(pic), to: p.flyTo, bird: bird ?? CGPoint(x: 0.5, y: 0.5), spot: spot, apiKey: config.openRouterKey)
            try r.data.write(to: dir.appendingPathComponent(name))
            p.imagesUSD += r.cost
        }
        p.landings[pic] = name
        try saveMediaResult(p, startedFrom: base, dir: dir)
    }

    /// Orders the flight there and back (two 5 s clips) and joins them into one loop clip. Each half is remembered on disk, so trying again after a
    /// failure finishes the job without paying again for the half that worked.
    static func makeFlightClip(_ p: inout LoopProject, dir: URL, landing b: String, config: Config, onPhase: ((String) -> Void)?,
                               generate: ((String, Data, Data, @escaping (String) throws -> Void) async throws -> OpenRouterVideo.Clip)? = nil,
                               fetch: ((String) async -> OpenRouterVideo.JobResult)? = nil) async throws {
        let base = p
        guard let pic = p.picture, let first = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(pic)),
              let second = Pipeline.firstFrameJPEG(file: dir.appendingPathComponent(b)) else { throw MVError("The two flight pictures couldn't be read.") }
        let key = String(stableSeed(pic + "|" + b))
        let record = dir.appendingPathComponent("flight-\(key).json")
        var legs = Flight.Legs()
        if FileManager.default.fileExists(atPath: record.path) { legs = try JSONDecoder().decode(Flight.Legs.self, from: Data(contentsOf: record)) }
        func keep() throws { try JSONEncoder().encode(legs).write(to: record, options: .atomic) }
        let files = [0, 1].map { dir.appendingPathComponent("flight-\(key)-\($0 + 1).mp4") }
        for n in 0..<2 where !FileManager.default.fileExists(atPath: files[n].path) {
            let half = n == 0 ? "there" : "back"
            if let job = legs.jobs[n] {
                onPhase?("Collecting the flight \(half), which is already paid for…")
                let status = if let fetch { await fetch(job) } else { await OpenRouterVideo.fetchFinished(jobID: job, apiKey: config.openRouterKey) }
                switch status {
                case .finished(let data, let cost):
                    legs.costs[n] = cost ?? Double(Flight.legSeconds) * OpenRouterVideo.fallbackPricePerSecond; try keep()
                    try data.write(to: files[n], options: .atomic)
                    continue
                case .running, .unknown: throw MVError("The flight \(half) is already ordered and paid for (job \(job)) and isn't ready yet. Press the button again in a few minutes: you will not be charged again for it.")
                case .failed: legs.jobs[n] = nil; try keep()
                }
            }
            onPhase?("Making the flight \(half) (clip \(n + 1) of 2)…")
            let prompt = Flight.clipPrompt(to: p.flyTo, returning: n == 1)
            let from = n == 0 ? first : second, to = n == 0 ? second : first
            let onJob: (String) throws -> Void = { id in legs.jobs[n] = id; try keep() }
            let clip: OpenRouterVideo.Clip
            if let generate { clip = try await generate(prompt, from, to, onJob) }
            else { clip = try await OpenRouterVideo.generate(prompt: prompt, firstFrameJPEG: from, lastFrameJPEG: to, seconds: Flight.legSeconds, apiKey: config.openRouterKey, onJob: onJob, onPhase: onPhase) }
            legs.costs[n] = clip.costUSD ?? Double(Flight.legSeconds) * OpenRouterVideo.fallbackPricePerSecond; try keep()
            try clip.data.write(to: files[n], options: .atomic)
        }
        onPhase?("Joining the two halves…")
        let name = "clip-flight-\(key)-\(UUID().uuidString.prefix(6)).mp4"
        try await Flight.join(files, to: dir.appendingPathComponent(name))
        let cost = legs.costs.reduce(0, +)
        _ = PictureLibrary.saveClip(dir.appendingPathComponent(name), pictureName: nil, title: p.title, config: config)
        p.clips.append(name); p.clip = name; p.videoUSD += cost; p.versionCosts[name] = cost; p.versionQualities[name] = "Flight 768p"
        p.clipFlights[name] = b; p.clipWarning = nil
        // the whole clip, never cut to a "best loop" (that would cut the flight out); it ends on the picture it started from
        p.trims[name] = nativeJoin(dir.appendingPathComponent(name)) ?? ClipTrim(blend: 0.25)
        try saveMediaResult(p, startedFrom: base, dir: dir)
        // keep the paid halves until the project has saved the joined clip
        for f in files + [record] { try? FileManager.default.removeItem(at: f) }
    }
}
