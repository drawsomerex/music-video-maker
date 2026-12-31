// Google Lyria 4 music generation & audio-to-audio remix client via OpenRouter ($0.10 flat per full song, 48 kHz stereo MP3).
import Foundation
import AVFoundation

public enum Lyria {
    public static let model = "google/lyria-4"
    public static let pricePerSongUSD = 0.10

    public struct Result: Sendable {
        public var mp3Data: Data
        public var planText: String
        public var costUSD: Double
        public var file: URL?       // where the song was saved the moment it arrived
    }

    public struct Preset: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let prompt: String
    }

    public static let presets: [Preset] = [
        Preset(id: "cabin", name: "Warm Acoustic Cabin",
               prompt: "Peaceful, warm 2-minute instrumental acoustic track (no vocals) for a misty mountain cabin at twilight: gentle fingerpicked acoustic guitar, soft felt upright piano chords, subtle warm cello pads, slow 68 BPM tempo, organic room feel, smooth natural ending."),
        Preset(id: "sleep", name: "Ambient Sleep Pads",
               prompt: "Dreamy 2-minute ambient sleep and meditation instrumental (no vocals, no percussion): lush warm analog synth pads, delicate Celtic harp arpeggios, soft airy flute harmonics, slow floating atmosphere suitable for looping under nature sounds."),
        Preset(id: "piano", name: "Gentle Felt Piano",
               prompt: "Intimate, unhurried 2-minute solo felt upright piano piece (no vocals) for quiet reading and reflection: soft resonant chords, simple tender melody, natural hammer warmth, calm slow tempo, gentle fading ending."),
        Preset(id: "lofi", name: "Calm Study Lo-Fi",
               prompt: "Relaxing 2-minute instrumental lo-fi study beat (no vocals): warm Rhodes electric piano, mellow soft jazz guitar chords, gentle brushed percussion, subtle vinyl warmth, steady unhurried 76 BPM groove, clean ending."),
        Preset(id: "orchestral", name: "Hopeful Cinematic Strings",
               prompt: "Warm, luminous 2-minute instrumental acoustic-orchestral piece (no vocals): expressive cello and viola swells, gentle acoustic arpeggios, soft French horn warmth, gradual hopeful build and peaceful resolution."),
    ]

    /// Generates a full 48 kHz stereo MP3 track with `google/lyria-4` via OpenRouter SSE streaming (`stream: true` is required by OpenRouter).
    /// When `referenceAudioURL` is provided, sends up to the first ~25 s as `input_audio` for melody-preserving remixing/re-arrangement.
    public static func generate(
        prompt: String,
        referenceAudioURL: URL? = nil,
        apiKey: String,
        saveIn folder: URL? = nil,
        onPhase: ((String) -> Void)? = nil
    ) async throws -> Result {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MVError("Enter your OpenRouter API key first to generate music with Lyria 4.") }
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MVError("Describe the music you want Lyria 4 to create.") }

        var userContent: Any = trimmed
        if let refURL = referenceAudioURL, FileManager.default.fileExists(atPath: refURL.path) {
            onPhase?("Preparing reference audio clip…")
            let (refData, fmt) = try await makeSeedClipData(from: refURL)
            userContent = [
                ["type": "text", "text": trimmed],
                ["type": "input_audio", "input_audio": ["data": refData.base64EncodedString(), "format": fmt]]
            ]
        }

        let body: [String: Any] = [
            "model": model,
            "stream": true,
            "modalities": ["text", "audio"],
            "audio": ["format": "mp3"],
            "messages": [["role": "user", "content": userContent]]
        ]

        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://github.com/drawsomerex/music-video-maker", forHTTPHeaderField: "HTTP-Referer")
        req.setValue("Music Video Maker", forHTTPHeaderField: "X-Title")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        // the order is written down before it is sent, so a charge can always be traced
        if let folder { try log("asked for a song (\(formatted(pricePerSongUSD))): \(trimmed)", in: folder) }
        onPhase?("Generating music with Lyria 4 (~20 s)…")
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            var errText = ""
            for try await line in bytes.lines { errText += line + "\n"; if errText.count > 600 { break } }
            if status == 402 { throw MVError(OpenRouter.creditMessage) }
            throw MVError("Lyria 4 request failed (HTTP \(status)): \(errText.prefix(240))")
        }

        var textParts = ""
        var audioChunks: [String] = []
        var cost: Double = pricePerSongUSD

        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let ev = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let u = ev["usage"] as? [String: Any], let c = (u["cost"] as? NSNumber)?.doubleValue, c > 0 {
                cost = c
            }
            if let choices = ev["choices"] as? [[String: Any]] {
                for ch in choices {
                    guard let delta = ch["delta"] as? [String: Any] else { continue }
                    if let t = delta["content"] as? String, !t.isEmpty { textParts += t }
                    if let aud = delta["audio"] as? [String: Any] {
                        if let tr = aud["transcript"] as? String, !tr.isEmpty { textParts += tr }
                        if let d = aud["data"] as? String, !d.isEmpty { audioChunks.append(d) }
                    }
                }
            }
        }

        guard !audioChunks.isEmpty else {
            throw MVError("Lyria 4 did not return any audio data. Try again in a moment.")
        }

        var combined = Data()
        var chunkDecodeOK = true
        for ch in audioChunks {
            if let d = Data(base64Encoded: ch) { combined.append(d) }
            else { chunkDecodeOK = false; break }
        }
        if !chunkDecodeOK {
            let joined = audioChunks.joined()
            guard let d = Data(base64Encoded: joined) else {
                throw MVError("Could not decode the audio returned by Lyria 4.")
            }
            combined = d
        }
        guard !combined.isEmpty else {
            throw MVError("Lyria 4 returned an empty audio track.")
        }
        var file: URL? = nil
        if let folder {
            let music = songsFolder(folder)
            try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
            let f = music.appendingPathComponent("lyria4-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).mp3")
            try combined.write(to: f, options: .atomic); file = f
            try? log("saved \(f.lastPathComponent), billed \(formatted(cost))", in: folder)
        }
        return Result(mp3Data: combined, planText: textParts.trimmingCharacters(in: .whitespacesAndNewlines), costUSD: cost, file: file)
    }

    public static func songsFolder(_ project: URL) -> URL { project.appendingPathComponent("music", isDirectory: true) }
    /// Songs already made (and paid for) for this project, newest first.
    public static func songs(in project: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: songsFolder(project), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "mp3" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    private static func formatted(_ usd: Double) -> String { String(format: "$%.2f", usd) }
    private static func log(_ line: String, in folder: URL) throws {
        let f = folder.appendingPathComponent("lyria_orders.log"), data = Data("\(Date()) \(line.replacingOccurrences(of: "\n", with: " "))\n".utf8)
        if let h = try? FileHandle(forWritingTo: f) { defer { try? h.close() }; try h.seekToEnd(); try h.write(contentsOf: data) } else { try data.write(to: f) }
    }

    /// Reads up to ~1.5 MB of the reference audio (so requests stay fast and well within payload limits).
    static func makeSeedClipData(from url: URL) async throws -> (Data, String) {
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased(), own = ["wav", "m4a"].contains(ext) ? ext : "mp3"     // the label follows what is actually sent
        if data.count <= 1_800_000 { return (data, own) }
        // Trim first 25 s into a lightweight M4A if the input file is large
        let asset = AVURLAsset(url: url)
        let dur = CMTimeGetSeconds((try? await asset.load(.duration)) ?? .zero)
        let start = dur > 40 ? 10.0 : 0.0
        let len = min(25.0, max(5.0, dur - start))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mv-lyria-seed-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: tmp) }
        if let exp = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
            exp.outputURL = tmp
            exp.outputFileType = .m4a
            exp.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: len, preferredTimescale: 600))
            await exp.export()
            if exp.status == .completed, let trimmed = try? Data(contentsOf: tmp), !trimmed.isEmpty {
                return (trimmed, "m4a")
            }
        }
        return (data.prefix(1_800_000), own)
    }
}
