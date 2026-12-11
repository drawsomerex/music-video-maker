// "Design your thumbnail": a big live preview you click and drag, with a short list of friendly choices beside it.
// One screen for both video types and both designs: it is opened from the "For YouTube" row (YouTubeFilesRow).
import SwiftUI
import AppKit
import MVCore

struct ThumbnailStudio: View {
    @StateObject var model: ThumbnailStudioModel
    @Environment(\.dismiss) private var dismiss
    @State private var askClose = false
    @AppStorage("thumbHintStep", store: Updater.defaults) private var hintStep = 0          // how many of the first-time tips were seen
    @FocusState private var canvasFocus: Bool

    init(source: ThumbnailStudioSource) { _model = StateObject(wrappedValue: ThumbnailStudioModel(source: source)) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(alignment: .top, spacing: 0) {
                left.frame(minWidth: 640, maxWidth: .infinity)
                Divider()
                ThumbnailPanels(model: model).frame(width: 390)
            }
        }
        .frame(minWidth: 1080, idealWidth: 1120, minHeight: 700, idealHeight: 760)
        .confirmationDialog("Keep your changes?", isPresented: $askClose, titleVisibility: .visible) {
            Button("Keep my changes") { finish(save: true) }
            Button("Throw them away", role: .destructive) { dismiss() }
            Button("Keep working", role: .cancel) {}
        } message: { Text("You changed the thumbnail since you opened this.") }
        .alert("Note", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) { Button("OK") {} } message: { Text(model.notice ?? "") }
        .onAppear { if Updater.env["MV_DEMO_THUMB"] == "practice" { model.enterPractice() } }
    }

    func finish(save: Bool) {
        if save && !model.practice { let r = model.resultToSave; model.source.save(r.0, r.1) }
        model.cancelDemo(); dismiss()
    }

    // MARK: header
    var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Design your thumbnail").font(.title2.weight(.semibold))
                Text(model.practice ? "Practice picture: play freely, nothing here is saved." : "Click anything in the picture, then drag it. Everything can be undone.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.disabled(!model.canUndo).keyboardShortcut("z", modifiers: .command)
                .help("Takes back your last change. You can press it again and again (Command-Z).")
            Button { model.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }.disabled(!model.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
                .help("Brings back a change you just undid (Shift-Command-Z).")
            Button { model.startAgain() } label: { Label("Start again", systemImage: "arrow.counterclockwise") }
                .help("Puts the thumbnail back to the app's own design, with the app's own words. You can still undo it.")
            Menu {
                Button(model.practice ? "Back to my thumbnail" : "Try it on a practice picture") { model.practice ? model.leavePractice() : model.enterPractice() }
                Button("Watch a short demo") { model.runDemo() }
                Button("Show the tips again") { hintStep = 0 }
            } label: { Label("Help me learn", systemImage: "questionmark.circle") }.menuStyle(.borderlessButton).fixedSize()
                .help("Try the editor on a practice picture (never saved), watch a short demo, or see the first-time tips again.")
            Button("Cancel") { model.changed ? (askClose = true) : dismiss() }.keyboardShortcut(.cancelAction)
                .help("Close without saving. If you changed something, you are asked first.")
            if model.practice {
                Button("Back to my thumbnail") { model.leavePractice() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).help("Leaves the practice picture and returns to your real thumbnail.")
            } else {
                Button("Done") { finish(save: true) }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .help("Saves your design with this video and draws the thumbnail file again.")
            }
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: the picture on the left
    var left: some View {
        VStack(alignment: .leading, spacing: 10) {
            ThumbnailCanvas(model: model, hintStep: $hintStep).frame(minHeight: 300)
            selectedBar
            guideBar
            HowItWillLook(model: model)
            Spacer(minLength: 0)
        }.padding(14)
    }

    /// What is selected, with the two things you most want to do to it.
    var selectedBar: some View {
        HStack(spacing: 10) {
            if let id = model.selection, id != "picture" {
                Image(systemName: "hand.point.up.left.fill").foregroundStyle(.tint)
                Text("Selected: \(model.name(of: id))").font(.callout.weight(.semibold))
                Button { model.scaleSelected(1 / 1.15) } label: { Label("Smaller", systemImage: "minus.magnifyingglass") }.help("Makes this a little smaller. You can also pull the round dot at its corner.")
                Button { model.scaleSelected(1.15) } label: { Label("Bigger", systemImage: "plus.magnifyingglass") }.help("Makes this a little bigger. You can also pull the round dot at its corner.")
                Button { model.resetThis(id) } label: { Label("Reset this", systemImage: "arrow.counterclockwise") }.help("Puts just this piece back where the design puts it, looking the way it normally does. Nothing else changes.")
                if id.hasPrefix("text:") || id.hasPrefix("sticker:") || id == "logo" {
                    Button(role: .destructive) { model.removeSelected() } label: { Label("Remove", systemImage: "trash") }.help("Takes this off the thumbnail.")
                }
                Text("Arrow keys move it a little.").font(.caption).foregroundStyle(.secondary)
            } else if model.selection == "picture" {
                Image(systemName: "photo").foregroundStyle(.tint)
                Text("Drag the picture to move it. Use Closer in “Picture” to zoom.").font(.callout)
                Button { model.resetThis("picture") } label: { Label("Reset this", systemImage: "arrow.counterclockwise") }.help("Puts the picture back: no zoom, centred, not flipped.")
            } else {
                Image(systemName: "cursorarrow.click.2").foregroundStyle(.secondary)
                Text("Click the words, logo or a shape to select it, then drag it. Drag the picture itself to move the picture.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.controlSize(.small).frame(height: 24)
    }

    var guideBar: some View {
        HStack(spacing: 16) {
            Toggle("Show YouTube's safe area", isOn: $model.showSafeArea).toggleStyle(.checkbox)
                .help("Draws guides on the preview only (never in the saved thumbnail): the dotted line is the edge phones and TVs may trim, and the hatched corner is where YouTube shows the video's length.")
            Toggle("Snap to guides", isOn: $model.snapOn).toggleStyle(.checkbox)
                .help("While you drag, things click into the middle, the thirds, the safe edge and the edges of other pieces. Yellow lines show where.")
            Spacer()
            if let p = model.problems.first {
                Label(p.message, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).lineLimit(2).help("A friendly warning about how this will look when the thumbnail is small. It does not stop you saving.")
                Button("Fix it") { model.fixReadability() }.controlSize(.small).help("Makes the words easier to read: a darker shade behind them, an outline, and a slightly bigger title. Undo if you prefer it as it was.")
            } else if model.output != nil {
                Label("Easy to read, even when small", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green).help("Checked at the size of a small YouTube search result.")
            }
        }.font(.callout)
    }
}

// MARK: the live picture you click and drag

struct ThumbnailCanvas: View {
    @ObservedObject var model: ThumbnailStudioModel
    @Binding var hintStep: Int
    @State private var dragging = false
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height * 16 / 9), h = w * 9 / 16
            ZStack(alignment: .topLeading) {
                if let o = model.output {
                    Image(decorative: o.image, scale: 1).resizable().interpolation(.high).frame(width: w, height: h)
                } else {
                    Rectangle().fill(Color.primary.opacity(0.06)).frame(width: w, height: h).overlay(model.hasPicture ? AnyView(ProgressView()) : AnyView(Text("No picture yet").foregroundStyle(.secondary)))
                }
                overlays(w: w, h: h)
                if let g = model.ghost { GhostPointer().position(x: g.x * w, y: g.y * h).allowsHitTesting(false) }
                coach(w: w, h: h)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.25)))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let p = CGPoint(x: v.location.x / w, y: v.location.y / h)
                if !dragging { dragging = true; model.cancelDemo(); model.beginDrag(at: CGPoint(x: v.startLocation.x / w, y: v.startLocation.y / h), canvas: CGSize(width: w, height: h)) }
                model.continueDrag(to: p, canvas: CGSize(width: w, height: h))
            }.onEnded { v in
                let tiny = hypot(v.translation.width, v.translation.height) < 3
                model.endDrag(); dragging = false
                if tiny && model.selection == "picture" { model.selection = nil }
                if tiny && model.selection != nil && hintStep == 0 { hintStep = 1 }
            })
            .focusable().focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat]) { press in
                guard let id = model.selection, id != "picture" else { return .ignored }
                let step = press.modifiers.contains(.shift) ? 0.02 : 0.004
                switch press.key {
                case .leftArrow: model.nudge(id, dx: -step, dy: 0)
                case .rightArrow: model.nudge(id, dx: step, dy: 0)
                case .upArrow: model.nudge(id, dx: 0, dy: -step)
                case .downArrow: model.nudge(id, dx: 0, dy: step)
                case .delete, .deleteForward: if id.hasPrefix("text:") || id.hasPrefix("sticker:") { model.removeSelected() } else { return .ignored }
                case .escape: model.selection = nil
                default: return .ignored
                }
                return .handled
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
            .help("This is the real thumbnail, drawn live. Click a piece to select it and drag to move it. Pull the round dot at its corner to resize. Drag the picture itself to move the picture.")
        }
    }

    @ViewBuilder func overlays(w: Double, h: Double) -> some View {
        if model.showSafeArea {
            let s = ThumbnailGuides.safeArea
            Rectangle().stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(.white.opacity(0.75)).frame(width: s.width * w, height: s.height * h).offset(x: s.minX * w, y: s.minY * h).allowsHitTesting(false)
            let d = ThumbnailGuides.durationBadge
            ZStack {
                Rectangle().fill(Color.black.opacity(0.35)); Rectangle().stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Text("length label").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
            }.frame(width: d.width * w, height: d.height * h).offset(x: d.minX * w, y: d.minY * h).allowsHitTesting(false)
        }
        if let gx = model.guides.x { Rectangle().fill(Color.yellow).frame(width: 1.5, height: h).offset(x: gx * w).allowsHitTesting(false) }
        if let gy = model.guides.y { Rectangle().fill(Color.yellow).frame(width: w, height: 1.5).offset(y: gy * h).allowsHitTesting(false) }
        if let id = model.selection, id != "picture", let f = model.output?.frames[id] {
            let r = CGRect(x: f.minX * w, y: f.minY * h, width: f.width * w, height: f.height * h).insetBy(dx: -3, dy: -3)
            Rectangle().stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 3])).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false)
            ForEach(0..<3, id: \.self) { i in
                let pts = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)]
                Circle().fill(Color.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2)).frame(width: 9, height: 9).position(pts[i]).allowsHitTesting(false)
            }
            Circle().fill(Color.accentColor).overlay(Circle().stroke(Color.white, lineWidth: 2)).frame(width: 15, height: 15).position(x: f.maxX * w + 3, y: f.maxY * h + 3).allowsHitTesting(false)
        }
    }

    // MARK: first-time tips
    @ViewBuilder func coach(w: Double, h: Double) -> some View {
        if hintStep < 3, model.output != nil, !model.practice || model.demoCaption == nil {
            let tips = [("Move anything", "Click the words, then drag them where you like. The yellow lines help you line things up.", "title", false),
                        ("Make it bigger or smaller", "Pull the round dot at a corner of the selected piece. Or use the Bigger and Smaller buttons.", "title", true),
                        ("Try a look", "Click a look on the right to see your own picture and words in it. Undo is always one click away.", "", false)]
            let t = tips[hintStep]
            if let f = model.output?.frames[t.2] {
                let c = t.3 ? CGPoint(x: f.maxX * w, y: f.maxY * h) : CGPoint(x: f.midX * w, y: f.midY * h), r = t.3 ? 20.0 : min(f.width * w, 150) / 2 + 16
                Circle().stroke(Color.yellow, lineWidth: 3).frame(width: r * 2, height: r * 2).scaleEffect(pulse ? 1.12 : 0.92).opacity(pulse ? 1 : 0.45).position(c).allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Tip \(hintStep + 1) of 3: \(t.0)").font(.headline)
                Text(t.1).font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack { Button("Got it") { hintStep += 1 }.buttonStyle(.borderedProminent).controlSize(.small); Button("Skip the tips") { hintStep = 3 }.controlSize(.small); Spacer() }
            }
            .padding(10).frame(width: min(300, w - 20)).background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial)).shadow(radius: 6)
            .position(x: w / 2, y: h - 62)
        }
        if let cap = model.demoCaption {
            Text(cap).font(.headline).padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(.regularMaterial)).shadow(radius: 4).position(x: w / 2, y: h - 28).allowsHitTesting(false)
        }
    }
}

struct GhostPointer: View {
    var body: some View {
        Image(systemName: "cursorarrow").font(.system(size: 30)).foregroundStyle(.white).shadow(color: .black, radius: 2).overlay(Image(systemName: "cursorarrow").font(.system(size: 30)).foregroundStyle(.black).opacity(0.0))
            .offset(x: 10, y: 14)
    }
}

// MARK: how it will look

/// The same picture as it appears on a computer, on a phone and in a small search result, with YouTube's length label.
struct HowItWillLook: View {
    @ObservedObject var model: ThumbnailStudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How it will look").font(.headline).help("The very same picture at the three sizes people will see. The small one is the real test: can you still read it?")
            HStack(alignment: .top, spacing: 18) {
                card("On a computer", width: 230)
                card("On a phone", width: 190)
                card("In a search result", width: 168)
            }
        }
    }
    func card(_ name: String, width: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ZStack(alignment: .bottomTrailing) {
                if let o = model.output { Image(decorative: o.image, scale: 1).resizable().interpolation(.high).aspectRatio(16 / 9, contentMode: .fit) }
                else { Rectangle().fill(Color.primary.opacity(0.08)).aspectRatio(16 / 9, contentMode: .fit) }
                Text("8:00:00").font(.system(size: max(8, width / 22), weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 3).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.8))).padding(3)
            }.frame(width: width).clipShape(RoundedRectangle(cornerRadius: width > 200 ? 8 : 5))
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .help("\(name): about \(Int(width)) points wide here. YouTube puts the video's length in the corner.")
    }
}
