// Hybrid Anti-Loop Ambient Soundscape Renderer & Live AVAudioEngine Player (48 kHz stereo Float PCM).
// Streams arbitrarily long videos (10 min to 12 hours) in tiny chunks with multi-clip granular crossfading,
// 3D Poisson wildlife scattering, 21 infinite DSP engines, per-layer pan/tone/activity, and forest reverb.
import Foundation
import AVFoundation
import CShine

public enum AmbientExportFormat: String, CaseIterable, Identifiable, Sendable {
    case mp3, m4a, wav
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .mp3: return "MP3 (256 kbps)"
        case .m4a: return "M4A / AAC (256 kbps)"
        case .wav: return "WAV (Lossless)"
        }
    }
    public var shortLabel: String {
        switch self {
        case .mp3: return "MP3"
        case .m4a: return "M4A"
        case .wav: return "WAV"
        }
    }
    public var fileExtension: String { rawValue }
}

public enum AmbientExportEnding: String, CaseIterable, Identifiable, Sendable {
    case fadeOut, seamlessLoop
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .fadeOut: return "Natural fade-out"
        case .seamlessLoop: return "Seamless loop"
        }
    }
}

/// Fast stereo biquad filter (lowpass, highpass, bandpass, peaking, lowshelf, highshelf).
struct StereoBiquad {
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    var z1L: Float = 0, z2L: Float = 0, z1R: Float = 0, z2R: Float = 0

    mutating func reset() { z1L = 0; z2L = 0; z1R = 0; z2R = 0 }

    mutating func setLowpass(freq: Double, q: Double = 0.707, sr: Double = 48000) {
        let f = max(20, min(sr * 0.47, freq))
        let w = 2 * Double.pi * f / sr, c = cos(w), s = sin(w), a = s / (2 * max(0.1, q))
        let a0 = 1 + a
        b0 = Float(((1 - c) / 2) / a0); b1 = Float((1 - c) / a0); b2 = b0
        a1 = Float((-2 * c) / a0); a2 = Float((1 - a) / a0)
    }

    mutating func setHighpass(freq: Double, q: Double = 0.707, sr: Double = 48000) {
        let f = max(20, min(sr * 0.47, freq))
        let w = 2 * Double.pi * f / sr, c = cos(w), s = sin(w), a = s / (2 * max(0.1, q))
        let a0 = 1 + a
        b0 = Float(((1 + c) / 2) / a0); b1 = Float(-(1 + c) / a0); b2 = b0
        a1 = Float((-2 * c) / a0); a2 = Float((1 - a) / a0)
    }

    mutating func setBandpass(freq: Double, q: Double = 0.8, sr: Double = 48000) {
        let f = max(30, min(sr * 0.45, freq))
        let w = 2 * Double.pi * f / sr, c = cos(w), s = sin(w), a = s / (2 * max(0.1, q))
        let a0 = 1 + a
        b0 = Float(a / a0); b1 = 0; b2 = Float(-a / a0)
        a1 = Float((-2 * c) / a0); a2 = Float((1 - a) / a0)
    }

    mutating func setPeaking(freq: Double, q: Double = 1.0, gainDB: Double, sr: Double = 48000) {
        let A = pow(10, gainDB / 40)
        let f = max(20, min(sr * 0.45, freq))
        let w = 2 * Double.pi * f / sr, c = cos(w), s = sin(w), a = s / (2 * max(0.1, q))
        let a0 = 1 + a / A
        b0 = Float((1 + a * A) / a0); b1 = Float((-2 * c) / a0); b2 = Float((1 - a * A) / a0)
        a1 = Float((-2 * c) / a0); a2 = Float((1 - a / A) / a0)
    }

    mutating func setLowShelf(freq: Double, gainDB: Double, sr: Double = 48000) {
        let A = pow(10, gainDB / 40), w = 2 * Double.pi * max(20, min(sr * 0.4, freq)) / sr
        let c = cos(w), s = sin(w), beta = 2 * sqrt(A) * (s / sqrt(2))
        let a0 = (A + 1) + (A - 1) * c + beta
        b0 = Float((A * ((A + 1) - (A - 1) * c + beta)) / a0)
        b1 = Float((2 * A * ((A - 1) - (A + 1) * c)) / a0)
        b2 = Float((A * ((A + 1) - (A - 1) * c - beta)) / a0)
        a1 = Float((-2 * ((A - 1) + (A + 1) * c)) / a0)
        a2 = Float(((A + 1) + (A - 1) * c - beta) / a0)
    }

    mutating func setHighShelf(freq: Double, gainDB: Double, sr: Double = 48000) {
        let A = pow(10, gainDB / 40), w = 2 * Double.pi * max(20, min(sr * 0.45, freq)) / sr
        let c = cos(w), s = sin(w), beta = 2 * sqrt(A) * (s / sqrt(2))
        let a0 = (A + 1) - (A - 1) * c + beta
        b0 = Float((A * ((A + 1) + (A - 1) * c + beta)) / a0)
        b1 = Float((-2 * A * ((A - 1) + (A + 1) * c)) / a0)
        b2 = Float((A * ((A + 1) + (A - 1) * c - beta)) / a0)
        a1 = Float((2 * ((A - 1) - (A + 1) * c)) / a0)
        a2 = Float(((A + 1) - (A - 1) * c - beta) / a0)
    }

    @inline(__always)
    mutating func process(_ l: Float, _ r: Float) -> (Float, Float) {
        let yL = b0 * l + z1L
        z1L = b1 * l - a1 * yL + z2L
        z2L = b2 * l - a2 * yL
        let yR = b0 * r + z1R
        z1R = b1 * r - a1 * yR + z2R
        z2R = b2 * r - a2 * yR
        return (yL, yR)
    }
}

/// Lush, warm stereo Schroeder/Freeverb-style forest reverb (4 damped comb filters + 2 allpasses per channel).
final class StereoForestReverb {
    private struct Comb {
        var buf: [Float]; var idx = 0; var lp: Float = 0; let fb: Float; let damp: Float
        init(_ len: Int, fb: Float = 0.80, damp: Float = 0.42) { buf = [Float](repeating: 0, count: len); self.fb = fb; self.damp = damp }
        @inline(__always) mutating func tick(_ x: Float) -> Float {
            let y = buf[idx]
            lp = y * (1 - damp) + lp * damp
            buf[idx] = x + lp * fb
            idx += 1; if idx >= buf.count { idx = 0 }
            return y
        }
    }
    private struct Allpass {
        var buf: [Float]; var idx = 0
        init(_ len: Int) { buf = [Float](repeating: 0, count: len) }
        @inline(__always) mutating func tick(_ x: Float) -> Float {
            let b = buf[idx], y = -x + b
            buf[idx] = x + b * 0.5
            idx += 1; if idx >= buf.count { idx = 0 }
            return y
        }
    }
    private var combsL: [Comb], combsR: [Comb], apL: [Allpass], apR: [Allpass]
    init() {
        combsL = [Comb(1687), Comb(1891), Comb(2113), Comb(2377)]
        combsR = [Comb(1721), Comb(1933), Comb(2153), Comb(2417)]
        apL = [Allpass(556), Allpass(441)]
        apR = [Allpass(579), Allpass(464)]
    }
    @inline(__always) func process(_ inL: Float, _ inR: Float) -> (Float, Float) {
        let mono = (inL + inR) * 0.18
        var l: Float = 0, r: Float = 0
        for i in 0..<4 { l += combsL[i].tick(mono + inL * 0.08); r += combsR[i].tick(mono + inR * 0.08) }
        for i in 0..<2 { l = apL[i].tick(l); r = apR[i].tick(r) }
        return (l * 0.45, r * 0.45)
    }
}

/// Decoded stereo 48 kHz PCM clip cache (shared across renderers, thread-safe).
public final class AmbientClipCache: @unchecked Sendable {
    public static let shared = AmbientClipCache()
    private let lock = NSLock()
    private var cache: [String: [Float]] = [:]

    public func samples(for clipID: String) -> [Float]? {
        lock.lock()
        if let hit = cache[clipID] { lock.unlock(); return hit }
        lock.unlock()
        guard let url = AmbientCatalog.clipURL(clipID), let pcm = try? Self.decodeStereo48k(url), pcm.count >= 4800 else { return nil }
        lock.lock()
        cache[clipID] = pcm
        lock.unlock()
        return pcm
    }

    static func decodeStereo48k(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let targetFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: true)!
        guard let converter = AVAudioConverter(from: file.processingFormat, to: targetFmt) else {
            throw MVError("Could not convert \(url.lastPathComponent)")
        }
        let inFrames = AVAudioFrameCount(file.length)
        let ratio = 48000.0 / max(1, file.processingFormat.sampleRate)
        let estOut = Int(Double(inFrames) * ratio) + 4096
        var result: [Float] = []
        result.reserveCapacity(estOut * 2)

        let chunkIn: AVAudioFrameCount = 16384
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkIn),
              let outBuf = AVAudioPCMBuffer(pcmFormat: targetFmt, frameCapacity: AVAudioFrameCount(Double(chunkIn) * ratio) + 2048) else { return [] }

        var eof = false
        while !eof {
            var err: NSError?
            let status = converter.convert(to: outBuf, error: &err) { _, outStatus in
                do {
                    try file.read(into: inBuf, frameCount: chunkIn)
                    if inBuf.frameLength == 0 { eof = true; outStatus.pointee = .endOfStream; return nil }
                    outStatus.pointee = .haveData; return inBuf
                } catch {
                    eof = true; outStatus.pointee = .endOfStream; return nil
                }
            }
            if status == .error { break }
            let n = Int(outBuf.frameLength)
            if n > 0, let ptr = outBuf.audioBufferList.pointee.mBuffers.mData?.assumingMemoryBound(to: Float.self) {
                result.append(contentsOf: UnsafeBufferPointer(start: ptr, count: n * 2))
            }
            if status == .endOfStream { break }
        }
        return result
    }
}

/// Deterministic, chunk-streaming hybrid anti-loop soundscape renderer (48 kHz stereo interleaved Float PCM).
public final class AmbientRenderer: @unchecked Sendable {
    public static let sampleRate: Double = 48000

    private let lock = NSLock()
    private var mix: AmbientMix
    private var soloID: String? = nil
    private var rng: SeededRNG
    private var frameCursor: Int64 = 0

    // Master FX
    private let reverb = StereoForestReverb()
    private var lowShelf = StereoBiquad()
    private var highShelf = StereoBiquad()

    // Per-layer runtime state
    private var layerStates: [String: LayerState] = [:]

    private struct GranularSlice {
        var clipID: String
        var samples: [Float]
        var pos: Double          // current frame position inside clip
        var endPos: Double
        var played: Int = 0
        var totalFrames: Int
        var fadeInFrames: Int
        var fadeOutFrames: Int
        var rate: Double
        var panL: Float
        var panR: Float
        var gainScale: Float
    }

    private struct ScatterVoice {
        var samples: [Float]
        var pos: Double
        var played: Int = 0
        var totalFrames: Int
        var fadeIn: Int
        var fadeOut: Int
        var rate: Double
        var gainL: Float
        var gainR: Float
        var reverbSend: Float
        var filter: StereoBiquad
    }

    private struct DspVoice {
        enum Kind { case bubble, drop, cricket, bowl, chime }
        var kind: Kind
        var phase: Double = 0
        var phase2: Double = 0
        var phase3: Double = 0
        var f0: Double
        var f1: Double
        var age: Int = 0
        var dur: Int
        var amp: Float
        var panL: Float
        var panR: Float
    }

    private final class LayerState {
        let spec: AmbientLayerSpec
        var smoothGain: Float = 0
        var toneFilter = StereoBiquad()
        var lastTone: Double = -1
        var breathPhase: Double
        var breathInc: Double

        // Granular state (up to 2 overlapping heads)
        var slices: [GranularSlice] = []
        var headNextFrame: [Int64] = []
        var headLastClip: [String] = []
        var headLastOffset: [Double] = []
        var naivePos: Int = 0

        // Scatter state
        var scatterVoices: [ScatterVoice] = []
        var nextScatterFrame: Int64 = 0
        var lastScatterClip: String = ""

        // Infinite DSP state
        var pinkL = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
        var pinkR = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
        var brownL: Float = 0, brownR: Float = 0
        var prevWL: Float = 0, prevWR: Float = 0, prevBL: Float = 0, prevBR: Float = 0
        var lpWL: Float = 0, lpWR: Float = 0
        var f1 = StereoBiquad(), f2 = StereoBiquad(), f3 = StereoBiquad()
        var oscPhase: [Double] = [0, 0, 0, 0, 0]
        var lfoPhase1: Double = 0, lfoPhase2: Double = 0
        var dspVoices: [DspVoice] = []
        var nextDspEventFrame: Int64 = 0

        init(spec: AmbientLayerSpec, rng: inout SeededRNG) {
            self.spec = spec
            let primes: [Double] = [37, 43, 53, 61, 71, 83, 97, 113]
            let period = primes[Int(rng.next() % UInt64(primes.count))]
            self.breathPhase = Double(rng.next() % 1000) / 1000.0 * 2 * .pi
            self.breathInc = (2 * .pi) / (period * AmbientRenderer.sampleRate)
            self.toneFilter.setLowpass(freq: 18500)
            let heads = spec.dualHead ? 2 : 1
            self.headNextFrame = (0..<heads).map { Int64($0) * 96000 }
            self.headLastClip = Array(repeating: "", count: heads)
            self.headLastOffset = Array(repeating: -1, count: heads)
            self.nextScatterFrame = Int64(24000 + Int(rng.next() % 72000))
            self.nextDspEventFrame = Int64(4800 + Int(rng.next() % 24000))
            configureStaticFilters()
        }

        func configureStaticFilters() {
            switch spec.dspType {
            case "green":
                f1.setBandpass(freq: 500, q: 0.62)
            case "grey":
                f1.setPeaking(freq: 2600, q: 0.8, gainDB: -7.5)
                f2.setLowShelf(freq: 220, gainDB: 5.5)
                f3.setHighShelf(freq: 6500, gainDB: 3.5)
            case "sub":
                f1.setLowpass(freq: 145, q: 0.7)
            case "fan":
                f1.setLowpass(freq: 1150, q: 0.7)
                f2.setPeaking(freq: 118, q: 3.2, gainDB: 5.5)
            case "ac":
                f1.setHighpass(freq: 65, q: 0.7)
                f2.setLowpass(freq: 820, q: 0.7)
            case "airplane":
                f1.setLowpass(freq: 310, q: 0.7)
                f2.setBandpass(freq: 780, q: 0.7)
            case "starship":
                f1.setLowpass(freq: 210, q: 0.7)
            case "waterfall":
                f1.setLowpass(freq: 420, q: 0.7)
                f2.setBandpass(freq: 1250, q: 0.65)
                f3.setBandpass(freq: 4800, q: 0.7)
            case "creek":
                f1.setBandpass(freq: 950, q: 0.75)
            case "rain":
                f1.setHighpass(freq: 650, q: 0.7)
                f2.setLowpass(freq: 7200, q: 0.7)
            case "wind":
                f1.setBandpass(freq: 380, q: 2.5)
                f2.setBandpass(freq: 640, q: 2.5)
            case "drone":
                f1.setLowpass(freq: 620, q: 0.7)
            default: break
            }
        }
    }

    public init(mix: AmbientMix, seed: UInt64 = 0xA1B2_C3D4_E5F6_0719) {
        var clean = mix; clean.sanitize()
        self.mix = clean
        self.rng = SeededRNG(seed)
        self.updateMasterEQ()
        self.preloadActiveClips()
    }

    public func update(mix newMix: AmbientMix, soloID: String? = nil) {
        var clean = newMix; clean.sanitize()
        lock.lock()
        let warmthChanged = abs(clean.warmthDB - mix.warmthDB) > 0.01
        let antiLoopChanged = clean.smartAntiLoop != mix.smartAntiLoop
        self.mix = clean
        self.soloID = soloID
        if warmthChanged { updateMasterEQ() }
        if antiLoopChanged {
            for st in layerStates.values where st.spec.kind == .granular {
                st.slices.removeAll()
                for h in st.headNextFrame.indices { st.headNextFrame[h] = frameCursor + Int64(h) * 72000 }
            }
        }
        lock.unlock()
        preloadActiveClips()
    }

    public func preloadActiveClips() {
        lock.lock()
        let active = mix.levels.filter { $0.value > 0.5 }.map(\.key)
        lock.unlock()
        for id in active {
            guard let spec = AmbientCatalog.byID[id], !spec.clips.isEmpty else { continue }
            for cid in spec.clips { _ = AmbientClipCache.shared.samples(for: cid) }
        }
    }

    private func updateMasterEQ() {
        lowShelf.setLowShelf(freq: 160, gainDB: mix.warmthDB)
        highShelf.setHighShelf(freq: 5500, gainDB: -mix.warmthDB * 0.65)
    }

    @inline(__always) private func rand01() -> Double { Double(rng.next() & 0xFFFFFF) / Double(0x1000000) }
    @inline(__always) private func randBi() -> Float { Float(rand01() * 2 - 1) }

    private func state(for spec: AmbientLayerSpec) -> LayerState {
        if let s = layerStates[spec.id] { return s }
        let s = LayerState(spec: spec, rng: &rng)
        layerStates[spec.id] = s
        return s
    }

    private func targetGain(for spec: AmbientLayerSpec) -> Float {
        let pct = mix.levels[spec.id] ?? 0
        let t = mix.tuning[spec.id] ?? AmbientLayerTuning()
        if pct <= 0.5 || t.muted { return 0 }
        if let solo = soloID, solo != spec.id { return 0 }
        return Float(pow(min(1, max(0, pct / 100.0)), 1.45) * spec.baseGain)
    }

    /// Generates `count` stereo interleaved Float frames into `out`. When `addToExisting` is true, blends into `out`.
    public func fill(_ out: inout [Float], count: Int, addToExisting: Bool = false, fadeOutMultiplier: ((Int) -> Float)? = nil) {
        if out.count < count * 2 { out = [Float](repeating: 0, count: count * 2) }
        if !addToExisting {
            for i in 0..<(count * 2) { out[i] = 0 }
        }
        lock.lock()
        defer { lock.unlock() }

        let masterVol = Float(mix.masterVolume)
        let revAmt = Float(mix.reverbAmount)
        guard masterVol > 0.0005 else { frameCursor += Int64(count); return }

        // Temporary dry + reverb send buffers for this chunk
        var dry = [Float](repeating: 0, count: count * 2)
        var revIn = [Float](repeating: 0, count: count * 2)

        for spec in AmbientCatalog.layers {
            let tg = targetGain(for: spec)
            let existing = layerStates[spec.id]
            if tg <= 0 && (existing == nil || existing!.smoothGain < 0.0002) { continue }
            let st = existing ?? state(for: spec)
            let tune = mix.tuning[spec.id] ?? AmbientLayerTuning()

            if abs(tune.tone - st.lastTone) > 0.5 {
                let freq = 650.0 * pow(18500.0 / 650.0, tune.tone / 100.0)
                st.toneFilter.setLowpass(freq: freq)
                st.lastTone = tune.tone
            }

            let pan = Float(tune.pan)
            let panL: Float = cos((pan + 1) * 0.25 * .pi) * 1.4142
            let panR: Float = sin((pan + 1) * 0.25 * .pi) * 1.4142
            let revSend = Float(spec.reverbSend)
            let breathDepth: Float = !mix.organicBreathing ? 0 : (spec.group == .noise ? 0.04 : (spec.dspType == "binaural" ? 0 : 0.12))

            switch spec.kind {
            case .granular:
                renderGranular(st, targetGain: tg, panL: panL, panR: panR, revSend: revSend, breathDepth: breathDepth, count: count, dry: &dry, revIn: &revIn)
            case .scatter:
                renderScatter(st, targetGain: tg, panL: panL, panR: panR, density: tune.density, count: count, dry: &dry, revIn: &revIn)
            case .dsp:
                renderDSP(st, targetGain: tg, panL: panL, panR: panR, revSend: revSend, breathDepth: breathDepth, density: tune.density, count: count, dry: &dry, revIn: &revIn)
            }
        }

        // Master Reverb + Warmth EQ + Master Volume + Soft Limiter
        for i in 0..<count {
            let idx = i * 2
            let (rvL, rvR) = reverb.process(revIn[idx], revIn[idx + 1])
            let sumL = dry[idx] + rvL * revAmt
            let sumR = dry[idx + 1] + rvR * revAmt
            let (e1L, e1R) = lowShelf.process(sumL, sumR)
            let (e2L, e2R) = highShelf.process(e1L, e1R)
            let env = fadeOutMultiplier?(i) ?? 1.0
            let fL = e2L * masterVol * env
            let fR = e2R * masterVol * env
            let mL = out[idx] + fL
            let mR = out[idx + 1] + fR
            out[idx] = Self.softLimit(mL)
            out[idx + 1] = Self.softLimit(mR)
        }

        frameCursor += Int64(count)
    }

    @inline(__always)
    private static func softLimit(_ x: Float) -> Float {
        let ax = abs(x)
        if ax <= 0.92 { return x }
        return (x < 0 ? -1 : 1) * (0.92 + 0.07 * Float(tanh(Double(ax - 0.92) / 0.07)))
    }

    // MARK: - Granular Anti-Loop Bed Renderer
    private func renderGranular(_ st: LayerState, targetGain: Float, panL: Float, panR: Float, revSend: Float, breathDepth: Float,
                                count: Int, dry: inout [Float], revIn: inout [Float]) {
        let spec = st.spec
        let available: [(String, [Float])] = spec.clips.compactMap { cid in
            AmbientClipCache.shared.samples(for: cid).map { (cid, $0) }
        }
        guard !available.isEmpty else { return }

        if !mix.smartAntiLoop {
            // Simple end-to-end loop comparison mode
            let pcm = available[0].1
            let frames = pcm.count / 2
            guard frames > 0 else { return }
            for i in 0..<count {
                st.smoothGain += (targetGain - st.smoothGain) * 0.0015
                let p = st.naivePos % frames
                st.naivePos += 1
                let (fl, fr) = st.toneFilter.process(pcm[p * 2], pcm[p * 2 + 1])
                let g = st.smoothGain
                let l = fl * panL * g, r = fr * panR * g
                dry[i * 2] += l; dry[i * 2 + 1] += r
                if revSend > 0 { revIn[i * 2] += l * revSend; revIn[i * 2 + 1] += r * revSend }
            }
            return
        }

        // Spawn new slices whenever a head reaches its scheduled frame
        let sr = AmbientRenderer.sampleRate
        for h in st.headNextFrame.indices {
            while st.headNextFrame[h] <= frameCursor + Int64(count) {
                var pick = available[Int(rng.next() % UInt64(available.count))]
                if available.count > 1 && pick.0 == st.headLastClip[h] && rand01() < 0.75 {
                    let others = available.filter { $0.0 != st.headLastClip[h] }
                    pick = others[Int(rng.next() % UInt64(others.count))]
                }
                let clipFrames = pick.1.count / 2
                let durSec = Double(clipFrames) / sr
                let minSlice = min(max(5.2, mix.crossfadeSeconds * 2.05), durSec * 0.5)
                let maxSlice = min(14.0, durSec * 0.80)
                let sliceSec = minSlice + rand01() * max(0.4, maxSlice - minSlice)
                let xfadeSec = min(mix.crossfadeSeconds, sliceSec * 0.43)
                let maxOff = max(0, durSec - sliceSec - 0.12)

                var offSec = rand01() * maxOff
                if pick.0 == st.headLastClip[h] && maxOff > 3.0 {
                    for _ in 0..<6 {
                        let cand = rand01() * maxOff
                        if abs(cand - st.headLastOffset[h]) > durSec * 0.22 { offSec = cand; break }
                    }
                }
                let rate = 1.0 + (rand01() * 2 - 1) * spec.rateJitter * mix.driftScale
                let realFrames = max(4800, Int((sliceSec / rate) * sr))
                let fadeFrames = max(480, min(Int((xfadeSec / rate) * sr), realFrames * 45 / 100))
                let headBias: Double = st.headNextFrame.count == 2 ? (h == 0 ? -0.18 : 0.18) : 0
                let slicePan = max(-0.85, min(0.85, headBias + (rand01() * 2 - 1) * spec.panSpread * min(1.5, mix.driftScale)))
                let spL = Float(cos((slicePan + 1) * 0.25 * .pi) * 1.4142)
                let spR = Float(sin((slicePan + 1) * 0.25 * .pi) * 1.4142)
                let headScale: Float = st.headNextFrame.count == 2 ? 0.90 : 1.25
                // First slice on head 0 fades in quickly (~0.4 s) for immediate audible response;
                // all subsequent slices and fade-outs use the full equal-power crossfade window.
                let isInitialStart = (st.headLastClip[h].isEmpty && h == 0)
                let fadeIn = isInitialStart ? min(fadeFrames, Int(0.4 * sr)) : fadeFrames

                let slice = GranularSlice(
                    clipID: pick.0, samples: pick.1, pos: offSec * sr,
                    endPos: min(Double(clipFrames - 2), (offSec + sliceSec) * sr),
                    played: 0, totalFrames: realFrames, fadeInFrames: fadeIn, fadeOutFrames: fadeFrames,
                    rate: rate, panL: spL, panR: spR, gainScale: headScale
                )
                st.slices.append(slice)
                st.headLastClip[h] = pick.0
                st.headLastOffset[h] = offSec
                st.headNextFrame[h] = max(frameCursor, st.headNextFrame[h]) + Int64(max(2400, realFrames - fadeFrames))
            }
        }

        // Mix active slices sample-by-sample with linear interpolation & equal-power sin/cos fades
        for i in 0..<count {
            st.smoothGain += (targetGain - st.smoothGain) * 0.0015
            var accL: Float = 0, accR: Float = 0
            var k = 0
            while k < st.slices.count {
                var sl = st.slices[k]
                let idx0 = Int(sl.pos)
                let maxIdx = (sl.samples.count / 2) - 2
                if sl.played >= sl.totalFrames || idx0 >= maxIdx || idx0 < 0 {
                    st.slices.remove(at: k)
                    continue
                }
                let frac = Float(sl.pos - Double(idx0))
                let sL = sl.samples[idx0 * 2] * (1 - frac) + sl.samples[(idx0 + 1) * 2] * frac
                let sR = sl.samples[idx0 * 2 + 1] * (1 - frac) + sl.samples[(idx0 + 1) * 2 + 1] * frac

                var env: Float = sl.gainScale
                if sl.played < sl.fadeInFrames {
                    env *= Float(sin((Double(sl.played) / Double(sl.fadeInFrames)) * .pi * 0.5))
                } else if sl.played >= sl.totalFrames - sl.fadeOutFrames {
                    let rem = sl.totalFrames - sl.played
                    env *= Float(sin((Double(rem) / Double(sl.fadeOutFrames)) * .pi * 0.5))
                }
                accL += sL * env * sl.panL
                accR += sR * env * sl.panR
                sl.pos += sl.rate
                sl.played += 1
                st.slices[k] = sl
                k += 1
            }

            st.breathPhase += st.breathInc
            let breath: Float = 1 + breathDepth * Float(sin(st.breathPhase))
            let (fl, fr) = st.toneFilter.process(accL, accR)
            let g = st.smoothGain * breath
            let outL = fl * panL * g, outR = fr * panR * g
            dry[i * 2] += outL; dry[i * 2 + 1] += outR
            if revSend > 0 { revIn[i * 2] += outL * revSend; revIn[i * 2 + 1] += outR * revSend }
        }
    }

    // MARK: - 3D Poisson Wildlife & Weather Event Scatterer
    private func renderScatter(_ st: LayerState, targetGain: Float, panL: Float, panR: Float, density: Double,
                               count: Int, dry: inout [Float], revIn: inout [Float]) {
        let spec = st.spec
        let available: [(String, [Float])] = spec.clips.compactMap { cid in
            AmbientClipCache.shared.samples(for: cid).map { (cid, $0) }
        }
        guard !available.isEmpty else { return }

        let sr = AmbientRenderer.sampleRate
        if targetGain > 0.001 && frameCursor + Int64(count) >= st.nextScatterFrame {
            var pick = available[Int(rng.next() % UInt64(available.count))]
            if available.count > 1 && pick.0 == st.lastScatterClip {
                let others = available.filter { $0.0 != st.lastScatterClip }
                pick = others[Int(rng.next() % UInt64(others.count))]
            }
            st.lastScatterClip = pick.0
            let clipFrames = pick.1.count / 2
            let durSec = Double(clipFrames) / sr
            let playSec = min(durSec, 4.5 + rand01() * 8.0)
            let maxOff = max(0, durSec - playSec - 0.08)
            let offSec = maxOff > 0.5 ? rand01() * maxOff : 0
            let rate = 1.0 + (rand01() * 2 - 1) * spec.rateJitter * mix.driftScale
            let dist = rand01()
            let pan = (rand01() * 2 - 1) * spec.panSpread
            let distGain = Float(0.42 + (1 - dist) * 0.58)
            let realFrames = max(2400, Int((playSec / rate) * sr))
            let fi = min(Int(0.35 * sr), realFrames / 5)
            let fo = min(Int(0.60 * sr), realFrames / 4)

            var filt = StereoBiquad()
            filt.setLowpass(freq: spec.farLowpass + (1 - dist) * (14000 - spec.farLowpass))

            let v = ScatterVoice(
                samples: pick.1, pos: offSec * sr, played: 0, totalFrames: realFrames,
                fadeIn: max(120, fi), fadeOut: max(240, fo), rate: rate,
                gainL: distGain * Float(cos((pan + 1) * 0.25 * .pi) * 1.4142),
                gainR: distGain * Float(sin((pan + 1) * 0.25 * .pi) * 1.4142),
                reverbSend: Float(spec.reverbSend * (0.65 + dist * 0.65)),
                filter: filt
            )
            st.scatterVoices.append(v)

            let lvlFactor = max(0.15, (mix.levels[spec.id] ?? 30) / 100.0)
            let pace = (0.55 + lvlFactor * 0.85) * max(0.25, density)
            let minG = spec.minGap / pace
            let maxG = spec.maxGap / pace
            let expDraw = -log(1 - rand01() * 0.85)
            let gapSec = min(maxG * 1.4, minG + expDraw * (maxG - minG) * 0.55)
            st.nextScatterFrame = frameCursor + Int64((min(playSec * 0.6, 5.0) + gapSec) * sr)
        }

        for i in 0..<count {
            st.smoothGain += (targetGain - st.smoothGain) * 0.0015
            var accL: Float = 0, accR: Float = 0, revL: Float = 0, revR: Float = 0
            var k = 0
            while k < st.scatterVoices.count {
                var v = st.scatterVoices[k]
                let idx0 = Int(v.pos)
                let maxIdx = (v.samples.count / 2) - 2
                if v.played >= v.totalFrames || idx0 >= maxIdx || idx0 < 0 {
                    st.scatterVoices.remove(at: k); continue
                }
                let frac = Float(v.pos - Double(idx0))
                let sL = v.samples[idx0 * 2] * (1 - frac) + v.samples[(idx0 + 1) * 2] * frac
                let sR = v.samples[idx0 * 2 + 1] * (1 - frac) + v.samples[(idx0 + 1) * 2 + 1] * frac
                let (fl, fr) = v.filter.process(sL, sR)
                var env: Float = 1
                if v.played < v.fadeIn { env = Float(v.played) / Float(v.fadeIn) }
                else if v.played >= v.totalFrames - v.fadeOut { env = Float(v.totalFrames - v.played) / Float(v.fadeOut) }
                let vl = fl * env * v.gainL, vr = fr * env * v.gainR
                accL += vl; accR += vr
                revL += vl * v.reverbSend; revR += vr * v.reverbSend
                v.pos += v.rate; v.played += 1
                st.scatterVoices[k] = v
                k += 1
            }
            let (tl, tr) = st.toneFilter.process(accL, accR)
            let g = st.smoothGain
            dry[i * 2] += tl * panL * g; dry[i * 2 + 1] += tr * panR * g
            revIn[i * 2] += revL * g; revIn[i * 2 + 1] += revR * g
        }
    }

    // MARK: - 21 Infinite Procedural DSP Engines
    @inline(__always)
    private func nextPink(_ p: inout (Float, Float, Float, Float, Float, Float, Float), _ w: Float) -> Float {
        p.0 = 0.99886 * p.0 + w * 0.0555179
        p.1 = 0.99332 * p.1 + w * 0.0750759
        p.2 = 0.96900 * p.2 + w * 0.1538520
        p.3 = 0.86650 * p.3 + w * 0.3104856
        p.4 = 0.55000 * p.4 + w * 0.5329522
        p.5 = -0.7616 * p.5 - w * 0.0168980
        let out = (p.0 + p.1 + p.2 + p.3 + p.4 + p.5 + p.6 + w * 0.5362) * 0.095
        p.6 = w * 0.115926
        return out
    }

    private func renderDSP(_ st: LayerState, targetGain: Float, panL: Float, panR: Float, revSend: Float, breathDepth: Float,
                           density: Double, count: Int, dry: inout [Float], revIn: inout [Float]) {
        let dt = st.spec.dspType
        let sr = AmbientRenderer.sampleRate
        let twoPi = 2 * Double.pi
        let dens = max(0.3, density)

        // Update slow modulated filters once per chunk (super cheap & silky smooth)
        if dt == "waterfall" {
            st.lfoPhase1 += Double(count) / (19.0 * sr) * twoPi
            st.f2.setBandpass(freq: 1250 + 260 * sin(st.lfoPhase1), q: 0.65)
        } else if dt == "wind" {
            st.lfoPhase1 += Double(count) / (17.0 * sr) * twoPi
            st.lfoPhase2 += Double(count) / (29.0 * sr) * twoPi
            st.f1.setBandpass(freq: 380 + 185 * sin(st.lfoPhase1), q: 2.5)
            st.f2.setBandpass(freq: 640 + 250 * sin(st.lfoPhase2), q: 2.5)
        } else if dt == "drone" {
            st.lfoPhase1 += Double(count) / (23.0 * sr) * twoPi
            st.f1.setLowpass(freq: 560 + 200 * sin(st.lfoPhase1), q: 0.7)
        }

        // Spawn procedural micro-events (bubbles, raindrops, crickets, singing bowls, wind chimes)
        if targetGain > 0.001 && ["creek", "rain", "crickets", "bowls", "chimes"].contains(dt) {
            while st.nextDspEventFrame <= frameCursor + Int64(count) {
                let pan = (rand01() * 2 - 1) * 0.8
                let pL = Float(cos((pan + 1) * 0.25 * .pi) * 1.4142)
                let pR = Float(sin((pan + 1) * 0.25 * .pi) * 1.4142)
                switch dt {
                case "creek":
                    let f0 = 420 + rand01() * 1650
                    let dur = Int((0.025 + rand01() * 0.055) * sr)
                    st.dspVoices.append(DspVoice(kind: .bubble, f0: f0, f1: f0 * (1.28 + rand01() * 0.45), dur: dur, amp: Float(0.03 + rand01() * 0.08), panL: pL, panR: pR))
                    st.nextDspEventFrame += Int64(((0.045 + rand01() * 0.16) / dens) * sr)
                case "rain":
                    let f0 = 1400 + rand01() * 3400
                    let dur = Int(0.024 * sr)
                    st.dspVoices.append(DspVoice(kind: .drop, f0: f0, f1: f0 * 0.55, dur: dur, amp: Float(0.018 + rand01() * 0.045), panL: pL, panR: pR))
                    st.nextDspEventFrame += Int64(((0.03 + rand01() * 0.12) / dens) * sr)
                case "crickets":
                    let f0 = 4150 + rand01() * 480
                    let dur = Int(0.22 * sr)
                    st.dspVoices.append(DspVoice(kind: .cricket, f0: f0, f1: f0, dur: dur, amp: Float(0.03 + rand01() * 0.04), panL: pL, panR: pR))
                    st.nextDspEventFrame += Int64(((0.45 + rand01() * 0.65) / dens) * sr)
                case "bowls":
                    let notes = [196.0, 220.0, 261.63, 293.66, 329.63, 392.0]
                    let f0 = notes[Int(rng.next() % UInt64(notes.count))]
                    let dur = Int((6.5 + rand01() * 4.5) * sr)
                    st.dspVoices.append(DspVoice(kind: .bowl, f0: f0, f1: f0, dur: dur, amp: 0.22, panL: pL, panR: pR))
                    st.nextDspEventFrame += Int64(((7.0 + rand01() * 11.0) / dens) * sr)
                case "chimes":
                    let scale = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.51]
                    let f0 = scale[Int(rng.next() % UInt64(scale.count))]
                    let dur = Int((2.6 + rand01() * 2.2) * sr)
                    st.dspVoices.append(DspVoice(kind: .chime, f0: f0, f1: f0, dur: dur, amp: 0.14, panL: pL, panR: pR))
                    st.nextDspEventFrame += Int64(((2.2 + rand01() * 6.5) / dens) * sr)
                default:
                    st.nextDspEventFrame += Int64(sr)
                }
                if st.dspVoices.count > 24 { st.dspVoices.removeFirst() }
            }
        }

        let droneRoot = AmbientCatalog.droneKeys[mix.droneKey] ?? 130.81
        let binHz = mix.binauralHz

        for i in 0..<count {
            st.smoothGain += (targetGain - st.smoothGain) * 0.0015
            var sL: Float = 0, sR: Float = 0

            switch dt {
            case "white":
                let wL = randBi(), wR = randBi()
                st.lpWL = st.lpWL * 0.22 + wL * 0.78
                st.lpWR = st.lpWR * 0.22 + wR * 0.78
                sL = st.lpWL * 0.55; sR = st.lpWR * 0.55
            case "pink":
                sL = nextPink(&st.pinkL, randBi()); sR = nextPink(&st.pinkR, randBi())
            case "brown":
                st.brownL = (st.brownL + 0.022 * randBi()) / 1.022
                st.brownR = (st.brownR + 0.022 * randBi()) / 1.022
                sL = st.brownL * 2.2; sR = st.brownR * 2.2
            case "green":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (fl, fr) = st.f1.process(pL, pR)
                sL = fl * 1.45; sR = fr * 1.45
            case "blue":
                let wL = randBi(), wR = randBi()
                let dL = (wL - st.prevWL) * 0.5, dR = (wR - st.prevWR) * 0.5
                st.prevWL = wL; st.prevWR = wR
                st.lpWL = st.lpWL * 0.25 + dL * 0.75; st.lpWR = st.lpWR * 0.25 + dR * 0.75
                sL = st.lpWL * 0.45; sR = st.lpWR * 0.45
            case "violet":
                let wL = randBi(), wR = randBi()
                let d1L = wL - st.prevWL, d1R = wR - st.prevWR
                let d2L = (d1L - st.prevBL) * 0.35, d2R = (d1R - st.prevBR) * 0.35
                st.prevWL = wL; st.prevWR = wR; st.prevBL = d1L; st.prevBR = d1R
                st.lpWL = st.lpWL * 0.35 + d2L * 0.65; st.lpWR = st.lpWR * 0.35 + d2R * 0.65
                sL = st.lpWL * 0.45; sR = st.lpWR * 0.45
            case "grey":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (aL, aR) = st.f1.process(pL, pR)
                let (bL, bR) = st.f2.process(aL, aR)
                (sL, sR) = st.f3.process(bL, bR)
            case "sub":
                st.brownL = (st.brownL + 0.022 * randBi()) / 1.022
                st.brownR = (st.brownR + 0.022 * randBi()) / 1.022
                (sL, sR) = st.f1.process(st.brownL * 2.8, st.brownR * 2.8)
            case "fan":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (aL, aR) = st.f1.process(pL, pR)
                (sL, sR) = st.f2.process(aL, aR)
            case "ac":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (aL, aR) = st.f1.process(pL, pR)
                let (bL, bR) = st.f2.process(aL, aR)
                st.oscPhase[0] += 60.0 / sr * twoPi
                let hum = Float(sin(st.oscPhase[0]) * 0.03 + sin(st.oscPhase[0] * 2) * 0.02)
                sL = bL + hum; sR = bR + hum
            case "airplane":
                st.brownL = (st.brownL + 0.022 * randBi()) / 1.022
                st.brownR = (st.brownR + 0.022 * randBi()) / 1.022
                let (bL, bR) = st.f1.process(st.brownL * 2.4, st.brownR * 2.4)
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (aL, aR) = st.f2.process(pL, pR)
                sL = bL * 0.85 + aL * 0.45; sR = bR * 0.85 + aR * 0.45
            case "starship":
                st.brownL = (st.brownL + 0.020 * randBi()) / 1.020
                st.brownR = (st.brownR + 0.020 * randBi()) / 1.020
                let (bL, bR) = st.f1.process(st.brownL * 2.6, st.brownR * 2.6)
                st.oscPhase[0] += 55.0 / sr * twoPi
                st.oscPhase[1] += 82.4 / sr * twoPi
                st.oscPhase[2] += 110.2 / sr * twoPi
                let hum = Float(sin(st.oscPhase[0]) * 0.075 + sin(st.oscPhase[1]) * 0.045 + sin(st.oscPhase[2]) * 0.03)
                sL = bL * 0.9 + hum; sR = bR * 0.9 + hum
            case "waterfall":
                st.brownL = (st.brownL + 0.022 * randBi()) / 1.022
                st.brownR = (st.brownR + 0.022 * randBi()) / 1.022
                let (bL, bR) = st.f1.process(st.brownL * 2.2, st.brownR * 2.2)
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (mL, mR) = st.f2.process(pL, pR)
                let (hL, hR) = st.f3.process(randBi() * 0.35, randBi() * 0.35)
                sL = bL * 0.72 + mL * 0.65 + hL * 0.16
                sR = bR * 0.72 + mR * 0.65 + hR * 0.16
            case "creek":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (bL, bR) = st.f1.process(pL, pR)
                sL = bL * 0.48; sR = bR * 0.48
            case "rain":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (aL, aR) = st.f1.process(pL, pR)
                let (bL, bR) = st.f2.process(aL, aR)
                sL = bL * 0.62; sR = bR * 0.62
            case "wind":
                let pL = nextPink(&st.pinkL, randBi()), pR = nextPink(&st.pinkR, randBi())
                let (v1L, v1R) = st.f1.process(pL, pR)
                let (v2L, v2R) = st.f2.process(pR, pL)
                sL = (v1L * 0.8 + v2L * 0.45) * 0.85
                sR = (v1R * 0.45 + v2R * 0.8) * 0.85
            case "crickets", "bowls", "chimes":
                break
            case "drone":
                st.oscPhase[0] += droneRoot / sr * twoPi
                st.oscPhase[1] += (droneRoot * 1.003) / sr * twoPi
                st.oscPhase[2] += (droneRoot * 1.5) / sr * twoPi
                st.oscPhase[3] += (droneRoot * 2.0) / sr * twoPi
                let v0 = Float(sin(st.oscPhase[0])) * 0.25
                let v1 = Float(sin(st.oscPhase[1])) * 0.16
                let v2 = Float(sin(st.oscPhase[2])) * 0.17
                let v3 = Float(sin(st.oscPhase[3])) * 0.12
                (sL, sR) = st.f1.process(v0 + v2 * 0.9 + v3 * 0.5, v1 + v2 * 0.5 + v3 * 0.9)
            case "binaural":
                st.oscPhase[0] += 200.0 / sr * twoPi
                st.oscPhase[1] += (200.0 + binHz) / sr * twoPi
                sL = Float(sin(st.oscPhase[0])) * 0.5
                sR = Float(sin(st.oscPhase[1])) * 0.5
            default: break
            }

            // Add active procedural micro-voices
            var k = 0
            while k < st.dspVoices.count {
                var v = st.dspVoices[k]
                if v.age >= v.dur { st.dspVoices.remove(at: k); continue }
                let t = Double(v.age) / Double(max(1, v.dur))
                var sample: Float = 0
                switch v.kind {
                case .bubble:
                    let f = v.f0 * pow(v.f1 / v.f0, t)
                    v.phase += f / sr * twoPi
                    let env: Float = t < 0.2 ? Float(t / 0.2) : Float(pow(1 - (t - 0.2) / 0.8, 2.2))
                    sample = Float(sin(v.phase)) * env * v.amp
                case .drop:
                    let f = v.f0 * pow(v.f1 / v.f0, t)
                    v.phase += f / sr * twoPi
                    let env: Float = t < 0.12 ? Float(t / 0.12) : Float(pow(1 - (t - 0.12) / 0.88, 2.5))
                    sample = Float(sin(v.phase)) * env * v.amp
                case .cricket:
                    v.phase += v.f0 / sr * twoPi
                    // 3 rhythmic pulses inside 0.22 s
                    let pulsePhase = (t * 3.0).truncatingRemainder(dividingBy: 1.0)
                    let env: Float = pulsePhase < 0.65 ? Float(sin(pulsePhase / 0.65 * .pi)) : 0
                    sample = Float(sin(v.phase)) * env * v.amp
                case .bowl:
                    v.phase += v.f0 / sr * twoPi
                    v.phase2 += (v.f0 * 2.76) / sr * twoPi
                    v.phase3 += (v.f0 * 1.004) / sr * twoPi
                    let atk = min(1.0, Double(v.age) / (0.06 * sr))
                    let dec1 = exp(-3.8 * t), dec2 = exp(-6.8 * t)
                    sample = Float(atk * ((sin(v.phase) * 0.65 + sin(v.phase3) * 0.35) * dec1 + sin(v.phase2) * 0.25 * dec2)) * v.amp
                case .chime:
                    v.phase += v.f0 / sr * twoPi
                    v.phase2 += (v.f0 * 2.01) / sr * twoPi
                    let atk = min(1.0, Double(v.age) / (0.015 * sr))
                    let dec1 = exp(-4.2 * t), dec2 = exp(-8.0 * t)
                    sample = Float(atk * (sin(v.phase) * dec1 + sin(v.phase2) * 0.26 * dec2)) * v.amp
                }
                sL += sample * v.panL
                sR += sample * v.panR
                v.age += 1
                st.dspVoices[k] = v
                k += 1
            }

            st.breathPhase += st.breathInc
            let breath: Float = 1 + breathDepth * Float(sin(st.breathPhase))
            let (fl, fr) = dt == "binaural" ? (sL, sR) : st.toneFilter.process(sL, sR)
            let g = st.smoothGain * breath
            let outL = dt == "binaural" ? fl * g : fl * panL * g
            let outR = dt == "binaural" ? fr * g : fr * panR * g
            dry[i * 2] += outL; dry[i * 2 + 1] += outR
            if revSend > 0 { revIn[i * 2] += outL * revSend; revIn[i * 2 + 1] += outR * revSend }
        }
    }

    /// Streams a standalone stereo 48 kHz ambient audio file (MP3, M4A, or WAV) of up to 3 hours in O(1) memory.
    /// - MP3 uses the built-in offline Shine MPEG-1 Layer III encoder (psychoacoustic model + Xing/LAME Info tag).
    /// - M4A uses native CoreAudio AAC encoding.
    /// - WAV writes lossless 16-bit stereo PCM directly to disk.
    public static func exportAudio(
        mix: AmbientMix,
        seconds: Int,
        format: AmbientExportFormat = .mp3,
        ending: AmbientExportEnding = .fadeOut,
        bitrateKbps: Int = 256,
        to url: URL,
        shouldCancel: (() -> Bool)? = nil,
        progress: ((Double) -> Void)? = nil
    ) throws {
        let secs = max(5, min(10_800, seconds)) // 5 sec up to 3 hours (WAV stays safely under 4 GB limit)
        let sr = Int(sampleRate)
        let totalFrames = secs * sr
        let renderer = AmbientRenderer(mix: mix, seed: UInt64.random(in: 1...UInt64.max))

        let chunkFrames = 4800
        var chunk = [Float](repeating: 0, count: chunkFrames * 2)

        // Prepare seamless pre-buffer or short warm-up so audio opens smoothly with zero clicks
        let xfadeFrames = ending == .seamlessLoop ? min(sr * 3, totalFrames / 6) : 0
        var preBuf: [Float] = []
        if ending == .seamlessLoop {
            // Warm up 2 s so granular slices & reverb are settled, then capture preBuf right before frame 0
            let warm = sr * 2
            var w = 0
            while w < warm {
                if shouldCancel?() == true { throw CancellationError() }
                let n = min(chunkFrames, warm - w)
                renderer.fill(&chunk, count: n, addToExisting: false)
                w += n
            }
            preBuf = [Float](repeating: 0, count: xfadeFrames * 2)
            var p = 0
            while p < xfadeFrames {
                if shouldCancel?() == true { throw CancellationError() }
                let n = min(chunkFrames, xfadeFrames - p)
                renderer.fill(&chunk, count: n, addToExisting: false)
                for i in 0..<(n * 2) { preBuf[p * 2 + i] = chunk[i] }
                p += n
            }
        } else {
            // Short 0.25 s warm-up for reverb/filters
            let warm = sr / 4
            var w = 0
            while w < warm {
                let n = min(chunkFrames, warm - w)
                renderer.fill(&chunk, count: n, addToExisting: false)
                w += n
            }
        }

        let fadeInFrames = ending == .fadeOut ? min(sr / 2, totalFrames / 10) : 0
        let fadeOutFrames = ending == .fadeOut ? min(Int(3.5 * Double(sr)), totalFrames / 5) : 0

        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent()
            .appendingPathComponent(".mv-ambient-\(UUID().uuidString).\(format.fileExtension)")
        defer { try? fm.removeItem(at: tmp) }

        func streamFrames(_ sink: ([Float], Int) throws -> Void) throws {
            var writtenFrames = 0
            var lastReported = -1
            let tailStart = totalFrames - xfadeFrames
            while writtenFrames < totalFrames {
                if shouldCancel?() == true { throw CancellationError() }
                let n = min(chunkFrames, totalFrames - writtenFrames)
                renderer.fill(&chunk, count: n, addToExisting: false)

                if ending == .seamlessLoop {
                    for f in 0..<n {
                        let g = writtenFrames + f
                        if g >= tailStart && xfadeFrames > 0 {
                            let k = g - tailStart
                            let angle = (Double(k) / Double(xfadeFrames)) * .pi * 0.5
                            let a = Float(cos(angle))
                            let b = Float(sin(angle))
                            chunk[f * 2] = Self.softLimit(chunk[f * 2] * a + preBuf[k * 2] * b)
                            chunk[f * 2 + 1] = Self.softLimit(chunk[f * 2 + 1] * a + preBuf[k * 2 + 1] * b)
                        }
                    }
                } else {
                    for f in 0..<n {
                        let g = writtenFrames + f
                        var env: Float = 1.0
                        if fadeInFrames > 0 && g < fadeInFrames {
                            env *= Float(sin((Double(g) / Double(fadeInFrames)) * .pi * 0.5))
                        }
                        if fadeOutFrames > 0 && g >= totalFrames - fadeOutFrames {
                            let rem = totalFrames - 1 - g
                            env *= Float(sin((Double(max(0, rem)) / Double(fadeOutFrames)) * .pi * 0.5))
                        }
                        if env < 0.9999 {
                            chunk[f * 2] *= env
                            chunk[f * 2 + 1] *= env
                        }
                    }
                }

                try sink(chunk, n)
                writtenFrames += n
                let pct = Int((Double(writtenFrames) / Double(totalFrames)) * 200)
                if pct != lastReported {
                    lastReported = pct
                    progress?(Double(writtenFrames) / Double(totalFrames))
                }
            }
        }

        @inline(__always) func toInt16(_ x: Float) -> Int16 {
            let c = max(-1.0 as Float, min(1.0 as Float, x))
            return Int16((c * 32767.0).rounded())
        }

        switch format {
        case .mp3:
            var cfg = shine_config_t()
            shine_set_config_mpeg_defaults(&cfg.mpeg)
            cfg.wave.channels = 2
            cfg.wave.samplerate = Int32(sr)
            cfg.mpeg.mode = SHINE_JOINT_STEREO
            cfg.mpeg.bitrate = Int32(bitrateKbps)
            cfg.mpeg.quality = SHINE_QUALITY_MAX
            guard shine_check_config(cfg.wave.samplerate, cfg.mpeg.bitrate) >= 0,
                  let enc = shine_initialise(&cfg) else {
                throw NSError(domain: "MVCore.AmbientExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not initialize the MP3 encoder."])
            }
            defer { shine_close(enc) }

            fm.createFile(atPath: tmp.path, contents: nil)
            let fh = try FileHandle(forWritingTo: tmp)
            defer { try? fh.close() }

            var infoLen: Int32 = 0
            var hasInfo = false
            if let ptr = shine_info_frame(enc, SHINE_INFO_FORMAT, totalFrames, &infoLen), infoLen > 0 {
                try fh.write(contentsOf: Data(bytes: ptr, count: Int(infoLen)))
                hasInfo = true
            }

            let passFrames = Int(shine_samples_per_pass(enc))
            var passPCM = [Int16](repeating: 0, count: passFrames * 2)
            var fillCount = 0

            func encodePass() throws {
                var written: Int32 = 0
                let outPtr = passPCM.withUnsafeBufferPointer { buf in
                    shine_encode_buffer_interleaved(enc, buf.baseAddress, &written)
                }
                if written < 0 {
                    throw NSError(domain: "MVCore.AmbientExport", code: 2, userInfo: [NSLocalizedDescriptionKey: "MP3 encoding failed (out of memory)."])
                }
                if written > 0, let outPtr {
                    try fh.write(contentsOf: Data(bytes: outPtr, count: Int(written)))
                }
                fillCount = 0
            }

            try streamFrames { buf, n in
                for f in 0..<n {
                    passPCM[fillCount * 2] = toInt16(buf[f * 2])
                    passPCM[fillCount * 2 + 1] = toInt16(buf[f * 2 + 1])
                    fillCount += 1
                    if fillCount == passFrames {
                        try encodePass()
                    }
                }
            }
            if fillCount > 0 {
                for f in fillCount..<passFrames {
                    passPCM[f * 2] = 0; passPCM[f * 2 + 1] = 0
                }
                try encodePass()
            }
            var flushWritten: Int32 = 0
            if let flushPtr = shine_flush(enc, &flushWritten), flushWritten > 0 {
                try fh.write(contentsOf: Data(bytes: flushPtr, count: Int(flushWritten)))
            }
            if hasInfo {
                var finalInfoLen: Int32 = 0
                if let ptr = shine_info_frame(enc, SHINE_INFO_FORMAT, totalFrames, &finalInfoLen), finalInfoLen == infoLen {
                    try fh.seek(toOffset: 0)
                    try fh.write(contentsOf: Data(bytes: ptr, count: Int(finalInfoLen)))
                }
            }
            try fh.close()

        case .wav:
            fm.createFile(atPath: tmp.path, contents: nil)
            let fh = try FileHandle(forWritingTo: tmp)
            defer { try? fh.close() }
            let byteCount = UInt32(totalFrames * 4)
            var hdr = Data(capacity: 44)
            func appendU32(_ v: UInt32) { var le = v.littleEndian; withUnsafeBytes(of: &le) { hdr.append(contentsOf: $0) } }
            func appendU16(_ v: UInt16) { var le = v.littleEndian; withUnsafeBytes(of: &le) { hdr.append(contentsOf: $0) } }
            hdr.append(contentsOf: "RIFF".utf8); appendU32(36 &+ byteCount)
            hdr.append(contentsOf: "WAVEfmt ".utf8); appendU32(16); appendU16(1); appendU16(2)
            appendU32(UInt32(sr)); appendU32(UInt32(sr * 4)); appendU16(4); appendU16(16)
            hdr.append(contentsOf: "data".utf8); appendU32(byteCount)
            try fh.write(contentsOf: hdr)

            var pcm16 = [Int16](repeating: 0, count: chunkFrames * 2)
            try streamFrames { buf, n in
                for i in 0..<(n * 2) { pcm16[i] = toInt16(buf[i]) }
                try pcm16.withUnsafeBytes { raw in
                    let slice = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: raw.baseAddress!), count: n * 4, deallocator: .none)
                    try fh.write(contentsOf: slice)
                }
            }
            try fh.close()

        case .m4a:
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: Double(sr),
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: bitrateKbps * 1000
            ]
            let file = try AVAudioFile(forWriting: tmp, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let pcmFmt = file.processingFormat
            guard let pcmBuf = AVAudioPCMBuffer(pcmFormat: pcmFmt, frameCapacity: AVAudioFrameCount(chunkFrames)) else {
                throw NSError(domain: "MVCore.AmbientExport", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not allocate audio buffer."])
            }
            try streamFrames { buf, n in
                pcmBuf.frameLength = AVAudioFrameCount(n)
                if let ch = pcmBuf.floatChannelData {
                    let l = ch[0], r = ch[1]
                    for f in 0..<n {
                        l[f] = buf[f * 2]
                        r[f] = buf[f * 2 + 1]
                    }
                }
                try file.write(from: pcmBuf)
            }
        }

        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        try fm.moveItem(at: tmp, to: url)
        progress?(1.0)
    }

    /// Exports a seamless stereo 48 kHz 16-bit WAV file (crossfading an extra tail cleanly into the opening).
    public static func exportSeamlessWav(mix: AmbientMix, seconds: Int, to url: URL) throws {
        try exportAudio(mix: mix, seconds: seconds, format: .wav, ending: .seamlessLoop, to: url)
    }

    /// Pre-renders a seamless stereo 48 kHz interleaved Float32 super-loop (default 300 s = 5 min, ~115 MB RAM).
    /// Used by long looping video exports so hours of audio don't rerun sample-by-sample Swift DSP.
    public static func renderSeamlessSuperLoop(mix: AmbientMix, seconds: Int = 300, seed: UInt64 = 0xA1B2_C3D4_E5F6_0719) -> [Float] {
        let secs = max(10, min(600, seconds))
        let sr = Int(sampleRate)
        let outFrames = secs * sr
        let xfadeFrames = min(sr * 3, outFrames / 6)
        let renderer = AmbientRenderer(mix: mix, seed: seed)

        let chunkFrames = 4800
        var chunk = [Float](repeating: 0, count: chunkFrames * 2)

        // Warm up 2 s so granular slices & reverb settle
        var w = 0
        while w < sr * 2 {
            let n = min(chunkFrames, sr * 2 - w)
            renderer.fill(&chunk, count: n, addToExisting: false)
            w += n
        }

        // Capture pre-roll to crossfade cleanly into the end
        var preBuf = [Float](repeating: 0, count: xfadeFrames * 2)
        var p = 0
        while p < xfadeFrames {
            let n = min(chunkFrames, xfadeFrames - p)
            renderer.fill(&chunk, count: n, addToExisting: false)
            for i in 0..<(n * 2) { preBuf[p * 2 + i] = chunk[i] }
            p += n
        }

        var out = [Float](repeating: 0, count: outFrames * 2)
        let tailStart = outFrames - xfadeFrames
        var pos = 0
        while pos < outFrames {
            let n = min(chunkFrames, outFrames - pos)
            renderer.fill(&chunk, count: n, addToExisting: false)
            for f in 0..<n {
                let g = pos + f
                var l = chunk[f * 2], r = chunk[f * 2 + 1]
                if g >= tailStart && xfadeFrames > 0 {
                    let k = g - tailStart
                    let angle = (Double(k) / Double(xfadeFrames)) * .pi * 0.5
                    let a = Float(cos(angle))
                    let b = Float(sin(angle))
                    l = Self.softLimit(l * a + preBuf[k * 2] * b)
                    r = Self.softLimit(r * a + preBuf[k * 2 + 1] * b)
                }
                out[g * 2] = l
                out[g * 2 + 1] = r
            }
            pos += n
        }
        return out
    }
}

/// Real-time live audition player powered by AVAudioEngine + AVAudioSourceNode.
public final class AmbientLivePlayer: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var renderer: AmbientRenderer
    private let lock = NSLock()
    private var scratch = [Float](repeating: 0, count: 4096)
    public private(set) var isPlaying = false
    public private(set) var currentLevel: Float = 0

    public init(mix: AmbientMix) {
        self.renderer = AmbientRenderer(mix: mix)
    }

    public func update(mix: AmbientMix, soloID: String? = nil) {
        renderer.update(mix: mix, soloID: soloID)
    }

    public func start() throws {
        if isPlaying { return }
        let eng = AVAudioEngine()
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!
        let node = AVAudioSourceNode(format: fmt) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let n = Int(frameCount)
            self.lock.lock()
            if self.scratch.count < n * 2 { self.scratch = [Float](repeating: 0, count: n * 2) }
            self.renderer.fill(&self.scratch, count: n, addToExisting: false)
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            var peak: Float = 0
            if abl.count >= 2,
               let lPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let rPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                for i in 0..<n {
                    let l = self.scratch[i * 2], r = self.scratch[i * 2 + 1]
                    lPtr[i] = l; rPtr[i] = r
                    peak = max(peak, max(abs(l), abs(r)))
                }
            }
            self.currentLevel = self.currentLevel * 0.72 + peak * 0.28
            self.lock.unlock()
            return noErr
        }
        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: fmt)
        try eng.start()
        engine = eng; sourceNode = node; isPlaying = true
    }

    public func stop() {
        engine?.stop()
        engine = nil; sourceNode = nil; isPlaying = false; currentLevel = 0
    }

    deinit { stop() }
}
