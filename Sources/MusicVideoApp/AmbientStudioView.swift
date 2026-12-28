// Native SwiftUI Ambient Soundscape Studio (57 layers: 64 CC0/PD recordings + 21 infinite DSP engines, 36 presets,
// Smart Anti-Loop controls, per-layer Mute/Solo/Pan/Brightness/Activity, live AVAudioEngine audition, and WAV export).
import SwiftUI
import UniformTypeIdentifiers
import MVCore

/// Compact summary row used in Music Video and Looping Video (both Original and New Design) to open the studio.
struct AmbientSoundscapeRow: View {
    @Binding var mix: AmbientMix
    var hasSongs: Bool = true
    var label: String = "Ambient soundscape"
    @State private var showStudio = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: mix.isActive ? "waveform.badge.plus" : "leaf")
                    .foregroundStyle(mix.isActive ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.callout.weight(.semibold))
                    Text(mix.isActive ? mix.summary : "Off — add waterfalls, creeks, rain, birds, crickets, fireplace or sleep noise (free, local)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                if mix.isActive {
                    Button("Off") { mix = AmbientMix() }
                        .buttonStyle(.bordered).controlSize(.small)
                        .help("Turns off the ambient soundscape.")
                }
                Button(mix.isActive ? "Edit soundscape…" : "Soundscape Studio…") { showStudio = true }
                    .buttonStyle(.bordered).controlSize(.small)
                    .help("Opens the Ambient Soundscape Studio with 36 presets and 57 mixable nature & noise layers (all free, offline, non-repeating).")
            }
            if mix.isActive && hasSongs {
                HStack(spacing: 8) {
                    Text("Song volume").font(.caption).foregroundStyle(.secondary).frame(width: 82, alignment: .leading)
                    Slider(value: $mix.musicVolume, in: 0...1)
                        .help("How loud your music plays compared to the ambient soundscape.")
                    Text("\(Int((mix.musicVolume * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(mix.isActive ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(mix.isActive ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.2)))
        .sheet(isPresented: $showStudio) {
            AmbientStudioSheet(mix: $mix, hasSongs: hasSongs)
        }
    }
}

struct AmbientStudioSheet: View {
    @Binding var mix: AmbientMix
    var hasSongs: Bool = false
    var standaloneMode: Bool = false
    var onStartLoopingVideo: ((AmbientMix) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var draft: AmbientMix = AmbientMix()
    @State private var player: AmbientLivePlayer? = nil
    @State private var isPlaying = false
    @State private var liveLevel: Float = 0
    @State private var meterTimer: Timer? = nil

    @State private var presetCategory: AmbientPresetCategory = .all
    @State private var customPresets: [AmbientPreset] = AmbientCustomPresets.load()
    @State private var saveName = ""

    @State private var selectedGroup: AmbientGroupID? = nil
    @State private var activeOnly = false
    @State private var searchText = ""
    @State private var soloID: String? = nil
    @State private var expandedTune: Set<String> = []

    @State private var exportFormat: AmbientExportFormat = .mp3
    @State private var exportSeconds: Int = 300   // default 5 min
    @State private var customMinutes: Int = 15
    @State private var exportEnding: AmbientExportEnding = .fadeOut
    @State private var exporting = false
    @State private var exportProgress: Double = 0
    @State private var exportCancelFlag = ExportCancelBox()
    @State private var statusLine: String? = nil

    private final class ExportCancelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        func reset() { lock.lock(); cancelled = false; lock.unlock() }
        func cancel() { lock.lock(); cancelled = true; lock.unlock() }
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    }

    private var effectiveExportSeconds: Int {
        exportSeconds == -1 ? max(60, min(10_800, customMinutes * 60)) : exportSeconds
    }

    private var visiblePresets: [AmbientPreset] {
        switch presetCategory {
        case .all: return AmbientCatalog.presets + customPresets
        case .custom: return customPresets
        default: return AmbientCatalog.presets.filter { $0.category == presetCategory }
        }
    }

    private var visibleLayers: [AmbientLayerSpec] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return AmbientCatalog.layers.filter { l in
            if let g = selectedGroup, l.group != g { return false }
            if activeOnly, (draft.levels[l.id] ?? 0) <= 0.5 { return false }
            if !q.isEmpty && !l.title.lowercased().contains(q) && !l.desc.lowercased().contains(q) && !l.group.title.lowercased().contains(q) { return false }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    topControlsGrid
                    filterBar
                    layerGrid
                }
                .padding(18)
            }
            Divider()
            exportAudioBar
            Divider()
            footerBar
        }
        .frame(minWidth: 960, idealWidth: 1080, minHeight: 700, idealHeight: 780)
        .onAppear {
            draft = mix
            draft.sanitize()
            player = AmbientLivePlayer(mix: draft)
        }
        .onDisappear {
            exportCancelFlag.cancel()
            stopAudio()
        }
        .onChange(of: draft) { _, newVal in
            player?.update(mix: newVal, soloID: soloID)
        }
        .onChange(of: soloID) { _, newSolo in
            player?.update(mix: draft, soloID: newSolo)
        }
    }

    // MARK: Header
    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.circle.fill").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("Ambient Soundscape Studio").font(.headline)
                Text("57 mixable layers (64 free CC0/PD recordings + 21 infinite DSP engines) · Smart anti-loop slicing so long videos never repeat.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { togglePlayback() } label: {
                Label(isPlaying ? "Pause" : "Play Preview", systemImage: isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .help("Listen to your soundscape live while you adjust sliders and presets.")

            Button {
                draft = AmbientMix.surpriseMix()
                soloID = nil
                statusLine = "Loaded \(draft.presetName ?? "Surprise Mix")"
                if !isPlaying { togglePlayback() }
            } label: {
                Label("Surprise Mix", systemImage: "dice")
            }
            .help("Creates a balanced random ambient soundscape from a matching mood.")

            Button("Clear All") {
                draft.levels = [:]
                draft.presetName = nil
                soloID = nil
                statusLine = "Cleared all layers."
            }
            .help("Sets every layer slider back to 0%.")
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.regularMaterial)
    }

    // MARK: Presets + Master & Anti-Loop panels
    private var topControlsGrid: some View {
        HStack(alignment: .top, spacing: 14) {
            // Left: Presets & Moods
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Presets & Moods").font(.subheadline.weight(.semibold))
                    Spacer()
                    let packed = AmbientCatalog.soundsDirectory() != nil
                    Text(packed ? "64 CC0/PD recordings ready" : "DSP mode (recordings folder not found)")
                        .font(.caption).foregroundStyle(packed ? Color.secondary : Color.orange)
                }

                // Category tabs
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(AmbientPresetCategory.allCases) { cat in
                            let on = presetCategory == cat
                            Button {
                                presetCategory = cat
                            } label: {
                                Text(cat == .custom ? "My Saved (\(customPresets.count))" : cat.label)
                                    .font(.caption.weight(on ? .semibold : .regular))
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)))
                                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Color.accentColor : Color.clear))
                            }.buttonStyle(.plain)
                        }
                    }
                }

                // Preset pills
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(visiblePresets) { preset in
                            let selected = draft.presetName == preset.name
                            HStack(spacing: 4) {
                                Button {
                                    applyPreset(preset)
                                } label: {
                                    Text(preset.name).font(.caption.weight(.medium)).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.06)))
                                        .foregroundStyle(selected ? .white : .primary)
                                }.buttonStyle(.plain)
                                if preset.isCustom {
                                    Button {
                                        customPresets.removeAll { $0.id == preset.id }
                                        AmbientCustomPresets.save(customPresets)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary)
                                    }.buttonStyle(.plain).help("Delete this saved preset.")
                                }
                            }
                        }
                    }
                }
                .frame(height: 126)

                HStack(spacing: 6) {
                    TextField("Save current mix as preset…", text: $saveName).textFieldStyle(.roundedBorder)
                    Button("Save Mix") { saveCurrentPreset() }.disabled(!draft.isActive)
                        .help("Saves your current sliders and tuning under My Saved so you can reuse them in any project.")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.18)))

            // Right: Master, Anti-Loop & Live Meter
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Master & Smart Anti-Loop").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(draft.activeCount) active \(draft.activeCount == 1 ? "layer" : "layers")")
                        .font(.caption).foregroundStyle(.secondary)
                }

                // Live stereo level bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08))
                        RoundedRectangle(cornerRadius: 5)
                            .fill(LinearGradient(colors: [.teal, .green, .yellow], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(min(1, liveLevel * 1.45)))))
                            .animation(.linear(duration: 0.08), value: liveLevel)
                    }
                }.frame(height: 10)

                HStack(spacing: 12) {
                    Toggle("Smart Anti-Loop", isOn: $draft.smartAntiLoop)
                        .help("Random non-repeating multi-clip slicing with equal-power crossfades and micro-variation so long videos never sound like a loop. Turn off to compare against a plain loop.")
                    Toggle("Organic Breathing", isOn: $draft.organicBreathing)
                        .help("Gentle prime-period swells keep long ambient tracks feeling naturally alive.")
                }.font(.caption)

                HStack(spacing: 10) {
                    Picker("Drift", selection: $draft.driftScale) {
                        Text("Subtle").tag(0.45); Text("Natural").tag(1.0); Text("Lively").tag(1.75)
                    }.frame(width: 125).help("How much subtle variation is applied between anti-loop slices.")
                    Picker("Drone", selection: $draft.droneKey) {
                        ForEach(AmbientCatalog.droneKeyOrder, id: \.self) { Text($0).tag($0) }
                    }.frame(width: 100).help("Musical key for the Warm Ambient Pad Drone layer.")
                    Picker("Binaural", selection: $draft.binauralHz) {
                        ForEach(AmbientCatalog.binauralChoices, id: \.hz) { Text($0.label).tag($0.hz) }
                    }.help("Beat frequency for the Binaural Beat Carrier layer (best on headphones).")
                }.controlSize(.small)

                sliderRow("Master Volume", value: $draft.masterVolume, range: 0...1, fmt: "\(Int((draft.masterVolume * 100).rounded()))%")
                sliderRow("Tone (Warmth)", value: $draft.warmthDB, range: -6...6, fmt: String(format: "%+.1f dB", draft.warmthDB))
                sliderRow("Forest Space", value: $draft.reverbAmount, range: 0...1, fmt: "\(Int((draft.reverbAmount * 100).rounded()))%")
                sliderRow("Crossfade", value: $draft.crossfadeSeconds, range: 1.5...6.0, fmt: String(format: "%.1f s", draft.crossfadeSeconds))
                if hasSongs {
                    sliderRow("Song Volume", value: $draft.musicVolume, range: 0...1, fmt: "\(Int((draft.musicVolume * 100).rounded()))%")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.18)))
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, fmt: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small)
            Text(fmt).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
    }

    // MARK: Filter bar
    private var filterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    groupTab(nil, "All (\(AmbientCatalog.layers.count))")
                    ForEach(AmbientGroupID.allCases) { g in
                        let c = AmbientCatalog.layers.filter { $0.group == g }.count
                        groupTab(g, "\(g.shortTitle) (\(c))")
                    }
                }
            }
            Toggle("Active only", isOn: $activeOnly).font(.caption).fixedSize()
            TextField("Search 57 sounds…", text: $searchText).textFieldStyle(.roundedBorder).frame(width: 190)
        }
    }

    private func groupTab(_ g: AmbientGroupID?, _ title: String) -> some View {
        let on = selectedGroup == g
        return Button { selectedGroup = g } label: {
            Text(title).font(.caption.weight(on ? .semibold : .regular))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : Color.clear))
        }.buttonStyle(.plain)
    }

    // MARK: 57 Layer Cards Grid
    private var layerGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 10)], spacing: 10) {
            ForEach(visibleLayers) { layer in
                layerCard(layer)
            }
        }
    }

    private func layerCard(_ layer: AmbientLayerSpec) -> some View {
        let lvl = draft.levels[layer.id] ?? 0
        let active = lvl > 0.5
        let tune = draft.tuning[layer.id] ?? AmbientLayerTuning()
        let isMuted = tune.muted
        let isSolo = soloID == layer.id
        let isExpanded = expandedTune.contains(layer.id)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(layer.title).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Button("M") {
                    var t = tune; t.muted.toggle()
                    draft.tuning[layer.id] = t
                }
                .buttonStyle(.bordered).controlSize(.mini)
                .tint(isMuted ? .orange : nil)
                .help("Mute this layer temporarily without losing its volume.")

                Button("S") {
                    soloID = (soloID == layer.id) ? nil : layer.id
                }
                .buttonStyle(.bordered).controlSize(.mini)
                .tint(isSolo ? .accentColor : nil)
                .help("Solo this layer to hear it by itself.")

                Button("Tune") {
                    if isExpanded { expandedTune.remove(layer.id) } else { expandedTune.insert(layer.id) }
                }
                .buttonStyle(.bordered).controlSize(.mini)
                .tint(isExpanded ? .accentColor : nil)
                .help("Fine-tune stereo Pan, Brightness/Distance, and event Activity.")

                Text("\(Int(lvl.rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(active ? Color.accentColor : .secondary)
                    .frame(width: 34, alignment: .trailing)
            }

            Text(layer.desc).font(.caption2).foregroundStyle(.secondary).lineLimit(2).frame(minHeight: 26, alignment: .topLeading)

            Slider(
                value: Binding(
                    get: { draft.levels[layer.id] ?? 0 },
                    set: { v in
                        draft.levels[layer.id] = v > 0.5 ? v : nil
                        draft.presetName = nil
                        if v > 0.5 && !isPlaying { togglePlayback() }
                    }
                ),
                in: 0...100
            ).controlSize(.small)

            HStack {
                Text(badgeText(layer))
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(badgeColor(layer).opacity(0.16)))
                    .foregroundStyle(badgeColor(layer))
                Spacer()
                Text(layer.kind == .scatter ? "3D Poisson" : (layer.dualHead ? "Dual-head xfade" : (layer.kind == .dsp ? "Infinite DSP" : "Random slice")))
                    .font(.caption2).foregroundStyle(.tertiary)
            }

            if isExpanded {
                Divider()
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Pan").font(.caption2).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                        Slider(value: Binding(get: { tune.pan }, set: { v in var t = tune; t.pan = v; draft.tuning[layer.id] = t }), in: -1...1).controlSize(.mini)
                        Text(abs(tune.pan) < 0.05 ? "Center" : (tune.pan < 0 ? "L \(Int(-tune.pan * 100))%" : "R \(Int(tune.pan * 100))%"))
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                    HStack(spacing: 6) {
                        Text("Brightness").font(.caption2).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                        Slider(value: Binding(get: { tune.tone }, set: { v in var t = tune; t.tone = v; draft.tuning[layer.id] = t }), in: 0...100).controlSize(.mini)
                        Text(tune.tone >= 95 ? "Full" : (tune.tone < 35 ? "Muffled" : "\(Int(tune.tone))%"))
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                    if layer.hasActivityControl {
                        HStack(spacing: 6) {
                            Text("Activity").font(.caption2).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                            Slider(value: Binding(get: { tune.density }, set: { v in var t = tune; t.density = v; draft.tuning[layer.id] = t }), in: 0.3...2.2).controlSize(.mini)
                            Text(String(format: "%.1f×", tune.density))
                                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(active ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: active ? 1.5 : 1))
        .opacity(isMuted ? 0.55 : 1.0)
    }

    private func badgeText(_ l: AmbientLayerSpec) -> String {
        switch l.kind {
        case .dsp: return "Infinite DSP"
        case .scatter: return "3D Scatter · \(l.clips.count) CC0"
        case .granular: return "Anti-Loop · \(l.clips.count) CC0"
        }
    }

    private func badgeColor(_ l: AmbientLayerSpec) -> Color {
        switch l.kind {
        case .dsp: return .blue
        case .scatter: return .orange
        case .granular: return .teal
        }
    }

    // MARK: Standalone Audio Export Bar (MP3 / M4A / WAV)
    private var exportAudioBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Label("Save standalone audio", systemImage: "arrow.down.doc.fill")
                    .font(.callout.weight(.semibold))

                Picker("", selection: $exportFormat) {
                    ForEach(AmbientExportFormat.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }.labelsHidden().frame(width: 170)
                    .help("MP3 works everywhere (phones, podcasts, Spotify, YouTube) and exports 100% offline. M4A is compact Apple AAC. WAV is uncompressed lossless.")

                Picker("", selection: $exportSeconds) {
                    Text("30 sec").tag(30)
                    Text("1 min").tag(60)
                    Text("5 min").tag(300)
                    Text("10 min").tag(600)
                    Text("30 min").tag(1800)
                    Text("60 min").tag(3600)
                    Text("Custom…").tag(-1)
                }.labelsHidden().frame(width: 104)
                    .onChange(of: exportSeconds) { _, secs in
                        if secs > 0 && secs <= 60 { exportEnding = .seamlessLoop }
                        else if secs >= 300 || secs == -1 { exportEnding = .fadeOut }
                    }
                    .help("Length of the exported audio file (up to 3 hours).")

                if exportSeconds == -1 {
                    HStack(spacing: 4) {
                        TextField("", value: $customMinutes, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 50)
                        Stepper("", value: $customMinutes, in: 1...180).labelsHidden()
                        Text("min").font(.caption).foregroundStyle(.secondary)
                    }
                }

                Picker("", selection: $exportEnding) {
                    ForEach(AmbientExportEnding.allCases) { e in
                        Text(e.label).tag(e)
                    }
                }.labelsHidden().frame(width: 148)
                    .help("Natural fade-out eases smoothly in and out for listening tracks. Seamless loop blends the ending cleanly back into the opening with zero click.")

                Spacer(minLength: 6)

                if exporting {
                    ProgressView(value: max(0.02, exportProgress))
                        .frame(width: 110)
                    Text("\(Int((exportProgress * 100).rounded()))%")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                    Button("Cancel") { exportCancelFlag.cancel() }
                        .buttonStyle(.bordered).controlSize(.small)
                } else {
                    Button { exportAudioFile() } label: {
                        Label("Export \(exportFormat.shortLabel)…", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!draft.isActive)
                    .help("Exports this soundscape directly to an \(exportFormat.shortLabel) file on your Mac (completely free & offline).")
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color.primary.opacity(0.03))
    }

    // MARK: Footer
    private var footerBar: some View {
        HStack {
            if let statusLine {
                Text(statusLine).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("All 64 bundled nature recordings are verified CC0 / Public Domain (YouTube-safe).").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if standaloneMode {
                Button("Done") {
                    draft.sanitize()
                    if draft.isActive { mix = draft }
                    stopAudio()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                if let onStartLoopingVideo {
                    Button {
                        draft.sanitize()
                        mix = draft
                        stopAudio()
                        dismiss()
                        onStartLoopingVideo(draft)
                    } label: {
                        Label("Use in Looping Video", systemImage: "repeat")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!draft.isActive)
                    .help("Sends this soundscape straight into a new Looping Video (10 min to 12 hours, with scenes — no music file needed).")
                }
            } else {
                Button("Cancel") {
                    stopAudio()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                Button("Use This Soundscape") {
                    draft.sanitize()
                    mix = draft
                    stopAudio()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.regularMaterial)
    }

    // MARK: Actions
    private func applyPreset(_ p: AmbientPreset) {
        let keepMusicVol = draft.musicVolume
        let keepAntiLoop = draft.smartAntiLoop
        let keepBreathing = draft.organicBreathing
        draft = AmbientMix.fromPreset(p)
        draft.musicVolume = keepMusicVol
        draft.smartAntiLoop = keepAntiLoop
        draft.organicBreathing = keepBreathing
        soloID = nil
        statusLine = "Loaded preset: \(p.name)"
        if !isPlaying { togglePlayback() }
    }

    private func saveCurrentPreset() {
        guard draft.isActive else { return }
        let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = name.isEmpty ? "Custom Mix #\(customPresets.count + 1)" : name
        let p = AmbientPreset(
            id: "custom_\(Int(Date().timeIntervalSince1970))",
            category: .custom,
            name: label,
            values: draft.levels,
            tuning: draft.tuning,
            droneKey: draft.droneKey,
            binauralHz: draft.binauralHz,
            isCustom: true
        )
        customPresets.append(p)
        AmbientCustomPresets.save(customPresets)
        draft.presetName = label
        saveName = ""
        presetCategory = .custom
        statusLine = "Saved “\(label)” to My Saved presets."
    }

    private func togglePlayback() {
        if isPlaying {
            stopAudio()
        } else {
            if !draft.isActive, let first = AmbientCatalog.presets.first {
                applyPreset(first)
                return
            }
            do {
                if player == nil { player = AmbientLivePlayer(mix: draft) }
                player?.update(mix: draft, soloID: soloID)
                try player?.start()
                isPlaying = true
                meterTimer?.invalidate()
                meterTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                    Task { @MainActor in liveLevel = player?.currentLevel ?? 0 }
                }
            } catch {
                statusLine = "Could not start live audio: \(error.localizedDescription)"
            }
        }
    }

    private func stopAudio() {
        meterTimer?.invalidate(); meterTimer = nil
        player?.stop()
        isPlaying = false; liveLevel = 0
    }

    private func exportAudioFile() {
        let secs = effectiveExportSeconds
        let fmt = exportFormat
        let end = exportEnding
        let panel = NSSavePanel()
        switch fmt {
        case .mp3: panel.allowedContentTypes = [.mp3]
        case .m4a: panel.allowedContentTypes = [.mpeg4Audio]
        case .wav: panel.allowedContentTypes = [.wav]
        }
        let rawSlug = (draft.presetName ?? "ambient-soundscape")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = rawSlug.isEmpty ? "ambient-soundscape" : rawSlug
        let lenTag = secs >= 60 && secs % 60 == 0 ? "\(secs / 60)min" : "\(secs)s"
        panel.nameFieldStringValue = "\(slug)-\(lenTag).\(fmt.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var snap = draft
        snap.sanitize()
        let cancelBox = exportCancelFlag
        cancelBox.reset()
        exporting = true
        exportProgress = 0
        statusLine = "Exporting \(lenTag) \(fmt.shortLabel) (\(end.label.lowercased()))…"
        Task.detached(priority: .userInitiated) {
            do {
                try AmbientRenderer.exportAudio(
                    mix: snap,
                    seconds: secs,
                    format: fmt,
                    ending: end,
                    bitrateKbps: 256,
                    to: url,
                    shouldCancel: { cancelBox.isCancelled },
                    progress: { p in
                        Task { @MainActor in exportProgress = p }
                    }
                )
                await MainActor.run {
                    exporting = false
                    exportProgress = 1.0
                    statusLine = "Saved \(url.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            } catch is CancellationError {
                await MainActor.run {
                    exporting = false
                    exportProgress = 0
                    statusLine = "Export cancelled."
                }
            } catch {
                await MainActor.run {
                    exporting = false
                    exportProgress = 0
                    statusLine = "Export failed: \(error.localizedDescription)"
                }
            }
        }
    }
}
