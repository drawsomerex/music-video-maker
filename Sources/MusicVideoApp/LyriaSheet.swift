// SwiftUI sheet for generating a full 48 kHz stereo MP3 track (or audio-conditioned remix) with Google Lyria 4 ($0.10/song).
import SwiftUI
import UniformTypeIdentifiers
import MVCore

struct LyriaSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// Optional reference audio file already loaded in the project (allows 1-click melody-preserving remixing).
    var referenceAudioURL: URL? = nil
    /// The project the songs are saved in (so a paid song is never lost when this window closes).
    var folder: URL? = nil
    /// Callback when the user chooses to save/apply the generated MP3 (receives temp file URL + suggested title).
    var onSave: ((URL, String) -> Void)? = nil
    var actionLabel: String = "Use This Music"

    @State private var prompt = Lyria.presets[0].prompt
    @State private var useReference = false
    @State private var customTitle = "Lyria 4 Instrumental"
    @State private var busy = false
    @State private var phase = ""
    @State private var errorText: String? = nil
    @State private var resultURL: URL? = nil
    @State private var resultPlan = ""
    @State private var resultCost: Double = Lyria.pricePerSongUSD

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "music.quarternote.3").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Generate Music with Lyria 4").font(.headline)
                    Text("Creates a full 48 kHz stereo MP3 track via OpenRouter for \(OpenRouter.formatUSD(Lyria.pricePerSongUSD)) flat per song (~20 s).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Quick moods").font(.callout.weight(.semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Lyria.presets) { preset in
                            Button(preset.name) {
                                prompt = preset.prompt
                                customTitle = preset.name
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Describe the track").font(.callout.weight(.semibold))
                TextEditor(text: $prompt)
                    .font(.body)
                    .frame(height: 88)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
            }

            if let ref = referenceAudioURL, FileManager.default.fileExists(atPath: ref.path) {
                Toggle(isOn: $useReference) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Remix from current audio (“\(ref.lastPathComponent)”)")
                            .font(.callout.weight(.medium))
                        Text("Sends a short clip of your current song so Lyria 4 creates a matching alternate arrangement or instrumental.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.toggleStyle(.checkbox)
            }

            if !model.hasOpenRouterKey {
                Label("Add your OpenRouter API key in Settings first to use Lyria 4.", systemImage: "key.fill")
                    .font(.callout).foregroundStyle(.orange)
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            if let folder, !Lyria.songs(in: folder).isEmpty, !busy {
                Menu("Songs already made for this project (free to use again)") {
                    ForEach(Lyria.songs(in: folder), id: \.self) { f in Button(f.lastPathComponent) { resultURL = f; resultPlan = "" } }
                }
            }

            if let url = resultURL {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Generated! (\(OpenRouter.formatUSD(resultCost)))", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.semibold)).foregroundStyle(.green)
                        Spacer()
                        Button("Save MP3 Copy…") { saveCopy(from: url) }.controlSize(.small)
                    }
                    ClipPlayer(url: url, autoplay: false, aspect: 16.0 / 2.2)
                        .frame(height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    if !resultPlan.isEmpty {
                        ScrollView {
                            Text(resultPlan).font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 90)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                    }
                }
            }

            Divider()

            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    Text(phase.isEmpty ? "Generating…" : phase).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Price: \(OpenRouter.formatUSD(Lyria.pricePerSongUSD)) flat per song").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { generateTrack() } label: {
                    Label(resultURL == nil ? "Generate Track (\(OpenRouter.formatUSD(Lyria.pricePerSongUSD)))" : "Regenerate (\(OpenRouter.formatUSD(Lyria.pricePerSongUSD)))", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || !model.hasOpenRouterKey || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let url = resultURL, let onSave {
                    Button(actionLabel) {
                        onSave(url, customTitle)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 580, idealWidth: 640)
    }

    private func generateTrack() {
        errorText = nil; busy = true; phase = "Starting Lyria 4…"
        let p = prompt
        let ref = useReference ? referenceAudioURL : nil
        let key = model.config.effectiveOpenRouterKey
        let folder = folder, model = model
        // closing this window does not stop this: the song is saved in the project and its cost counted either way
        Task {
            do {
                let res = try await Lyria.generate(prompt: p, referenceAudioURL: ref, apiKey: key, saveIn: folder) { ph in
                    Task { @MainActor in phase = ph }
                }
                let out = try res.file ?? {
                    let t = FileManager.default.temporaryDirectory.appendingPathComponent("lyria4-\(Int(Date().timeIntervalSince1970)).mp3")
                    try res.mp3Data.write(to: t, options: .atomic); return t
                }()
                await MainActor.run {
                    if let folder { model.recordMusicCost(res.costUSD, folder: folder) }
                    resultURL = out
                    resultPlan = res.planText
                    resultCost = res.costUSD
                    busy = false; phase = ""
                }
            } catch {
                await MainActor.run {
                    errorText = error.localizedDescription
                    busy = false; phase = ""
                }
            }
        }
    }

    private func saveCopy(from src: URL) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mp3]
        let slug = customTitle.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(slug.isEmpty ? "lyria-4-track" : slug).mp3"
        if panel.runModal() == .OK, let dst = panel.url {
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.copyItem(at: src, to: dst)
            NSWorkspace.shared.activateFileViewerSelecting([dst])
        }
    }
}

extension AppModel {
    /// A Lyria song's charge goes on the project it was made for, open or not.
    func recordMusicCost(_ usd: Double, folder: URL) {
        if loopDir == folder { editLoop { $0.imagesUSD += usd } }
        else if workDir == folder, plan != nil { editSong { $0.totalGenerationCostUSD += usd } }
        else if var p = try? LoopVideo.load(folder) { p.imagesUSD += usd; try? LoopVideo.saveChecked(p, folder) }
        else if var p = try? Pipeline.loadPlan(folder) { p.totalGenerationCostUSD += usd; try? Pipeline.savePlan(p, folder) }
    }
}
