// The camera director: set up the camera like a director of photography. A big live monitor on your own picture, a timeline under it with numbered stops at exact
// seconds, and for each stop where the camera looks, how close it is, how it turns and how much 3D shows. Ready-made moves are only starting points that fill in
// the stops. The same view is used by both designs (it sits in the loop clip card, which the New Design's Scenes inspector hosts too).
import SwiftUI
import MVCore

struct CameraDirectorView: View {
    @EnvironmentObject var model: AppModel
    let picture: String
    @StateObject private var stage = CameraStage()
    @StateObject private var board = CameraTileBoard()
    @State private var selectedKey = 0
    @State private var seam: CameraSeamReport?
    @State private var checking = false
    @State private var revision = 0
    @State private var pictureSize = CGSize(width: 1920, height: 1080)
    @State private var dragStart: CameraKey?

    private var project: LoopProject { model.loopProject ?? LoopProject() }
    private var shot: CameraShot { LoopVideo.cameraShot(project, picture: picture) }
    private var url: URL? { model.loopFile(picture) }
    private var sel: Int { min(selectedKey, shot.keys.count - 1) }
    private var depthOn: Bool { shot.depth.strength > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Text("Set up the camera like a film director. Watch your picture below, put numbered stops on the timeline at the exact seconds you want, and choose where the camera is at each stop. The camera glides from one stop to the next.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                CameraDemoButton(kind: .timeline)
            }
            monitorBlock
            stopsBlock
            depthBlock.padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.08)))
            repeatBlock
            joinBlock
            startersBlock
        }
        .onChange(of: shot, initial: true) { _, s in stage.shot = s; revision += 1; stage.requestDraw() }
        .task(id: picture) {
            guard let u = url else { return }
            if let size = pixelSize(u) { pictureSize = size }
            await stage.load(picture: u, depthSettings: shot.depth)
            board.start(stage: stage, amount: { stage.shot.amount }, smooth: { stage.shot.smooth }, hover: { nil })
        }
        .onDisappear { board.stop(); stage.joinMode = false }
    }

    // MARK: choosing and changing
    private func apply(_ s: CameraShot) {
        let c = s.cleaned
        model.editLoop { LoopVideo.setCameraShot(&$0, picture: picture, c) }
        seam = nil
    }
    /// A ready-made move only fills in the stops; everything stays editable.
    private func pick(_ p: CameraPreset) {
        var s = CameraShot.preset(p, amount: shot.amount, smooth: shot.smooth)
        s.depth = CameraDepth(strength: max(s.depth.strength, shot.depth.strength), focus: shot.depth.focus, source: shot.depth.source, hash: shot.depth.hash)
        if p.usesDepth && !stage.ready { s.depth.strength = 0 }
        apply(s); selectedKey = 0; stage.scrub(to: 0)
        if s.depth.strength > 0 && s.depth.hash == nil { measureDepth(force: false) }
    }
    private func editKey(_ i: Int, _ f: (inout CameraKey) -> Void) {
        var s = shot; guard s.keys.indices.contains(i) else { return }
        f(&s.keys[i]); s.preset = nil; apply(s)
    }
    private func select(_ i: Int) { selectedKey = i; stage.scrub(to: shot.keys[min(i, shot.keys.count - 1)].t) }
    private func measureDepth(force: Bool) {
        let settings = shot.depth
        Task { if let s = await stage.remeasureDepth(settings: settings, force: force) { var c = shot; c.depth.source = s.source; c.depth.hash = s.hash; apply(c) } }
    }

    // MARK: the monitor
    private var monitorBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                ZStack {
                    Rectangle().fill(.black)
                    if CameraRenderer.shared == nil {
                        Text("This Mac can't show the live monitor. The move is still made normally when you press the button below.").font(.callout).foregroundStyle(.white).padding()
                    } else {
                        CameraMonitor(stage: stage, revision: revision)
                        if !stage.ready && !stage.failed { ProgressView("Getting your picture ready…").controlSize(.small).foregroundStyle(.white).padding(8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8)) }
                        if stage.failed { Text("The picture could not be shown here.").foregroundStyle(.white) }
                        Color.clear.contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 1).onChanged { g in frameDrag(g.translation, geo.size) }.onEnded { _ in dragStart = nil })
                        ScrollZoomCatcher { dy in
                            editKey(sel) { $0.zoom = min(3, max(1, $0.zoom * exp(dy * 0.01))) }
                        }.allowsHitTesting(false)
                        if depthOn {
                            VStack { HStack {
                                Picker("", selection: $stage.flatPreview) { Text("3D on").tag(false); Text("3D off").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 150)
                                    .onChange(of: stage.flatPreview) { _, _ in stage.requestDraw() }
                                    .help("Compare: switch the 3D off and on again in the monitor to see what it adds. This only changes the preview, not your clip.")
                                CameraDemoButton(kind: .how3D)
                                Spacer() }.padding(8); Spacer() }
                        }
                        VStack { Spacer(); HStack { Spacer(); Text(String(format: "Stop %d  ·  %.1f s", sel + 1, shot.time(of: sel))).font(.caption.monospacedDigit()).foregroundStyle(.white).padding(6).background(.black.opacity(0.55), in: Capsule()).padding(8) } }.allowsHitTesting(false)
                    }
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit).frame(maxWidth: 820)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.4)))
            .accessibilityLabel("Live preview of the camera move")
            .help("Your picture as the camera sees it. Drag the picture to choose where the camera looks at the chosen stop. Scroll, or use the “How close” slider, to come closer.")
            Text("Drag the picture to place the camera at the chosen stop. Scroll over it to come closer or go back.").font(.caption).foregroundStyle(.secondary)
            CameraTimeline(stage: stage, shot: shot, selected: sel, onSelect: select, onMoveKey: { i, sec in apply(shot.settingTime(i, (sec * 10).rounded() / 10)) }).frame(maxWidth: 820)
            HStack(spacing: 12) {
                Button { stage.togglePlay() } label: { Image(systemName: stage.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34)) }
                    .buttonStyle(.plain).help(stage.playing ? "Pause the preview (or press the space bar)." : "Play the preview.").keyboardShortcut(.space, modifiers: [])
                Picker("", selection: $stage.fast) { Text("Real speed").tag(false); Text("5× faster").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
                    .help("Watch at the speed the video will really have, or five times faster to see the whole move quickly.")
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                    Text(String(format: "%.1f of %d seconds", stage.currentTau, Int(shot.seconds))).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: 820)
        }
    }
    /// Dragging on the monitor moves the camera at the chosen stop (the picture follows the hand).
    private func frameDrag(_ t: CGSize, _ size: CGSize) {
        if dragStart == nil {
            dragStart = shot.keys[sel]
            if stage.playing { stage.togglePlay() }
            stage.scrub(to: shot.keys[sel].t)
        }
        guard let k0 = dragStart, size.width > 1, size.height > 1 else { return }
        let room = max(0.08, k0.zoom - 1)
        editKey(sel) { k in
            k.x = min(1, max(0, k0.x - Double(t.width / size.width) / room))
            k.y = min(1, max(0, k0.y - Double(t.height / size.height) / room))
        }
    }

    // MARK: the stops
    private var stopsBlock: some View {
        let keys = shot.keys, k = keys[sel], i = sel
        let nextT = i + 1 < keys.count ? keys[i + 1].t : 1
        let room = max(0, (nextT - k.t) * shot.seconds - 0.2)
        let canHold = shot.repeatMode != .endless && (i + 1 < keys.count || shot.repeatMode != .oneWayBlend) && room > 0.3
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Stops").font(.headline)
                CameraDemoButton(kind: .timeline)
            }
            HStack(spacing: 8) {
                Button { let r = shot.addingStop(atSeconds: stage.currentTau); apply(r.shot); select(r.index) } label: { Label("Add a stop here", systemImage: "plus.circle") }
                    .help("Adds a new stop where the playhead is now, with the camera exactly as you see it.")
                Button { let r = shot.duplicating(sel); apply(r.shot); select(r.index) } label: { Label("Copy this stop", systemImage: "plus.square.on.square") }
                    .help("Makes another stop just like this one, a little later.")
                Button { apply(shot.removingStop(sel)); select(max(0, sel - 1)) } label: { Label("Remove", systemImage: "minus.circle") }.disabled(keys.count <= 2)
                    .help("Takes this stop out. At least two stops stay.")
                Button { apply(shot.settingTime(sel, shot.time(of: sel) - 0.5)); select(sel) } label: { Label("Earlier", systemImage: "arrow.left") }.disabled(sel == 0)
                    .help("Moves this stop half a second earlier.")
                Button { apply(shot.settingTime(sel, shot.time(of: sel) + 0.5)); select(sel) } label: { Label("Later", systemImage: "arrow.right") }.disabled(sel == 0)
                    .help("Moves this stop half a second later.")
            }
            HStack {
                Text("How long is the clip").frame(width: 150, alignment: .leading)
                Slider(value: Binding(get: { shot.seconds }, set: { v in apply(shot.rebuilt(seconds: (v / 5).rounded() * 5)) }), in: 10...120).frame(maxWidth: 320)
                    .help("The whole clip, in seconds. The stops keep their place along it: a stop at the middle stays at the middle.")
                Text("\(Int(shot.seconds)) seconds").font(.callout.monospacedDigit()).frame(width: 90, alignment: .leading)
                CameraDemoButton(kind: .how_slow)
            }
            Text("Stop \(i + 1) of \(keys.count)").font(.callout.weight(.semibold))
            HStack {
                Text("Happens at").frame(width: 150, alignment: .leading)
                TextField("", value: Binding(get: { (shot.time(of: sel) * 10).rounded() / 10 }, set: { v in apply(shot.settingTime(sel, v)) }), format: .number.precision(.fractionLength(0...1)))
                    .frame(width: 70).multilineTextAlignment(.trailing).disabled(sel == 0)
                    .help(sel == 0 ? "The first stop is always at the very start." : "The exact second this stop happens. You can also drag the numbered marker on the timeline.")
                Text("seconds").foregroundStyle(.secondary)
            }
            keySlider("How close", demo: .closer, value: Binding(get: { k.zoom }, set: { v in editKey(sel) { $0.zoom = v } }), range: 1...3, shown: String(format: "%.1f×", k.zoom), help: "How close the camera is at this stop. 1 shows the whole picture.")
            keySlider("Left or right", demo: .closer, value: Binding(get: { k.x }, set: { v in editKey(sel) { $0.x = v } }), range: 0...1, shown: k.x < 0.4 ? "left" : (k.x > 0.6 ? "right" : "middle"), help: "Where the camera looks across the picture. You can also drag the picture above. This only has room when the camera is closer than 1×.", disabled: k.zoom < 1.03)
            keySlider("Up or down", demo: .closer, value: Binding(get: { k.y }, set: { v in editKey(sel) { $0.y = v } }), range: 0...1, shown: k.y < 0.4 ? "up" : (k.y > 0.6 ? "down" : "middle"), help: "Where the camera looks up and down the picture.", disabled: k.zoom < 1.03)
            keySlider("Tilt the picture", demo: .tilt, value: Binding(get: { k.roll }, set: { v in editKey(sel) { $0.roll = v } }), range: -10...10, shown: String(format: "%.0f°", k.roll), help: "Turns the picture a little to one side, like tilting your head.")
            Text("3D camera at this stop").font(.callout.weight(.semibold)).padding(.top, 2)
            if !depthOn { Label("Switch on “Make it 3D” below to use these.", systemImage: "cube").font(.callout).foregroundStyle(.secondary) }
            keySlider("Turn left or right", demo: .look, value: Binding(get: { k.yaw }, set: { v in editKey(sel) { $0.yaw = v } }), range: -8...8, shown: String(format: "%.0f°", k.yaw), help: "Swings the camera round the scene, left or right. Near things slide more than far ones.", disabled: !depthOn)
            keySlider("Tip up or down", demo: .look, value: Binding(get: { k.pitch }, set: { v in editKey(sel) { $0.pitch = v } }), range: -8...8, shown: String(format: "%.0f°", k.pitch), help: "Tips the camera up or down round the scene.", disabled: !depthOn)
            keySlider("Vertigo zoom", demo: .dolly, value: Binding(get: { k.dolly }, set: { v in editKey(sel) { $0.dolly = v } }), range: 0...1, shown: "\(Int(k.dolly * 100))%", help: "The lens widens as the camera moves in, so the middle stays the same size and the background stretches.", disabled: !depthOn)
            keySlider("How much 3D here", demo: .how3D, value: Binding(get: { k.depthAmount }, set: { v in editKey(sel) { $0.depthAmount = v } }), range: 0...1, shown: "\(Int(k.depthAmount * 100))%", help: "How much of the 3D shows at this stop. Use a little at one stop and a lot at another to grow the effect.", disabled: !depthOn)
            Text("Getting to the next stop").font(.callout.weight(.semibold)).padding(.top, 2)
            HStack {
                Text("How it moves").frame(width: 150, alignment: .leading)
                Picker("", selection: Binding(get: { k.ease }, set: { v in editKey(sel) { $0.ease = v } })) { ForEach(CameraEase.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380).disabled(shot.repeatMode == .endless)
                    .help(shot.repeatMode == .endless ? "An endless drift is always smooth." : "Steady keeps one speed. Gentle start and stop eases in and out. Very soft glides most.")
                CameraDemoButton(kind: .how_smooth(k.ease))
            }
            keySlider("Stay here for", demo: .hold, value: Binding(get: { min(k.holdSeconds, max(0.01, room)) }, set: { v in editKey(sel) { $0.holdSeconds = (v * 2).rounded() / 2 } }), range: 0...max(0.5, room), shown: k.holdSeconds < 0.05 ? "no wait" : String(format: "%.1f s", k.holdSeconds),
                      help: canHold ? "The camera stays still at this stop for this many seconds, then moves on to the next stop." : "There is no next stop to move to from here (or no room before it), so there is nothing to wait for.", disabled: !canHold)
            Text(summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let warn = softnessWarning { Label(warn, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func keySlider(_ title: String, demo: CameraDemoKind, value: Binding<Double>, range: ClosedRange<Double>, shown: String, help: String, disabled: Bool = false) -> some View {
        HStack {
            Text(title).frame(width: 150, alignment: .leading)
            Slider(value: value, in: range).frame(maxWidth: 300).disabled(disabled).help(help)
            Text(shown).font(.callout.monospacedDigit()).frame(width: 70, alignment: .leading)
            CameraDemoButton(kind: demo)
        }
    }
    private var summary: String {
        let ks = shot.keys.enumerated().map { String(format: "stop %d at %.0f s", $0.offset + 1, shot.time(of: $0.offset)) }.joined(separator: ", ")
        return "The clip lasts \(Int(shot.seconds)) seconds: \(ks)."
    }

    // MARK: ready-made moves (starting points) and quick sliders
    private var startersBlock: some View {
        let custom = shot.preset == nil
        return VStack(alignment: .leading, spacing: 8) {
            Text("Start from a ready-made move").font(.headline)
            Text("Pick one to fill in the stops above, then change anything you like. Each tile shows the move on your own picture.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            CameraTileGrid(board: board, shot: shot, pick: pick)
            Text("Quick changes to the whole move").font(.callout.weight(.semibold)).padding(.top, 4)
            sliderRow("How far", demo: .how_far, left: "A little", right: "A lot", value: Binding(get: { shot.amount }, set: { v in apply(shot.rebuilt(amount: v)) }), range: 0...1, disabled: custom,
                      help: custom ? "This only scales a ready-made move. Pick a tile above (this replaces your own stops)." : "How far the camera travels and how close it gets.")
            HStack {
                Text("How smooth").frame(width: 92, alignment: .leading)
                Picker("", selection: Binding(get: { shot.smooth }, set: { v in apply(shot.rebuilt(smooth: v)) })) {
                    ForEach(CameraEase.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380).disabled(shot.repeatMode == .endless)
                    .help(shot.repeatMode == .endless ? "An endless drift is always smooth." : "Sets how every stop eases to the next. Steady keeps one speed all the way. Very soft glides most.")
                CameraDemoButton(kind: .how_smooth(shot.smooth))
            }
        }
    }

    private func sliderRow(_ title: String, demo: CameraDemoKind, left: String, right: String, value: Binding<Double>, range: ClosedRange<Double>, disabled: Bool, help: String) -> some View {
        HStack {
            Text(title).frame(width: 92, alignment: .leading)
            Text(left).font(.caption).foregroundStyle(.secondary)
            Slider(value: value, in: range).frame(maxWidth: 300).disabled(disabled).help(help)
            Text(right).font(.caption).foregroundStyle(.secondary)
            CameraDemoButton(kind: demo)
        }
    }
    private var softnessWarning: String? {
        let zmax = CameraRig(shot).shot.keys.map(\.zoom).max() ?? 1
        let up = zmax * 1920 / max(1, pictureSize.width * (pictureSize.width / pictureSize.height > 16.0 / 9 ? (1080 / pictureSize.height) / (1920 / pictureSize.width) : 1))
        return up > 1.7 ? "A lot of zoom can look a little soft on this picture. “Make highest quality” on the picture first, or a smaller “How far”, keeps it sharp." : nil
    }


    // MARK: repeating
    private var repeatBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("How should it repeat?").font(.headline); CameraDemoButton(kind: .repeatMode(shot.repeatMode)) }
            Text("The long video plays this clip again and again, so the end has to meet the start. Choose how.").font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(CameraRepeat.allCases, id: \.self) { r in
                    Button { apply(shot.withRepeat(r)) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            CameraDemoView(kind: .repeatMode(r)).frame(height: 84).clipShape(RoundedRectangle(cornerRadius: 6))
                            Text(r.title).font(.callout.weight(.semibold))
                            Text(r.explanation).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(8).frame(maxWidth: 200, alignment: .leading)
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(shot.repeatMode == r ? Color.accentColor : .secondary.opacity(0.3), lineWidth: shot.repeatMode == r ? 3 : 1))
                    }.buttonStyle(.plain).help(r.explanation)
                }
            }
        }
    }

    // MARK: 3D
    private var depthBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { depthOn }, set: { on in
                var s = shot; s.depth.strength = on ? 0.5 : 0; apply(s)
                if on && s.depth.hash == nil { measureDepth(force: false) }
            })) { Text("Make it 3D").font(.title3.weight(.semibold)) }
                .help("Works out what is near and what is far in your picture, so when the camera moves or turns, the picture shifts the way a real place would. Free; nothing is sent anywhere.")
            if depthOn {
                Text("3D shows when the camera slides or turns: near things move more than far things. A move that only zooms gets a small gentle sway added so you can see it. Use “3D off / on” on the monitor to compare. Quick 3D is made on this Mac in a moment; Better 3D is cleaner and needs a one-time download.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                sliderRow("How much 3D", demo: .how3D, left: "A little", right: "A lot", value: Binding(get: { shot.depth.strength }, set: { v in var s = shot; s.depth.strength = max(0.05, v); apply(s) }), range: 0...1, disabled: false,
                          help: "How strongly the picture is pulled apart in depth.")
                sliderRow("Keep still", demo: .keepStill, left: "Far", right: "Near", value: Binding(get: { shot.depth.focus }, set: { v in var s = shot; s.depth.focus = v; apply(s) }), range: 0...1, disabled: false,
                          help: "The depth that stays put while nearer things slide one way and farther things the other. Pick the main subject's depth.")
                HStack(alignment: .top, spacing: 12) {
                    if let d = stage.depthImage {
                        VStack(spacing: 2) { Image(decorative: d, scale: 1).resizable().frame(width: 128, height: 72).clipShape(RoundedRectangle(cornerRadius: 4)); Text("near = bright").font(.caption2).foregroundStyle(.secondary) }
                            .help("What the app thinks is near (bright) and far (dark) in your picture.")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        if stage.depthBusy { HStack { ProgressView().controlSize(.small); Text("Working out what is near and far…").font(.callout) } }
                        else if !stage.depthKind.isEmpty { Text("Using: \(stage.depthKind)").font(.callout) }
                        betterThreeD
                    }
                }
            }
        }
    }
    @ViewBuilder private var betterThreeD: some View {
        if let p = stage.modelProgress {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: p).frame(width: 260)
                HStack { Text("Downloading Better 3D… \(Int(p * 100))%").font(.callout.monospacedDigit()); Button("Cancel") { stage.cancelDownload() } }
                Text("About \(DepthModel.approximateMegabytes) MB, one time only. You can keep working.").font(.caption).foregroundStyle(.secondary)
            }
        } else if let e = stage.modelError {
            VStack(alignment: .leading, spacing: 4) {
                Label(e, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { stage.startModelDownload { measureDepth(force: true) } }.help("Starts the download again from where it stopped.")
            }
        } else if !stage.modelInstalled {
            Button { stage.startModelDownload { measureDepth(force: true) } } label: { Label("Get Better 3D (about \(DepthModel.approximateMegabytes) MB, one time)", systemImage: "arrow.down.circle") }
                .help("Downloads a small open depth model (Depth Anything V2 Small, free licence) once, from Hugging Face. It makes the 3D look cleaner. The quick 3D works without it.")
        } else if stage.depthKind != "Better 3D" {
            Button { measureDepth(force: true) } label: { Label("Use Better 3D on this picture", systemImage: "wand.and.stars") }.help("Measures this picture again with the better model installed on this Mac.")
        } else { Text("Better 3D is installed and in use.").font(.caption).foregroundStyle(.secondary) }
    }

    // MARK: the join
    private var joinBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Does it loop smoothly?").font(.headline)
            HStack(spacing: 10) {
                Button { runCheck() } label: { Label(checking ? "Checking…" : "Check the join", systemImage: "checkmark.seal") }.disabled(checking || !stage.ready)
                    .help("Looks at the place where the end of the clip meets its start and tells you if you would notice a jump.")
                Button { stage.playJoin(!stage.joinMode) } label: { Label(stage.joinMode ? "Back to the whole move" : "Play the join", systemImage: stage.joinMode ? "arrow.uturn.backward" : "repeat") }.disabled(!stage.ready)
                    .help("Plays the last two seconds and then the first two seconds, over and over, so you can watch the join yourself.")
            }
            if let r = seam {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(r.ok ? .green : .orange).font(.title3)
                    Text(r.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if !r.ok { Button("Fix it") { apply(CameraRig(shot).fixedForJoin()); runCheck(after: 0.4) }.buttonStyle(.borderedProminent).help("Makes the picture softly dissolve from the end back to the start.") }
                }
            }
        }
    }
    private func runCheck(after delay: Double = 0) {
        guard let sc = stage.scene, let r = CameraRenderer.shared else { return }
        checking = true
        let s = delay > 0 ? CameraRig(shot).fixedForJoin() : shot
        Task.detached(priority: .userInitiated) {
            let report = CameraSeam.check(shot: s, scene: sc, renderer: r)
            await MainActor.run { seam = report; checking = false }
        }
    }

    private func pixelSize(_ u: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? Int) ?? 1
        return o >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }
}

// MARK: the move tiles

private struct CameraTileGrid: View {
    @ObservedObject var board: CameraTileBoard
    let shot: CameraShot
    let pick: (CameraPreset) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
            ForEach(CameraPreset.allCases, id: \.self) { p in
                let on = shot.preset == p.rawValue
                Button { pick(p) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        ZStack {
                            Rectangle().fill(.black.opacity(0.85))
                            if let img = board.images[p] { Image(decorative: img, scale: 1).resizable().scaledToFill() }
                        }.aspectRatio(16.0 / 9.0, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(p.title).font(.callout.weight(.semibold)).lineLimit(1)
                        Text(p.caption).font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(5).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 3))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help("\(p.title): \(p.caption) This fills in the stops; you can change them afterwards." + (p.usesDepth ? " It looks best with 3D, which is switched on for you." : ""))
            }
        }
    }
}

// MARK: the timeline

private struct CameraTimeline: View {
    @ObservedObject var stage: CameraStage
    let shot: CameraShot
    let selected: Int
    let onSelect: (Int) -> Void
    let onMoveKey: (Int, Double) -> Void
    @State private var dragging: Int?
    private let pad: CGFloat = 20
    var body: some View {
        GeometryReader { geo in
            let W = max(1, geo.size.width - 2 * pad), secs = shot.seconds
            let step = [1.0, 2, 5, 10, 15, 30].first { secs / $0 <= 12 } ?? 30
            ZStack(alignment: .topLeading) {
                ForEach(Array(stride(from: 0.0, through: secs, by: step)), id: \.self) { s in
                    VStack(spacing: 1) { Text("\(Int(s))").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary); Rectangle().fill(.secondary.opacity(0.6)).frame(width: 1, height: 5) }
                        .frame(width: 30).position(x: pad + W * s / secs, y: 9)
                }
                Text("seconds").font(.system(size: 9)).foregroundStyle(.secondary).position(x: geo.size.width - 22, y: 9)
                Capsule().fill(.secondary.opacity(0.25)).frame(width: W, height: 10).offset(x: pad, y: 28)
                if shot.repeatMode == .oneWayBlend {
                    let f = shot.blendSeconds / secs
                    Capsule().fill(Color.orange.opacity(0.45)).frame(width: max(4, W * f), height: 10).offset(x: pad + W * (1 - f), y: 28).help("The soft blend: the end dissolves into the start here.")
                }
                ForEach(Array(shot.keys.enumerated()), id: \.offset) { i, k in
                    if k.holdSeconds > 0.05 {
                        Capsule().fill(Color.accentColor.opacity(0.55)).frame(width: max(4, W * k.holdSeconds / secs), height: 10).offset(x: pad + W * k.t, y: 28)
                    }
                }
                ForEach(Array(shot.keys.enumerated()), id: \.offset) { i, k in
                    Image(systemName: "diamond.fill").font(.system(size: i == selected ? 30 : 24)).foregroundStyle(i == selected ? Color.yellow : Color.white)
                        .shadow(radius: 1.5).overlay(Text("\(i + 1)").font(.system(size: 11, weight: .bold)).foregroundColor(.black))
                        .position(x: pad + W * k.t, y: 33)
                }
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !stage.playing)) { _ in
                    Rectangle().fill(Color.red).frame(width: 3, height: 52).position(x: pad + W * stage.playhead, y: 38)
                }.allowsHitTesting(false)
            }
            .frame(height: 64).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let u = min(1, max(0, (g.location.x - pad) / W))
                if dragging == nil, let near = shot.keys.enumerated().min(by: { abs($0.element.t - u) < abs($1.element.t - u) }), abs(pad + W * near.element.t - g.location.x) < 16 {
                    dragging = near.offset; onSelect(near.offset)
                }
                if let d = dragging { if d > 0 { onMoveKey(d, u * secs) } }
                else { stage.scrub(to: u) }
            }.onEnded { _ in dragging = nil })
        }.frame(height: 64)
        .help("The timeline of the whole clip, in seconds. Click or drag along it to jump to any moment (the red line). Each numbered marker is one stop: drag it left or right to choose exactly when it happens. The blue bar after a stop is how long the camera stays there.")
    }
}

/// Catches the scroll wheel while the pointer is over this spot (used to zoom the picture on the monitor).
private struct ScrollZoomCatcher: NSViewRepresentable {
    let onScroll: (Double) -> Void
    func makeNSView(context: Context) -> NSView { let v = CatchView(); v.onScroll = onScroll; return v }
    func updateNSView(_ v: NSView, context: Context) { (v as? CatchView)?.onScroll = onScroll }
    final class CatchView: NSView {
        var onScroll: ((Double) -> Void)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                guard let self, e.window === self.window else { return e }
                let p = self.convert(e.locationInWindow, from: nil)
                guard self.bounds.contains(p) else { return e }
                self.onScroll?(Double(e.scrollingDeltaY)); return nil
            }
        }
        deinit { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}
