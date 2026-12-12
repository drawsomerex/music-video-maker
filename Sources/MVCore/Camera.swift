// The camera director's model: a "shot" is a camera move on one picture. It is a list of stops (keys) the camera visits, how it repeats, and (for 3D) how much the
// picture is pulled apart in depth. `CameraRig` turns a shot into the camera at any moment (pure maths, no pictures: the preview, the demos, the saved clip and the
// tests all use it, so what you see is what you get). The older "dots" (`KenBurnsPath`) are read as shots, so every saved project still opens and renders.
import Foundation
import CoreGraphics

/// How the move repeats. The long video plays the clip over and over, so the join between the end and the start has to be hidden.
public enum CameraRepeat: String, Codable, CaseIterable, Hashable {
    case roundTrip = "roundTrip"          // goes there and comes back to where it began (slowing at each stop)
    case oneWayBlend = "oneWayBlend"      // one steady move, then the picture softly dissolves back to the start
    case endless = "endless"              // a smooth loop that never stops or resets (a gentle circle)
    public var title: String { switch self { case .roundTrip: "Back and forth"; case .oneWayBlend: "One way, then a soft blend"; case .endless: "Endless drift" } }
    public var explanation: String {
        switch self {
        case .roundTrip: "The camera goes to the end of the move and comes back to where it began."
        case .oneWayBlend: "The camera makes one steady move. At the end the picture softly dissolves back to the start."
        case .endless: "The camera drifts round a smooth loop that never stops and never jumps."
        }
    }
}
/// How the camera moves between two stops.
public enum CameraEase: String, Codable, CaseIterable {
    case flow = "flow"                    // keeps moving as it passes the stop
    case smooth = "smooth"                // slows down into the stop and speeds up after it
    case soft = "soft"                    // slows down a lot
    public var title: String { switch self { case .flow: "Steady"; case .smooth: "Gentle start and stop"; case .soft: "Very soft" } }
}

/// One stop of the camera.
public struct CameraKey: Codable, Hashable {
    public var t = 0.0                    // when, as a share of the shot (0…1)
    public var x = 0.5, y = 0.5           // where the view sits: 0 = against the left / top edge of the picture, 1 = against the right / bottom edge, 0.5 = the middle
    public var zoom = 1.0                 // how close (1 = the whole picture, up to 3×)
    public var roll = 0.0                 // tilt the picture, degrees (±10)
    public var yaw = 0.0, pitch = 0.0     // look round the 3D scene, degrees (±8; needs the 3D depth to be noticeable)
    public var depthAmount = 1.0          // 0…1: how much of the picture's 3D shows at this stop (1 = all of the 3D amount chosen for the clip)
    public var dolly = 0.0                // 0…1: the lens widens as the camera moves in (the "vertigo" look; needs depth)
    public var hold = 0.0                 // 0…0.8: the share of the next stretch the camera rests here (older projects)
    public var holdSeconds = 0.0          // 0…120: seconds the camera rests here before it moves on (wins over `hold` when above 0)
    public var ease: CameraEase = .smooth
    public init(t: Double = 0, x: Double = 0.5, y: Double = 0.5, zoom: Double = 1, roll: Double = 0, yaw: Double = 0, pitch: Double = 0, dolly: Double = 0, hold: Double = 0, holdSeconds: Double = 0, depthAmount: Double = 1, ease: CameraEase = .smooth) {
        self.depthAmount = depthAmount; self.holdSeconds = holdSeconds; self.t = t; self.x = x; self.y = y; self.zoom = zoom; self.roll = roll; self.yaw = yaw; self.pitch = pitch; self.dolly = dolly; self.hold = hold; self.ease = ease
    }
    enum CodingKeys: String, CodingKey { case t, x, y, zoom, roll, yaw, pitch, dolly, hold, holdSeconds, depthAmount, ease }
    public init(from d: Decoder) throws {                        // every field is optional so a partial or newer file still opens
        let c = try d.container(keyedBy: CodingKeys.self)
        func num(_ k: CodingKeys, _ def: Double) -> Double { ((try? c.decodeIfPresent(Double.self, forKey: k)) ?? nil) ?? def }
        t = num(.t, 0); x = num(.x, 0.5); y = num(.y, 0.5); zoom = num(.zoom, 1); roll = num(.roll, 0); yaw = num(.yaw, 0); pitch = num(.pitch, 0); dolly = num(.dolly, 0); hold = num(.hold, 0); holdSeconds = num(.holdSeconds, 0); depthAmount = num(.depthAmount, 1)
        ease = ((try? c.decodeIfPresent(String.self, forKey: .ease)) ?? nil).flatMap(CameraEase.init(rawValue:)) ?? .smooth
        self = cleaned
    }
    public func encode(to e: Encoder) throws {                   // only finite numbers are ever written (a NaN once made a project impossible to save)
        let k = cleaned
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(k.t, forKey: .t); try c.encode(k.x, forKey: .x); try c.encode(k.y, forKey: .y); try c.encode(k.zoom, forKey: .zoom); try c.encode(k.roll, forKey: .roll)
        try c.encode(k.yaw, forKey: .yaw); try c.encode(k.pitch, forKey: .pitch); try c.encode(k.dolly, forKey: .dolly); try c.encode(k.hold, forKey: .hold); try c.encode(k.holdSeconds, forKey: .holdSeconds); try c.encode(k.depthAmount, forKey: .depthAmount); try c.encode(k.ease.rawValue, forKey: .ease)
    }
    public var cleaned: CameraKey {
        func f(_ v: Double, _ lo: Double, _ hi: Double, _ def: Double) -> Double { v.isFinite ? min(hi, max(lo, v)) : def }
        return CameraKey(t: f(t, 0, 1, 0), x: f(x, 0, 1, 0.5), y: f(y, 0, 1, 0.5), zoom: f(zoom, 1, 3, 1), roll: f(roll, -10, 10, 0), yaw: f(yaw, -8, 8, 0), pitch: f(pitch, -8, 8, 0),
                         dolly: f(dolly, 0, 1, 0), hold: f(hold, 0, 0.8, 0), holdSeconds: f(holdSeconds, 0, 120, 0), depthAmount: f(depthAmount, 0, 1, 1), ease: ease)
    }
}

/// How the picture is pulled apart in depth (3D). `strength` 0 = flat.
public struct CameraDepth: Codable, Hashable {
    public var strength = 0.0             // 0 (flat) … 1 (a lot)
    public var focus = 0.5                // the depth that stays put while nearer things move more and farther things less (0 far … 1 near)
    public var source = "none"            // "none" | "light" (built-in guess) | "model" (the 3D model) | "embedded" (the photo's own depth)
    public var hash: String? = nil        // the picture the saved depth belongs to; a different picture needs new depth
    public init(strength: Double = 0, focus: Double = 0.5, source: String = "none", hash: String? = nil) { self.strength = strength; self.focus = focus; self.source = source; self.hash = hash }
    enum CodingKeys: String, CodingKey { case strength, focus, source, hash }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        strength = ((try? c.decodeIfPresent(Double.self, forKey: .strength)) ?? nil) ?? 0; focus = ((try? c.decodeIfPresent(Double.self, forKey: .focus)) ?? nil) ?? 0.5
        source = ((try? c.decodeIfPresent(String.self, forKey: .source)) ?? nil) ?? "none"; hash = (try? c.decodeIfPresent(String.self, forKey: .hash)) ?? nil
        self = cleaned
    }
    public func encode(to e: Encoder) throws {
        let k = cleaned
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(k.strength, forKey: .strength); try c.encode(k.focus, forKey: .focus); try c.encode(k.source, forKey: .source); try c.encodeIfPresent(k.hash, forKey: .hash)
    }
    public var cleaned: CameraDepth { CameraDepth(strength: strength.isFinite ? min(1, max(0, strength)) : 0, focus: focus.isFinite ? min(1, max(0, focus)) : 0.5, source: source, hash: hash) }
}

/// The named moves offered as one-click tiles.
public enum CameraPreset: String, CaseIterable, Codable {
    case still, pushIn, pullBack, driftRight, driftLeft, rise, sink, lookAround, float, dollyZoom
    public var title: String {
        switch self {
        case .still: "Hold still"; case .pushIn: "Slow push in"; case .pullBack: "Slow pull back"; case .driftRight: "Drift right"; case .driftLeft: "Drift left"
        case .rise: "Rise up"; case .sink: "Sink down"; case .lookAround: "Look around"; case .float: "Float"; case .dollyZoom: "Vertigo zoom"
        }
    }
    public var caption: String {
        switch self {
        case .still: "The camera does not move."
        case .pushIn: "Glides closer and ends tighter."
        case .pullBack: "Starts close and slowly widens."
        case .driftRight: "Slides gently to the right and back."
        case .driftLeft: "Slides gently to the left and back."
        case .rise: "Lifts up the picture like a crane."
        case .sink: "Settles down the picture."
        case .lookAround: "Turns like a head on a tripod."
        case .float: "Floats in a tiny circle, so near things shift more than far things."
        case .dollyZoom: "Moves in while the lens widens: the background stretches."
        }
    }
    /// Moves that look flat without depth (they are offered on a picture of any kind, but only come alive with 3D).
    public var usesDepth: Bool { self == .lookAround || self == .float || self == .dollyZoom }
}

/// One camera move on one picture.
public struct CameraShot: Codable, Hashable {
    public var version = 1
    public var preset: String? = nil          // the named move this started as (nil = made by hand)
    public var keys: [CameraKey]
    public var seconds = 45.0                 // how long one round takes
    public var repeatMode: CameraRepeat = .roundTrip
    public var blend = 1.6                    // seconds of soft blend for "one way"
    public var amount = 0.5                   // "how far" (0 little … 1 lots): the preset is rebuilt from it
    public var smooth: CameraEase = .smooth   // "how smooth": the ease of the preset's stops
    public var depth = CameraDepth()

    public init(preset: String? = nil, keys: [CameraKey], seconds: Double = 45, repeatMode: CameraRepeat = .roundTrip, blend: Double = 1.6, amount: Double = 0.5, smooth: CameraEase = .smooth, depth: CameraDepth = CameraDepth()) {
        self.preset = preset; self.keys = keys; self.seconds = seconds; self.repeatMode = repeatMode; self.blend = blend; self.amount = amount; self.smooth = smooth; self.depth = depth
    }
    enum CodingKeys: String, CodingKey { case version, preset, keys, seconds, repeatMode, blend, amount, smooth, depth }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func num(_ k: CodingKeys, _ def: Double) -> Double { ((try? c.decodeIfPresent(Double.self, forKey: k)) ?? nil) ?? def }
        version = ((try? c.decodeIfPresent(Int.self, forKey: .version)) ?? nil) ?? 1
        preset = (try? c.decodeIfPresent(String.self, forKey: .preset)) ?? nil
        keys = ((try? c.decodeIfPresent([CameraKey].self, forKey: .keys)) ?? nil) ?? []
        seconds = num(.seconds, 45); blend = num(.blend, 1.6); amount = num(.amount, 0.5)
        repeatMode = ((try? c.decodeIfPresent(String.self, forKey: .repeatMode)) ?? nil).flatMap(CameraRepeat.init(rawValue:)) ?? .roundTrip
        smooth = ((try? c.decodeIfPresent(String.self, forKey: .smooth)) ?? nil).flatMap(CameraEase.init(rawValue:)) ?? .smooth
        depth = ((try? c.decodeIfPresent(CameraDepth.self, forKey: .depth)) ?? nil) ?? CameraDepth()
        self = cleaned
    }
    public func encode(to e: Encoder) throws {
        let k = cleaned
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(k.version, forKey: .version); try c.encodeIfPresent(k.preset, forKey: .preset); try c.encode(k.keys, forKey: .keys); try c.encode(k.seconds, forKey: .seconds)
        try c.encode(k.repeatMode.rawValue, forKey: .repeatMode); try c.encode(k.blend, forKey: .blend); try c.encode(k.amount, forKey: .amount); try c.encode(k.smooth.rawValue, forKey: .smooth); try c.encode(k.depth, forKey: .depth)
    }

    public static let minSeconds = 6.0, maxSeconds = 180.0
    /// Always two stops or more in order, every number finite and in range.
    public var cleaned: CameraShot {
        var ks = keys.map(\.cleaned).sorted { $0.t < $1.t }
        while ks.count < 2 { ks.append(CameraKey(t: ks.isEmpty ? 0 : 1, zoom: 1.1)) }
        ks[0].t = 0
        for i in 1..<ks.count where ks[i].t <= ks[i - 1].t { ks[i].t = min(1, ks[i - 1].t + 0.01) }
        if (ks.last?.t ?? 0) >= 1, repeatMode != .oneWayBlend { ks = ks.map { var k = $0; k.t = min(0.99, k.t); return k } }
        return CameraShot(preset: preset, keys: ks, seconds: seconds.isFinite ? min(Self.maxSeconds, max(Self.minSeconds, seconds)) : 45, repeatMode: repeatMode,
                          blend: blend.isFinite ? min(4, max(0.4, blend)) : 1.6, amount: amount.isFinite ? min(1, max(0, amount)) : 0.5, smooth: smooth, depth: depth.cleaned)
    }
    /// Stops spread evenly: one way ends exactly at the end; a closed move gives the way back the last share.
    public func retimed() -> CameraShot {
        var s = self; let n = s.keys.count
        for i in 0..<n { s.keys[i].t = repeatMode == .oneWayBlend ? Double(i) / Double(max(1, n - 1)) : Double(i) / Double(n) }
        return s
    }
    /// True when the clip is one steady move whose end is dissolved into its start by the long video.
    public var blendSeconds: Double { repeatMode == .oneWayBlend ? min(blend, seconds / 3) : 0 }

    // MARK: stops placed at exact times (the director's timeline)
    /// When stop `i` happens, in seconds from the start of the clip.
    public func time(of i: Int) -> Double { cleaned.keys[min(max(0, i), cleaned.keys.count - 1)].t * cleaned.seconds }
    /// The stop's time moved to `sec` (kept between its neighbours, at least 0.2 s from each; the first stop stays at 0).
    public func settingTime(_ i: Int, _ sec: Double) -> CameraShot {
        var s = cleaned; guard s.keys.indices.contains(i), i > 0 else { return s }
        let gap = 0.2 / s.seconds
        let lo = s.keys[i - 1].t + gap, hi = i + 1 < s.keys.count ? s.keys[i + 1].t - gap : (repeatMode == .oneWayBlend ? 1 : 1 - gap)
        if hi >= lo { s.keys[i].t = min(hi, max(lo, sec / s.seconds)) }
        s.preset = nil; return s
    }
    /// A new stop at `sec`, with the camera exactly as it is there now.
    public func addingStop(atSeconds sec: Double) -> (shot: CameraShot, index: Int) {
        var s = cleaned
        let u = min(0.98, max(0.01, sec / s.seconds)), f = CameraRig(s).frame(at: u)
        var k = CameraKey(t: u, x: f.x, y: f.y, zoom: f.zoom, roll: f.roll, yaw: f.yaw, pitch: f.pitch, dolly: f.dolly, depthAmount: f.depthAmount, ease: s.smooth)
        if let near = s.keys.firstIndex(where: { abs($0.t - u) < 0.2 / s.seconds }) { k.t = min(0.98, s.keys[near].t + 0.5 / s.seconds) }
        s.keys.append(k); s.preset = nil; s = s.cleaned
        return (s, s.keys.firstIndex { abs($0.t - k.t) < 1e-6 } ?? 0)
    }
    /// A copy of stop `i` half a second later (or in the next free gap).
    public func duplicating(_ i: Int) -> (shot: CameraShot, index: Int) {
        var s = cleaned; guard s.keys.indices.contains(i) else { return (s, 0) }
        var k = s.keys[i]; k.t = min(0.98, k.t + 0.5 / s.seconds)
        if i + 1 < s.keys.count, k.t >= s.keys[i + 1].t - 0.1 / s.seconds { k.t = (s.keys[i].t + s.keys[i + 1].t) / 2 }
        s.keys.append(k); s.preset = nil; s = s.cleaned
        return (s, s.keys.firstIndex { abs($0.t - k.t) < 1e-6 } ?? 0)
    }
    public func removingStop(_ i: Int) -> CameraShot {
        var s = cleaned; guard s.keys.count > 2, s.keys.indices.contains(i) else { return s }
        s.keys.remove(at: i); s.preset = nil; return s.cleaned
    }
    /// Changes the clip's length, keeping every stop at the same share of it (a stop at 40 % stays at 40 %).
    public func withSeconds(_ sec: Double) -> CameraShot { var s = self; s.seconds = sec; return s.cleaned }

    // MARK: the older "dots"
    /// An older path of dots read as a shot: a smooth closed loop through the dots at the same time spacing. The dots' absolute positions (which the old clamp
    /// silently pulled back inside the picture) become positions in the legal range, so the first and middle frames look as they always did.
    public init(legacy path: LoopVideo.KenBurnsPath) {
        let p = path.cleaned
        let keys = p.points.enumerated().map { (i, q) -> CameraKey in
            func norm(_ v: Double, _ z: Double) -> Double { z <= 1.0001 ? 0.5 : min(1, max(0, (min(max(v, 1 / (2 * z)), 1 - 1 / (2 * z)) - 1 / (2 * z)) / (1 - 1 / z))) }
            return CameraKey(t: Double(i) / Double(p.points.count), x: norm(q.x, q.zoom), y: norm(q.y, q.zoom), zoom: q.zoom, ease: .flow)
        }
        self.init(preset: nil, keys: keys, seconds: p.seconds, repeatMode: .roundTrip, smooth: .flow)
    }
    /// The same move as the older dots (so an older copy of the app that opens a newer project still finds a move).
    public var legacyPath: LoopVideo.KenBurnsPath {
        let c = cleaned
        let pts = c.keys.map { k -> LoopVideo.KenBurnsPoint in
            let hx = 1 / (2 * k.zoom), hy = 1 / (2 * k.zoom)
            return LoopVideo.KenBurnsPoint(x: hx + k.x * (1 - 2 * hx), y: hy + k.y * (1 - 2 * hy), zoom: k.zoom)
        }
        return LoopVideo.KenBurnsPath(points: pts, seconds: min(120, max(6, c.seconds))).cleaned
    }

    // MARK: presets
    /// The named move, rebuilt from "how far" (`amount`), "how slow" (`seconds`) and "how smooth" (`smooth`).
    public static func preset(_ p: CameraPreset, amount a: Double = 0.5, seconds: Double? = nil, smooth: CameraEase = .smooth, depthStrength: Double? = nil) -> CameraShot {
        let a = min(1, max(0, a))
        let dz = 0.08 + 0.40 * a                                  // how much closer a push in ends
        let pan = 0.20 + 0.30 * a                                 // how far a drift slides, as a share of the way across
        func k(_ x: Double = 0.5, _ y: Double = 0.5, z: Double = 1, roll: Double = 0, yaw: Double = 0, pitch: Double = 0, dolly: Double = 0) -> CameraKey {
            CameraKey(x: x, y: y, zoom: z, roll: roll, yaw: yaw, pitch: pitch, dolly: dolly, ease: smooth)
        }
        var keys: [CameraKey], mode = CameraRepeat.roundTrip, secs = 45.0, strength = 0.0
        switch p {
        case .still: keys = [k(z: 1), k(z: 1)]; secs = 20
        case .pushIn: keys = [k(0.5, 0.5, z: 1.04), k(0.55, 0.5, z: 1.04 + dz)]; mode = .oneWayBlend
        case .pullBack: keys = [k(0.55, 0.5, z: 1.04 + dz), k(0.5, 0.5, z: 1.04)]; mode = .oneWayBlend
        case .driftRight: keys = [k(0.5 - pan, 0.5, z: 1.12 + 0.1 * a), k(0.5 + pan, 0.5, z: 1.12 + 0.1 * a)]; secs = 40
        case .driftLeft: keys = [k(0.5 + pan, 0.5, z: 1.12 + 0.1 * a), k(0.5 - pan, 0.5, z: 1.12 + 0.1 * a)]; secs = 40
        case .rise: keys = [k(0.5, 0.9, z: 1.15 + 0.1 * a, roll: -0.4), k(0.5, 0.1, z: 1.15 + 0.1 * a, roll: 0.4)]; mode = .oneWayBlend
        case .sink: keys = [k(0.5, 0.1, z: 1.15 + 0.1 * a, roll: 0.4), k(0.5, 0.9, z: 1.15 + 0.1 * a, roll: -0.4)]; mode = .oneWayBlend
        case .lookAround:
            let yaw = 2 + 4 * a
            keys = [k(0.5 - pan * 0.7, 0.5, z: 1.14, yaw: -yaw), k(0.5, 0.5, z: 1.14), k(0.5 + pan * 0.7, 0.5, z: 1.14, yaw: yaw), k(0.5, 0.5, z: 1.14)]
            mode = .endless; secs = 50; strength = 0.5
        case .float:
            let r = 0.4 + 0.6 * a
            keys = (0..<8).map { i -> CameraKey in
                let th = 2 * Double.pi * Double(i) / 8
                return k(0.5 + 0.30 * r * cos(th), 0.5 + 0.22 * r * sin(th), z: 1.16, roll: 0.5 * r * sin(th), yaw: 4 * r * cos(th), pitch: 2.5 * r * sin(th))
            }
            mode = .endless; secs = 40; strength = 0.6
        case .dollyZoom:
            keys = [k(0.5, 0.5, z: 1.14), k(0.5, 0.5, z: 1.14, dolly: 0.6 + 0.4 * a)]
            secs = 30; strength = 0.7
        }
        if let s = seconds { secs = s }
        var shot = CameraShot(preset: p.rawValue, keys: keys, seconds: secs, repeatMode: mode, blend: 1.6, amount: a, smooth: smooth, depth: CameraDepth(strength: depthStrength ?? strength))
        if mode == .endless { for i in shot.keys.indices { shot.keys[i].ease = .flow } }
        return shot.retimed().cleaned
    }
    /// A named move rebuilt with new sliders, keeping what else was chosen (the way it repeats, the 3D settings).
    public func rebuilt(amount: Double? = nil, seconds: Double? = nil, smooth: CameraEase? = nil) -> CameraShot {
        guard let name = preset, let p = CameraPreset(rawValue: name) else {
            var s = self; if let sec = seconds { s.seconds = sec }
            if let sm = smooth { s.smooth = sm; for i in s.keys.indices { s.keys[i].ease = sm } }
            return s.cleaned
        }
        var s = Self.preset(p, amount: amount ?? self.amount, seconds: seconds ?? self.seconds, smooth: smooth ?? self.smooth, depthStrength: depth.strength)
        s.depth = depth
        if repeatMode != s.repeatMode { s = s.withRepeat(repeatMode) }
        return s.cleaned
    }
    /// The same stops with another way of repeating (the stops are spaced again to suit it).
    public func withRepeat(_ r: CameraRepeat) -> CameraShot {
        var s = self; s.repeatMode = r
        if r == .endless { for i in s.keys.indices { s.keys[i].ease = .flow } }
        else if preset != nil { for i in s.keys.indices { s.keys[i].ease = smooth } }
        return s.retimed().cleaned
    }
}

/// The camera at one moment, in plain numbers. `x`/`y` are positions in the legal range (see `CameraKey`).
public struct CameraFrame: Equatable {
    public var x = 0.5, y = 0.5, zoom = 1.0, roll = 0.0, yaw = 0.0, pitch = 0.0, dolly = 0.0, depthAmount = 1.0
    public init(x: Double = 0.5, y: Double = 0.5, zoom: Double = 1, roll: Double = 0, yaw: Double = 0, pitch: Double = 0, dolly: Double = 0, depthAmount: Double = 1) {
        self.depthAmount = depthAmount; self.x = x; self.y = y; self.zoom = zoom; self.roll = roll; self.yaw = yaw; self.pitch = pitch; self.dolly = dolly
    }
    public var isFinite: Bool { [x, y, zoom, roll, yaw, pitch, dolly, depthAmount].allSatisfy { $0.isFinite } }

    /// Where the camera really looks on a canvas of `w`×`h` (in canvas pixels), with the zoom raised just enough that the view never leaves the picture (a tilt or a
    /// turn needs a little extra room), and the middle of the view moved so that the whole view stays inside.
    public struct View: Equatable { public var cx: Double, cy: Double, zoom: Double }
    public func view(w: Double, h: Double, depthStrength: Double = 0, focus: Double = 0.5) -> View {
        let r = abs(roll) * .pi / 180
        var zmin = max(cos(r) + (h / w) * sin(r), cos(r) + (w / h) * sin(r))                // the view, turned, still inside the picture
        // 3D: turning the scene slides near and far parts sideways, and a "vertigo" shrinks the far parts; the view keeps clear of the edge by that much
        let zr = depthStrength * 0.4 * w * max(focus, 1 - focus)                             // the farthest bit from the stay-put depth, in canvas pixels
        let dolly = min(1, max(0, self.dolly)), D = w * (6 - 4.5 * dolly), D0 = 6 * w
        let pad = w * 0.012 * (abs(yaw) + abs(pitch)) / 8 * (D0 / D) * (depthStrength > 0 ? 1 : 0.5)
        let extraX = zr * abs(sin(yaw * .pi / 180)) + pad, extraY = zr * abs(sin(pitch * .pi / 180)) + pad * (h / w)
        zmin = max(zmin, 1 / max(0.2, 1 - 2 * extraX / w), 1 / max(0.2, 1 - 2 * extraY / h))
        if depthStrength > 0 && dolly > 0 { zmin *= (D * (D0 + zr)) > 0 ? (D0 * (D + zr)) / (D * (D0 + zr)) : 1 }
        let z = max(min(3, max(1, zoom)), zmin)
        let hx = (w * abs(cos(r)) + h * abs(sin(r))) / (2 * z) + extraX, hy = (w * abs(sin(r)) + h * abs(cos(r))) / (2 * z) + extraY
        let cx = hx >= w / 2 ? w / 2 : hx + min(1, max(0, x)) * (w - 2 * hx), cy = hy >= h / 2 ? h / 2 : hy + min(1, max(0, y)) * (h - 2 * hy)
        return View(cx: cx, cy: cy, zoom: z)
    }
    /// How far apart two camera moments are, in steps that a viewer would notice (1 ≈ a whole frame of travel).
    public func distance(to o: CameraFrame) -> Double {
        let zz = (zoom + o.zoom) / 2
        return hypot((x - o.x) * (1 - 1 / zz), (y - o.y) * (1 - 1 / zz) * (9.0 / 16)) + abs(log(zoom / o.zoom)) + abs(roll - o.roll) / 20 + (abs(yaw - o.yaw) + abs(pitch - o.pitch)) / 20 + abs(dolly - o.dolly)
    }
}

/// Turns a shot into the camera at any moment.
public struct CameraRig {
    public let shot: CameraShot
    private let keys: [CameraKey]
    private let closed: Bool
    public init(_ shot: CameraShot) {
        let s = shot.cleaned
        self.shot = s; keys = s.keys; closed = s.repeatMode != .oneWayBlend
    }
    private func vec(_ k: CameraKey) -> [Double] { [k.x, k.y, log(k.zoom), k.roll, k.yaw, k.pitch, k.dolly, k.depthAmount] }
    private func ease(_ s: Double, _ e: CameraEase) -> Double {
        let s = min(1, max(0, s))
        switch e { case .flow: return s; case .smooth: return s * s * (3 - 2 * s); case .soft: return s * s * s * (s * (s * 6 - 15) + 10) }
    }

    /// The camera `u` of the way through the shot. A closed move (back and forth, endless) repeats every 1; a one-way move runs from u = 0 to u = 1.
    public func frame(at u: Double) -> CameraFrame {
        var f = baseFrame(at: u)
        guard let sway = autoSway(at: u) else { return f }
        f.yaw = min(8, max(-8, f.yaw + sway.yaw)); f.pitch = min(8, max(-8, f.pitch + sway.pitch)); return f
    }
    /// With 3D on, a move that never turns the camera (a plain push-in, for one) would show no depth at all, because 3D only shows when the camera slides or turns.
    /// So such a move gets a small automatic sideways sway that starts and ends at rest (so the clip still loops). Moves with their own turns are left alone.
    public var swaysAutomatically: Bool { shot.depth.strength > 0 && keys.allSatisfy { $0.yaw == 0 && $0.pitch == 0 } }
    public func autoSway(at u: Double) -> (yaw: Double, pitch: Double)? {
        guard swaysAutomatically else { return nil }
        let uu = closed ? (u.isFinite ? u - u.rounded(.down) : 0) : min(1, max(0, u.isFinite ? u : 0))
        let a = 2 + 4 * min(1, shot.depth.strength), w = closed ? sin(2 * .pi * uu) : sin(.pi * uu)
        return (a * w, 0.25 * a * w)
    }
    private func baseFrame(at u: Double) -> CameraFrame {
        let n = keys.count
        let u = u.isFinite ? u : 0
        let uu = closed ? u - u.rounded(.down) : min(1, max(0, u))
        func T(_ i: Int) -> Double { closed ? keys[((i % n) + n) % n].t + Double(Int((Double(i) / Double(n)).rounded(.down))) : keys[min(n - 1, max(0, i))].t }
        // which stretch: from key i to key i + 1 (for a closed move the last stretch runs back to the first key at time 1)
        var i = 0
        for k in 0..<n where uu >= keys[k].t { i = k }
        let last = i == n - 1
        if !closed && last { return resolve(vec(keys[n - 1])) }
        let t0 = keys[i].t, t1 = last ? 1.0 : keys[i + 1].t
        let a = vec(keys[i]), b = vec(keys[(i + 1) % n])
        let span = max(1e-9, t1 - t0)
        var s = (uu - t0) / span
        let endless = shot.repeatMode == .endless
        let holdFrac = keys[i].holdSeconds > 0 ? min(0.95, keys[i].holdSeconds / max(1e-6, span * shot.seconds)) : keys[i].hold
        let hold = endless ? 0 : holdFrac
        s = hold >= 1 ? 0 : min(1, max(0, (s - hold) / (1 - hold)))
        let kind: CameraEase = endless ? .flow : keys[i].ease
        var out = [Double](repeating: 0, count: 8)
        if kind == .flow && n > 2 || (kind == .flow && closed) {
            // a smooth curve through the stops (Catmull-Rom with uneven spacing in time); the first and last stops of a one-way move have the chord as their slope
            func tangent(_ j: Int) -> [Double] {
                if !closed && (j <= 0 || j >= n - 1) {
                    let p = max(0, min(n - 1, j == 0 ? 0 : n - 2)), q = p + 1
                    let vp = vec(keys[p]), vq = vec(keys[q]), dt = max(1e-9, keys[q].t - keys[p].t)
                    return zip(vp, vq).map { ($1 - $0) / dt }
                }
                let jm = j - 1, jp = j + 1
                let vm = vec(keys[((jm % n) + n) % n]), vp = vec(keys[((jp % n) + n) % n])
                let dt = max(1e-9, T(jp) - T(jm))
                return zip(vm, vp).map { ($1 - $0) / dt }
            }
            let m0 = tangent(i), m1 = tangent(i + 1)
            let s2 = s * s, s3 = s2 * s
            for d in 0..<8 {
                out[d] = (2 * s3 - 3 * s2 + 1) * a[d] + (s3 - 2 * s2 + s) * span * m0[d] + (-2 * s3 + 3 * s2) * b[d] + (s3 - s2) * span * m1[d]
            }
        } else {
            let e = ease(s, kind)
            for d in 0..<8 { out[d] = a[d] + (b[d] - a[d]) * e }
        }
        return resolve(out)
    }
    private func resolve(_ v: [Double]) -> CameraFrame {
        CameraFrame(x: min(1, max(0, v[0])), y: min(1, max(0, v[1])), zoom: min(3, max(1, exp(v[2]))), roll: min(10, max(-10, v[3])), yaw: min(8, max(-8, v[4])), pitch: min(8, max(-8, v[5])), dolly: min(1, max(0, v[6])), depthAmount: min(1, max(0, v[7])))
    }
    /// How many frames the clip has at `fps`, and the moment of each.
    public func frameCount(fps: Int) -> Int { max(2, Int((shot.seconds * Double(fps)).rounded())) }
    public func u(forFrame f: Int, of count: Int) -> Double { closed ? Double(f) / Double(count) : Double(f) / Double(max(1, count - 1)) }
    public var isClosed: Bool { closed }

    // MARK: the join
    public struct Join { public var jump: Double; public var typicalStep: Double; public var softened: Bool
        /// Plain words about what a viewer sees where the clip starts again.
        public var seamless: Bool { softened || jump <= max(typicalStep * 2.5, 0.01) }
    }
    /// How big the jump is where the end of the clip meets its start, against an ordinary step.
    public func join(fps: Int = 30) -> Join {
        let n = frameCount(fps: fps)
        let a = frame(at: u(forFrame: n - 1, of: n)), b = frame(at: u(forFrame: 0, of: n))
        let step: Double = (1..<min(n, 60)).map { frame(at: u(forFrame: $0, of: n)).distance(to: frame(at: u(forFrame: $0 - 1, of: n))) }.max() ?? 0
        let jump = closed ? a.distance(to: b) : a.distance(to: b)
        return Join(jump: jump, typicalStep: closed ? step : max(step, 1e-6), softened: shot.repeatMode == .oneWayBlend && shot.blendSeconds >= 0.8)
    }
    /// A move that does not come back (one way with no soft blend) would jump; this is the one-click fix.
    public func fixedForJoin() -> CameraShot {
        if shot.repeatMode == .oneWayBlend { var s = shot; s.blend = min(4, max(shot.blend, 1.6)); return s.cleaned }
        return shot.withRepeat(.oneWayBlend)
    }
}

extension LoopVideo {
    /// The camera move for a picture: the one chosen with the camera director, else the older dots read as a shot, else the gentle default.
    public static func cameraShot(_ p: LoopProject, picture pic: String) -> CameraShot {
        if let s = p.cameraShots[pic] { return s.cleaned }
        return CameraShot(legacy: p.kenBurnsPaths[pic] ?? .standard)
    }
    /// Stores a picture's camera move (and the older dots that approximate it, so an older copy of the app still finds a move).
    public static func setCameraShot(_ p: inout LoopProject, picture pic: String, _ shot: CameraShot) {
        let s = shot.cleaned
        p.cameraShots[pic] = s
        p.kenBurnsPaths[pic] = s.legacyPath
    }
}
