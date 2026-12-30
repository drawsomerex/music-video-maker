// The right-hand side of the thumbnail editor: six short sections, one open at a time, in plain words.
import SwiftUI
import AppKit
import MVCore

struct ThumbnailPanels: View {
    @ObservedObject var model: ThumbnailStudioModel
    @State private var lookName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ThumbnailStudioModel.Section.allCases, id: \.self) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        Button { withAnimation(.easeInOut(duration: 0.15)) { model.section = s } } label: {
                            HStack {
                                Image(systemName: icon(s)).frame(width: 22).foregroundStyle(.tint)
                                Text("\(number(s))  \(s.rawValue)").font(.headline)
                                Spacer()
                                Image(systemName: model.section == s ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).help(blurb(s))
                        if model.section == s { content(s).padding(.leading, 4).padding(.bottom, 6) }
                    }
                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(model.section == s ? 0.06 : 0.03)))
                }
            }.padding(12)
        }
    }

    func icon(_ s: ThumbnailStudioModel.Section) -> String {
        switch s { case .look: return "square.grid.2x2"; case .words: return "textformat"; case .picture: return "photo"; case .light: return "sun.max"; case .extras: return "star.square"; case .saved: return "heart" }
    }
    func number(_ s: ThumbnailStudioModel.Section) -> String { "\((ThumbnailStudioModel.Section.allCases.firstIndex(of: s) ?? 0) + 1)" }
    func blurb(_ s: ThumbnailStudioModel.Section) -> String {
        switch s {
        case .look: return "Ready-made designs. Click one to see your own picture and words in it."
        case .words: return "What it says, and how the words look: font, size, colour, outline, glow."
        case .picture: return "Which picture to use, how close, and which part shows."
        case .light: return "Brighter, richer, darker edges, a softer background."
        case .extras: return "Your logo, arrows and shapes, extra words, and your own pictures."
        case .saved: return "Keep a design you like and use it on any video."
        }
    }
    @ViewBuilder func content(_ s: ThumbnailStudioModel.Section) -> some View {
        switch s {
        case .look: LooksSection(model: model)
        case .words: WordsSection(model: model)
        case .picture: PictureSection(model: model)
        case .light: LightSection(model: model)
        case .extras: ExtrasSection(model: model)
        case .saved: SavedSection(model: model, name: $lookName)
        }
    }
}

// MARK: 1 looks

struct LooksSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Click one. Your own picture and words are shown in each.").font(.callout).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 10) {
                ForEach(ThumbnailPresets.all) { p in
                    let current = p.applied(to: model.design) == model.design
                    Button { model.applyPreset(p) } label: {
                        VStack(spacing: 3) {
                            Group {
                                if let c = model.cards[p.id] { Image(decorative: c, scale: 1).resizable().interpolation(.medium).aspectRatio(16 / 9, contentMode: .fit) }
                                else { Rectangle().fill(Color.primary.opacity(0.08)).aspectRatio(16 / 9, contentMode: .fit) }
                            }.clipShape(RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(current ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: current ? 3 : 1))
                            Text(p.name).font(.caption.weight(current ? .bold : .regular)).lineLimit(1)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("\(p.blurb) Your words, picture and logo stay as they are.")
                }
            }
            HStack {
                Button { if let p = ThumbnailPresets.all.filter({ $0.applied(to: model.design) != model.design }).randomElement() { model.applyPreset(p) } } label: { Label("Surprise me", systemImage: "dice") }
                    .help("Tries a look picked at random. Press Undo if you don't like it.")
                Spacer()
            }.controlSize(.small)
        }
    }
}

// MARK: 2 words

struct WordsSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Title", id: "title", show: \.showTitle, words: \.title, placeholder: model.autoWords.title, help: "The big words. Leave it empty to use the video's title.")
            row("Badge", id: "badge", show: \.showBadge, words: \.badge, placeholder: model.autoWords.badge ?? "e.g. 8 HOURS", help: "A small label above the title.")
            row("Line", id: "line", show: \.showLine, words: \.line, placeholder: model.autoWords.line ?? "e.g. Study · Focus · Relax", help: "A short line under the title.")
            ForEach(model.design.extras) { e in extraRow(e) }
            HStack {
                Button { model.addWords() } label: { Label("Add more words", systemImage: "plus.circle") }.help("Adds another piece of text you can type, move and style (up to 4).")
                Spacer()
                Button("Use the app's words") { model.set { $0.text = ThumbnailText() } }.help("Empties your own words, so the app's words are used again (the title, the length, Study · Focus · Relax).")
            }.controlSize(.small)
            Divider()
            if let id = model.selection, id != "picture", ["title", "badge", "line"].contains(id) || id.hasPrefix("text:") {
                StyleEditor(model: model, id: id)
            } else {
                Text("Click a piece of text in the picture, or its name here, to change how it looks.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
    func row(_ name: String, id: String, show: WritableKeyPath<ThumbnailText, Bool>, words: WritableKeyPath<ThumbnailText, String>, placeholder: String, help: String) -> some View {
        let on = model.snap.text[keyPath: show], selected = model.selection == id
        return HStack(spacing: 8) {
            Button { model.set { $0.text[keyPath: show].toggle() } } label: { Image(systemName: on ? "eye" : "eye.slash").frame(width: 20) }.buttonStyle(.plain)
                .help(on ? "Shown on the thumbnail. Click to hide it." : "Hidden. Click to show it again.")
            TextField(placeholder, text: Binding(get: { model.snap.text[keyPath: words] }, set: { v in model.set("text:" + id) { $0.text[keyPath: words] = v } })).textFieldStyle(.roundedBorder).disabled(!on)
                .onTapGesture { model.selection = id }
            Button(name) { model.selection = id }.buttonStyle(.bordered).controlSize(.small).tint(selected ? .accentColor : nil).frame(width: 56)
                .help("Choose \(name.lowercased()) to change how it looks (font, size, colour).")
        }.help(help)
    }
    func extraRow(_ e: ThumbExtraText) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "text.bubble").frame(width: 20).foregroundStyle(.secondary)
            TextField("Your words", text: Binding(get: { e.text }, set: { v in model.edit("text:" + e.id) { d in if let i = d.extras.firstIndex(where: { $0.id == e.id }) { d.extras[i].text = v } } })).textFieldStyle(.roundedBorder)
                .onTapGesture { model.selection = "text:" + e.id }
            Button("Style") { model.selection = "text:" + e.id }.buttonStyle(.bordered).controlSize(.small).tint(model.selection == "text:" + e.id ? .accentColor : nil).frame(width: 56)
            Button { model.selection = "text:" + e.id; model.removeSelected() } label: { Image(systemName: "trash") }.buttonStyle(.plain).help("Removes these extra words.")
        }
    }
}

/// How the chosen piece of text looks.
struct StyleEditor: View {
    @ObservedObject var model: ThumbnailStudioModel
    let id: String
    var role: String { id.hasPrefix("text:") ? "extra" : id }
    var style: ThumbTextStyle { model.design.style(for: id) ?? ThumbTextStyle() }
    var r: ThumbnailRenderer.RText { ThumbnailRenderer.resolve(style, role: role) }
    func bind<T>(_ kp: WritableKeyPath<ThumbTextStyle, T?>, _ value: @escaping () -> T) -> Binding<T> {
        Binding(get: { value() }, set: { v in model.edit(id + String(describing: kp)) { d in var s = d.style(for: id) ?? ThumbTextStyle(); s[keyPath: kp] = v; d.setStyle(s, for: id) } })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Looks of \(model.name(of: id))").font(.subheadline.weight(.semibold)); Spacer()
                Button { model.resetThis(id) } label: { Label("Reset this", systemImage: "arrow.counterclockwise") }.controlSize(.small).help("Puts these words back where the design puts them and how they normally look.") }
            Text("Font").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(ThumbFonts.all, id: \.id) { f in
                    Button { bind(\.font) { r.font }.wrappedValue = f.id } label: {
                        VStack(spacing: 0) { Text("Abc").font(Font(ThumbFonts.preview(f.id, size: 20))); Text(f.name).font(.caption2) }.frame(maxWidth: .infinity).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).stroke(r.font == f.id ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: r.font == f.id ? 2.5 : 1))
                    }.buttonStyle(.plain).help("The \(f.name) font, shown in its own letters.")
                }
            }
            slider("Smaller / Bigger", bind(\.size) { r.size }, 0.3...2.5, help: "How big these words are. You can also pull the round dot in the picture.")
            Text("Colour").font(.caption).foregroundStyle(.secondary)
            Swatches(current: r.color, set: { bind(\.color) { r.color }.wrappedValue = $0 })
            Text("Style").font(.caption).foregroundStyle(.secondary)
            Picker("Style", selection: bind(\.look) { r.look }) {
                Text("Plain").tag("plain"); Text("Shadow").tag("shadow"); Text("Outline").tag("outline"); Text("Glow").tag("glow")
            }.pickerStyle(.segmented).labelsHidden().help("Plain: just the letters. Shadow: a soft shadow. Outline: a line round every letter. Glow: a soft halo.")
            if r.look != "plain" {
                slider("How strong", bind(\.strength) { r.strength }, 0.2...2, help: "How strong the shadow, outline or glow is.")
                if r.look == "outline" || r.look == "glow" {
                    Text(r.look == "outline" ? "Outline colour" : "Glow colour").font(.caption).foregroundStyle(.secondary)
                    Swatches(current: r.effect, set: { bind(\.effectColor) { r.effect }.wrappedValue = $0 })
                }
            }
            HStack {
                Picker("Sits", selection: bind(\.align) { r.align }) { Text("Follow the look").tag("auto"); Image(systemName: "text.alignleft").tag("left"); Image(systemName: "text.aligncenter").tag("center"); Image(systemName: "text.alignright").tag("right") }
                    .help("Which side the words line up to.")
                Toggle("CAPITALS", isOn: bind(\.caps) { r.caps }).toggleStyle(.checkbox).help("Shows the words in capital letters.")
            }
            if role == "badge" || r.backing != nil {
                Text("Label behind the words").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Swatches(current: r.backing ?? "", set: { bind(\.backing) { r.backing ?? "none" }.wrappedValue = $0 })
                    Button("None") { bind(\.backing) { "none" }.wrappedValue = "none" }.controlSize(.small).help("Takes the coloured label away.")
                }
            }
        }
    }
    func slider(_ name: String, _ b: Binding<Double>, _ range: ClosedRange<Double>, help: String) -> some View {
        HStack { Text(name).font(.caption).frame(width: 96, alignment: .leading); Slider(value: b, in: range) }.help(help)
    }
}

struct Swatches: View {
    let current: String
    let set: (String) -> Void
    var body: some View {
        HStack(spacing: 5) {
            ForEach(ThumbPalette.colors, id: \.hex) { c in
                Button { set(c.hex) } label: {
                    Circle().fill(Color(nsColor: ThumbPalette.ns(c.hex))).frame(width: 20, height: 20)
                        .overlay(Circle().stroke(Color.primary.opacity(0.35), lineWidth: 1))
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: current.uppercased() == c.hex ? 3 : 0).padding(-3))
                }.buttonStyle(.plain).help(c.name)
            }
            ColorPicker("", selection: Binding(get: { Color(nsColor: ThumbPalette.ns(current.isEmpty || current == "none" ? "#FFFFFF" : current)) },
                                               set: { c in let n = NSColor(c).usingColorSpace(.sRGB) ?? .white; set(ThumbPalette.hex(r: Double(n.redComponent), g: Double(n.greenComponent), b: Double(n.blueComponent))) }), supportsOpacity: false)
                .labelsHidden().frame(width: 30).help("More colours…")
        }
    }
}

// MARK: 3 picture

struct PictureSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    @State private var frame = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Which picture").font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 8) {
                    choice(label: "Automatic", file: nil, url: model.source.defaultPicture ?? model.source.pictures.first?.url, help: "The picture the app picks: your title picture (or the first scene).")
                    ForEach(model.source.pictures) { p in choice(label: p.label, file: p.id, url: p.url, help: "Use “\(p.label)” for the thumbnail.") }
                }.padding(.vertical, 2)
            }
            HStack {
                Button { chooseOwn() } label: { Label("My own picture…", systemImage: "folder") }.disabled(model.practice).help("Choose any picture file on this Mac. A copy is kept with this video.")
                Spacer()
            }.controlSize(.small)
            if model.source.clip != nil && model.clipDuration > 0 {
                Text("A frame from the video clip").font(.caption).foregroundStyle(.secondary)
                HStack { Slider(value: $frame, in: 0...1).help("Slide to a moment in the clip, then press Use this frame."); Button("Use this frame") { model.useClipFrame(at: frame) }.controlSize(.small).disabled(model.practice).help("Makes a still of this moment the thumbnail's picture.") }
            }
            Divider()
            slider("Closer", Binding(get: { model.design.zoom ?? 1 }, set: { v in model.edit("zoom") { $0.zoom = v == 1 ? nil : v } }), 1...3, help: "Zooms in on the picture. Then drag the picture in the preview to choose which part shows.")
            HStack {
                Toggle("Flip left to right", isOn: Binding(get: { model.design.flipped ?? false }, set: { v in model.edit { $0.flipped = v ? true : nil } })).toggleStyle(.checkbox)
                    .help("Mirrors the picture. Handy if you want the main person on the other side.")
                Spacer()
                Button("Centre on the main thing") { centre() }.controlSize(.small).help("Moves the picture so the main person or object is in the middle (when zoomed in).")
            }
            HStack { Text("Drag the picture in the preview to move it.").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Reset the picture") { model.resetThis("picture") }.controlSize(.small).help("No zoom, centred, not flipped.") }
        }
    }
    func slider(_ name: String, _ b: Binding<Double>, _ range: ClosedRange<Double>, help: String) -> some View {
        HStack { Text(name).font(.caption).frame(width: 60, alignment: .leading); Slider(value: b, in: range) }.help(help)
    }
    func choice(label: String, file: String?, url: URL?, help: String) -> some View {
        let on = model.design.pictureFile == file || (file == nil && (model.design.pictureFile ?? "").isEmpty)
        return Button { model.edit { $0.pictureFile = file; $0.zoom = nil; $0.panX = nil; $0.panY = nil } } label: {
            VStack(spacing: 2) {
                Group { if let url { Thumb(file: url) } else { Rectangle().fill(Color.primary.opacity(0.1)) } }.frame(width: 88, height: 50).clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(on ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: on ? 3 : 1))
                Text(label).font(.caption2).lineLimit(1).frame(width: 88)
            }
        }.buttonStyle(.plain).help(help)
    }
    func chooseOwn() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = false; p.message = "Choose a picture for the thumbnail"
        if p.runModal() == .OK, let u = p.url { model.useOwnPicture(u) }
    }
    func centre() {
        guard let o = model.output, o.frames.isEmpty == false else { return }
        // the main thing in the picture as the renderer sees it: use the focus of the original picture
        let pts = ThumbnailStudioModel.mainPoint(of: model)
        model.edit { $0.panX = pts.x; $0.panY = pts.y }
    }
}

// MARK: 4 colour and light

struct LightSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(["Natural", "Vivid", "Moody", "Bright"], id: \.self) { n in
                    Button(n) { quick(n) }.controlSize(.small).help("\(n): sets the sliders below in one click. You can fine-tune after.")
                }
                Spacer()
            }
            slider("Brighter", \.brightness, -0.3...0.3, 0, "Makes the picture lighter (right) or darker (left).")
            slider("More contrast", \.contrast, 0.7...1.4, 1, "Makes lights lighter and darks darker.")
            slider("Richer colour", \.saturation, 0...2, 1, "More colour (right) or fading towards black-and-white (left).")
            slider("Darker edges", \.vignette, 0...0.8, 0.35, "Darkens the corners of the picture so the middle stands out.")
            slider("Darker behind the words", \.shade, 0...1, 0.72, "A soft dark shade behind the words to make them easier to read.")
            slider("Soften the background", \.blur, 0...1, 0, "Blurs everything except the main thing, so it stands out.")
            Divider()
            Button { model.fixReadability() } label: { Label("Make the words easier to read", systemImage: "wand.and.stars") }.controlSize(.small)
                .help("One click: a darker shade behind the words, an outline, and a slightly bigger title.")
            if !model.problems.isEmpty {
                ForEach(model.problems.indices, id: \.self) { i in Label(model.problems[i].message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            }
        }
    }
    func slider(_ name: String, _ kp: WritableKeyPath<ThumbLook, Double?>, _ range: ClosedRange<Double>, _ normal: Double, _ help: String) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.caption).frame(width: 118, alignment: .leading)
            Slider(value: Binding(get: { model.design.look[keyPath: kp] ?? normal }, set: { v in model.edit("look:\(name)") { $0.look[keyPath: kp] = abs(v - normal) < 0.001 ? nil : v } }), in: range)
            Button { model.resetLook(kp) } label: { Image(systemName: "arrow.counterclockwise") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Puts “\(name)” back to normal.")
        }.help(help)
    }
    func quick(_ n: String) {
        model.edit { d in
            d.look.brightness = nil; d.look.contrast = nil; d.look.saturation = nil
            switch n { case "Vivid": d.look.saturation = 1.35; d.look.contrast = 1.1
            case "Moody": d.look.brightness = -0.08; d.look.contrast = 1.2; d.look.saturation = 0.8; d.look.vignette = 0.55
            case "Bright": d.look.brightness = 0.12; d.look.saturation = 1.15; d.look.vignette = 0.2
            default: d.look.vignette = nil }
        }
    }
}

// MARK: 5 logo and extras

struct ExtrasSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    var hasLogo: Bool { Config.load().logoURL != nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your logo").font(.subheadline.weight(.semibold))
            if hasLogo {
                Toggle("Show my logo", isOn: Binding(get: { model.design.logo.show != false }, set: { v in model.edit { $0.logo.show = v ? nil : false } })).toggleStyle(.checkbox).help("Shows or hides your logo (set in Settings).")
                HStack { Text("Size").font(.caption).frame(width: 60, alignment: .leading); Slider(value: Binding(get: { model.design.logo.size ?? 1 }, set: { v in model.edit("logo.size") { $0.logo.size = v } }), in: 0.4...3).help("How big the logo is.") }
                HStack { Text("See-through").font(.caption).frame(width: 60, alignment: .leading); Slider(value: Binding(get: { 1 - (model.design.logo.opacity ?? 0.9) }, set: { v in model.edit("logo.op") { $0.logo.opacity = 1 - v } }), in: 0...0.8).help("Makes the logo fainter.") }
                HStack { Text("Drag the logo in the picture to place it.").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Reset this") { model.resetThis("logo") }.controlSize(.small).help("Puts the logo back in its corner at normal size.") }
            } else {
                Text("You have not added a logo yet. You can add one in Settings, under “Your logo on thumbnails”.").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Text("Shapes").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                shape("arrow", "Arrow", "arrow.right"); shape("ring", "Circle", "circle"); shape("box", "Label box", "rectangle.fill"); shape("star", "Star", "star.fill")
            }
            Text("Click one to add it, then drag it. Use Colour to change it.").font(.caption).foregroundStyle(.secondary)
            if let id = model.selection, id.hasPrefix("sticker:"), let i = model.design.stickers.firstIndex(where: { "sticker:" + $0.id == id }), model.design.stickers[i].kind != "picture" {
                Swatches(current: model.design.stickers[i].color, set: { c in model.edit { d in if let j = d.stickers.firstIndex(where: { "sticker:" + $0.id == id }) { d.stickers[j].color = c } } })
            }
            if let id = model.selection, id.hasPrefix("sticker:"), let i = model.design.stickers.firstIndex(where: { "sticker:" + $0.id == id }), model.design.stickers[i].kind == "picture" {
                Button { model.removeSelectedStickerBackground() } label: {
                    Label(model.removingBg ? "Removing background…" : "Remove background ($0.01)", systemImage: "person.crop.rectangle")
                }.controlSize(.small).disabled(model.removingBg)
                    .help("Removes the background from the selected sticker picture using Recraft ($0.01 flat, transparent PNG).")
            }
            Button { addPicture() } label: { Label("Add a picture…", systemImage: "photo.badge.plus") }.controlSize(.small).disabled(model.practice).help("Lays another picture on the thumbnail (a small photo or badge). A copy is kept with this video.")
            Button { model.addWords() } label: { Label("Add more words", systemImage: "textformat.abc") }.controlSize(.small).help("Adds extra words you can type, move and style.")
        }
    }
    func shape(_ kind: String, _ name: String, _ icon: String) -> some View {
        Button { model.addShape(kind) } label: { VStack(spacing: 2) { Image(systemName: icon).font(.title3); Text(name).font(.caption2) }.frame(width: 62, height: 46).background(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.25))) }
            .buttonStyle(.plain).help("Adds a \(name.lowercased()) to the thumbnail.")
    }
    func addPicture() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = false; p.message = "Choose a picture to lay on the thumbnail"
        if p.runModal() == .OK, let u = p.url { model.addPictureSticker(u) }
    }
}

// MARK: 6 saved looks

struct SavedSection: View {
    @ObservedObject var model: ThumbnailStudioModel
    @Binding var name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keep this design to use on any video. Your picture and words are not part of it.").font(.callout).foregroundStyle(.secondary)
            HStack { TextField("Name it, e.g. “My yellow look”", text: $name).textFieldStyle(.roundedBorder)
                Button("Save this look") { model.saveLook(named: name); name = "" }.help("Saves the current design (layout, fonts, colours, light, shapes) so you can use it again.") }
            if model.looks.looks.isEmpty { Text("Nothing saved yet.").font(.callout).foregroundStyle(.secondary) }
            ForEach(model.looks.looks) { l in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.name).font(.callout.weight(.semibold))
                        if model.looks.defaultID == l.id { Text("Used for all my videos").font(.caption).foregroundStyle(.green) }
                    }
                    Spacer()
                    Button("Use") { model.useLook(l) }.help("Puts this look on the thumbnail you are working on.")
                    Menu {
                        Button(model.looks.defaultID == l.id ? "Stop using for all my videos" : "Use for all my videos") { model.useForAll(model.looks.defaultID == l.id ? nil : l.id) }
                        Button("Delete", role: .destructive) { model.deleteLook(l.id) }
                    } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("More: use this look for all my videos, or delete it.")
                }.controlSize(.small).padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }
}

extension ThumbnailStudioModel {
    /// The middle of the main people or objects in the original picture, 0...1 from the top left (the middle if none are found).
    static func mainPoint(of m: ThumbnailStudioModel) -> CGPoint {
        guard let img = m.sourceImageForChecks else { return CGPoint(x: 0.5, y: 0.5) }
        let pts = ThumbnailRenderer.subjects(of: img)
        guard !pts.isEmpty else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: pts.map { Double($0.x) }.reduce(0, +) / Double(pts.count), y: pts.map { Double($0.y) }.reduce(0, +) / Double(pts.count))
    }
}
