// Looping long music video: its own screen. One column of four steps (song, picture, loop clip, long video) that reads top to bottom
// in a small window and spreads out in full screen.
import SwiftUI
import AVKit
import UniformTypeIdentifiers
import MVCore

/// Plays a short file over and over without a gap (the loop preview).
struct LoopingPlayer: NSViewRepresentable {
    let url: URL
    final class Box { var player: AVQueuePlayer?; var looper: AVPlayerLooper? }
    func makeCoordinator() -> Box { Box() }
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView(); v.controlsStyle = .none; v.videoGravity = .resizeAspect
        load(url, into: v, box: context.coordinator); return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) {
        if (context.coordinator.player?.currentItem?.asset as? AVURLAsset)?.url != url { load(url, into: v, box: context.coordinator) }
    }
    private func load(_ u: URL, into v: AVPlayerView, box: Box) {
        let item = AVPlayerItem(url: u), q = AVQueuePlayer()
        box.looper = AVPlayerLooper(player: q, templateItem: item); box.player = q
        q.isMuted = true; v.player = q; q.play()
    }
}

struct LoopView: View {
    /// The original design shows all four cards on one screen; the New Design shows them one stage at a time.
    enum Part { case all, music, scenes, shorts, export, look, sceneIdea, sceneClip, sceneVersions }
    var part: Part = .all
    @State private var confirmRemoveVersion: String?
    @EnvironmentObject var model: AppModel
    @State private var ideas: [String] = []
    @State private var ideasBusy = false
    @State private var confirmClip = false
    @State private var confirmFlight = false
    @State private var customHours = 2.0
    @State private var pictureTargeted = false
    @State private var clipTargeted = false
    @State private var showTrim = false
    @State private var moveStyle = 0                // the scene's clip: 0 a moving loop (TBC Mischief 2), 1 slow pan and zoom (Ken Burns), 2 a still picture
    @State private var showSubject = false
    @State private var confirmAddScene = false
    @State private var showLyria = false

    var p: LoopProject { model.loopProject ?? LoopProject() }
    func bind<T>(_ k: WritableKeyPath<LoopProject, T>) -> Binding<T> { Binding(get: { p[keyPath: k] }, set: { v in model.editLoop { $0[keyPath: k] = v } }) }
    var working: Bool { model.loopJob != nil }

    var body: some View {
        VStack(spacing: 0) {
            if part == .all { topBar; Divider() }
            if let id = model.loopClipForSong, let t = p.tracks.first(where: { $0.id == id }) {
                HStack(spacing: 10) {
                    Image(systemName: "link").foregroundStyle(.tint)
                    Text("Making a clip for “\(t.title)”. Draw or choose its picture, then make its clip: the new clip is tied to this song.").font(.callout.weight(.semibold))
                    Spacer()
                    Button("Cancel") { model.loopClipForSong = nil }
                }.padding(.horizontal, 20).padding(.vertical, 8).background(Color.accentColor.opacity(0.12))
                Divider()
            }
            ScrollViewReader { scroller in
            ScrollView {
                if part == .look { lookPanel.padding(28).frame(maxWidth: .infinity, alignment: .leading) }
                else if part == .sceneIdea { pictureCard.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading) }
                else if part == .sceneVersions {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Every picture made or added, oldest first. Click one to base the clip on it again (free).").font(Classical.body(12)).foregroundStyle(Classical.neutral700)
                        if p.pictures.isEmpty { Text("No pictures yet.").font(Classical.body(12)).foregroundStyle(Classical.neutral600) }
                        else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) { ForEach(p.pictures, id: \.self) { f in pictureVersion(f) } } }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                else if part == .sceneClip { clipCard.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading) }
                else if part == .scenes {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 28) { pictureCard.id("pictureStep").frame(maxWidth: .infinity); VHairline(); clipCard.frame(maxWidth: .infinity) }.frame(maxWidth: 1400).padding(24).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 18) { pictureCard.id("pictureStep"); clipCard }.frame(maxWidth: 980).padding(24).frame(maxWidth: .infinity)
                    }
                }
                else if part != .all {
                    VStack(alignment: .leading, spacing: 18) {
                        if part == .music { songCard }
                        if part == .export || part == .shorts { longVideoCard }
                    }.frame(maxWidth: 980).padding(24).frame(maxWidth: .infinity)
                } else {
                ViewThatFits(in: .horizontal) {
                    // full screen: song and picture on the left, the loop and the long video on the right
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 18) { songCard; pictureCard.id("pictureStep") }.frame(width: 760)
                        VStack(alignment: .leading, spacing: 18) { clipCard; longVideoCard }.frame(width: 760)
                    }
                    VStack(alignment: .leading, spacing: 18) { songCard; pictureCard.id("pictureStep"); clipCard; longVideoCard }.frame(maxWidth: 980)
                }
                .padding(24).frame(maxWidth: .infinity)
                }
            }
            .onChange(of: model.loopClipForSong) { _, v in if v != nil { withAnimation { scroller.scrollTo("pictureStep", anchor: .top) } } }
            }
        }
        .onChange(of: p.clips) { old, new in
            // the new clip made for a song is tied to it
            guard let id = model.loopClipForSong, let made = new.last(where: { !old.contains($0) }) else { return }
            model.editLoop { q in if let k = q.tracks.firstIndex(where: { $0.id == id }) { q.tracks[k].clip = made }; q.sceneChange = .songs }
            model.loopClipForSong = nil
        }
        .task { model.refreshVideoPrice() }
        .onChange(of: model.loopAutoFinished) { _, v in if v { model.loopAutoFinished = false; model.loopPreview(.start) } }
        .alert("Notice", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) { Button("OK", role: .cancel) {} } message: { Text(model.notice ?? "") }
        .sheet(isPresented: $model.showOpenRouterKeySheet) { OpenRouterKeySheet().environmentObject(model) }
        .sheet(isPresented: $showSubject) { FindPictureSheet(set: { model.loopSetReference($0) }) }
        .sheet(isPresented: $showLyria) {
            let ref = p.tracks.first.flatMap { t in model.loopDir?.appendingPathComponent(t.file) }
            LyriaSheet(referenceAudioURL: ref, folder: model.loopDir, onSave: { url, name in
                model.loopApplyReplacementAudio(from: url, displayName: "\(name).mp3")
            }, actionLabel: "Use as Export Audio")
            .environmentObject(model)
        }
        .sheet(isPresented: Binding(get: { model.loopSample != nil }, set: { if !$0 { model.loopSample = nil } })) {
            let portrait = model.loopSample?.lastPathComponent == "short-preview.mp4"
            VStack(spacing: 12) {
                HStack {
                    Text("Preview").font(.headline); Spacer()
                    if let u = model.loopSample {
                        Button { let t = p.title; model.loopSample = nil; FullScreenPlayer.show(u, title: "Preview – \(t)", loop: false, muted: false) } label: { Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") }
                            .help("Watch this preview full screen, with sound, and zoom in on any part (Esc closes).")
                    }
                    Button("Done") { model.loopSample = nil }.keyboardShortcut(.defaultAction)
                }
                if let u = model.loopSample { ClipPlayer(url: u, autoplay: true, aspect: portrait ? 9.0 / 16 : 16.0 / 9).frame(width: portrait ? 320 : 640, height: portrait ? 568 : 360) }
                Text(portrait ? "Your portrait Short with the chosen text and framing, with sound." : "A short part of the long video, exactly as it will be, with sound.").font(.callout).foregroundStyle(.secondary)
            }.padding(20).frame(minWidth: portrait ? 360 : 680, idealWidth: portrait ? 420 : 900)
        }
    }

    var topBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "repeat.circle.fill").font(.system(size: 26)).foregroundStyle(.linearGradient(colors: [.teal, .blue, .purple], startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 1) {
                Text("Looping long music video").font(.headline)
                Text(p.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 8) {
                    Button { model.loopDirectorPlan() } label: { Label("Plan with the director…", systemImage: "person.crop.rectangle.stack") }
                        .disabled(working)
                        .help("The director suggests the scenes, then you see and change its choices (brightness, style, weather, time of day, quality, the picture to base it on, how many scenes) and can change or remove each scene. Nothing is drawn until you approve.")
                    Button { model.loopAutoAsk() } label: { Label("Make it all automatically (≈ \(OpenRouter.formatUSD(model.loopAutoPrice)))", systemImage: "wand.and.stars") }
                        .buttonStyle(.borderedProminent).disabled(working)
                        .help("One click, no questions: a director makes up \(model.loopAutoScenes) scene\(model.loopAutoScenes == 1 ? "" : "s") and the style (and finds a reference photo if it helps), then the app draws the pictures, makes the loop clips and opens a preview.")
                }
                Text("“Plan with the director”: the director suggests the scenes first; you read and change each scene and the choices, and nothing is drawn until you approve.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("“Make it all automatically”: one click. The director makes up the scenes, draws the pictures and makes the clips, with no questions.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("You can also write your own idea for each scene in the Scenes list (every scene has its own idea, picture and clip), make them one at a time, and remove any picture you do not like under Versions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 520, alignment: .trailing)
            .fixedSize(horizontal: false, vertical: true)
            Text("Spent: \(OpenRouter.formatUSD(p.imagesUSD + p.videoUSD))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .help("Picture \(OpenRouter.formatUSD(p.imagesUSD)) and loop clip \(OpenRouter.formatUSD(p.videoUSD)) for this looping video (the cost OpenRouter reported).")
            Button { if let d = model.loopDir { NSWorkspace.shared.activateFileViewerSelecting([d]) } } label: { Label("Show folder", systemImage: "folder") }.labelStyle(.iconOnly)
                .help("Opens this looping video's folder in Finder: the song, pictures, clips and previews.")
            Button { model.showProjects = true } label: { Label("Projects", systemImage: "square.grid.2x2") }.labelStyle(.iconOnly).help("All your projects (Command-O).")
            HelpButton(screen: "Looping long music video")
            Button { model.closeLoop() } label: { Label("Close", systemImage: "xmark.circle") }
                .help("Closes this looping video and returns to the start. Everything is saved; open it again from “Projects” (Command-O).")
        }
        .padding(.horizontal, 20).padding(.vertical, 8).background(.regularMaterial)
    }

    func card<C: View>(_ n: Int, _ title: String, _ subtitle: String, @ViewBuilder _ content: () -> C) -> some View {
        if part != .all { return AnyView(classicalCard(title, subtitle, content)) }
        return AnyView(oldCard(n, title, subtitle, content))
    }
    /// The New Design's card: a Cormorant title over a hairline, no filled number or panel.
    func classicalCard<C: View>(_ title: String, _ subtitle: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Classical.heading(26))
                Text(subtitle).font(Classical.body(12)).foregroundStyle(Classical.neutral700).fixedSize(horizontal: false, vertical: true)
            }
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func oldCard<C: View>(_ n: Int, _ title: String, _ subtitle: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(n)").font(.headline.monospacedDigit()).foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(Color.accentColor))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold())
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }

    // MARK: 1 song
    var songCard: some View {
        card(1, "The music", p.tracks.count > 1 ? "\(p.tracks.count) songs, in this order (drag to reorder; click a name to rename it). The video plays them until it reaches the length you choose. “Repeat” plays a song several times, or for a set time, before the next."
                                                 : "One song, or add more for a playlist (up to 100). Click the name to rename it; “Repeat” plays it several times, or for a set time, before the playlist goes on.") {
            VStack(alignment: .leading, spacing: 10) {
                trackList
                HStack(spacing: 8) {
                    Button { model.loopAddSongs() } label: { Label("Add songs…", systemImage: "plus") }.disabled(working || p.tracks.count >= LoopVideo.maxTracks)
                        .help("Add one or more songs (MP3, WAV, M4A…). You can also drag files onto the list. Or leave it empty and use only an Ambient Soundscape.")
                    Spacer()
                    Text(p.tracks.isEmpty ? "No songs (ambient soundscape / silent)" : "\(p.tracks.count) song\(p.tracks.count == 1 ? "" : "s") · \(timeString(p.tracks.reduce(0) { $0 + $1.seconds }))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                AmbientSoundscapeRow(
                    mix: Binding(get: { p.ambient ?? AmbientMix() }, set: { newMix in
                        var clean = newMix; clean.sanitize()
                        model.editLoop { $0.ambient = clean.isActive ? clean : nil }
                    }),
                    hasSongs: !p.tracks.isEmpty,
                    label: p.tracks.isEmpty ? "Ambient soundscape" : "Ambient soundscape (blended under songs)"
                )
                TextField("About the music (optional), e.g. Gentle acoustic guitar for rainy afternoons of reading", text: bind(\.about), axis: .vertical)
                    .lineLimit(1...3).textFieldStyle(.roundedBorder)
                    .help("Your own words about the music: its mood, style and what it is for. “Suggest scenes” and the YouTube description follow them.")
                Divider()
                transitionControls
                Divider()
                cardControls
                titleField
                if part == .music { Divider(); lengthBlock }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in let a = urls.filter { ["mp3", "wav", "m4a", "aac", "aif", "aiff", "flac", "caf"].contains($0.pathExtension.lowercased()) }; guard !a.isEmpty else { return false }; model.loopAddSongs(a); return true }
    }

    var trackRows: some View {
        List {
            ForEach(Array(p.tracks.enumerated()), id: \.element.id) { i, t in
                TrackRow(index: i, track: t, project: p, working: working)
            }
            // each song keeps its clip when the order changes
            .onMove { from, to in model.editLoop { LoopVideo.pinSongClips(&$0); $0.tracks.move(fromOffsets: from, toOffset: to) } }
        }
    }
    @ViewBuilder var trackList: some View {
        let h = min(420, CGFloat(max(1, p.tracks.count)) * (p.tracks.count > 1 || (p.sceneChange == .songs && !p.clips.isEmpty) ? 54 : 34) + 12)
        if part == .all { trackRows.listStyle(.bordered(alternatesRowBackgrounds: true)).frame(height: h) }
        else { trackRows.listStyle(.plain).scrollContentBackground(.hidden).frame(height: h).overlay(Rectangle().stroke(Classical.divider, lineWidth: 1)) }
    }

    var transitionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Between songs").font(.callout.weight(.semibold))
                Picker("", selection: Binding(get: { p.effectiveTransition }, set: { v in model.editLoop { $0.transition = v } })) {
                    ForEach(LoopTransition.allCases, id: \.self) { Text($0.name).tag($0) }
                }.labelsHidden().fixedSize()
                    .help("Back to back (the usual for several songs): every song plays in full, untouched, and the next one starts the moment it ends — you hear all of every song. Seamless: a 3-second blend (the usual for one song, so its end flows into its start). Crossfade: the end of one song blends into the start of the next over the seconds you choose. Album gaps: a pause after every song.")
                if p.effectiveTransition == .crossfade {
                    Slider(value: Binding(get: { p.crossfade }, set: { v in model.editLoop { $0.crossfade = v } }), in: 2...12, step: 0.5).frame(maxWidth: 200)
                    Text(String(format: "%.1f s", p.crossfade)).font(.caption.monospacedDigit())
                }
                if p.effectiveTransition == .albumGaps {
                    Slider(value: Binding(get: { p.gap }, set: { v in model.editLoop { $0.gap = v } }), in: 0.5...5, step: 0.5).frame(maxWidth: 200)
                    Text(String(format: "%.1f s", p.gap)).font(.caption.monospacedDigit())
                }
                if p.transition == nil { Text("(the usual for \(p.tracks.count > 1 ? "several songs" : "one song"))").font(.caption).foregroundStyle(.secondary) }
            }
            if p.tracks.count > 1 {
                HStack(spacing: 16) {
                    Toggle("Even out the volume between songs", isOn: Binding(get: { p.effectiveEvenVolume }, set: { v in model.editLoop { $0.evenVolume = v } })).toggleStyle(.checkbox)
                        .help("Each song is measured and raised or lowered as a whole to the same loudness (YouTube's reference level); the music inside is not changed. A safety limiter stops a raised song from clipping.")
                    if !p.playOnce {
                        Toggle("Shuffle each time the playlist repeats", isOn: bind(\.shuffle)).toggleStyle(.checkbox)
                            .help("The first time through plays in your order; every time after that is shuffled (never the same song twice in a row).")
                    }
                }
            }
        }
    }

    var cardControls: some View {
        HStack(spacing: 10) {
            Text("Title cards").font(.callout.weight(.semibold))
            Picker("", selection: bind(\.cards)) {
                ForEach(LoopCards.allCases, id: \.self) { c in Text(c == .everySong && p.tracks.count == 1 ? "Song too" : c.name).tag(c) }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
                .help("None: just the scene. Only at the beginning: the video's title fades into the scene. Every song: the video's title, then each song's name as it starts (the first one after the title has faded). Cards are drawn on top; the loop underneath never changes.")
            if p.cards != .none {
                TextField(p.title.isEmpty ? "Video title" : p.title, text: bind(\.screenTitle)).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                    .help("The title on the opening card. Empty = the video's name.")
            }
        }
    }
    var titleField: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Name of this video").font(.callout.weight(.semibold))
            TextField("e.g. Rainy Library", text: bind(\.title)).textFieldStyle(.roundedBorder).help("Names the files, the YouTube title and the opening card (unless you type another title for the card).")
        }
    }
    var screenTitleField: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Title on the opening screen").font(.callout.weight(.semibold))
            TextField(p.title.isEmpty ? "The song title" : p.title, text: bind(\.screenTitle)).textFieldStyle(.roundedBorder)
                .help("Shown large at the very start of the video, then it fades into the loop. Leave it empty to use the song title.")
        }
    }

    // MARK: 2 picture
    var pictureCard: some View {
        card(2, "The picture", "The loop clip starts from this picture. Use your own, or describe a scene and let the app draw it.") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Scene").font(.callout.weight(.semibold))
                    Spacer()
                    Menu {
                        if ideas.isEmpty { Text(ideasBusy ? "Thinking of scenes…" : "Press “Suggest scenes” first") }
                        ForEach(ideas, id: \.self) { i in Button(i) { model.editLoop { $0.scene = i } } }
                    } label: { Label("Ideas (\(ideas.count))", systemImage: "list.bullet") }.fixedSize().disabled(ideas.isEmpty)
                    Button { suggest() } label: { Label(ideasBusy ? "Thinking…" : "Suggest scenes", systemImage: "lightbulb") }.disabled(ideasBusy)
                        .help("The app suggests 10 calm scenes that loop well (written on this Mac, free).")
                }
                TextEditor(text: bind(\.scene)).font(.callout).frame(minHeight: 54, maxHeight: 90).scrollContentBackground(.hidden).padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.background.opacity(0.7))).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                HStack(spacing: 8) {
                    Text("Look").font(.callout.weight(.semibold))
                    TextField("optional, e.g. soft watercolor", text: bind(\.style)).textFieldStyle(.roundedBorder)
                    Menu("Styles") { ForEach(StylePreset.all) { s in Button(s.name) { model.editLoop { $0.style = s.prompt } } } }.fixedSize()
                }
                referenceRows
                Toggle("Cloudless sky (loops most cleanly)", isOn: bind(\.clearSky)).font(.callout)
                    .help("New pictures are drawn with a clear, cloudless sky. Clouds that move can't come back to where they started, so a clear sky gives the cleanest loop. Clouds still work: they just blend slowly at the join.")
                Toggle("Keep the clouds still", isOn: bind(\.stillClouds)).font(.callout)
                    .help("The clip's instructions say the clouds and the sky stay completely still and frozen: no billowing, no drifting, no sliding. Use it when the clouds move too much for a clean loop. It works with Cloudless sky: that keeps clouds out of new pictures, this keeps the clouds in the clip from moving.")
                if let pic = p.picture, p.subjectClose[pic] != nil {
                    Label("This picture looks a lot like your subject photo (a similar pose or angle). To be safe, draw another.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                pictureWell
                if let pic = p.picture, let check = p.checks[pic], check.count == 2 {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("The picture check found: \(check[0])").font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button { model.loopFixPicture() } label: { Label("Fix it (≈ \(OpenRouter.formatUSD(model.perImageCostUSD)))", systemImage: "wand.and.rays") }
                            .buttonStyle(.borderedProminent).tint(.orange).disabled(working)
                            .help("Redraws this picture changing only that (\(check[1])), keeping everything else. The picture you have now stays in the list below.")
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
                }
                HStack(spacing: 8) {
                    Button { model.loopMakePicture() } label: { Label(p.picture == nil ? "Draw the picture from the scene (≈ \(OpenRouter.formatUSD(model.perImageCostUSD)))" : "Draw another picture (≈ \(OpenRouter.formatUSD(model.perImageCostUSD)))", systemImage: "sparkles") }
                        .buttonStyle(.borderedProminent).disabled(working || p.scene.trimmingCharacters(in: .whitespaces).isEmpty)
                        .help("Draws a widescreen picture of the scene above with the picture maker (a few cents).")
                    Button { model.loopChoosePicture() } label: { Label("Use my own picture as it is…", systemImage: "photo") }.disabled(working)
                        .help("Uses a picture from your Mac exactly as it is (or drag it onto the box). The loop clip starts from it.")
                }
                if p.picture != nil { nextSceneButton }
                if p.pictures.count > 1 { thumbs(p.pictures, selected: p.picture) { n in model.loopSelectPicture(n) } }
                if p.picture != nil {
                    HStack {
                        Text("What moves").font(.callout.weight(.semibold))
                        Spacer()
                        Button { model.loopDescribeMotion(force: true) } label: { Label("Describe it from the picture", systemImage: "eye") }.disabled(working || !model.hasOpenRouterKey)
                            .help("Looks at the picture and lists what should move in the clip (a fraction of a cent). Done automatically for every new picture.")
                    }
                    TextField("e.g. waves rolling onto the beach, foam washing up the sand, clouds drifting very slowly", text: bind(\.motion), axis: .vertical)
                        .lineLimit(2...4).textFieldStyle(.roundedBorder)
                        .help("Goes into the clip's instructions word for word. Anything else that would naturally move moves gently too; clouds and the sky move very slowly so the loop's seam stays invisible (Keep the clouds still freezes them instead).")
                }
            }
        }
    }
    var pictureWell: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(pictureTargeted ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.05))
            if let u = model.loopFile(p.picture) {
                Thumb(file: u).clipShape(RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle()).onTapGesture { FullScreenPlayer.showImage(u, title: "Picture") }
                    .help("Click to see the picture full screen and zoom in.")
                HStack(spacing: 8) {
                    if let pic = p.picture, p.enlarged.contains(pic) {
                        Text("Enlarged on this Mac").font(.caption).padding(6).background(.black.opacity(0.65)).foregroundStyle(.white)
                    }
                    if let pic = p.picture, p.enhanced.contains(pic) {
                        Label("Highest quality", systemImage: "sparkles").font(.callout.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.65))).foregroundStyle(.green)
                            .help("This picture was redrawn at the highest quality. The earlier version is in the list below.")
                    } else {
                        Button { model.loopHighestQuality() } label: {
                            Label("Make highest quality", systemImage: "sparkles").font(.callout.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(Color.black.opacity(0.65))).foregroundStyle(.white)
                        }.buttonStyle(.plain).disabled(working)
                        .help("Redraws this same picture at the picture maker's very highest level (about \(OpenRouter.formatUSD(PictureQuality.enhanceEstimate)), under a minute): finer detail, crisper edges and sharper textures, keeping the composition and colours. On supported Macs, the app also tries free on-device enlargement. The picture you have now stays in the list below.")
                    }
                    Button { FullScreenPlayer.showImage(u, title: "Picture") } label: {
                        Label("View larger", systemImage: "plus.magnifyingglass").font(.callout.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.65))).foregroundStyle(.white)
                    }.buttonStyle(.plain)
                }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            else {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("Drag your own picture here, or draw one from the scene").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(16.0 / 9, contentMode: .fit).frame(maxWidth: 560)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: p.picture == nil ? [6, 5] : [])).foregroundStyle(.secondary.opacity(0.5)))
        .dropDestination(for: URL.self) { urls, _ in guard let u = urls.first else { return false }; model.loopUsePicture(u); return true } isTargeted: { pictureTargeted = $0 }
    }

    // MARK: 3 clip
    var clipCard: some View {
        card(3, "The loop clip", "A short clip made by TBC Mischief 2 from the picture: a still frame with gentle, repeating motion. Its first and last frames match, so it loops without a seam.") {
            VStack(alignment: .leading, spacing: 10) {
                choice("Movement", selection: $moveStyle) {
                    Text("Moving loop").tag(0); Text("Camera move").tag(1); Text("Still").tag(2)
                }.disabled(working)
                    .help("How this scene moves. Every scene can move in its own way, so one video can mix them. A moving loop is made by TBC Mischief 2 (it costs a little). A camera move on the picture (the Ken Burns effect: a slow pan, zoom, drift or 3D float) and a still picture are free, made on this Mac in seconds.")
                Text(moveStyle == 0 ? "A moving loop: gentle repeating motion (water, light, weather) made from the picture. You see the price first."
                     : moveStyle == 1 ? "Camera move (Ken Burns): the camera glides across your picture, and you watch it live below. It repeats without a seam. Free, made on this Mac."
                     : "Still: the picture stays perfectly still. Free and instant.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if moveStyle == 1, let pic = p.picture { CameraDirectorView(picture: pic).id(pic) }
                if moveStyle == 0 {
                choice("Clip length", selection: Binding(get: { OpenRouterVideo.clipSeconds(forSectionSeconds: Double(p.clipLength ?? 15)) }, set: { length in model.editLoop { $0.clipLength = length } })) {
                    ForEach(OpenRouterVideo.supportedDurations, id: \.self) { Text("\($0) seconds (≈ \(OpenRouter.formatUSD(Double($0) * model.videoPricePerSecond)))").tag($0) }
                }.disabled(working)
                    .help("Choose how much motion to loop. You pay for the whole clip. Clips are made at 768p; the long video is 1080p or 4K.")
                Text(ClipOptions.durationExplanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                SharpenClipsRow(isOn: bind(\.sharpenClips), disabled: working)
                FlightControls(on: bind(\.allowTravel), words: bind(\.flyTo), mover: moverBinding, effects: bind(\.effects), busy: working)
                if p.allowTravel {
                    Picker("What should the \(Flight.noun(p.mover)) do?", selection: bind(\.flightStays)) {
                        Text("Go once and stay there").tag(true)
                        Text("Go there and back, again and again").tag(false)
                    }.pickerStyle(.radioGroup).disabled(working)
                    Text(p.flightStays
                         ? "Two steps. First the trip (≈ \(OpenRouter.formatUSD(model.loopFlightPrice))). You watch it, and only if you like it the app makes a calm clip of the \(Flight.noun(p.mover)) resting at the new spot (≈ \(OpenRouter.formatUSD(model.loopRestPrice))). Together ≈ \(OpenRouter.formatUSD(model.loopFlightPrice + model.loopRestPrice)). The \(Flight.noun(p.mover)) goes once, then rests for the rest of the video."
                         : "This clip is at least 10 seconds: there, a short rest, and back (≈ \(OpenRouter.formatUSD(model.loopClipPrice))). Watch each one; the video maker can still get it wrong.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if p.flightDraft == nil, LoopVideo.clipIsOutOfDate(p) {
                    Label("The clip you have was made with different movement settings. Make a new one to see the change.", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if let f = p.flightDraft { flightQuestion(f) }
                ClipFirstFrameView(file: model.loopFile(p.picture), isLoop: true)
                }
                HStack(alignment: .top, spacing: 14) {
                    if part != .sceneClip { clipWell }      // the New Design's Scenes stage shows the loop on its canvas
                    VStack(alignment: .leading, spacing: 8) {
                        if moveStyle == 0 {
if p.allowTravel && p.flightStays {
    if p.flightDraft == nil {
        Button { confirmFlight = true } label: { Label("Make the \(Flight.noun(p.mover)) go (step 1 of 2, ≈ \(OpenRouter.formatUSD(model.loopFlightPrice)))", systemImage: "arrow.right.circle") }
            .buttonStyle(.borderedProminent).disabled(working || p.picture == nil)
    }
} else {
Button {
    if p.allowTravel { confirmClip = true }
    else { model.checkClipsThen([ClipRisk.Item(label: "This scene", idea: p.scene, motion: p.motion)], kind: .loop) { confirmClip = true } }
} label: { Label(p.clip == nil ? "Make the loop clip (≈ \(OpenRouter.formatUSD(model.loopClipPrice)))" : "Make another clip (≈ \(OpenRouter.formatUSD(model.loopClipPrice)))", systemImage: "film") }
                            .buttonStyle(.borderedProminent).disabled(working || p.picture == nil)
                            .help(p.picture == nil ? "Add or draw the picture first." : "Makes the chosen length from the picture. You see the price first.")
}
}
if moveStyle == 1 {
Button { model.loopUseKenBurns() } label: { Label("Make the camera move clip (free)", systemImage: "camera.viewfinder") }.buttonStyle(.borderedProminent).disabled(working || p.picture == nil)
                            .help("Makes the clip you see in the live preview, on this Mac: free, and about as long as the move itself (a minute or so for a long one). It loops without a seam (no paid video order).")
}
if moveStyle == 2 {
Button { model.loopUseStill() } label: { Label("Use the picture as a still (free)", systemImage: "photo") }.buttonStyle(.borderedProminent).disabled(working || p.picture == nil)
                            .help("The whole video shows this picture, perfectly still, with the music (an album, for example). It is free and instant: nothing is drawn or waited for, and title cards, Shorts and the YouTube files all work as usual.")
}
Button { model.loopChooseClip() } label: { Label("Use my own video clip…", systemImage: "film.stack") }.disabled(working)
                            .help("Loop a video from your Mac instead (or drag it onto the box). A still camera works best.")
                        if p.clip != nil {
                            Text("This is exactly how it repeats in the long video (shown without sound). Click it to watch full screen and zoom in.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let w = p.clipWarning {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                if let c = p.clip {
                    HStack(spacing: 8) {
                        if let s = p.loopScores[c], s < 90 {
                            Label("Loop: " + LoopVideo.loopQuality(s) + slowNote(p.loopDrift[c]), systemImage: s <= 3 ? "checkmark.seal" : "exclamationmark.triangle").font(.callout)
                                .foregroundStyle(s <= 3 ? Color.green : (s <= 5 ? Color.secondary : Color.orange)).fixedSize(horizontal: false, vertical: true)
                                .help("The app chose the stretch of the clip whose end matches its start most closely (in picture and motion), so the dissolve from the end back to the start joins two nearly identical moments. Parts that move one way and so can never match (like clouds sliding across) dissolve slowly over several seconds instead, and any slow change of brightness or colour is spread over the whole loop.")
                        }
                        Spacer()
                        Button { model.loopFindBestLoop() } label: { Label("Find the best loop", systemImage: "wand.and.stars") }.disabled(working)
                            .help("Searches the clip for the start and end that match most closely and moves the markers there (it is done automatically for every new clip).")
                    }
                }
                if let c = p.clip, let u = model.loopFile(c), moveStyle == 0 {
                    GhostPanel(p: p, clip: c, fileURL: u, working: working).id(c)
                }
                if let c = p.clip, let u = model.loopFile(c) {
                    let sourceLength = CMTimeGetSeconds(AVURLAsset(url: u).duration)
                    let times = LoopVideo.loopTimes(p.trim, length: sourceLength.isFinite ? sourceLength : 15)
                    Text(String(format: "Repeats every %.2f seconds after blending.", times.1)).font(.callout).foregroundStyle(.secondary)
                    DisclosureGroup(isExpanded: $showTrim) {
                        VideoTrimView(fileURL: u, length: nil, start: p.trim.start, end: p.trim.end, heading: "The part that loops",
                                      subheading: "Only the part between the green and red markers repeats. Leave out anything you don't want (a jump, a flip, a moment that looks odd).") { s, e in model.loopSetTrim(start: s, end: e) }
                            .id(c).padding(.top, 6)
                    } label: { Label("Choose the part that loops", systemImage: "scissors").font(.callout.weight(.semibold)) }
                        .onAppear { if p.clipWarning != nil { showTrim = true } }
                }
                if let dir = model.loopDir, !LoopVideo.pendingLoopJobs(dir).isEmpty {
                    HStack {
                        Label("A paid clip is waiting to be collected.", systemImage: "clock")
                        Button("Recover paid clip") { model.recoverLoopClip() }.disabled(working || model.recoveringLoop)
                    }.font(.callout).help("Checks the existing paid job without placing another order.")
                }
                if !p.clips.isEmpty { clipStrip }
            }
        }
        .onAppear { syncMoveStyle() }
        .onChange(of: p.clip) { _, _ in syncMoveStyle() }
        .confirmationDialog("Make the \(Flight.noun(p.mover)) go?", isPresented: $confirmFlight, titleVisibility: .visible) {
            Button("Make step 1 (≈ \(OpenRouter.formatUSD(model.loopFlightPrice)))") { model.loopMakeFlight() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is step 1 of 2. It costs about \(OpenRouter.formatUSD(model.loopFlightPrice)). If you like it, the resting clip costs about \(OpenRouter.formatUSD(model.loopRestPrice)) more (about \(OpenRouter.formatUSD(model.loopFlightPrice + model.loopRestPrice)) in all). It takes a few minutes; you can keep working.")
        }
        .confirmationDialog("Make the loop clip?", isPresented: $confirmClip, titleVisibility: .visible) {
            Button("Make it (≈ \(OpenRouter.formatUSD(model.loopClipPrice)))") { model.loopMakeClip() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(loopClipConfirmation)
        }
    }
    /// Choosing an animal that goes on the ground selects "go once and stay there"; choosing a flyer again goes back to there and back.
    var moverBinding: Binding<String> {
        Binding(get: { model.loopProject?.mover ?? "" }, set: { v in
            model.editLoop { q in
                let was = Flight.isWalker(q.mover)
                q.mover = v
                if Flight.isWalker(v) != was { q.flightStays = !was }
            }
        })
    }

    /// Step 2 of "Go once and stay there": watch the trip, then decide.
    func flightQuestion(_ f: FlightDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Flight.noun(f.mover).lowercased() == "bird" ? "Did the bird land where you wanted?" : "Did the \(Flight.noun(f.mover)) end up where you wanted?").font(.headline)
            if Flight.noun(f.mover) != Flight.noun(p.mover) || f.words != p.flyTo || Set(f.effects ?? []) != Set(p.effects) {
                Label("You changed the movement settings after this clip was made. Press “No, try step 1 again” to use the new ones.", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let u = model.loopFile(f.file) {
                LoopingPlayer(url: u).aspectRatio(16.0 / 9, contentMode: .fit).frame(maxWidth: 480).id(f.file)
                Button("Watch it full screen") { FullScreenPlayer.show(u, title: "Step 1", loop: true, muted: true) }
            }
            Text("(It repeats here so you can look again. In your video the \(Flight.noun(f.mover)) goes only once.)").font(.caption).foregroundStyle(.secondary)
            Button("Yes, make \(Flight.pronoun(f.mover)) rest there (≈ \(OpenRouter.formatUSD(model.loopRestPrice)))") { model.loopMakeRestingClip() }.buttonStyle(.borderedProminent)
            Button("No, try step 1 again (≈ \(OpenRouter.formatUSD(model.loopFlightPrice)))") { model.loopMakeFlight() }
            Button("Stop (keep what I had)") { model.loopDropFlight() }
        }.disabled(working).padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.1)))
    }

    /// Shows the kind of clip the scene has now (so a scene with a Ken Burns clip opens on that choice).
    private func syncMoveStyle() {
        guard let c = p.clip, let q = p.versionQualities[c] else { return }
        moveStyle = q.hasPrefix("Ken Burns") ? 1 : (q.hasPrefix("Still") ? 2 : 0)
    }
    /// A choice of a few: a segmented control, or a menu in the New Design's narrow inspector.
    @ViewBuilder func choice<V: Hashable, C: View>(_ title: String, selection: Binding<V>, @ViewBuilder _ content: () -> C) -> some View {
        if part == .sceneClip { Picker(title, selection: selection, content: content).pickerStyle(.menu).fixedSize() }
        else { Picker(title, selection: selection, content: content).pickerStyle(.segmented).frame(maxWidth: 540) }
    }
    /// The picture to base the pictures on (optional), what to keep from it, the weather and time of day: the same rows as a music video's.
    var referenceRows: some View {
        let focus = model.loopDir.map { LoopVideo.nextFocus(p, dir: $0) } ?? .place
        return ReferenceRows(reference: model.loopFile(p.source),
                             note: p.source == nil ? "Optional: a picture or photo to base the pictures on. Without one, the picture is drawn from the scene words, and each next scene is based on the picture shown."
                                                   : "The picture and every next scene are based on this picture (always redrawn, never copied).",
                             useCurrent: p.picture != nil && p.source != p.picture ? { model.editLoop { $0.source = $0.picture; $0.nextFocus = nil } } : nil,
                             choose: { model.loopChooseSource() }, find: { showSubject = true },
                             remove: p.source != nil ? { model.editLoop { $0.source = nil } } : nil,
                             focus: Binding(get: { focus }, set: { v in model.editLoop { $0.nextFocus = v } }), weather: bind(\.weather), time: bind(\.timeOfDay),
                             disabled: working && model.directorRun?.waiting != true, quality: bind(\.pictureQuality), brightness: bind(\.brightness), shot: bind(\.shot))
    }
    /// The next scene of a series: the same place, building or subject, something new.
    var nextSceneButton: some View {
        let focus = model.loopDir.map { LoopVideo.nextFocus(p, dir: $0) } ?? .place
        return Button { model.loopMakeNextPicture() } label: { Label(focus.action + " (≈ \(OpenRouter.formatUSD(model.perImageCostUSD)))", systemImage: "arrow.forward.square") }
            .disabled(working || p.picture == nil)
            .help("Draws the next picture of the series from the picture it is based on: the same " + (focus == .subject ? "subject in a new place" : (focus == .building ? "building from a new view" : "place at a new moment")) + ". Make a clip from it to use it as another scene.")
    }

    /// More than one scene: which clips, and when the picture changes (a slow cross-fade).
    var scenesRow: some View {
        let have = model.loopPlan.map { Set(LoopVideo.sceneStarts(p, plan: $0).map(\.clip)).count } ?? LoopVideo.sceneClips(p).count
        let wanted = model.loopPlan.map { LoopVideo.scenesWanted(p, plan: $0) } ?? 1
        let changes = model.loopPlan.map { LoopVideo.sceneChangeTimes(p, plan: $0).count } ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Change the scene").font(.callout.weight(.semibold))
                Picker("", selection: bind(\.sceneChange)) { ForEach(LoopSceneChange.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden().fixedSize()
                if p.sceneChange == .time {
                    Stepper("every \(Int(p.sceneMinutes)) min", value: bind(\.sceneMinutes), in: 1...60, step: 1).fixedSize()
                }
                Spacer()
            }
            .help("One clip: the clip shown plays all through. At each song change: each song has its own clip (choose it in the song list). Every few minutes: the clips play in the order below. Changes are a slow cross-fade; the music never changes because of them.")
            if p.sceneChange == .songs && !p.clips.isEmpty {
                Label("Each song's clip is chosen in the song list under “The music”.", systemImage: "music.note.list").font(.caption).foregroundStyle(.secondary)
            }
            if p.sceneChange == .time && LoopVideo.sceneClips(p).count > 1 { clipOrder }
            if p.sceneChange != .never && p.clip != nil {
                if have < wanted && changes > 0 {
                    // the reminder: the video changes scene, but there are not enough scenes yet
                    VStack(alignment: .leading, spacing: 8) {
                        Label(have <= 1 ? "This video changes scene \(changes) time\(changes == 1 ? "" : "s"), but it has only one scene, so it stays the same picture. Add another scene."
                                        : "This video changes scene \(changes) times and has \(have) scenes. \(wanted) would look best.", systemImage: "lightbulb.fill")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                        Button { confirmAddScene = true } label: { Label("Add another scene (picture + clip, ≈ \(OpenRouter.formatUSD(model.loopAddScenePrice)))", systemImage: "plus.rectangle.on.rectangle").font(.headline) }
                            .buttonStyle(.borderedProminent).disabled(working)
                            .help("Draws the next picture (the same place, building or subject, something new), makes its clip, and adds it to the video. You see the price first.")
                    }
                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Color.yellow.opacity(0.14)))
                } else {
                    HStack(spacing: 10) {
                        Text(changes == 0 ? "No scene changes at this length." : p.sceneChange == .songs ? "\(p.tracks.count) songs, \(have) clip\(have == 1 ? "" : "s") in use." : "The scene changes \(changes) time\(changes == 1 ? "" : "s"), going through \(have) clip\(have == 1 ? "" : "s") in this order.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button { confirmAddScene = true } label: { Label("Add another scene (≈ \(OpenRouter.formatUSD(model.loopAddScenePrice)))", systemImage: "plus.rectangle.on.rectangle") }.disabled(working)
                    }
                }
            }
        }
        .confirmationDialog("Add another scene?", isPresented: $confirmAddScene, titleVisibility: .visible) {
            Button("Add it (≈ \(OpenRouter.formatUSD(model.loopAddScenePrice)))") { model.loopAddScene() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The app draws the next picture (about \(OpenRouter.formatUSD(model.perImageCostUSD))), then TBC Mischief 2 makes its chosen-length clip (about \(OpenRouter.formatUSD(model.loopClipPrice)) at list price). It takes a few minutes; you can keep working. The new scene joins the video automatically.")
        }
    }

    /// Every few minutes: the clips in the order they play. Drag to change it; the order then repeats.
    var clipOrder: some View {
        let order = LoopVideo.sceneClips(p)
        return VStack(alignment: .leading, spacing: 4) {
            Text("The order they play (drag to change; it then starts again from 1)").font(.callout.weight(.semibold))
            List {
                ForEach(Array(order.enumerated()), id: \.element) { k, c in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Text("\(k + 1)").font(.headline.monospacedDigit()).frame(width: 22)
                        ZStack { Color.black; if let d = model.loopDir, let t = LoopVideo.clipThumbnail(c, dir: d) { Thumb(file: t) } }
                            .frame(width: 64, height: 36).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(LoopVideo.sceneName(p, c))
                        Spacer()
                        if k > 0 { Button { moveClip(c, to: k - 1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.borderless).help("Move up") }
                        if k < order.count - 1 { Button { moveClip(c, to: k + 1) } label: { Image(systemName: "arrow.down") }.buttonStyle(.borderless).help("Move down") }
                    }
                }
                .onMove { from, to in model.editLoop { q in var l = LoopVideo.sceneClips(q); l.move(fromOffsets: from, toOffset: to); q.sceneClips = l } }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true)).frame(height: min(260, CGFloat(order.count) * 46 + 10))
        }
    }
    func moveClip(_ c: String, to k: Int) {
        model.editLoop { q in var l = LoopVideo.sceneClips(q); l.removeAll { $0 == c }; l.insert(c, at: min(k, l.count)); q.sceneClips = l }
    }

    /// The clips as pictures: click one to look at it (and use it to start the video); the tick says whether it is one of the scenes in the video.
    var loopClipConfirmation: String {
        let quality = "Made at 768p"
        let credit = model.openRouterCredits.map { " Your credit: " + OpenRouter.formatCredits($0) + "." } ?? ""
        return ClipOptions.durationExplanation + " " + quality + ", at TBC Mischief 2's list price." + credit + " It takes a few minutes; you can keep working." + model.clipAdviceNote
    }

    var clipStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(p.sceneChange == .never ? "Your clips (click one to use it)" : "Your clips (click one to look at it)").font(.callout.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 10) {
                    ForEach(Array(p.clips.enumerated()), id: \.offset) { i, c in
                        let shown = c == p.clip, inVideo = LoopVideo.sceneClips(p).contains(c)
                        let tied = p.sceneChange == .songs ? zip(p.tracks, LoopVideo.songClips(p)).filter { $0.1.clip == c }.map(\.0.title) : []
                        VStack(spacing: 4) {
                            Button {
                                model.editLoop { $0.clip = c }
                                if let u = model.loopPreviewURL(for: c), !FileManager.default.fileExists(atPath: u.path) { model.loopMakePreview(c) }
                            } label: {
                                ZStack {
                                    Color.black
                                    if let d = model.loopDir, let t = LoopVideo.clipThumbnail(c, dir: d) { Thumb(file: t) }
                                }
                                .frame(width: 128, height: 72).clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(shown ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: shown ? 3 : 1))
                            }.buttonStyle(.plain).disabled(working)
                                .help((p.sceneChange == .never ? (shown ? "The video uses this clip. " : "Use this clip in the video. ") : "Look at this clip. ") + versionDetails(c))
                            HStack {
                                if let file = model.loopFile(c) { Button("View larger") { FullScreenPlayer.show(file, title: "Scene", loop: true, muted: true) }.font(.caption).help("Inspect the original clip full screen.") }
                                Button(role: .destructive) { model.editLoop { q in q.clips.removeAll { $0 == c }; q.sceneClips.removeAll { $0 == c }; for k in q.tracks.indices where q.tracks[k].clip == c { q.tracks[k].clip = nil }; if q.clip == c { q.clip = q.clips.first } } } label: { Image(systemName: "trash") }
                                    .disabled(working).help("Remove this scene assignment. Its original stays on disk and Undo restores it.").accessibilityLabel("Remove scene \(i + 1)")
                            }
                            Text(LoopVideo.sceneName(p, c)).font(.caption.weight(.semibold))
                            if p.sceneChange != .never {
                                Toggle(isOn: Binding(get: { inVideo }, set: { v in model.editLoop { q in
                                    var list = LoopVideo.sceneClips(q)
                                    if v { if !list.contains(c) { list.append(c) } } else if list.count > 1 { list.removeAll { $0 == c } }
                                    q.sceneClips = list
                                } })) { Text(p.sceneChange == .songs ? "Auto can use" : "In the order").font(.caption) }
                                    .toggleStyle(.checkbox).disabled(working || (inVideo && LoopVideo.sceneClips(p).count <= 1))
                                    .help(p.sceneChange == .songs ? "Songs on Auto take turns with the ticked clips. Any clip can still be chosen for a song." : "Tick to play this clip in the order.")
                            }
                            if p.sceneChange == .songs {
                                Text(tied.isEmpty ? "No song" : tied.joined(separator: ", ")).font(.caption2).foregroundStyle(tied.isEmpty ? .tertiary : .secondary)
                                    .lineLimit(3).multilineTextAlignment(.center).frame(width: 128).help(tied.joined(separator: "\n"))
                            }
                        }
                    }
                }.padding(.vertical, 2)
            }
        }
    }

    /// The part of the picture that dissolves slowly, in words.
    func slowNote(_ share: Double?) -> String {
        guard let s = share, s >= 0.03 else { return "" }
        return ". Parts that drift one way (about \(max(5, Int((s * 20).rounded()) * 5))% of the picture, such as clouds) blend slowly, so they never jump"
    }

    var clipWell: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(clipTargeted ? Color.accentColor.opacity(0.15) : Color.black.opacity(0.85))
            if let c = p.clip, let u = model.loopPreviewURL(for: c), FileManager.default.fileExists(atPath: u.path) {
                LoopingPlayer(url: u).clipShape(RoundedRectangle(cornerRadius: 10))
                Color.clear.contentShape(Rectangle()).onTapGesture { FullScreenPlayer.show(u, title: "The loop – \(p.title)", loop: true, muted: true) }
                    .help("Click to watch it full screen and zoom in on any part.")
                    .accessibilityElement().accessibilityLabel("The loop. Opens full screen.").accessibilityAddTraits(.isButton)
                Button { FullScreenPlayer.show(u, title: "The loop – \(p.title)", loop: true, muted: true) } label: {
                    Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right").font(.callout.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.65))).foregroundStyle(.white)
                }.buttonStyle(.plain).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .help("Watch the loop full screen and zoom in on any part (Esc closes).")
            }
            else if p.clip != nil { VStack(spacing: 6) { ProgressView().controlSize(.small); Text("Preparing the preview…").font(.caption).foregroundStyle(.white.opacity(0.8)) } }
            else { Text("The loop appears here").font(.callout).foregroundStyle(.white.opacity(0.7)) }
        }
        .aspectRatio(16.0 / 9, contentMode: .fit).frame(maxWidth: 480)
        .dropDestination(for: URL.self) { urls, _ in guard let u = urls.first else { return false }; model.loopUseClip(u); return true } isTargeted: { clipTargeted = $0 }
    }

    // MARK: 4 long video
    /// The New Design's Look window for a looping video: the same choices as a music video's, plus what only a loop needs.
    var lookPanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                ClassicalHeading(text: "Look", size: 28)
                Text("Used for every picture drawn from now on. Pictures you already have stay as they are.").font(Classical.body(12)).foregroundStyle(Classical.neutral700)
            }
            Hairline(); ClassicalHeading(text: "Art style", size: 20)
            FlowLayout(spacing: 6) {
                ForEach(Array(StylePreset.all.prefix(8))) { st in
                    Button { model.editLoop { $0.style = st.prompt } } label: { Text(st.name).font(Classical.body(12)).foregroundStyle(p.style == st.prompt ? Classical.accent700 : Classical.neutral800).padding(.horizontal, 10).padding(.vertical, 5).background(p.style == st.prompt ? Classical.accent100 : .clear).overlay(RoundedRectangle(cornerRadius: 4).stroke(p.style == st.prompt ? Classical.accent : Classical.neutral300, lineWidth: 1)) }.buttonStyle(.plain)
                }
                Menu { ForEach(StylePreset.all) { st in Button(st.name) { model.editLoop { $0.style = st.prompt } } } } label: { Text("All \(StylePreset.all.count) styles…").font(Classical.body(12)).foregroundStyle(Classical.accent700) }.menuStyle(.borderlessButton).fixedSize()
            }
            CField(label: "In your own words", prompt: "optional, e.g. soft watercolor", text: bind(\.style), axis: .vertical, lines: 1...3)
            Hairline(); ClassicalHeading(text: "Setting", size: 20)
            CField(label: "About the music", prompt: "e.g. Gentle acoustic guitar for rainy afternoons of reading", text: bind(\.about), axis: .vertical, lines: 1...3)
            Hairline(); ClassicalHeading(text: "Pictures", size: 20)
            referenceRows
            Hairline(); ClassicalHeading(text: "Loops add", size: 20)
            Toggle("Cloudless sky (loops most cleanly)", isOn: bind(\.clearSky))
            Toggle("Keep the clouds still", isOn: bind(\.stillClouds))
                .help("The clip's instructions say the clouds and the sky stay completely still and frozen: no billowing, no drifting, no sliding. Use it when the clouds move too much for a clean loop. It works with Cloudless sky: that keeps clouds out of new pictures, this keeps the clouds in the clip from moving.")
            CField(label: "What moves", prompt: "e.g. rain on the glass; the rest stays still", text: bind(\.motion), axis: .vertical, lines: 1...3)
        }
    }

    /// How long the video is: the length choice and the exact length once the songs are measured.
    var lengthBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("Length").font(.callout.weight(.semibold))
                    Picker("", selection: Binding(get: { p.playOnce ? -2 : ([LoopVideo.tenMinutes, 0.5, 1.0, 3, 8, 12].contains(p.hours) ? p.hours : -1) }, set: { v in
                        model.editLoop { q in
                            if v == -2 { q.playOnce = true } else { q.playOnce = false; q.hours = v > 0 ? v : customHours }
                        } })) {
                        Text(p.tracks.count > 1 ? "Each song once" : "The song once").tag(-2.0)
                        Text("10 min").tag(LoopVideo.tenMinutes); Text("30 min").tag(0.5); Text("1 hour").tag(1.0); Text("3 hours").tag(3.0); Text("8 hours").tag(8.0); Text("12 hours").tag(12.0); Text("Other").tag(-1.0)
                    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 720)
                        .help("Each song once: play one complete pass through the album (or the one song), then add a short picture fade. The hours are the exact video length, including the final fade. The last song is shortened if needed.")
                    if !p.playOnce && ![LoopVideo.tenMinutes, 0.5, 1.0, 3, 8, 12].contains(p.hours) {
                        Stepper(String(format: "%.1f h", p.hours), value: Binding(get: { p.hours }, set: { v in customHours = v; model.editLoop { $0.hours = v } }), in: 0.5...12, step: 0.5).fixedSize()
                    }
                }
                lengthLine
        }
    }

    var longVideoCard: some View {
        card(4, "The long video", "The scene with the music for exactly the length you choose, including a gentle final fade. A YouTube thumbnail and a description written for search are made with it.") {
            if part != .shorts {
            Button("Check before export") {
                if let dir = model.loopDir { let health = ExportHealth.loop(p, work: dir); model.notice = health.text.isEmpty ? "Referenced songs and scenes are ready for export." : health.text }
            }.help("Checks referenced songs, scenes and pending paid clips. The export also checks disk space.")
            }
            VStack(alignment: .leading, spacing: 10) {
                if part != .shorts {
                if part == .all { lengthBlock }
                scenesRow
                if p.pictures.count >= 2 {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(0..<(p.pictures.count - 1), id: \.self) { i in
                                Button("Morph picture \(i + 1) → picture \(i + 2) (5 s, $0.10)") {
                                    model.loopMakeMorphTransition(from: p.pictures[i], to: p.pictures[i + 1])
                                }
                            }
                        } label: {
                            Label("Create morph transition ($0.10)…", systemImage: "wand.and.rays")
                        }
                        .fixedSize().disabled(working || !model.hasOpenRouterKey)
                        .help("Uses TBC Mischief 2 (first frame → last frame) to generate a smooth 5-second morph transition between two scene pictures.")
                        Spacer(minLength: 0)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    if !p.tracks.isEmpty && !p.hasReplacementAudio {
                        Toggle(isOn: bind(\.includeMusic)) {
                            Text(p.includeMusic ? "Include input song audio" : "Input song audio muted (exporting without the input songs — silent or ambient only)")
                                .font(.callout)
                        }
                        .help("Uncheck to keep your songs for scene timing and length, while exporting previews, the long video, and Shorts without those songs' audio.")
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath.circle").foregroundStyle(p.hasReplacementAudio ? Color.accentColor : .secondary)
                        Text(p.hasReplacementAudio ? "Export & preview audio: \(p.exportAudioName.isEmpty ? p.exportAudioFile : p.exportAudioName)" : "Use a different audio file for export & previews (optional)")
                            .font(.callout).foregroundStyle(p.hasReplacementAudio ? .primary : .secondary).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        if p.hasReplacementAudio {
                            Button("Clear") { model.loopClearReplacementAudio() }.controlSize(.small)
                        }
                        Button(p.hasReplacementAudio ? "Change…" : "Choose audio…") { model.loopChooseReplacementAudio() }.controlSize(.small)
                            .help("Replaces the input songs in previews, the long video, and Shorts with another MP3, WAV, or M4A while keeping all your scenes and timing.")
                        Button("Lyria 4 ($0.10)…") { showLyria = true }.controlSize(.small)
                            .help("Generate a new 48 kHz instrumental track or remix your first song with Google Lyria 4 ($0.10 flat per song).")
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.03)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.18)))
                let outH = (p.exportHeight >= 2160) ? 2160 : 1080
                let need = LoopVideo.estimatedBytes(seconds: model.loopPlan?.total ?? p.hours * 3600, height: outH, hevc: p.exportHEVC) * (p.songVideos && p.tracks.count > 1 ? 2 : 1), out = model.loopOutputURL(p)
                let free = LoopVideo.freeBytes(at: out.deletingLastPathComponent())
                HStack(spacing: 12) {
                    Text("Quality").font(.callout.weight(.semibold))
                    Picker("", selection: bind(\.exportHeight)) {
                        Text("1080p HD").tag(1080)
                        Text("4K UHD").tag(2160)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
                    Toggle("Smaller file (HEVC)", isOn: bind(\.exportHEVC))
                        .toggleStyle(.checkbox)
                        .help("Uses Apple Silicon hardware HEVC (hvc1) — about 40–50% smaller files at crisp quality. Plays natively on YouTube, QuickTime, iPhone & Windows.")
                    Spacer(minLength: 0)
                }
                Text("\(outH == 2160 ? "4K" : "1080p") \(p.exportHEVC ? "HEVC" : "H.264") · about \(ByteCountFormatter.string(fromByteCount: need, countStyle: .file))" + (free.map { " · \(ByteCountFormatter.string(fromByteCount: $0, countStyle: .file)) free on this disk" } ?? "") + ". Saved as “\(out.lastPathComponent)”.")
                    .font(.callout).foregroundStyle((free ?? .max) < need + 2_000_000_000 ? .orange : .secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Menu {
                        Button("The start (45 seconds)") { model.loopPreview(.start) }
                        if p.tracks.count > 1 { Button("A song change (40 seconds)") { model.loopPreview(.change) } }
                        Button("The end (40 seconds)") { model.loopPreview(.end) }
                    } label: { Label("Preview", systemImage: "play.rectangle") }
                        .fixedSize().disabled(working || p.clip == nil)
                        .help("Watch a short part of the long video with sound — the scene, the music or ambient soundscape, the joins and the title cards — exactly as it will be. It takes a few seconds to make.")
                    Button { model.loopRender() } label: { Label(p.songVideos && p.tracks.count > 1 ? "Make the long video and \(p.tracks.count) song videos" : "Make the long video", systemImage: "film").font(.headline).padding(.horizontal, 6).padding(.vertical, 2) }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(working || p.clip == nil)
                        .help(p.clip == nil ? "Make or add the loop clip first." : "Makes the long video. Only a minute of video is drawn; the rest is the same loop written again and again, so even 12 hours takes minutes, not hours. Progress shows in the strip at the top.")
                    if let o = p.output, FileManager.default.fileExists(atPath: o) {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: o)]) } label: { Label("Show the last video in Finder", systemImage: "folder") }
                    }
                }
                }
                if part != .shorts && p.tracks.count > 1 {
                    Toggle(isOn: bind(\.songVideos)) { Text("Also make a separate video of each song (\(p.tracks.count) more videos)").font(.callout) }
                        .help("Besides the long video, one video for each song: the song with its own repeats, over the scene it plays under, each with its own title, YouTube thumbnail and description. Six songs that each repeat for 10 minutes give one 60-minute video and six 10-minute videos. Set each song's repeats in the song list above.")
                    if p.songVideos {
                        HStack(spacing: 10) {
                            Button { model.loopRender(songsOnly: true) } label: { Label("Make only the song videos", systemImage: "film.stack") }.disabled(working || p.clip == nil || p.tracks.isEmpty)
                                .help("Makes just the video of each song (when the long video is already made).")
                            if FileManager.default.fileExists(atPath: model.loopSongVideosFolder(p).path) {
                                Button { NSWorkspace.shared.open(model.loopSongVideosFolder(p)) } label: { Label("Show the song videos", systemImage: "folder") }
                            }
                        }
                    }
                }
                if part == .all || part == .shorts {
                LoopShortsOptionsView(project: p)
                HStack(spacing: 10) {
                    Button { model.loopMakeShorts() } label: { Label(p.tracks.count > 1 ? "Make Shorts (one per song, \(p.tracks.count))" : "Make a Short", systemImage: "rectangle.portrait.on.rectangle.portrait") }
                        .disabled(working || p.clip == nil)
                        .help("YouTube Shorts: for each song, its liveliest 45 seconds with the scene it plays over (full-screen portrait crop by default, with your chosen text and per-scene framing). A text file beside each has its YouTube title, description and tags. Free and made on this Mac.")
                    let shorts = model.loopShortsFolder(p)
                    if FileManager.default.fileExists(atPath: shorts.path) {
                        Button { NSWorkspace.shared.open(shorts) } label: { Label("Show the Shorts", systemImage: "folder") }
                    }
                }
                }
                if part != .shorts {
                YouTubeFilesRow(files: p.thumbnail.flatMap { t in p.listing.map { (URL(fileURLWithPath: t), URL(fileURLWithPath: $0)) } }.flatMap { FileManager.default.fileExists(atPath: $0.0.path) ? $0 : nil },
                                busy: model.loopJob?.title.hasPrefix("Writing the YouTube") == true,
                                text: Binding(get: { p.thumbText }, set: { model.setLoopThumbText($0) }),
                                auto: { let a = LoopVideo.thumbAuto(p); return (a.title, a.badge, a.line) }(), revision: model.thumbRevision, studio: { model.loopThumbStudio() }) { model.loopMakeYouTube() }
                    .disabled(working && model.loopJob?.title.hasPrefix("Writing the YouTube") != true)
                }
            }
        }
    }

    /// The exact length, once the songs have been listened to.
    var lengthLine: some View {
        Group {
            if let plan = model.loopPlan {
                if p.tracks.isEmpty {
                    let soundDesc = (p.ambient?.isActive == true) ? "ambient soundscape (\(p.ambient!.summary))" : "silent ambient visual"
                    Label("Your video will be \(LoopVideo.clock(plan.total)) long: \(soundDesc).", systemImage: "clock")
                        .font(.callout.weight(.medium))
                } else {
                let turns = plan.turns.count
                let rounds = turns == 0 ? 0 : Double(turns) / Double(max(1, p.tracks.count))
                let repeating = p.tracks.contains { $0.repeatMode != .once }
                let detail: String = p.playOnce
                    ? (p.tracks.count > 1 ? "\(p.tracks.count) songs, each \(repeating ? "with its repeats" : "played once")." : (repeating ? "the song with its repeats." : "the song played once."))
                    : "\(turns) song\(turns == 1 ? "" : "s")\(repeating ? " (with their repeats)" : "")\(p.tracks.count > 1 && rounds > 1.05 ? String(format: ", the playlist plays %.1f times", rounds) : "")."
                let ambSuffix = (p.ambient?.isActive == true) ? " Blended with \(p.ambient!.summary)." : ""
                Label("Your video will be \(LoopVideo.clock(plan.total)) long: \(detail)\(ambSuffix)", systemImage: "clock")
                    .font(.callout.weight(.medium))
                }
            } else if !p.tracks.isEmpty {
                Label(model.loopListening ?? "Listening to the songs to work out the exact length…", systemImage: "ear").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    func versionDetails(_ file: String) -> String {
        let date = model.loopFile(file).flatMap { try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate }.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Earlier version"
        let quality = p.versionQualities[file] ?? "Imported or older media"
        let cost = p.versionCosts[file].map { " · " + OpenRouter.formatUSD($0) } ?? ""
        return date + " · " + quality + cost
    }

    func thumbs(_ files: [String], selected: String?, pick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                ForEach(files, id: \.self) { f in
                    Button { pick(f) } label: {
                        Group { if let u = model.loopFile(f) { Thumb(file: u) } else { Color.secondary.opacity(0.2) } }
                            .frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(f == selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: f == selected ? 3 : 1))
                    }.buttonStyle(.plain).help((f == selected ? "In use now. " : "Use this picture again (free). ") + versionDetails(f))
                    .overlay(alignment: .topTrailing) {
                        if p.pictures.contains(f) {
                            Button { confirmRemoveVersion = f } label: { Image(systemName: "xmark.circle.fill").padding(3).background(.black.opacity(0.6)).foregroundStyle(.white) }
                                .buttonStyle(.plain).disabled(working).help("Remove this picture version. Undo restores it; the file stays on disk.").accessibilityLabel("Remove picture version")
                                .confirmationDialog("Remove this picture?", isPresented: Binding(get: { confirmRemoveVersion == f }, set: { if !$0 { confirmRemoveVersion = nil } }), titleVisibility: .visible) {
                                    Button("Remove it", role: .destructive) { model.editLoop { q in q.pictures.removeAll { $0 == f }; if q.picture == f { q.picture = q.pictures.last } } }
                                    Button("Keep it", role: .cancel) {}
                                } message: { Text("Undo brings it back.") }
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let u = model.loopFile(f) {
                            Button { FullScreenPlayer.showImage(u, title: "Picture") } label: { Image(systemName: "plus.magnifyingglass").font(.caption.weight(.bold)).padding(4).background(Circle().fill(.black.opacity(0.6))).foregroundStyle(.white) }
                                .buttonStyle(.plain).padding(3).help("See it larger")
                        }
                    }
                }
            }
        }
    }

    /// One picture version in the New Design's Versions tab: click to use it again; the cross removes it.
    func pictureVersion(_ f: String) -> some View {
        Button { model.loopSelectPicture(f) } label: {
            Group { if let u = model.loopFile(f) { Thumb(file: u) } else { Color.secondary.opacity(0.2) } }
                .frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(f == p.picture ? Classical.accent : Classical.divider, lineWidth: f == p.picture ? 2 : 1))
        }.buttonStyle(.plain).help((f == p.picture ? "In use now. " : "Use this picture again (free). ") + versionDetails(f))
        .overlay(alignment: .topTrailing) {
            Button { confirmRemoveVersion = f } label: { Image(systemName: "xmark.circle.fill").padding(2).foregroundStyle(.white, .black.opacity(0.6)) }
                .buttonStyle(.plain).disabled(working).help("Remove this picture version. Undo restores it; the file stays on disk.").accessibilityLabel("Remove picture version")
                .confirmationDialog("Remove this picture?", isPresented: Binding(get: { confirmRemoveVersion == f }, set: { if !$0 { confirmRemoveVersion = nil } }), titleVisibility: .visible) {
                    Button("Remove it", role: .destructive) { model.editLoop { q in q.pictures.removeAll { $0 == f }; if q.picture == f { q.picture = q.pictures.last } } }
                    Button("Keep it", role: .cancel) {}
                } message: { Text("Undo brings it back.") }
        }
    }

    func suggest() {
        ideasBusy = true
        Task {
            defer { ideasBusy = false }
            do {
                ideas = try await model.loopSuggestScenes(avoid: ideas)
                // the first idea goes straight into the scene, unless you have written one yourself
                if let first = ideas.first, p.scene.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.editLoop { $0.scene = first } }
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}

/// The front page when "Looping long music video" is chosen: pick the song and a title, then start.
struct LoopStartView: View {
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject var model: AppModel
    @State private var songs: [URL] = []
    var song: URL? { songs.first }
    @State private var title = ""
    @State private var targeted = false
    var canBegin: Bool { !songs.isEmpty || model.setupAmbient.isActive || !title.trimmingCharacters(in: .whitespaces).isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("One song, up to 100 songs, or an ambient nature soundscape with no music at all — over seamless looping scenes, from 10 minutes to 12 hours.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button {
                let o = NSOpenPanel(); o.allowedContentTypes = [.audio]; o.allowsMultipleSelection = true
                if o.runModal() == .OK { pick(o.urls) }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: song == nil ? "music.note" : "waveform.circle.fill").font(.system(size: 32)).foregroundStyle(song == nil ? .secondary : Color.accentColor)
                    Text(songs.count > 1 ? "\(songs.count) songs" : (song?.lastPathComponent ?? "Drag your song or songs here (optional — or use ambient soundscape below)")).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(song == nil ? "or click to choose MP3, WAV or M4A files" : "Click to choose different songs (you can add more on the next screen)").font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 22)
                .background(RoundedRectangle(cornerRadius: 12).fill(targeted ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).foregroundStyle(.secondary.opacity(0.5)))
            }.buttonStyle(.plain)
            .dropDestination(for: URL.self) { urls, _ in guard !urls.isEmpty else { return false }; pick(urls); return true } isTargeted: { targeted = $0 }
            VStack(alignment: .leading, spacing: 3) {
                Text("Name of this video").font(.callout.weight(.semibold))
                TextField("e.g. Rainy Library", text: $title).textFieldStyle(.roundedBorder)
            }
            AmbientSoundscapeRow(mix: $model.setupAmbient, hasSongs: !songs.isEmpty, label: "Ambient soundscape (optional — or use with no music)")
            if !model.hasOpenRouterKey {
                HStack(spacing: 10) {
                    Image(systemName: "key.fill").foregroundStyle(.secondary)
                    Text("Drawing pictures and “Do it all automatically” need your OpenRouter key.")
                    Spacer(minLength: 8)
                    Button("Add my key…") { openSettings() }
                }
            }
            HStack {
                Spacer()
                Button { if canBegin { model.startLoopProject(songs: songs, title: title, ambient: model.setupAmbient, automatic: true) } } label: { Label("Do it all automatically", systemImage: "wand.and.stars").font(.headline).padding(.horizontal, 6).padding(.vertical, 3) }
                    .controlSize(.large).disabled(!canBegin || !model.hasOpenRouterKey)
                    .help("Automatic mode: a director plans the scenes and the style, you see the price, then the app draws the pictures, makes the loop clips and opens a preview.")
                Button { if canBegin { model.startLoopProject(songs: songs, title: title, ambient: model.setupAmbient) } } label: { Label("Start the looping video", systemImage: "arrow.right.circle.fill").font(.headline).padding(.horizontal, 6).padding(.vertical, 3) }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(!canBegin)
                    .help("Creates a folder for this looping video (with songs, an ambient soundscape, or both) and opens its screen.")
            }
        }
        .frame(maxWidth: 620)
        .onAppear {
            if title.isEmpty, let name = model.setupAmbient.presetName, !name.isEmpty { title = name }
        }
        .onChange(of: model.setupAmbient.presetName) { _, name in
            if title.isEmpty, let name, !name.isEmpty { title = name }
        }
    }
    func pick(_ us: [URL]) {
        let audio = us.filter { ["mp3", "wav", "m4a", "aac", "aif", "aiff", "flac", "caf"].contains($0.pathExtension.lowercased()) }
        guard !audio.isEmpty else { return }
        songs = Array(audio.prefix(LoopVideo.maxTracks)); if title.isEmpty { title = audio[0].deletingPathExtension().lastPathComponent }
    }
}

/// One song in the looping video's list: its name (click to rename), how it repeats, its title card, its length.
struct TrackRow: View {
    @EnvironmentObject var model: AppModel
    let index: Int
    let track: LoopTrack
    let project: LoopProject
    let working: Bool
    @State private var renaming = false
    @State private var newName = ""
    @State private var choosingClip = false

    func set(_ f: @escaping (inout LoopTrack) -> Void) {
        let id = track.id
        model.editLoop { p in if let k = p.tracks.firstIndex(where: { $0.id == id }) { f(&p.tracks[k]) } }
    }
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to change the order.")
            if project.tracks.count > 1 {
                VStack(spacing: 0) {
                    Button { move(-1) } label: { Image(systemName: "chevron.up").font(.callout.weight(.semibold)).frame(width: 24, height: 20).contentShape(Rectangle()) }.buttonStyle(.borderless).disabled(index == 0).help("Move this song up (its clip goes with it).").accessibilityLabel("Move up")
                    Button { move(1) } label: { Image(systemName: "chevron.down").font(.callout.weight(.semibold)).frame(width: 24, height: 20).contentShape(Rectangle()) }.buttonStyle(.borderless).disabled(index >= project.tracks.count - 1).help("Move this song down (its clip goes with it).").accessibilityLabel("Move down")
                }
            }
            Button { newName = track.title; renaming = true } label: {
                HStack(spacing: 5) {
                    Text(track.title.isEmpty ? "Untitled song" : track.title).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Click to rename this song (its title card, chapter and the tracklist).")
            .popover(isPresented: $renaming, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Song name").font(.headline)
                    TextField("Song name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 340).onSubmit { save() }
                    Text("Shown on its title card, in the chapters and the tracklist.").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Use the file name") { newName = (track.file as NSString).deletingPathExtension.components(separatedBy: "/").last ?? newName }.help("Copies the original file name into the title field. Save applies it to the song card.")
                        Spacer()
                        Button("Cancel") { renaming = false }.keyboardShortcut(.cancelAction).help("Keep the existing song title.")
                        Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).help("Use this title on the song card and track list; the source file name stays the same.")
                    }
                }.padding(16)
            }
            Spacer(minLength: 6)
            if !project.clips.isEmpty {
                Button { model.loopPreviewSong(track.id) } label: { Image(systemName: "play.circle").font(.title3) }.buttonStyle(.borderless).disabled(working)
                    .help("Preview this song with its clip, with sound (30 seconds, takes a moment to prepare).").accessibilityLabel("Preview this song")
            }
            if project.sceneChange == .songs && !project.clips.isEmpty { clipButton }
            repeatMenu
            if project.cards == .everySong {
                Toggle("Card", isOn: Binding(get: { track.cardOn }, set: { v in set { $0.cardOn = v } })).toggleStyle(.checkbox).font(.caption)
                    .help("Show this song's title card when it starts.")
            }
            Text(LoopTrackTime.string(track.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if let a = project.analysis[track.file], project.tracks.count > 1 {
                Image(systemName: a.fadesOut ? "chart.line.downtrend.xyaxis" : "stop.fill").font(.caption2).foregroundStyle(.tertiary)
                    .help(a.fadesOut ? "Ends with a fade-out: in Automatic the next song starts during it." : "Ends on a clear stop: in Automatic a short pause follows.")
            }
            Button { model.loopRemoveSong(track.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                .disabled(working || project.tracks.count <= 1).help(project.tracks.count <= 1 ? "A looping video needs at least one song." : "Remove this song from the video (its file stays in the project folder).")
        }
        .padding(.vertical, 2)
    }
    func move(_ by: Int) {
        let id = track.id
        model.editLoop { p in
            guard let k = p.tracks.firstIndex(where: { $0.id == id }), p.tracks.indices.contains(k + by) else { return }
            LoopVideo.pinSongClips(&p); p.tracks.swapAt(k, k + by)
        }
    }
    func save() {
        let v = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v.isEmpty { set { $0.title = v } }
        renaming = false
    }

    /// The song's clip: click to choose another.
    var clipButton: some View {
        let tied = LoopVideo.songClips(project), mine = tied.indices.contains(index) ? tied[index] : (clip: nil, auto: true)
        return Button { choosingClip = true } label: {
            HStack(spacing: 6) {
                thumb(mine.clip).frame(width: 64, height: 36).clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 0) {
                    Text(LoopVideo.sceneName(project, mine.clip)).font(.caption.weight(.semibold))
                    Text(mine.auto ? "Auto" : "Chosen").font(.caption2).foregroundStyle(.secondary)
                }.frame(width: 62, alignment: .leading)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("The clip shown while this song plays. Click to choose another. It stays with the song when you change the order.")
        .popover(isPresented: $choosingClip, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Clip for “\(track.title)”").font(.headline)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 136))], spacing: 10) {
                        ForEach(project.clips, id: \.self) { c in
                            Button { set { $0.clip = c }; choosingClip = false } label: {
                                VStack(spacing: 3) {
                                    thumb(c).frame(width: 128, height: 72).clipShape(RoundedRectangle(cornerRadius: 7))
                                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(mine.clip == c && !mine.auto ? Color.accentColor : .clear, lineWidth: 3))
                                    Text(LoopVideo.sceneName(project, c)).font(.caption)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(width: 440).frame(maxHeight: 300)
                HStack {
                    Button("Auto (next clip in turn)") { set { $0.clip = nil }; choosingClip = false }.disabled(mine.auto)
                    Spacer()
                    Button { choosingClip = false; model.loopClipForSong = track.id } label: { Label("Make a new clip for this song", systemImage: "plus") }.disabled(working)
                }
            }.padding(16)
        }
    }
    @ViewBuilder func thumb(_ c: String?) -> some View {
        ZStack { Color.black; if let c, let d = model.loopDir, let t = LoopVideo.clipThumbnail(c, dir: d) { Thumb(file: t) } }
    }

    var repeatMenu: some View {
        Menu {
            Section("Play it") {
                choice(.once, "Once (no repeat)")
                ForEach([2, 3, 4, 5, 6, 8, 10], id: \.self) { n in choice(.times(n), "\(n) times in a row") }
            }
            Section("Repeat it for") {
                ForEach([5.0, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { m in choice(.minutes(m), TrackRepeat.minutes(m).label) }
                choice(.scene, "As long as its scene (\(Int(project.sceneMinutes)) min)")
            }
            Divider()
            Button("Use “\(track.repeatMode.label)” for every song") { model.editLoop { p in for k in p.tracks.indices { p.tracks[k].repeatMode = track.repeatMode } } }
        } label: {
            Label(track.repeatMode == .once ? "Repeat" : "Repeat: \(track.repeatMode == .scene ? "scene (\(Int(project.sceneMinutes)) min)" : track.repeatMode.label)",
                  systemImage: track.repeatMode == .once ? "repeat" : "repeat.circle.fill")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Play this song several times in a row, or for a set time, before the next song (or before the playlist starts again). Repeats join its end to its start smoothly; a set time that ends in the middle of the song fades it out at a quiet moment and blends straight into what comes next.")
    }
    func choice(_ r: TrackRepeat, _ text: String) -> some View {
        Button { set { $0.repeatMode = r } } label: { if track.repeatMode == r { Label(text, systemImage: "checkmark") } else { Text(text) } }
    }
}

enum LoopTrackTime {
    static func string(_ s: Double) -> String { let t = Int(s.rounded()); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }
}
