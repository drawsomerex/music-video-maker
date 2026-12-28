// Ambient Soundscape data model, 57-layer catalog (64 verified CC0/PD recordings + 21 infinite DSP engines),
// 36 curated presets across 6 moods, custom preset storage, and harmonious Surprise Mix generator.
import Foundation

public enum AmbientLayerKind: String, Codable, Hashable, Sendable {
    case granular   // Multi-clip CC0/PD recording with non-repeating granular crossfades
    case scatter    // 3D Poisson random event scatterer (birds, thunder, frogs, owls, bells, whales)
    case dsp        // Infinite procedural DSP engine (0 files, mathematically never repeats)
}

public enum AmbientGroupID: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case water, weather, wildlife, travel, noise, synth
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .water:    "Waterfalls, Creeks, Rivers & Ocean"
        case .weather:  "Rain, Storms, Wind & Cozy Hearth"
        case .wildlife: "Crickets, Frogs, Birds & Wild Nature"
        case .travel:   "Travel, Cozy Places & Bells"
        case .noise:    "Noise Colors & Sleep Machines"
        case .synth:    "Synthesized Nature, Drones & Chimes"
        }
    }
    public var shortTitle: String {
        switch self {
        case .water:    "Water"
        case .weather:  "Rain & Fire"
        case .wildlife: "Wildlife"
        case .travel:   "Travel"
        case .noise:    "Noise Colors"
        case .synth:    "Synth & Calm"
        }
    }
    public var subtitle: String {
        switch self {
        case .water:    "Multi-clip CC0 water beds — non-repeating granular crossfades"
        case .weather:  "CC0 rain, hearth & wind beds + distance-scattered thunder"
        case .wildlife: "Real CC0 & Public Domain wildlife scattered in 3D stereo"
        case .travel:   "Sleeper train, wooden sailboat, coffee shop murmur & distant bells"
        case .noise:    "Infinite DSP sleep spectrum: White, Pink, Brown, Green, Blue, Violet, Grey & Fans"
        case .synth:    "100% copyright-free procedural nature, singing bowls, wind chimes & binaural beats"
        }
    }
}

public struct AmbientLayerSpec: Identifiable, Hashable, Sendable {
    public let id: String
    public let group: AmbientGroupID
    public let kind: AmbientLayerKind
    public let title: String
    public let desc: String
    public let clips: [String]
    public let dspType: String
    public let baseGain: Double
    public let dualHead: Bool
    public let rateJitter: Double
    public let panSpread: Double
    public let reverbSend: Double
    public let minGap: Double
    public let maxGap: Double
    public let farLowpass: Double

    public var hasActivityControl: Bool {
        kind == .scatter || ["creek", "rain", "crickets", "bowls", "chimes"].contains(dspType)
    }

    public init(
        id: String, group: AmbientGroupID, kind: AmbientLayerKind, title: String, desc: String,
        clips: [String] = [], dspType: String = "", baseGain: Double = 0.75,
        dualHead: Bool = false, rateJitter: Double = 0.025, panSpread: Double = 0.28,
        reverbSend: Double = 0.14, minGap: Double = 6, maxGap: Double = 20, farLowpass: Double = 2800
    ) {
        self.id = id; self.group = group; self.kind = kind; self.title = title; self.desc = desc
        self.clips = clips; self.dspType = dspType; self.baseGain = baseGain
        self.dualHead = dualHead; self.rateJitter = rateJitter; self.panSpread = panSpread
        self.reverbSend = reverbSend; self.minGap = minGap; self.maxGap = maxGap; self.farLowpass = farLowpass
    }
}

public struct AmbientLayerTuning: Codable, Equatable, Hashable, Sendable {
    public var pan: Double = 0          // -1 (left) ... +1 (right)
    public var tone: Double = 100       // 0 (muffled/far 650 Hz) ... 100 (full 18.5 kHz)
    public var density: Double = 1.0    // 0.3 ... 2.2 (event activity multiplier)
    public var muted: Bool = false

    public init(pan: Double = 0, tone: Double = 100, density: Double = 1.0, muted: Bool = false) {
        self.pan = Self.clamp(pan, -1, 1, default: 0)
        self.tone = Self.clamp(tone, 0, 100, default: 100)
        self.density = Self.clamp(density, 0.3, 2.2, default: 1.0)
        self.muted = muted
    }

    enum CodingKeys: String, CodingKey { case pan, tone, density, muted }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        pan = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .pan) ?? 0, -1, 1, default: 0)
        tone = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .tone) ?? 100, 0, 100, default: 100)
        density = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .density) ?? 1.0, 0.3, 2.2, default: 1.0)
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double, default d: Double) -> Double {
        v.isFinite ? min(hi, max(lo, v)) : d
    }
}

public struct AmbientMix: Codable, Equatable, Hashable, Sendable {
    public var levels: [String: Double] = [:]                // layer ID -> 0...100
    public var tuning: [String: AmbientLayerTuning] = [:]
    public var masterVolume: Double = 0.80                   // 0...1
    public var warmthDB: Double = 0.0                        // -6...+6 dB
    public var reverbAmount: Double = 0.32                   // 0...1
    public var smartAntiLoop: Bool = true
    public var organicBreathing: Bool = true
    public var crossfadeSeconds: Double = 3.8                // 1.5...6.0 s
    public var driftScale: Double = 1.0                      // 0.45 subtle, 1.0 natural, 1.75 lively
    public var droneKey: String = "C"                        // C, D, F, G, A
    public var binauralHz: Double = 6.0                      // 2, 4, 6, 10, 15 Hz
    public var musicVolume: Double = 0.85                    // 0...1 when blended with songs
    public var presetName: String? = nil

    public init() {}

    public var activeLayerIDs: [String] {
        AmbientCatalog.layers.compactMap { l in
            let v = levels[l.id] ?? 0
            let m = tuning[l.id]?.muted ?? false
            return (v > 0.5 && !m) ? l.id : nil
        }
    }
    public var activeCount: Int { activeLayerIDs.count }
    public var isActive: Bool { activeCount > 0 && masterVolume > 0.001 }

    public var summary: String {
        guard isActive else { return "Off" }
        let n = activeCount
        if let name = presetName, !name.isEmpty { return "\(name) (\(n) \(n == 1 ? "layer" : "layers"))" }
        let names = activeLayerIDs.prefix(3).compactMap { id in AmbientCatalog.byID[id]?.title }
        let more = n > 3 ? " +\(n - 3) more" : ""
        return names.joined(separator: ", ") + more
    }

    public mutating func sanitize() {
        masterVolume = AmbientLayerTuning.clamp(masterVolume, 0, 1, default: 0.8)
        warmthDB = AmbientLayerTuning.clamp(warmthDB, -6, 6, default: 0)
        reverbAmount = AmbientLayerTuning.clamp(reverbAmount, 0, 1, default: 0.32)
        crossfadeSeconds = AmbientLayerTuning.clamp(crossfadeSeconds, 1.5, 6.0, default: 3.8)
        driftScale = AmbientLayerTuning.clamp(driftScale, 0.2, 2.5, default: 1.0)
        binauralHz = AmbientLayerTuning.clamp(binauralHz, 1, 30, default: 6.0)
        musicVolume = AmbientLayerTuning.clamp(musicVolume, 0, 1, default: 0.85)
        if !AmbientCatalog.droneKeys.keys.contains(droneKey) { droneKey = "C" }
        levels = levels.compactMapValues { v in v.isFinite && v > 0 ? min(100, max(0, v)) : nil }
    }

    enum CodingKeys: String, CodingKey {
        case levels, tuning, masterVolume, warmthDB, reverbAmount, smartAntiLoop, organicBreathing,
             crossfadeSeconds, driftScale, droneKey, binauralHz, musicVolume, presetName
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        levels = try c.decodeIfPresent([String: Double].self, forKey: .levels) ?? [:]
        tuning = try c.decodeIfPresent([String: AmbientLayerTuning].self, forKey: .tuning) ?? [:]
        masterVolume = try c.decodeIfPresent(Double.self, forKey: .masterVolume) ?? 0.8
        warmthDB = try c.decodeIfPresent(Double.self, forKey: .warmthDB) ?? 0
        reverbAmount = try c.decodeIfPresent(Double.self, forKey: .reverbAmount) ?? 0.32
        smartAntiLoop = try c.decodeIfPresent(Bool.self, forKey: .smartAntiLoop) ?? true
        organicBreathing = try c.decodeIfPresent(Bool.self, forKey: .organicBreathing) ?? true
        crossfadeSeconds = try c.decodeIfPresent(Double.self, forKey: .crossfadeSeconds) ?? 3.8
        driftScale = try c.decodeIfPresent(Double.self, forKey: .driftScale) ?? 1.0
        droneKey = try c.decodeIfPresent(String.self, forKey: .droneKey) ?? "C"
        binauralHz = try c.decodeIfPresent(Double.self, forKey: .binauralHz) ?? 6.0
        musicVolume = try c.decodeIfPresent(Double.self, forKey: .musicVolume) ?? 0.85
        presetName = try c.decodeIfPresent(String.self, forKey: .presetName)
        sanitize()
    }

    public static func fromPreset(_ p: AmbientPreset) -> AmbientMix {
        var m = AmbientMix()
        m.levels = p.values
        if let t = p.tuning { m.tuning = t }
        if let hz = p.binauralHz { m.binauralHz = hz }
        if let k = p.droneKey { m.droneKey = k }
        m.presetName = p.name
        m.sanitize()
        return m
    }

    public static func surpriseMix() -> AmbientMix {
        struct Theme { let name: String; let beds: [String]; let weather: [String]; let accent: [String]; let pad: [String] }
        let themes: [Theme] = [
            Theme(name: "Forest & Water", beds: ["rec_creek", "rec_stream", "rec_waterfall", "rec_bubbling"],
                  weather: ["rec_wind", "rec_rain_pond"], accent: ["evt_birds", "evt_doves_ducks", "dsp_chimes", "rec_birds_bed"],
                  pad: ["dsp_green", "dsp_sub", "dsp_drone"]),
            Theme(name: "Cozy Storm", beds: ["rec_rain_roof", "rec_rain_indoor", "rec_rain_steady", "rec_storm_wind"],
                  weather: ["rec_fire", "rec_bonfire", "rec_wind_winter"], accent: ["evt_thunder", "rec_ship_creak"],
                  pad: ["dsp_brown", "dsp_sub"]),
            Theme(name: "Night Wilderness", beds: ["rec_crickets", "rec_peepers", "rec_swamp", "rec_dock"],
                  weather: ["rec_wind", "rec_fire"], accent: ["evt_frogs", "evt_night", "evt_wolves"],
                  pad: ["dsp_pink", "dsp_sub"]),
            Theme(name: "Deep Sleep & Travel", beds: ["rec_train", "rec_boat", "dsp_airplane", "dsp_starship", "dsp_fan"],
                  weather: ["rec_rain_indoor", "rec_ocean"], accent: ["dsp_bowls", "evt_bells", "evt_whales"],
                  pad: ["dsp_brown", "dsp_green", "dsp_grey"]),
        ]
        let th = themes.randomElement()!
        var m = AmbientMix()
        m.levels[th.beds.randomElement()!] = Double(Int.random(in: 52...78))
        m.levels[th.weather.randomElement()!] = Double(Int.random(in: 28...60))
        m.levels[th.accent.randomElement()!] = Double(Int.random(in: 26...62))
        if Bool.random() || Bool.random() { m.levels[th.pad.randomElement()!] = Double(Int.random(in: 16...38)) }
        m.presetName = "Surprise: \(th.name)"
        m.sanitize()
        return m
    }
}

public enum AmbientPresetCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case all, water, storms, night, travel, sleep, meditation, custom
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .all:        "All (36)"
        case .water:      "Water & Mountains"
        case .storms:     "Rain & Storms"
        case .night:      "Night & Wildlife"
        case .travel:     "Coast & Travel"
        case .sleep:      "Sleep & Noise"
        case .meditation: "Meditation & Focus"
        case .custom:     "My Saved"
        }
    }
}

public struct AmbientPreset: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var category: AmbientPresetCategory
    public var name: String
    public var values: [String: Double]
    public var tuning: [String: AmbientLayerTuning]? = nil
    public var droneKey: String? = nil
    public var binauralHz: Double? = nil
    public var isCustom: Bool = false

    public init(id: String, category: AmbientPresetCategory, name: String, values: [String: Double],
                tuning: [String: AmbientLayerTuning]? = nil, droneKey: String? = nil, binauralHz: Double? = nil, isCustom: Bool = false) {
        self.id = id; self.category = category; self.name = name; self.values = values
        self.tuning = tuning; self.droneKey = droneKey; self.binauralHz = binauralHz; self.isCustom = isCustom
    }
}

public enum AmbientCustomPresets {
    private static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MusicVideo")
    }
    public static var fileURL: URL {
        supportDir.appendingPathComponent("ambient_presets.json")
    }
    public static func load() -> [AmbientPreset] {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([AmbientPreset].self, from: data) else { return [] }
        return list
    }
    public static func save(_ list: [AmbientPreset]) {
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: fileURL, options: .atomic) }
    }
}

public enum AmbientCatalog {
    public static let droneKeys: [String: Double] = [
        "C": 130.81, "D": 146.83, "F": 174.61, "G": 98.00, "A": 110.00,
    ]
    public static let droneKeyOrder = ["C", "D", "F", "G", "A"]
    public static let binauralChoices: [(hz: Double, label: String)] = [
        (2, "Delta 2 Hz (Sleep)"),
        (4, "Delta 4 Hz (Deep)"),
        (6, "Theta 6 Hz (Calm)"),
        (10, "Alpha 10 Hz (Focus)"),
        (15, "Beta 15 Hz (Alert)"),
    ]

    /// Locates the bundled Resources/AmbientSounds folder in the .app bundle or source tree.
    public static func soundsDirectory() -> URL? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("AmbientSounds"),
           FileManager.default.fileExists(atPath: res.path) { return res }
        // Development / CLI / swift test fallback: walk up from source file and executable
        var candidates: [URL] = []
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        candidates.append(exe.appendingPathComponent("../Resources/AmbientSounds").standardizedFileURL)
        candidates.append(exe.appendingPathComponent("AmbientSounds"))
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<5 {
            candidates.append(dir.appendingPathComponent("Resources/AmbientSounds"))
            dir = dir.deletingLastPathComponent()
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AmbientSounds"))
        for c in candidates where FileManager.default.fileExists(atPath: c.path) { return c }
        return nil
    }

    public static func clipURL(_ clipID: String) -> URL? {
        guard let dir = soundsDirectory() else { return nil }
        for ext in ["m4a", "mp3", "wav", "caf"] {
            let u = dir.appendingPathComponent("\(clipID).\(ext)")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    public static let layers: [AmbientLayerSpec] = [
        // Water & Ocean (9)
        AmbientLayerSpec(id: "rec_waterfall", group: .water, kind: .granular, title: "Waterfall Cascade",
                         desc: "Falling water spray & rushing mountain rapids blended across random non-repeating slices.",
                         clips: ["waterfall_spray", "heavy_stream"], baseGain: 0.78, dualHead: true, rateJitter: 0.03, panSpread: 0.25, reverbSend: 0.14),
        AmbientLayerSpec(id: "rec_creek", group: .water, kind: .granular, title: "Alpine Babbling Creek",
                         desc: "Mountain creek & woodland brook trickle with lively stony water sparkle.",
                         clips: ["creek_alpine", "brook_trickle"], baseGain: 0.85, dualHead: true, rateJitter: 0.025, panSpread: 0.30, reverbSend: 0.12),
        AmbientLayerSpec(id: "rec_stream", group: .water, kind: .granular, title: "Woodland Stream & River",
                         desc: "Rushing forest stream, fast brook & shallow stony river — rich continuous flow.",
                         clips: ["stream_blanket", "fast_brook", "stony_river"], baseGain: 0.80, dualHead: true, rateJitter: 0.025, panSpread: 0.28, reverbSend: 0.15),
        AmbientLayerSpec(id: "rec_bubbling", group: .water, kind: .granular, title: "Bubbling Spring",
                         desc: "Close-up gentle bubbling spring & gurgling rocky water.",
                         clips: ["water_bubbling"], baseGain: 0.72, dualHead: false, rateJitter: 0.03, panSpread: 0.32, reverbSend: 0.14),
        AmbientLayerSpec(id: "rec_dock", group: .water, kind: .granular, title: "Lake Water on Wooden Dock",
                         desc: "Calm lakeshore water gently lapping against timber planks.",
                         clips: ["water_dock"], baseGain: 0.78, dualHead: false, rateJitter: 0.035, panSpread: 0.25, reverbSend: 0.18),
        AmbientLayerSpec(id: "rec_ocean", group: .water, kind: .granular, title: "Ocean Beach Surf",
                         desc: "Rolling coastal waves & shoreline surf with asynchronous wave timing.",
                         clips: ["ocean_beach", "ocean_surf"], baseGain: 0.82, dualHead: false, rateJitter: 0.04, panSpread: 0.24, reverbSend: 0.18),
        AmbientLayerSpec(id: "rec_ocean_storm", group: .water, kind: .granular, title: "Thunderous Storm Waves",
                         desc: "Heavy crashing ocean surf for dramatic coastal storm soundscapes.",
                         clips: ["ocean_storm", "ocean_surf"], baseGain: 0.80, dualHead: false, rateJitter: 0.045, panSpread: 0.26, reverbSend: 0.24),
        AmbientLayerSpec(id: "rec_underwater", group: .water, kind: .granular, title: "Deep Underwater Current",
                         desc: "Submerged flowing water rumble — deeply calming underwater immersion.",
                         clips: ["water_underwater"], baseGain: 0.75, dualHead: true, rateJitter: 0.04, panSpread: 0.20, reverbSend: 0.28),
        AmbientLayerSpec(id: "rec_rain_pond", group: .water, kind: .granular, title: "Raindrops on Still Pond",
                         desc: "Soft rainfall landing directly on open water.",
                         clips: ["rain_pond"], baseGain: 0.78, dualHead: true, rateJitter: 0.03, panSpread: 0.28, reverbSend: 0.16),

        // Weather & Cozy Hearth (9)
        AmbientLayerSpec(id: "rec_rain_steady", group: .weather, kind: .granular, title: "Steady Rain",
                         desc: "Full outdoor steady rainfall sliced continuously across overlapping heads.",
                         clips: ["rain_steady"], baseGain: 0.80, dualHead: true, rateJitter: 0.03, panSpread: 0.25, reverbSend: 0.12),
        AmbientLayerSpec(id: "rec_rain_roof", group: .weather, kind: .granular, title: "Rain on Cabin Roof",
                         desc: "Cozy roof & veranda rainfall patter for reading, studying & sleep.",
                         clips: ["rain_roof", "rain_veranda"], baseGain: 0.82, dualHead: true, rateJitter: 0.025, panSpread: 0.24, reverbSend: 0.14),
        AmbientLayerSpec(id: "rec_rain_indoor", group: .weather, kind: .granular, title: "Muffled Rain Indoors",
                         desc: "Soft sheltered rain heard from inside a warm cabin or bedroom.",
                         clips: ["rain_indoor", "rain_veranda"], baseGain: 0.84, dualHead: true, rateJitter: 0.03, panSpread: 0.20, reverbSend: 0.16),
        AmbientLayerSpec(id: "rec_storm_wind", group: .weather, kind: .granular, title: "Heavy Storm & Driving Wind",
                         desc: "Dramatic heavy downpour with sweeping gusty rain sheets.",
                         clips: ["rain_storm_wind", "rain_steady"], baseGain: 0.78, dualHead: true, rateJitter: 0.035, panSpread: 0.30, reverbSend: 0.18),
        AmbientLayerSpec(id: "evt_thunder", group: .weather, kind: .scatter, title: "Distant Rolling Thunder",
                         desc: "Random storm rolls with distance filtering, wide stereo & pitch variation.",
                         clips: ["thunder_1", "thunder_2", "thunder_3"], baseGain: 0.90, rateJitter: 0.11, panSpread: 0.75, reverbSend: 0.45, minGap: 10, maxGap: 28, farLowpass: 950),
        AmbientLayerSpec(id: "rec_wind", group: .weather, kind: .granular, title: "Forest Wind & Breeze",
                         desc: "Natural pine canopy wind and gentle mountain air currents.",
                         clips: ["wind_forest", "wind_blustery"], baseGain: 0.78, dualHead: false, rateJitter: 0.045, panSpread: 0.35, reverbSend: 0.22),
        AmbientLayerSpec(id: "rec_wind_winter", group: .weather, kind: .granular, title: "Winter Blizzard Wind",
                         desc: "Deep cold howling arctic wind — perfect paired with a warm fireplace.",
                         clips: ["wind_winter", "wind_blustery"], baseGain: 0.76, dualHead: false, rateJitter: 0.05, panSpread: 0.40, reverbSend: 0.28),
        AmbientLayerSpec(id: "rec_fire", group: .weather, kind: .granular, title: "Crackling Fireplace",
                         desc: "Cozy wood hearth, soft embers & natural crackles from 3 CC0 recordings.",
                         clips: ["fire_hearth", "fire_crackle", "fire_campfire"], baseGain: 0.86, dualHead: true, rateJitter: 0.02, panSpread: 0.25, reverbSend: 0.10),
        AmbientLayerSpec(id: "rec_bonfire", group: .weather, kind: .granular, title: "Roaring Bonfire & Kindling",
                         desc: "Big outdoor campfire flames & dry kindling snaps.",
                         clips: ["fire_bonfire", "fire_kindling"], baseGain: 0.80, dualHead: true, rateJitter: 0.025, panSpread: 0.28, reverbSend: 0.14),

        // Wildlife & Night (13)
        AmbientLayerSpec(id: "rec_crickets", group: .wildlife, kind: .granular, title: "Summer Night Crickets",
                         desc: "Layered night & distant field crickets — randomly sliced so patterns never repeat.",
                         clips: ["crickets_night", "crickets_far", "summer_night"], baseGain: 0.70, dualHead: true, rateJitter: 0.02, panSpread: 0.35, reverbSend: 0.20),
        AmbientLayerSpec(id: "rec_peepers", group: .wildlife, kind: .granular, title: "Spring Peepers Chorus",
                         desc: "Authentic wetland evening peeper frog chorus.",
                         clips: ["frogs_peepers"], baseGain: 0.65, dualHead: false, rateJitter: 0.02, panSpread: 0.30, reverbSend: 0.22),
        AmbientLayerSpec(id: "evt_frogs", group: .wildlife, kind: .scatter, title: "Pond Frogs (Scattered)",
                         desc: "Individual frog croaks & evening ribbets placed around the pond.",
                         clips: ["frogs_croak", "frogs_ribbet"], baseGain: 0.72, rateJitter: 0.05, panSpread: 0.80, reverbSend: 0.30, minGap: 6, maxGap: 20, farLowpass: 2400),
        AmbientLayerSpec(id: "rec_jungle", group: .wildlife, kind: .granular, title: "Rainforest & Jungle Canopy",
                         desc: "Lush tropical woodland insects & distant jungle life.",
                         clips: ["jungle_ambience"], baseGain: 0.68, dualHead: false, rateJitter: 0.025, panSpread: 0.35, reverbSend: 0.24),
        AmbientLayerSpec(id: "rec_swamp", group: .wildlife, kind: .granular, title: "Wetland Dusk Ambience",
                         desc: "Quiet marsh & bayou evening background atmosphere.",
                         clips: ["swamp_ambience"], baseGain: 0.68, dualHead: false, rateJitter: 0.025, panSpread: 0.30, reverbSend: 0.24),
        AmbientLayerSpec(id: "rec_birds_bed", group: .wildlife, kind: .granular, title: "Forest Birdsong Canopy",
                         desc: "Gentle woodland dawn birdsong bed, anti-loop sliced across random phrases.",
                         clips: ["birds_forest"], baseGain: 0.68, dualHead: false, rateJitter: 0.02, panSpread: 0.32, reverbSend: 0.25),
        AmbientLayerSpec(id: "evt_birds", group: .wildlife, kind: .scatter, title: "Songbirds & Woodpecker",
                         desc: "7 species (Canyon Wren, Meadowlark, Goldfinch, Bunting, Woodpecker) in 3D space.",
                         clips: ["bird_wren", "bird_meadowlark", "bird_song_small", "bird_echo", "bird_goldfinch", "bird_bunting", "woodpecker"],
                         baseGain: 0.74, rateJitter: 0.04, panSpread: 0.88, reverbSend: 0.34, minGap: 3.5, maxGap: 14, farLowpass: 3800),
        AmbientLayerSpec(id: "evt_doves_ducks", group: .wildlife, kind: .scatter, title: "Mourning Doves & Pond Ducks",
                         desc: "Gentle garden dove coos & peaceful distant waterfowl.",
                         clips: ["doves_coo", "pond_ducks"], baseGain: 0.66, rateJitter: 0.04, panSpread: 0.80, reverbSend: 0.32, minGap: 7, maxGap: 22, farLowpass: 3200),
        AmbientLayerSpec(id: "evt_coast_birds", group: .wildlife, kind: .scatter, title: "Coastal Seagulls & Shorebirds",
                         desc: "Ocean gulls & shorebirds drifting over beach surf.",
                         clips: ["seagulls_1", "seagulls_2", "shorebirds"], baseGain: 0.62, rateJitter: 0.05, panSpread: 0.88, reverbSend: 0.36, minGap: 6, maxGap: 19, farLowpass: 3400),
        AmbientLayerSpec(id: "evt_hawk", group: .wildlife, kind: .scatter, title: "Mountain Red-Tailed Hawk",
                         desc: "Rare high-altitude canyon hawk cries echoing in the distance.",
                         clips: ["hawk_cry"], baseGain: 0.56, rateJitter: 0.04, panSpread: 0.85, reverbSend: 0.48, minGap: 16, maxGap: 42, farLowpass: 3000),
        AmbientLayerSpec(id: "evt_night", group: .wildlife, kind: .scatter, title: "Great Horned Owl & Loons",
                         desc: "Evocative night owl hoots & northern lake loons with lush distance echo.",
                         clips: ["owl_hoot", "loons_lake"], baseGain: 0.68, rateJitter: 0.04, panSpread: 0.85, reverbSend: 0.50, minGap: 12, maxGap: 32, farLowpass: 2200),
        AmbientLayerSpec(id: "evt_wolves", group: .wildlife, kind: .scatter, title: "Distant Wolves Howling",
                         desc: "Rare far-off wilderness wolf pack calls.",
                         clips: ["wolves_far"], baseGain: 0.62, rateJitter: 0.04, panSpread: 0.80, reverbSend: 0.52, minGap: 18, maxGap: 48, farLowpass: 2000),
        AmbientLayerSpec(id: "evt_whales", group: .wildlife, kind: .scatter, title: "Deep Ocean Whale Song",
                         desc: "Slow haunting underwater whale calls.",
                         clips: ["whales_song"], baseGain: 0.72, rateJitter: 0.05, panSpread: 0.75, reverbSend: 0.55, minGap: 12, maxGap: 30, farLowpass: 1800),

        // Travel, Cozy Places & Bells (5)
        AmbientLayerSpec(id: "rec_train", group: .travel, kind: .granular, title: "Night Sleeper Train",
                         desc: "Rhythmic train cabin interior & soft iron rails — iconic study & sleep vibe.",
                         clips: ["train_inside", "train_interior2", "train_clack"], baseGain: 0.76, dualHead: true, rateJitter: 0.02, panSpread: 0.20, reverbSend: 0.14),
        AmbientLayerSpec(id: "rec_boat", group: .travel, kind: .granular, title: "Wooden Sailboat at Sea",
                         desc: "Gentle hull gliding through water & rigging sway.",
                         clips: ["boat_water", "water_dock"], baseGain: 0.78, dualHead: false, rateJitter: 0.03, panSpread: 0.28, reverbSend: 0.18),
        AmbientLayerSpec(id: "rec_ship_creak", group: .travel, kind: .granular, title: "Old Timber Cabin / Ship Creaks",
                         desc: "Warm groaning timber beams for stormy cabins & wooden ships.",
                         clips: ["ship_creak"], baseGain: 0.64, dualHead: false, rateJitter: 0.05, panSpread: 0.40, reverbSend: 0.26),
        AmbientLayerSpec(id: "rec_coffee", group: .travel, kind: .granular, title: "Cozy Coffee Shop Murmur",
                         desc: "Warm indistinct cafe chatter & quiet cups — classic focus background.",
                         clips: ["coffee_shop"], baseGain: 0.72, dualHead: true, rateJitter: 0.02, panSpread: 0.30, reverbSend: 0.14),
        AmbientLayerSpec(id: "evt_bells", group: .travel, kind: .scatter, title: "Distant Village & Abbey Bells",
                         desc: "Rare resonant clock-tower & deep monastery bell tolls across the valley.",
                         clips: ["bell_tower", "bell_deep"], baseGain: 0.54, rateJitter: 0.02, panSpread: 0.70, reverbSend: 0.55, minGap: 18, maxGap: 48, farLowpass: 2400),

        // Noise Colors & Sleep Machines (12 Infinite DSP)
        AmbientLayerSpec(id: "dsp_white", group: .noise, kind: .dsp, title: "Soft White Noise",
                         desc: "True stereo uniform noise gently smoothed above 11 kHz for zero ear fatigue.", dspType: "white", baseGain: 0.36, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_pink", group: .noise, kind: .dsp, title: "Warm Pink Noise",
                         desc: "Paul Kellet 7-pole -3 dB/oct stereo pink noise — balanced focus & sleep bed.", dspType: "pink", baseGain: 0.56, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_brown", group: .noise, kind: .dsp, title: "Deep Brown / Red Noise",
                         desc: "Velvety -6 dB/oct stereo brown noise — deep waterfall-like roar for deep sleep.", dspType: "brown", baseGain: 0.70, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_green", group: .noise, kind: .dsp, title: "Green Noise (500 Hz Nature)",
                         desc: "Mid-centered 500 Hz natural spectrum — mimics dense forest & river calm.", dspType: "green", baseGain: 0.66, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_blue", group: .noise, kind: .dsp, title: "Crisp Blue Noise",
                         desc: "Bright airy +3 dB/oct hiss (gently tamed) — great for masking high ringing.", dspType: "blue", baseGain: 0.30, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_violet", group: .noise, kind: .dsp, title: "Sparkling Violet Noise",
                         desc: "High-band crystalline shimmer like fine waterfall mist & gentle steam.", dspType: "violet", baseGain: 0.25, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_grey", group: .noise, kind: .dsp, title: "Grey Noise (Equal Loudness)",
                         desc: "Psychoacoustically weighted noise perceived as evenly flat across frequencies.", dspType: "grey", baseGain: 0.52, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_sub", group: .noise, kind: .dsp, title: "Velvet Sub Rumble",
                         desc: "Ultra-low 145 Hz warmth adding deep cozy weight under rain, fire, or music.", dspType: "sub", baseGain: 0.80, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_fan", group: .noise, kind: .dsp, title: "Bedroom Box Fan",
                         desc: "Shaped broadband airflow + subtle warm 115 Hz motor resonance.", dspType: "fan", baseGain: 0.64, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_ac", group: .noise, kind: .dsp, title: "Air Conditioner / HVAC Hum",
                         desc: "Steady muffled room vent airflow with gentle 60/120 Hz warmth.", dspType: "ac", baseGain: 0.65, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_airplane", group: .noise, kind: .dsp, title: "Airplane Cabin Cruise",
                         desc: "Smooth 35,000 ft jet cabin hush — deep fuselage warmth + airy vent flow.", dspType: "airplane", baseGain: 0.72, reverbSend: 0),
        AmbientLayerSpec(id: "dsp_starship", group: .noise, kind: .dsp, title: "Starship Deep Space Deck",
                         desc: "Iconic sci-fi engine room & bridge hum with ultra-slow harmonic drift.", dspType: "starship", baseGain: 0.70, reverbSend: 0.08),

        // Synthesized Nature & Meditation (9 Infinite DSP)
        AmbientLayerSpec(id: "dsp_waterfall", group: .synth, kind: .dsp, title: "Procedural Waterfall",
                         desc: "3-band sculpted torrent + mist spray with irrational-period swell (0 files).", dspType: "waterfall", baseGain: 0.66, reverbSend: 0.14),
        AmbientLayerSpec(id: "dsp_creek", group: .synth, kind: .dsp, title: "Procedural Babbling Creek",
                         desc: "Synthesized stream bed + physically modeled rising water-bubble chirps.", dspType: "creek", baseGain: 0.68, reverbSend: 0.16),
        AmbientLayerSpec(id: "dsp_rain", group: .synth, kind: .dsp, title: "Procedural Rain & Drops",
                         desc: "Continuous misty rain veil + randomized stereo raindrop pings (0 files).", dspType: "rain", baseGain: 0.66, reverbSend: 0.16),
        AmbientLayerSpec(id: "dsp_wind", group: .synth, kind: .dsp, title: "Procedural Pine Wind",
                         desc: "Dual slow-drifting stereo formant sweeps breathing through tall trees.", dspType: "wind", baseGain: 0.68, reverbSend: 0.22),
        AmbientLayerSpec(id: "dsp_crickets", group: .synth, kind: .dsp, title: "Procedural Night Crickets",
                         desc: "Soft detuned organic cricket trills with randomized pauses (0 files).", dspType: "crickets", baseGain: 0.46, reverbSend: 0.20),
        AmbientLayerSpec(id: "dsp_drone", group: .synth, kind: .dsp, title: "Warm Ambient Pad Drone",
                         desc: "Lush detuned fifth/octave harmonic drone pad (key selectable above).", dspType: "drone", baseGain: 0.40, reverbSend: 0.45),
        AmbientLayerSpec(id: "dsp_bowls", group: .synth, kind: .dsp, title: "Tibetan Singing Bowls",
                         desc: "Scattered harmonic bronze bowl strikes with shimmering overtones & long decay.", dspType: "bowls", baseGain: 0.54, reverbSend: 0.55),
        AmbientLayerSpec(id: "dsp_chimes", group: .synth, kind: .dsp, title: "Pentatonic Wind Chimes",
                         desc: "Gentle breeze-triggered bamboo & metal pentatonic chimes in 3D stereo.", dspType: "chimes", baseGain: 0.48, reverbSend: 0.48),
        AmbientLayerSpec(id: "dsp_binaural", group: .synth, kind: .dsp, title: "Binaural Beat Carrier",
                         desc: "Pure stereo beat frequency for headphones (Delta, Theta, Alpha, Beta).", dspType: "binaural", baseGain: 0.26, reverbSend: 0),
    ]

    public static let byID: [String: AmbientLayerSpec] = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })

    public static let presets: [AmbientPreset] = [
        // Water & Mountains (6)
        AmbientPreset(id: "waterfall_birds", category: .water, name: "Mountain Waterfall & Birds", values: ["rec_waterfall": 68, "rec_creek": 34, "rec_birds_bed": 26, "evt_birds": 52, "dsp_sub": 18]),
        AmbientPreset(id: "woodland_creek", category: .water, name: "Babbling Creek in Woods", values: ["rec_creek": 74, "rec_stream": 30, "rec_wind": 26, "evt_birds": 48, "dsp_creek": 20]),
        AmbientPreset(id: "alpine_meadow", category: .water, name: "Alpine Meadow & Hawk", values: ["rec_creek": 48, "rec_wind": 42, "evt_birds": 44, "evt_hawk": 36, "dsp_green": 22]),
        AmbientPreset(id: "mossy_spring", category: .water, name: "Mossy Spring & Cave", values: ["rec_bubbling": 62, "rec_underwater": 36, "rec_creek": 28, "dsp_sub": 26]),
        AmbientPreset(id: "river_gorge", category: .water, name: "Rushing River Gorge", values: ["rec_stream": 76, "rec_waterfall": 42, "rec_wind": 32, "evt_birds": 28]),
        AmbientPreset(id: "misty_lake", category: .water, name: "Misty Lake at Dusk", values: ["rec_dock": 56, "rec_wind": 30, "evt_night": 70, "rec_crickets": 30, "dsp_pink": 16]),

        // Rain & Storms (6)
        AmbientPreset(id: "rainy_cabin", category: .storms, name: "Rainy Cabin Fireplace", values: ["rec_rain_roof": 66, "rec_fire": 64, "evt_thunder": 36, "dsp_brown": 22]),
        AmbientPreset(id: "porch_storm", category: .storms, name: "Thunderstorm on Porch", values: ["rec_rain_steady": 56, "rec_rain_roof": 48, "evt_thunder": 78, "rec_wind": 42, "dsp_brown": 24]),
        AmbientPreset(id: "cozy_window", category: .storms, name: "Muffled Rain Indoors", values: ["rec_rain_indoor": 76, "rec_rain_roof": 34, "rec_fire": 30, "dsp_sub": 22]),
        AmbientPreset(id: "pond_drizzle", category: .storms, name: "Spring Rain on Pond", values: ["rec_rain_pond": 70, "rec_birds_bed": 24, "evt_doves_ducks": 38, "rec_wind": 18]),
        AmbientPreset(id: "winter_blizzard", category: .storms, name: "Winter Blizzard & Hearth", values: ["rec_wind_winter": 64, "rec_bonfire": 62, "rec_ship_creak": 26, "dsp_brown": 28]),
        AmbientPreset(id: "monsoon_gale", category: .storms, name: "Heavy Monsoon Downpour", values: ["rec_storm_wind": 74, "rec_rain_steady": 46, "evt_thunder": 64, "dsp_brown": 30]),

        // Night & Wildlife (6)
        AmbientPreset(id: "summer_night", category: .night, name: "Summer Night Crickets & Frogs", values: ["rec_crickets": 66, "rec_peepers": 32, "evt_frogs": 46, "evt_night": 38, "rec_wind": 18]),
        AmbientPreset(id: "bayou_dusk", category: .night, name: "Wetland Peepers & Owl", values: ["rec_swamp": 58, "rec_peepers": 54, "evt_frogs": 52, "evt_night": 50, "rec_dock": 26]),
        AmbientPreset(id: "starlit_campfire", category: .night, name: "Campfire Under the Stars", values: ["rec_fire": 66, "rec_crickets": 52, "rec_wind": 24, "evt_night": 34]),
        AmbientPreset(id: "midnight_wolves", category: .night, name: "Arctic Pines & Distant Wolves", values: ["rec_wind_winter": 48, "rec_bonfire": 44, "evt_wolves": 58, "evt_night": 30, "dsp_sub": 20]),
        AmbientPreset(id: "rainforest_dawn", category: .night, name: "Tropical Rainforest Canopy", values: ["rec_jungle": 68, "rec_rain_pond": 38, "rec_stream": 34, "evt_birds": 42, "evt_frogs": 26]),
        AmbientPreset(id: "deep_whales", category: .night, name: "Deep Ocean Whales", values: ["rec_underwater": 64, "evt_whales": 68, "dsp_brown": 32, "dsp_sub": 30]),

        // Coast & Travel (6)
        AmbientPreset(id: "ocean_gulls", category: .travel, name: "Ocean Surf & Seagulls", values: ["rec_ocean": 76, "rec_wind": 32, "evt_coast_birds": 52, "dsp_brown": 18]),
        AmbientPreset(id: "stormy_lighthouse", category: .travel, name: "Stormy Lighthouse Coast", values: ["rec_ocean_storm": 72, "rec_storm_wind": 44, "evt_thunder": 48, "rec_ship_creak": 24]),
        AmbientPreset(id: "wooden_sailboat", category: .travel, name: "Wooden Sailboat at Sea", values: ["rec_boat": 72, "rec_ship_creak": 44, "rec_ocean": 34, "rec_wind": 32, "evt_coast_birds": 26]),
        AmbientPreset(id: "sleeper_train", category: .travel, name: "Night Sleeper Train in Rain", values: ["rec_train": 74, "rec_rain_indoor": 44, "evt_thunder": 24, "dsp_sub": 26]),
        AmbientPreset(id: "rainy_cafe", category: .travel, name: "Rainy Afternoon Coffee Shop", values: ["rec_coffee": 66, "rec_rain_roof": 46, "rec_fire": 24, "dsp_pink": 14]),
        AmbientPreset(id: "abbey_evening", category: .travel, name: "Highland Abbey & Evening Bells", values: ["rec_wind": 46, "rec_stream": 32, "evt_bells": 52, "evt_doves_ducks": 30, "dsp_drone": 22]),

        // Sleep & Noise Colors (6)
        AmbientPreset(id: "sleep_brown", category: .sleep, name: "Deep Sleep Brown & Rain", values: ["dsp_brown": 74, "dsp_pink": 28, "rec_rain_steady": 44, "dsp_sub": 34]),
        AmbientPreset(id: "green_sanctuary", category: .sleep, name: "Green Noise Forest Sanctuary", values: ["dsp_green": 72, "rec_creek": 30, "rec_wind": 24, "dsp_sub": 18]),
        AmbientPreset(id: "velvet_focus", category: .sleep, name: "Velvet Pink/Brown/Grey Blend", values: ["dsp_pink": 54, "dsp_brown": 46, "dsp_grey": 34, "dsp_white": 12]),
        AmbientPreset(id: "bedroom_fan", category: .sleep, name: "Bedroom Box Fan & Soft Rain", values: ["dsp_fan": 72, "rec_rain_indoor": 42, "dsp_ac": 24, "dsp_sub": 20]),
        AmbientPreset(id: "night_flight", category: .sleep, name: "Night Flight Airplane Cabin", values: ["dsp_airplane": 76, "dsp_brown": 30, "dsp_sub": 32, "dsp_pink": 18]),
        AmbientPreset(id: "starship_sleep", category: .sleep, name: "Starship Deep Space Deck", values: ["dsp_starship": 78, "dsp_sub": 44, "dsp_brown": 26, "dsp_drone": 18]),

        // Meditation & Focus (6)
        AmbientPreset(id: "celtic_valley", category: .meditation, name: "Celtic Valley Drone & Creek", values: ["dsp_drone": 52, "rec_creek": 54, "rec_wind": 28, "evt_birds": 28]),
        AmbientPreset(id: "zen_garden", category: .meditation, name: "Zen Garden Chimes & Brook", values: ["rec_creek": 56, "dsp_chimes": 58, "dsp_bowls": 30, "evt_doves_ducks": 24, "rec_wind": 20]),
        AmbientPreset(id: "tibetan_rain", category: .meditation, name: "Tibetan Bowls & Soft Rain", values: ["dsp_bowls": 64, "rec_rain_pond": 52, "dsp_drone": 34, "dsp_pink": 16]),
        AmbientPreset(id: "delta_sleep", category: .meditation, name: "Delta 2 Hz Deep Sleep + Brown", values: ["dsp_binaural": 54, "dsp_brown": 66, "dsp_sub": 36, "dsp_drone": 22], binauralHz: 2),
        AmbientPreset(id: "theta_calm", category: .meditation, name: "Theta 6 Hz Calm + Ocean", values: ["dsp_binaural": 50, "rec_ocean": 62, "dsp_drone": 30, "dsp_bowls": 26], binauralHz: 6),
        AmbientPreset(id: "pure_dsp", category: .meditation, name: "100% Procedural DSP (Zero Files)", values: ["dsp_creek": 60, "dsp_waterfall": 34, "dsp_wind": 38, "dsp_crickets": 28, "dsp_chimes": 34, "dsp_pink": 22]),
    ]
}
