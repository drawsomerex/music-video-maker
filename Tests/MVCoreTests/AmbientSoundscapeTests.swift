import XCTest
import AVFoundation
import CoreGraphics
@testable import MVCore

final class AmbientSoundscapeTests: XCTestCase {

    func testCatalogAndPresetsAreConsistentAndBundledSoundsExist() throws {
        XCTAssertEqual(AmbientCatalog.layers.count, 57)
        XCTAssertEqual(AmbientCatalog.presets.count, 36)

        // Every preset must reference valid layer IDs
        for preset in AmbientCatalog.presets {
            XCTAssertFalse(preset.values.isEmpty, "Preset \(preset.id) is empty")
            for layerID in preset.values.keys {
                XCTAssertNotNil(AmbientCatalog.byID[layerID], "Preset \(preset.id) references unknown layer \(layerID)")
            }
        }

        // All 64 bundled CC0/PD audio files must be discoverable and readable
        let dir = try XCTUnwrap(AmbientCatalog.soundsDirectory(), "Resources/AmbientSounds should be found")
        var uniqueClips = Set<String>()
        for layer in AmbientCatalog.layers {
            for cid in layer.clips { uniqueClips.insert(cid) }
        }
        XCTAssertEqual(uniqueClips.count, 64)
        for cid in uniqueClips {
            let url = AmbientCatalog.clipURL(cid)
            XCTAssertNotNil(url, "Missing bundled clip \(cid) in \(dir.path)")
        }
    }

    func testAmbientMixSanitizesNonFiniteAndRoundTripsCodable() throws {
        var mix = AmbientMix.fromPreset(AmbientCatalog.presets[0])
        mix.masterVolume = .nan
        mix.warmthDB = .infinity
        mix.crossfadeSeconds = -.infinity
        mix.levels["rec_waterfall"] = .nan
        mix.levels["dsp_brown"] = 65
        mix.sanitize()

        XCTAssertEqual(mix.masterVolume, 0.8, accuracy: 0.001)
        XCTAssertEqual(mix.warmthDB, 0.0, accuracy: 0.001)
        XCTAssertEqual(mix.crossfadeSeconds, 3.8, accuracy: 0.001)
        XCTAssertNil(mix.levels["rec_waterfall"])
        XCTAssertEqual(mix.levels["dsp_brown"], 65)

        let data = try JSONEncoder().encode(mix)
        let decoded = try JSONDecoder().decode(AmbientMix.self, from: data)
        XCTAssertEqual(decoded, mix)
    }

    func testAll21InfiniteDSPEnginesProduceCleanFiniteAudio() {
        let dspLayers = AmbientCatalog.layers.filter { $0.kind == .dsp }
        XCTAssertEqual(dspLayers.count, 21)

        var buf = [Float](repeating: 0, count: 4800 * 2)
        for layer in dspLayers {
            var mix = AmbientMix()
            mix.levels[layer.id] = 80
            mix.masterVolume = 0.85
            let renderer = AmbientRenderer(mix: mix, seed: 12345)
            // Render 1 second (10 chunks) so event-based engines (crickets, bowls, chimes) also fire
            var maxAmp: Float = 0
            for _ in 0..<10 {
                renderer.fill(&buf, count: 4800, addToExisting: false)
                for s in buf {
                    XCTAssertTrue(s.isFinite, "Non-finite sample in DSP layer \(layer.id)")
                    XCTAssertLessThanOrEqual(abs(s), 1.0, "Clipping in DSP layer \(layer.id)")
                    maxAmp = max(maxAmp, abs(s))
                }
            }
            if !["bowls", "chimes"].contains(layer.dspType) {
                XCTAssertGreaterThan(maxAmp, 0.002, "DSP layer \(layer.id) produced silence")
            }
        }
    }

    func testGranularAntiLoopAndScatterProduceRealAudioAndDoNotRepeatIdentically() {
        var mix = AmbientMix()
        mix.levels["rec_waterfall"] = 70
        mix.levels["rec_creek"] = 45
        mix.levels["evt_birds"] = 60
        mix.smartAntiLoop = true
        let renderer = AmbientRenderer(mix: mix, seed: 98765)

        var firstSec = [Float](repeating: 0, count: 4800 * 2)
        var laterSec = [Float](repeating: 0, count: 4800 * 2)
        // Warm up 1 s, capture chunk, advance 4 s, capture chunk
        for i in 0..<60 {
            var tmp = [Float](repeating: 0, count: 4800 * 2)
            renderer.fill(&tmp, count: 4800, addToExisting: false)
            if i == 10 { firstSec = tmp }
            if i == 50 { laterSec = tmp }
        }
        let rms1 = sqrt(firstSec.reduce(0) { $0 + $1 * $1 } / Float(firstSec.count))
        let rms2 = sqrt(laterSec.reduce(0) { $0 + $1 * $1 } / Float(laterSec.count))
        XCTAssertGreaterThan(rms1, 0.01, "Granular CC0 audio should be audible")
        XCTAssertGreaterThan(rms2, 0.01, "Granular CC0 audio should stay audible after slice transitions")
        XCTAssertNotEqual(firstSec, laterSec)
    }

    func testSeamlessWavExportProducesValidAudioFile() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mv-amb-test-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let mix = AmbientMix.fromPreset(AmbientCatalog.presets[0])
        try AmbientRenderer.exportSeamlessWav(mix: mix, seconds: 5, to: tmp)

        let asset = AVURLAsset(url: tmp)
        let dur = CMTimeGetSeconds(try await asset.load(.duration))
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(dur, 5.0, accuracy: 0.05)
    }

    func testBuiltInOfflineMP3AndM4AExportProducePlayableAudioFiles() async throws {
        let mix = AmbientMix.fromPreset(AmbientCatalog.presets[0])

        // 1. Built-in offline MP3 (fadeOut)
        let mp3URL = FileManager.default.temporaryDirectory.appendingPathComponent("mv-amb-test-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: mp3URL) }
        var lastProgress = 0.0
        try AmbientRenderer.exportAudio(
            mix: mix, seconds: 6, format: .mp3, ending: .fadeOut, bitrateKbps: 256, to: mp3URL,
            progress: { lastProgress = $0 }
        )
        XCTAssertEqual(lastProgress, 1.0, accuracy: 0.01)
        let mp3Bytes = try Data(contentsOf: mp3URL)
        XCTAssertGreaterThan(mp3Bytes.count, 100_000, "6s 256kbps MP3 should be ~192 KB")
        let mp3Asset = AVURLAsset(url: mp3URL)
        let mp3Dur = CMTimeGetSeconds(try await mp3Asset.load(.duration))
        let mp3Tracks = try await mp3Asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(mp3Tracks.count, 1)
        XCTAssertEqual(mp3Dur, 6.0, accuracy: 0.15)

        // 2. Built-in offline MP3 (seamless loop)
        let mp3LoopURL = FileManager.default.temporaryDirectory.appendingPathComponent("mv-amb-loop-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: mp3LoopURL) }
        try AmbientRenderer.exportAudio(mix: mix, seconds: 5, format: .mp3, ending: .seamlessLoop, bitrateKbps: 256, to: mp3LoopURL)
        let mp3LoopDur = CMTimeGetSeconds(try await AVURLAsset(url: mp3LoopURL).load(.duration))
        XCTAssertEqual(mp3LoopDur, 5.0, accuracy: 0.15)

        // 3. Built-in offline M4A (AAC)
        let m4aURL = FileManager.default.temporaryDirectory.appendingPathComponent("mv-amb-test-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: m4aURL) }
        try AmbientRenderer.exportAudio(mix: mix, seconds: 5, format: .m4a, ending: .fadeOut, bitrateKbps: 256, to: m4aURL)
        let m4aAsset = AVURLAsset(url: m4aURL)
        let m4aDur = CMTimeGetSeconds(try await m4aAsset.load(.duration))
        let m4aTracks = try await m4aAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(m4aTracks.count, 1)
        XCTAssertEqual(m4aDur, 5.0, accuracy: 0.15)
    }

    func testNoMusicNoCaptionsMusicVideoRendersCleanMP4WithAmbientAudio() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mv-nomusic-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Create a tiny solid still picture for the test
        let imgPath = dir.appendingPathComponent("still.png")
        let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.12, green: 0.30, blue: 0.24, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        let cgImg = ctx.makeImage()!
        try NSBitmapImageRep(cgImage: cgImg).representation(using: .png, properties: [:])!.write(to: imgPath)

        var cand = ImageCandidate(id: "local:1", provider: "local", thumbURL: "", fullURL: "", pageURL: "", width: 320, height: 180, credit: "", query: "", rank: 0)
        cand.fullFile = "still.png"
        var intro = PhotoSection(id: -1, start: 0, end: 1.0, lineIDs: [], queries: [], candidates: [cand], selected: 0, seed: 1)
        intro.prompt = "Calm green forest"
        var sec = PhotoSection(id: 0, start: 0, end: 3.0, lineIDs: [], queries: [], candidates: [cand], selected: 0, seed: 2)
        sec.prompt = "Calm green forest"

        var plan = Plan(title: "Ambient Test", subject: "", audioPath: "", audioFile: "", songDuration: 3.0,
                        lines: [], intro: intro, sections: [sec], description: "", style: "", introDuration: 1.0, audioOffset: 0, alignmentCoverage: 1)
        plan.showCaptions = false
        var amb = AmbientMix()
        amb.levels["dsp_pink"] = 60
        amb.levels["rec_creek"] = 50
        plan.ambient = amb

        let health = ExportHealth.music(plan, work: dir, height: 180)
        XCTAssertTrue(health.errors.isEmpty, "No-music plan should pass ExportHealth: \(health.errors)")

        let out = dir.appendingPathComponent("out.mp4")
        var settings = VideoSettings(height: 180)
        settings.width = 320
        settings.fps = 15
        try await VideoRenderer.render(plan: plan, work: dir, output: out, settings: settings)

        let lens = await VideoRenderer.lengths(of: out)
        XCTAssertNotNil(lens, "Rendered no-music ambient MP4 must contain both video and audio tracks")
        if let lens {
            XCTAssertEqual(lens.video, 3.0, accuracy: 0.2)
            XCTAssertEqual(lens.audio, 3.0, accuracy: 0.2)
        }
    }

    func testNoMusicLoopProjectPlansWithoutSongsAndMixesAmbient() throws {
        var p = LoopProject()
        p.title = "Forest Creek"
        p.hours = 1.0 / 6.0   // 10 minutes
        p.tracks = []
        var amb = AmbientMix()
        amb.levels["rec_waterfall"] = 65
        amb.levels["dsp_brown"] = 35
        p.ambient = amb

        let plan = try XCTUnwrap(LoopVideo.plan(p))
        XCTAssertTrue(plan.plays.isEmpty)
        XCTAssertEqual(plan.total, 600.0, accuracy: 0.1)

        let mixer = LoopAudio.Mixer(urls: [], plan: plan, ambient: p.ambient, seed: 42)
        var chunk = [Float](repeating: 0, count: 4800 * 2)
        try mixer.fill(&chunk, start: 0, count: 4800)
        let rms = sqrt(chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count))
        XCTAssertGreaterThan(rms, 0.01, "0-song LoopAudio.Mixer with AmbientMix must output sound")
    }

    func testSongPlannedVideoExportsSilentTextlessNoTitleCardAndWithReplacementAudio() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mv-silent-rep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Create a tiny solid still image for Scene 1 (intentionally leave intro blank!)
        let imgPath = dir.appendingPathComponent("scene1.png")
        let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.22, green: 0.28, blue: 0.45, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: imgPath)

        // Create an input song WAV (5s) and a different replacement MP3 (6s)
        let origMix = AmbientMix.fromPreset(AmbientCatalog.presets[0])
        let origSong = dir.appendingPathComponent("audio.wav")
        try AmbientRenderer.exportAudio(mix: origMix, seconds: 5, format: .wav, ending: .fadeOut, to: origSong)
        var repMix = AmbientMix()
        repMix.levels["dsp_drone"] = 70
        let repAudio = dir.appendingPathComponent("export-audio.mp3")
        try AmbientRenderer.exportAudio(mix: repMix, seconds: 6, format: .mp3, ending: .fadeOut, to: repAudio)

        var cand = ImageCandidate(id: "local:1", provider: "local", thumbURL: "", fullURL: "", pageURL: "", width: 320, height: 180, credit: "", query: "", rank: 0)
        cand.fullFile = "scene1.png"
        let blankIntro = PhotoSection(id: -1, start: 0, end: 4.0, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 1)
        let sec = PhotoSection(id: 0, start: 0, end: 3.0, lineIDs: [0], queries: [], candidates: [cand], selected: 0, seed: 2)
        let line = LyricLine(id: 0, text: "Sample lyric line", words: [TimedWord(text: "Sample", start: 0.2, end: 1.0)])

        var plan = Plan(title: "Guide Song", subject: "Subtitle", audioPath: origSong.path, audioFile: "audio.wav",
                        songDuration: 3.0, lines: [line], intro: blankIntro, sections: [sec],
                        description: "", style: "", introDuration: 4.0, audioOffset: 4.0, alignmentCoverage: 1)
        plan.showTitleCard = false
        plan.showCaptions = false
        plan.includeMusic = false

        // 1. Skipped title card is NOT counted as missing & passes ExportHealth
        XCTAssertTrue(Pipeline.missing(plan).isEmpty, "Blank intro must not count as missing when showTitleCard is false")
        XCTAssertNil(Pipeline.exportAudioURL(plan, work: dir))
        let health = ExportHealth.music(plan, work: dir, height: 180)
        XCTAssertTrue(health.errors.isEmpty, "Muted song-planned video should pass ExportHealth: \(health.errors)")

        // 2. Render clean silent textless MP4 (1 video track, 0 audio tracks, exact 3.0s without 4s title pre-roll)
        let silentOut = dir.appendingPathComponent("silent.mp4")
        var settings = VideoSettings(height: 180); settings.width = 320; settings.fps = 15
        try await VideoRenderer.render(plan: plan, work: dir, output: silentOut, settings: settings)

        let silentAsset = AVURLAsset(url: silentOut)
        let vTracks = try await silentAsset.loadTracks(withMediaType: .video)
        let aTracks = try await silentAsset.loadTracks(withMediaType: .audio)
        let vDur = CMTimeGetSeconds(try await silentAsset.load(.duration))
        XCTAssertEqual(vTracks.count, 1)
        XCTAssertEqual(aTracks.count, 0, "Silent export with no ambient soundscape should omit the audio track")
        XCTAssertEqual(vDur, 3.0, accuracy: 0.2, "Skipping title card must omit intro audioOffset pre-roll")

        // 3. Swap in replacement MP3 audio and verify rendered MP4 includes replacement audio trimmed to 3.0s
        plan.exportAudioFile = "export-audio.mp3"
        plan.exportAudioName = "Different Music.mp3"
        XCTAssertEqual(Pipeline.exportAudioURL(plan, work: dir)?.lastPathComponent, "export-audio.mp3")
        let repOut = dir.appendingPathComponent("replaced.mp4")
        try await VideoRenderer.render(plan: plan, work: dir, output: repOut, settings: settings)
        let lens = await VideoRenderer.lengths(of: repOut)
        XCTAssertNotNil(lens, "Replacement-audio MP4 must contain both video and audio tracks")
        if let lens {
            XCTAssertEqual(lens.video, 3.0, accuracy: 0.2)
            XCTAssertEqual(lens.audio, 3.0, accuracy: 0.2)
        }

        // 4. Backward compatibility: legacy JSON missing new keys decodes cleanly
        var legacyDict = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any])
        legacyDict.removeValue(forKey: "showTitleCard")
        legacyDict.removeValue(forKey: "includeMusic")
        legacyDict.removeValue(forKey: "exportAudioFile")
        legacyDict.removeValue(forKey: "exportAudioName")
        let decodedLegacy = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: legacyDict))
        XCTAssertTrue(decodedLegacy.showTitleCard, "Older saved projects must keep their opening title card by default")
        XCTAssertTrue(decodedLegacy.includeMusic)
        XCTAssertFalse(decodedLegacy.hasReplacementAudio)
    }

    func testUpgradedModelDefaultsAndClipDurationSnapping() {
        XCTAssertEqual(OpenRouter.imageModel, "bytedance-seed/seedream-5-5")
        XCTAssertEqual(OpenRouter.editImageModel, "microsoft/mai-image-2.7-flash")
        XCTAssertEqual(OpenRouter.removeBgModel, "recraft/remove-background")
        XCTAssertEqual(OpenRouterVideo.model, "tbc/mischief-2")
        XCTAssertEqual(OpenRouterVideo.fallbackPricePerSecond, 0.02, accuracy: 0.0001)
        XCTAssertEqual(Director.model, "meta/muse-ember-1.1")
        XCTAssertEqual(PictureCheck.model, "meta/muse-ember-1.1")
        XCTAssertEqual(PromptCheck.model, "meta/muse-ember-1.1")
        XCTAssertEqual(Lyria.model, "google/lyria-4")
        XCTAssertEqual(Lyria.pricePerSongUSD, 0.10, accuracy: 0.0001)
        XCTAssertEqual(OpenRouterVideo.clipSeconds(forSectionSeconds: 3), 5)
        XCTAssertEqual(OpenRouterVideo.clipSeconds(forSectionSeconds: 8), 10)
        XCTAssertEqual(OpenRouterVideo.clipSeconds(forSectionSeconds: 14), 15)
        XCTAssertEqual(OpenRouterVideo.clipSeconds(forSectionSeconds: 30), 15)
    }

    func testLoopVideo4KHEVCBitratesAndBackwardCompatibleDecode() throws {
        // 1080p vs 4K and H.264 vs HEVC target bitrates
        XCTAssertEqual(LoopVideo.targetBitrate(height: 1080, hevc: false), 3_500_000)
        XCTAssertEqual(LoopVideo.targetBitrate(height: 1080, hevc: true), 2_500_000)
        XCTAssertEqual(LoopVideo.targetBitrate(height: 2160, hevc: false), 16_000_000)
        XCTAssertEqual(LoopVideo.targetBitrate(height: 2160, hevc: true), 10_000_000)

        // Estimated sizes scale monotonically with resolution and codec
        let s1080h264 = LoopVideo.estimatedBytes(hours: 1, height: 1080, hevc: false)
        let s1080hevc = LoopVideo.estimatedBytes(hours: 1, height: 1080, hevc: true)
        let s4khevc = LoopVideo.estimatedBytes(hours: 1, height: 2160, hevc: true)
        let s4kh264 = LoopVideo.estimatedBytes(hours: 1, height: 2160, hevc: false)
        XCTAssertLessThan(s1080hevc, s1080h264)
        XCTAssertLessThan(s1080h264, s4khevc)
        XCTAssertLessThan(s4khevc, s4kh264)

        // Legacy LoopProject JSON missing exportHeight/exportHEVC decodes safely to 1080p H.264
        var p = LoopProject()
        p.title = "Legacy Loop"
        p.exportHeight = 2160
        p.exportHEVC = true
        var dict = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        dict.removeValue(forKey: "exportHeight")
        dict.removeValue(forKey: "exportHEVC")
        let legacy = try JSONDecoder().decode(LoopProject.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertEqual(legacy.exportHeight, 1080)
        XCTAssertFalse(legacy.exportHEVC)

        // 4K target on macOS 26 bypasses 2× low-latency cap to hit full 4K via Lanczos
        let mac26Caps = ClipUpscale.Capabilities(macOS26: true, lowLatencyFactors: { w, h in (w <= 960 && h <= 960) ? [2] : [] })
        if case .lanczos(let w, let h) = ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 3840, enabled: true, caps: mac26Caps) {
            XCTAssertEqual(w, 3840)
            XCTAssertEqual(h, 2158)
        } else {
            XCTFail("Expected Lanczos up to full 4K width when targetLong == 3840")
        }
    }

    func testSeamlessSuperLoopProducesExactFiniteNonSilentPCM() {
        var mix = AmbientMix()
        mix.levels["rec_waterfall"] = 70
        mix.levels["dsp_brown"] = 40
        mix.smartAntiLoop = true

        let pcm = AmbientRenderer.renderSeamlessSuperLoop(mix: mix, seconds: 10, seed: 777)
        XCTAssertEqual(pcm.count, 10 * 48_000 * 2)
        var maxAmp: Float = 0
        for s in pcm {
            XCTAssertTrue(s.isFinite)
            maxAmp = max(maxAmp, abs(s))
        }
        XCTAssertGreaterThan(maxAmp, 0.01)
    }
}
