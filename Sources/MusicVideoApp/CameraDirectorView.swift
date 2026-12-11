// The camera director: choose how the camera moves on a picture, watch it live on your own picture, and make the clip. It replaces the older numbered-dots editor
// (the dots still open: they are read as a "make my own" move). The same view is used by both designs (it sits in the loop clip card, which the New Design's
// Scenes inspector hosts too), so the names and the behaviour are the same everywhere.
import SwiftUI
import MVCore

struct CameraDirectorView: View {
    @EnvironmentObject var model: AppModel
    let picture: String
    @StateObject private var stage = CameraStage()
    @StateObject private var board = CameraTileBoard()
    @State private var selectedKey = 0
    @State private var advanced = false
    @State private var seam: CameraSeamReport?
    @State private var checking = false
    @State private var revision = 0
    @State private var pictureSize = CGSize(width: 1920, height: 1080)

    private var project: LoopProject { model.loopProject ?? LoopProject() }
    private var shot: CameraShot { LoopVideo.cameraShot(project, picture: picture) }
    private var url: URL? { model.loopFile(picture) }
    private var sel: Int { min(selectedKey, shot.keys.count - 1) }
    private var depthOn: Bool { shot.depth.strength > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pick how the camera moves. You watch it on your own picture, right here, as you change it. When you like it, press the button below to make the clip.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            CameraTileGrid(board: board, shot: shot, advanced: $advanced, pick: pick)
            monitorBlock
            shapeBlock
            repeatBlock
            depthBlock
            joinBlock
            DisclosureGroup(isExpanded: $advanced) { advancedBlock.padding(.top, 8) } label: {
                Label("Make my own (advanced): place each stop yourself", systemImage: "slider.horizontal.3").font(.callout.weight(.semibold))
            }.help("Place the stops the camera visits, one by one: where it looks, how close it is, how it tilts, and how long it rests at each stop.")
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
    private func measureDepth(force: Bool) {
        let settings = shot.depth
        Task { if let s = await stage.remeasureDepth(settings: settings, force: force) { var c = shot; c.depth.source = s.source; c.depth.hash = s.hash; apply(c) } }
    }

    // MARK: the monitor
    private var monitorBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Rectangle().fill(.black)
                if CameraRenderer.shared == nil {
                    Text("This Mac can't show the live monitor. The move is still made normally when you press the button below.").font(.callout).foregroundStyle(.white).padding()
                } else {
                    CameraMonitor(stage: stage, revision: revision)
                    if !stage.ready && !stage.failed { ProgressView("Getting your picture ready…").controlSize(.small).foregroundStyle(.white).padding(8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8)) }
                    if stage.failed { Text("The picture could not be shown here.").foregroundStyle(.white) }
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit).frame(maxWidth: 560)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.4)))
            .accessibilityLabel("Live preview of the camera move")
            CameraTimeline(stage: stage, shot: shot, selected: sel, editable: advanced, onSelect: { selectedKey = $0 }, onMoveKey: { i, t in editKey(i) { $0.t = t } }).frame(maxWidth: 560)
            HStack(spacing: 12) {
                Button { stage.togglePlay() } label: { Image(systemName: stage.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34)) }
                    .buttonStyle(.plain).help(stage.playing ? "Pause the preview (or press the space bar)." : "Play the preview.").keyboardShortcut(.space, modifiers: [])
                Picker("", selection: $stage.fast) { Text("Real speed").tag(false); Text("5× faster").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
                    .help("Watch at the speed the video will really have, or five times faster to see the whole move quickly.")
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    Text("\(Int(stage.currentTau)) of \(Int(stage.period)) seconds").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: 560)
        }
    }

    // MARK: how far, how slow, how smooth
    private var shapeBlock: some View {
        let custom = shot.preset == nil
        return VStack(alignment: .leading, spacing: 8) {
            Text("Shape the move").font(.headline)
            sliderRow("How far", demo: .how_far, left: "A little", right: "A lot", value: Binding(get: { shot.amount }, set: { v in apply(shot.rebuilt(amount: v)) }), range: 0...1, disabled: custom,
                      help: custom ? "This only changes a ready-made move. Pick one of the move tiles above." : "How far the camera travels and how close it gets.")
            sliderRow("How slow", demo: .how_slow, left: "Quicker", right: "Slower", value: Binding(get: { shot.seconds }, set: { v in apply(shot.rebuilt(seconds: (v / 5).rounded() * 5)) }), range: 15...120, disabled: false,
                      help: "How long one round takes. Slower is calmer. One round takes \(Int(shot.seconds)) seconds.")
            HStack {
                Text("How smooth").frame(width: 92, alignment: .leading)
                Picker("", selection: Binding(get: { shot.smooth }, set: { v in apply(shot.rebuilt(smooth: v)) })) {
                    ForEach(CameraEase.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380).disabled(shot.repeatMode == .endless)
                    .help(shot.repeatMode == .endless ? "An endless drift is always smooth." : "Steady keeps one speed all the way. Gentle start and stop eases in and out. Very soft glides most.")
                CameraDemoButton(kind: .how_smooth(shot.smooth))
            }
            if let warn = softnessWarning { Label(warn, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Text(summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
    private var summary: String {
        let rig = CameraRig(shot), a = rig.frame(at: 0), b = rig.frame(at: rig.isClosed ? 0.5 : 1)
        let closer = Int(((max(a.zoom, b.zoom) / max(1, min(a.zoom, b.zoom))) - 1) * 100)
        return "One round takes \(Int(shot.seconds)) seconds" + (closer > 3 ? " and the camera ends about \(closer)% closer." : ".")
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
            Text("3D").font(.headline)
            Toggle(isOn: Binding(get: { depthOn }, set: { on in
                var s = shot; s.depth.strength = on ? 0.5 : 0; apply(s)
                if on && s.depth.hash == nil { measureDepth(force: false) }
            })) { Text("Make it 3D: near things move more than far things") }
                .help("Works out what is near and what is far in your picture, so when the camera moves or turns, the picture shifts the way a real place would. Free; nothing is sent anywhere.")
            if depthOn {
                sliderRow("How 3D", demo: .how3D, left: "A little", right: "A lot", value: Binding(get: { shot.depth.strength }, set: { v in var s = shot; s.depth.strength = max(0.05, v); apply(s) }), range: 0...1, disabled: false,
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

    // MARK: make my own
    private var advancedBlock: some View {
        let keys = shot.keys, k = keys[sel]
        return VStack(alignment: .leading, spacing: 10) {
            Text("Drag a numbered stop to choose where the camera looks at that moment. The yellow frame is what it sees. Drag the diamonds under the preview to change when each stop happens.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            CameraRouteMap(picture: url, shot: shot, selected: sel, depth: shot.depth, onSelect: { selectedKey = $0; stage.scrub(to: shot.keys[$0].t) }, onMove: { i, x, y in editKey(i) { $0.x = x; $0.y = y } }).frame(maxWidth: 520)
            Text("Stop \(sel + 1) of \(keys.count)").font(.callout.weight(.semibold))
            keySlider("How close", demo: .closer, value: Binding(get: { k.zoom }, set: { v in editKey(sel) { $0.zoom = v } }), range: 1...3, shown: String(format: "%.1f×", k.zoom), help: "How close the camera is at this stop.")
            keySlider("Tilt the picture", demo: .tilt, value: Binding(get: { k.roll }, set: { v in editKey(sel) { $0.roll = v } }), range: -10...10, shown: String(format: "%.0f°", k.roll), help: "Turns the picture a little to one side.")
            keySlider("Look sideways", demo: .look, value: Binding(get: { k.yaw }, set: { v in editKey(sel) { $0.yaw = v } }), range: -8...8, shown: String(format: "%.0f°", k.yaw), help: depthOn ? "Turns the camera left or right round the scene." : "Turn on 3D above to see this.", disabled: !depthOn)
            keySlider("Look up or down", demo: .look, value: Binding(get: { k.pitch }, set: { v in editKey(sel) { $0.pitch = v } }), range: -8...8, shown: String(format: "%.0f°", k.pitch), help: depthOn ? "Tips the camera up or down round the scene." : "Turn on 3D above to see this.", disabled: !depthOn)
            keySlider("Vertigo zoom", demo: .dolly, value: Binding(get: { k.dolly }, set: { v in editKey(sel) { $0.dolly = v } }), range: 0...1, shown: "\(Int(k.dolly * 100))%", help: depthOn ? "The lens widens as the camera moves in." : "Turn on 3D above to see this.", disabled: !depthOn)
            keySlider("Rest here", demo: .how_slow, value: Binding(get: { k.hold }, set: { v in editKey(sel) { $0.hold = v } }), range: 0...0.8, shown: k.hold < 0.05 ? "no" : (k.hold < 0.4 ? "a little" : "a lot"), help: "How long the camera stays still at this stop before it moves on.", disabled: shot.repeatMode == .endless)
            HStack {
                Text("Slows into this stop").frame(width: 130, alignment: .leading)
                Picker("", selection: Binding(get: { k.ease }, set: { v in editKey(sel) { $0.ease = v } })) { ForEach(CameraEase.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380).disabled(shot.repeatMode == .endless)
                    .help("How the camera moves away from this stop.")
            }
            HStack(spacing: 10) {
                Button { addKey() } label: { Label("Add a stop here", systemImage: "plus.circle") }.help("Adds a stop where the playhead is now, with the camera exactly as you see it.")
                Button { removeKey() } label: { Label("Remove this stop", systemImage: "minus.circle") }.disabled(keys.count <= 2).help("Takes this stop out. At least two stops stay.")
                Button { pick(.driftRight); selectedKey = 0 } label: { Text("Start again") }.help("Goes back to a gentle drift you can change.")
            }
        }
    }
    private func keySlider(_ title: String, demo: CameraDemoKind, value: Binding<Double>, range: ClosedRange<Double>, shown: String, help: String, disabled: Bool = false) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Slider(value: value, in: range).frame(maxWidth: 260).disabled(disabled).help(help)
            Text(shown).font(.callout.monospacedDigit()).frame(width: 60, alignment: .leading)
            CameraDemoButton(kind: demo)
        }
    }
    private func addKey() {
        var s = shot
        let rig = CameraRig(s), u = min(0.98, max(0.02, stage.playhead))
        let f = rig.frame(at: u)
        var key = CameraKey(t: u, x: f.x, y: f.y, zoom: f.zoom, roll: f.roll, yaw: f.yaw, pitch: f.pitch, dolly: f.dolly, ease: s.smooth)
        if s.keys.contains(where: { abs($0.t - u) < 0.03 }) { key.t = min(0.97, (s.keys.map(\.t).filter { $0 > u }.min() ?? 1) * 0.5 + u * 0.5) }
        s.keys.append(key); s.preset = nil
        apply(s)
        selectedKey = shot.keys.firstIndex { abs($0.t - key.t) < 0.005 } ?? sel
    }
    private func removeKey() {
        guard shot.keys.count > 2 else { return }
        var s = shot; s.keys.remove(at: sel); s.preset = nil; apply(s); selectedKey = max(0, sel - 1)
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
    @Binding var advanced: Bool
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
                }.buttonStyle(.plain).help("\(p.title): \(p.caption)" + (p.usesDepth ? " It looks best with 3D, which is switched on for you." : ""))
            }
            Button { advanced.toggle() } label: {
                VStack(spacing: 6) {
                    Image(systemName: "pencil.and.ruler").font(.system(size: 28))
                    Text("Make my own").font(.callout.weight(.semibold))
                    Text("Place every stop yourself.").font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 18)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(shot.preset == nil ? Color.accentColor : .secondary.opacity(0.4), lineWidth: shot.preset == nil ? 3 : 1))
            }.buttonStyle(.plain).help("Open the stop-by-stop editor below.")
        }
    }
}

// MARK: the timeline

private struct CameraTimeline: View {
    @ObservedObject var stage: CameraStage
    let shot: CameraShot
    let selected: Int
    let editable: Bool
    let onSelect: (Int) -> Void
    let onMoveKey: (Int, Double) -> Void
    @State private var dragging: Int?
    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width - 28
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.25)).frame(height: 8).padding(.horizontal, 14)
                if shot.repeatMode == .oneWayBlend {
                    let f = shot.blendSeconds / shot.seconds
                    Capsule().fill(Color.orange.opacity(0.45)).frame(width: max(4, W * f), height: 8).offset(x: 14 + W * (1 - f)).help("The soft blend: the end dissolves into the start here.")
                }
                ForEach(Array(shot.keys.enumerated()), id: \.offset) { i, k in
                    Image(systemName: "diamond.fill").font(.system(size: i == selected ? 26 : 20)).foregroundStyle(i == selected ? Color.yellow : Color.white)
                        .shadow(radius: 1.5).overlay(Text("\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundColor(.black))
                        .position(x: 14 + W * k.t, y: 22)
                }
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !stage.playing)) { _ in
                    Rectangle().fill(Color.accentColor).frame(width: 3, height: 36).position(x: 14 + W * stage.playhead, y: 22)
                }
            }
            .frame(height: 44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let u = min(1, max(0, (g.location.x - 14) / max(1, W)))
                if dragging == nil, editable, let near = shot.keys.enumerated().min(by: { abs($0.element.t - u) < abs($1.element.t - u) }), abs(14 + W * near.element.t - g.location.x) < 16, near.offset > 0 { dragging = near.offset; onSelect(near.offset) }
                if let d = dragging {
                    let lo = shot.keys[d - 1].t + 0.02, hi = d + 1 < shot.keys.count ? shot.keys[d + 1].t - 0.02 : (shot.repeatMode == .oneWayBlend ? 1 : 0.98)
                    if hi > lo { onMoveKey(d, min(hi, max(lo, u))) }
                } else { stage.scrub(to: u) }
            }.onEnded { _ in dragging = nil })
        }.frame(height: 44)
        .help("Drag along the bar to jump to any moment. Each diamond is one stop of the camera." + (editable ? " Drag a diamond to change when that stop happens." : ""))
    }
}

// MARK: the route map (make my own)

private struct CameraRouteMap: View {
    let picture: URL?
    let shot: CameraShot
    let selected: Int
    let depth: CameraDepth
    let onSelect: (Int) -> Void
    let onMove: (Int, Double, Double) -> Void
    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let rig = CameraRig(shot)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.black)
                if let u = picture, let img = NSImage(contentsOf: u) { Image(nsImage: img).resizable().scaledToFit().frame(width: W, height: H) }
                Path { r in
                    for k in 0...90 {
                        let v = rig.frame(at: Double(k) / 90).view(w: W, h: H, depthStrength: depth.strength, focus: depth.focus)
                        let p = CGPoint(x: v.cx, y: v.cy); k == 0 ? r.move(to: p) : r.addLine(to: p)
                    }
                }.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [5, 4])).shadow(radius: 1)
                let kf = shot.keys[selected], kv = CameraFrame(x: kf.x, y: kf.y, zoom: kf.zoom, roll: kf.roll, yaw: kf.yaw, pitch: kf.pitch).view(w: W, h: H, depthStrength: depth.strength, focus: depth.focus)
                Rectangle().stroke(Color.yellow, lineWidth: 2).frame(width: W / kv.zoom, height: H / kv.zoom).rotationEffect(.degrees(kf.roll)).position(x: kv.cx, y: kv.cy)
                ForEach(Array(shot.keys.enumerated()), id: \.offset) { i, k in
                    let v = CameraFrame(x: k.x, y: k.y, zoom: k.zoom, roll: k.roll, yaw: k.yaw, pitch: k.pitch).view(w: W, h: H, depthStrength: depth.strength, focus: depth.focus)
                    ZStack {
                        Circle().fill(i == selected ? Color.yellow : Color.white).frame(width: 28, height: 28).shadow(radius: 2)
                        Text("\(i + 1)").font(.callout.weight(.bold)).foregroundStyle(.black)
                    }.position(x: v.cx, y: v.cy)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("route")).onChanged { g in
                        onSelect(i)
                        let hx = W / (2 * v.zoom), hy = H / (2 * v.zoom)
                        let nx = hx >= W / 2 - 0.5 ? 0.5 : (g.location.x - hx) / (W - 2 * hx), ny = hy >= H / 2 - 0.5 ? 0.5 : (g.location.y - hy) / (H - 2 * hy)
                        onMove(i, min(1, max(0, nx)), min(1, max(0, ny)))
                    })
                }
            }
            .coordinateSpace(name: "route").clipShape(RoundedRectangle(cornerRadius: 6))
        }.aspectRatio(16.0 / 9.0, contentMode: .fit)
        .help("The whole picture. The dashed line is the route of the camera, the yellow frame is what it sees at the chosen stop. If the picture is not zoomed in, there is nowhere to move: raise “How close” first.")
    }
}
