// The thumbnail editor's brain: what is being edited (with undo), the live picture drawn by the shared renderer, the selection, and dragging.
// All drawing is MVCore's `ThumbnailRenderer` (the same one that writes the saved JPEG); this file never draws the thumbnail itself.
import SwiftUI
import AppKit
import AVFoundation
import MVCore

/// A picture the thumbnail could use.
struct ThumbPicture: Identifiable, Equatable {
    var id: String            // the file name inside the project (or a full path): what the design stores
    var label: String
    var url: URL
}

/// Everything the editor needs to know about one video: music video and looping video fill this in the same way.
struct ThumbnailStudioSource {
    var pictures: [ThumbPicture]
    var defaultPicture: URL?                 // the picture the app picks by itself
    var auto: (title: String, badge: String?, line: String?)
    var text: ThumbnailText
    var design: ThumbnailDesign?
    var projectDir: URL                      // where this video's own pictures live
    var clip: URL? = nil                     // a looping video's clip, for "a frame from the clip"
    var save: (ThumbnailDesign?, ThumbnailText) -> Void
}

func smoothstep(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

@MainActor
final class ThumbnailStudioModel: ObservableObject {
    struct Snap: Equatable { var design: ThumbnailDesign; var text: ThumbnailText }
    enum Section: String, CaseIterable { case look = "Pick a look", words = "Words", picture = "Picture", light = "Colour and light", extras = "Logo and extras", saved = "My saved looks" }

    let source: ThumbnailStudioSource
    @Published private(set) var history: ThumbnailHistory<Snap>
    @Published private(set) var output: ThumbnailRenderer.Output?
    @Published var selection: String?
    @Published var section: Section = .look
    @Published private(set) var practice = false
    @Published private(set) var cards: [String: CGImage] = [:]
    @Published var looks = ThumbnailLooks.load()
    @Published var guides: (x: Double?, y: Double?) = (nil, nil)
    @Published var showSafeArea = true
    @Published var snapOn = true
    @Published var notice: String?
    @Published var ghost: CGPoint?                      // the demo's pretend pointer (0...1 of the picture)
    @Published var demoCaption: String?
    @Published private(set) var clipDuration: Double = 0

    private var image: CGImage?
    private var logoImage: CGImage? = Config.load().logoURL.flatMap { ThumbnailRenderer.loadLogo($0) }
    private var assets: [String: CGImage] = [:]
    private var savedHistory: ThumbnailHistory<Snap>?
    private var rendering = false, again = false
    private var loadedPictureKey: String?
    private var cardKey = "", cardTask: Task<Void, Never>?
    private var drag: DragState?
    let original: Snap

    var snap: Snap { history.current }
    var design: ThumbnailDesign { history.current.design }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    @Published var removingBg = false

    func removeSelectedStickerBackground() {
        guard let id = selection, id.hasPrefix("sticker:"),
              let idx = design.stickers.firstIndex(where: { "sticker:" + $0.id == id }),
              design.stickers[idx].kind == "picture",
              let fileName = design.stickers[idx].file, !fileName.isEmpty else { return }
        let extrasDir = source.projectDir.appendingPathComponent("thumbnail-extras")
        let srcURL = extrasDir.appendingPathComponent(fileName)
        guard let img = NSImage(contentsOf: srcURL),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let jpeg = PictureFit.jpegData(cg, quality: 0.92) else {
            notice = "Could not read that sticker picture."; return
        }
        let key = Config.load().effectiveOpenRouterKey
        guard !key.isEmpty else { notice = "Add your OpenRouter key in Settings to remove backgrounds."; return }
        removingBg = true; notice = "Removing background ($0.01)…"
        Task {
            do {
                let res = try await OpenRouter.removeBackground(imageJPEG: jpeg, apiKey: key)
                let newName = "cutout-\(Int(Date().timeIntervalSince1970)).png"
                try FileManager.default.createDirectory(at: extrasDir, withIntermediateDirectories: true)
                let dst = extrasDir.appendingPathComponent(newName)
                try res.data.write(to: dst, options: .atomic)
                await MainActor.run {
                    self.edit { d in
                        if let j = d.stickers.firstIndex(where: { "sticker:" + $0.id == id }) { d.stickers[j].file = newName }
                    }
                    self.loadAssets(); self.scheduleRender()
                    self.removingBg = false
                    self.notice = "Background removed (\(OpenRouter.formatUSD(res.costUSD)))."
                }
            } catch {
                await MainActor.run { self.removingBg = false; self.notice = error.localizedDescription }
            }
        }
    }
    var changed: Bool { history.current != original && !practice }
    var hasPicture: Bool { image != nil }
    var sourceImageForChecks: CGImage? { image }
    var autoWords: (title: String, badge: String?, line: String?) { practice ? ("A Song for the Evening", "Lyric video", "Practice words: nothing here is saved") : source.auto }
    var words: ThumbnailWords { ThumbnailWords(snap.text.resolved(title: autoWords.title, badge: autoWords.badge, line: autoWords.line)) }
    var problems: [ThumbnailChecks.Problem] { output.map { ThumbnailChecks.problems($0, design: design) } ?? [] }

    init(source: ThumbnailStudioSource) {
        self.source = source
        let start = Snap(design: source.design ?? ThumbnailLooks.effective(nil) ?? ThumbnailDesign(), text: source.text)
        original = Snap(design: source.design ?? ThumbnailDesign(), text: source.text)
        history = ThumbnailHistory(start)
        if source.defaultPicture == nil && source.pictures.isEmpty { practice = true; image = ThumbnailPractice.picture(); notice = "This video has no picture yet, so you are trying things out on a practice picture. Nothing here is saved." }
        else { loadPicture() }
        if practice { savedHistory = history; history = ThumbnailHistory(Snap(design: ThumbnailDesign(), text: ThumbnailText())) }
        loadAssets(); scheduleRender(); scheduleCards()
        if let c = source.clip { Task { [weak self] in let d = (try? await AVURLAsset(url: c).load(.duration)).map(CMTimeGetSeconds) ?? 0; self?.clipDuration = d.isFinite ? d : 0 } }
    }

    // MARK: editing
    func set(_ group: String? = nil, _ f: (inout Snap) -> Void) {
        var s = history.current; f(&s); history.set(s, group: group); afterChange()
    }
    func edit(_ group: String? = nil, _ f: (inout ThumbnailDesign) -> Void) { set(group) { f(&$0.design) } }
    func undo() { history.undo(); afterChange() }
    func redo() { history.redo(); afterChange() }
    func startAgain() { set { $0 = Snap(design: ThumbnailDesign(), text: ThumbnailText()) }; selection = nil }
    func applyPreset(_ p: ThumbPreset) { edit { $0 = p.applied(to: $0) }; selection = nil }
    func resetThis(_ id: String) { edit { $0.reset(id) } }
    func resetLook(_ f: WritableKeyPath<ThumbLook, Double?>) { edit { $0.look[keyPath: f] = nil } }

    private func afterChange() {
        loadPicture(); loadAssets(); scheduleRender(); scheduleCards()
    }

    // MARK: pictures
    var currentPictureURL: URL? {
        if practice { return nil }
        guard let fallback = source.defaultPicture ?? source.pictures.first?.url else { return nil }
        return ThumbnailRenderer.pictureURL(design, fallback: fallback, dir: source.projectDir)
    }
    private func loadPicture() {
        if practice { if loadedPictureKey != "practice" { image = ThumbnailPractice.picture(); loadedPictureKey = "practice" }; return }
        guard let u = currentPictureURL, u.path != loadedPictureKey else { return }
        loadedPictureKey = u.path
        Task { [weak self] in
            let img = await Task.detached(priority: .userInitiated) { ThumbnailRenderer.loadSource(u) }.value
            guard let self, self.loadedPictureKey == u.path else { return }
            self.image = img; self.scheduleRender(); self.scheduleCards()
        }
    }
    private func loadAssets() {
        guard !practice else { assets = [:]; return }
        let need = design.stickers.compactMap { $0.kind == "picture" ? $0.file : nil }.filter { assets[$0] == nil }
        guard !need.isEmpty else { return }
        let dir = source.projectDir
        Task { [weak self] in
            var d = ThumbnailDesign(); d.stickers = need.map { ThumbSticker(kind: "picture", file: $0) }
            let got = await Task.detached { ThumbnailRenderer.loadAssets(d, dir: dir) }.value
            guard let self else { return }
            self.assets.merge(got) { $1 }; self.scheduleRender()
        }
    }
    /// Copies a picture the user chose into the project, so the thumbnail keeps working if the original moves.
    func importPicture(_ url: URL) -> String? {
        guard !practice else { return nil }
        let folder = source.projectDir.appendingPathComponent(ThumbnailRenderer.extrasFolder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "own-" + UUID().uuidString.prefix(8) + "." + (url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased())
        do { try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name)); return name } catch { notice = "That picture could not be added: \(error.localizedDescription)"; return nil }
    }
    func useOwnPicture(_ url: URL) { if let n = importPicture(url) { edit { $0.pictureFile = ThumbnailRenderer.extrasFolder + "/" + n; $0.zoom = nil; $0.panX = nil; $0.panY = nil } } }
    func addPictureSticker(_ url: URL) {
        if let n = importPicture(url) { let s = ThumbSticker(kind: "picture", file: n, x: 0.75, y: 0.3, width: 0.22); edit { $0.stickers.append(s) }; selection = "sticker:" + s.id }
    }
    /// A still from the loop clip at `fraction` of its length, kept in the project.
    func useClipFrame(at fraction: Double) {
        guard !practice, let clip = source.clip else { return }
        let folder = source.projectDir.appendingPathComponent(ThumbnailRenderer.extrasFolder)
        Task { [weak self] in
            let asset = AVURLAsset(url: clip); let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = true
            let t = CMTime(seconds: max(0, (self?.clipDuration ?? 0) * fraction), preferredTimescale: 600)
            guard let img = try? await g.image(at: t).image else { self?.notice = "A picture could not be taken from the clip."; return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = "frame-\(Int(fraction * 1000))-\(UUID().uuidString.prefix(4)).jpg"
            guard let d = (try? ThumbnailRenderer.jpegData(img)), (try? d.write(to: folder.appendingPathComponent(name))) != nil else { return }
            self?.edit { $0.pictureFile = ThumbnailRenderer.extrasFolder + "/" + name; $0.zoom = nil; $0.panX = nil; $0.panY = nil }
        }
    }

    // MARK: drawing (never on the main thread)
    func scheduleRender() {
        if rendering { again = true; return }
        guard let img = image else { return }
        rendering = true
        let snap = self.snap, words = self.words, logo = logoImage, assets = self.assets
        Task { [weak self] in
            let out = await Task.detached(priority: .userInitiated) { ThumbnailRenderer.render(source: img, design: snap.design, words: words, logo: logo, assets: assets) }.value
            guard let self else { return }
            self.output = out; self.rendering = false
            if self.again { self.again = false; self.scheduleRender() }
        }
    }
    /// The little pictures of each look, drawn from this video's own picture and words.
    func scheduleCards() {
        guard let img = image else { return }
        let d = design, w = words
        let key = [d.pictureFile ?? "", String(d.zoom ?? 1), String(d.panX ?? 0.5), String(d.panY ?? 0.5), String(d.flipped ?? false), String(d.look.brightness ?? 0), String(d.look.contrast ?? 1), String(d.look.saturation ?? 1), String(d.look.blur ?? 0),
                   w.title ?? "", w.badge ?? "", w.line ?? "", practice ? "p" : "m", "\(img.width)x\(img.height)"].joined(separator: "|")
        guard key != cardKey else { return }
        cardKey = key; cardTask?.cancel()
        let logo = logoImage
        cardTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            let made = await Task.detached(priority: .utility) { () -> [String: CGImage] in
                var out: [String: CGImage] = [:]
                for p in ThumbnailPresets.all { out[p.id] = ThumbnailRenderer.render(source: img, design: p.applied(to: d), words: w, logo: logo, width: 480).image }
                return out
            }.value
            if !Task.isCancelled { self?.cards = made }
        }
    }

    // MARK: practice
    func enterPractice() {
        guard !practice else { return }
        savedHistory = history; practice = true; selection = nil
        history = ThumbnailHistory(Snap(design: ThumbnailDesign(), text: ThumbnailText()))
        image = ThumbnailPractice.picture(); loadedPictureKey = "practice"; assets = [:]; cardKey = ""; scheduleRender(); scheduleCards()
    }
    func leavePractice() {
        guard practice, let h = savedHistory else { return }
        practice = false; history = h; savedHistory = nil; selection = nil; ghost = nil; demoCaption = nil
        loadedPictureKey = nil; cardKey = ""; if source.defaultPicture == nil && source.pictures.isEmpty { image = ThumbnailPractice.picture() } else { loadPicture() }
        loadAssets(); scheduleRender(); scheduleCards()
    }

    // MARK: result
    /// What gets saved: nil (the app's own design) when nothing was changed and there is no look chosen for all videos.
    var resultToSave: (ThumbnailDesign?, ThumbnailText) {
        let d = history.current.design
        return (d.isDefault && ThumbnailLooks.load().defaultDesign == nil ? nil : d, history.current.text)
    }

    // MARK: pieces
    static let movable = ["title", "badge", "line", "logo"]
    var allIDs: [String] { Self.movable.filter { output?.frames[$0] != nil } + design.extras.map { "text:" + $0.id } + design.stickers.map { "sticker:" + $0.id } }
    func name(of id: String) -> String {
        switch id { case "title": return "the title"; case "badge": return "the badge"; case "line": return "the line"; case "logo": return "your logo"; case "picture": return "the picture"
        default: return id.hasPrefix("text:") ? "the extra words" : "this shape" }
    }
    func nudge(_ id: String, dx: Double, dy: Double) {
        edit("nudge:" + id) { d in
            switch id {
            case "title": d.title.dx = (d.title.dx ?? 0) + dx; d.title.dy = (d.title.dy ?? 0) + dy
            case "badge": d.badge.dx = (d.badge.dx ?? 0) + dx; d.badge.dy = (d.badge.dy ?? 0) + dy
            case "line": d.line.dx = (d.line.dx ?? 0) + dx; d.line.dy = (d.line.dy ?? 0) + dy
            case "logo": d.logo.dx = (d.logo.dx ?? 0) + dx; d.logo.dy = (d.logo.dy ?? 0) + dy
            default:
                if let i = d.extras.firstIndex(where: { "text:" + $0.id == id }) { d.extras[i].x = min(1, max(0, d.extras[i].x + dx)); d.extras[i].y = min(1, max(0, d.extras[i].y + dy)) }
                if let i = d.stickers.firstIndex(where: { "sticker:" + $0.id == id }) { d.stickers[i].x = min(1, max(0, d.stickers[i].x + dx)); d.stickers[i].y = min(1, max(0, d.stickers[i].y + dy)) }
            }
        }
    }
    func removeSelected() {
        guard let id = selection else { return }
        edit { d in
            d.extras.removeAll { "text:" + $0.id == id }; d.stickers.removeAll { "sticker:" + $0.id == id }
            if id == "logo" { d.logo.show = false }
        }
        if id == "title" { set { $0.text.showTitle = false } }; if id == "badge" { set { $0.text.showBadge = false } }; if id == "line" { set { $0.text.showLine = false } }
        selection = nil
    }
    func addWords() {
        guard design.extras.count < 4 else { notice = "That is the most extra words you can add (4). Remove one to add another."; return }
        var s = ThumbTextStyle(); s.look = "outline"
        let e = ThumbExtraText(text: "Your words", style: s, x: 0.5, y: 0.22 + 0.12 * Double(design.extras.count))
        edit { $0.extras.append(e) }; selection = "text:" + e.id; section = .words
    }
    func addShape(_ kind: String) {
        guard design.stickers.count < 8 else { notice = "That is the most shapes and pictures you can add (8)."; return }
        let s = ThumbSticker(kind: kind, x: 0.5, y: 0.5, width: kind == "arrow" ? 0.2 : 0.14)
        edit { $0.stickers.append(s) }; selection = "sticker:" + s.id
    }

    // MARK: dragging
    struct DragState {
        enum Mode { case move, resize, pan }
        var id: String, mode: Mode, start: CGPoint, startSnap: Snap, startFrame: CGRect
    }
    /// Picks what a press at `p` (0...1) grabbed: the corner dot of the selected piece, a piece, or the picture itself.
    func beginDrag(at p: CGPoint, canvas: CGSize) {
        guard let frames = output?.frames else { return }
        if let sel = selection, let f = frames[sel] {
            let h = CGPoint(x: f.maxX, y: f.maxY)
            if abs(p.x - h.x) * canvas.width < 14 && abs(p.y - h.y) * canvas.height < 14 { drag = DragState(id: sel, mode: .resize, start: p, startSnap: snap, startFrame: f); return }
        }
        if let id = ThumbnailSnap.hit(p, frames: frames, among: Array(frames.keys)) {
            selection = id; drag = DragState(id: id, mode: .move, start: p, startSnap: snap, startFrame: frames[id]!)
            if ["title", "badge", "line"].contains(id) || id.hasPrefix("text:") { if section != .words && section != .extras { section = .words } }
            if id == "logo" || id.hasPrefix("sticker:") { section = .extras }
        } else {
            selection = "picture"; drag = DragState(id: "picture", mode: .pan, start: p, startSnap: snap, startFrame: .zero)
        }
    }
    func continueDrag(to p: CGPoint, canvas: CGSize) {
        guard let ds = drag, let frames = output?.frames else { return }
        let dx = p.x - ds.start.x, dy = p.y - ds.start.y
        switch ds.mode {
        case .pan:
            guard let img = image else { return }
            let r = ThumbnailCrop.rect(imageW: Double(img.width), imageH: Double(img.height), frameW: 1280, frameH: 720, zoom: ds.startSnap.design.zoom ?? 1, panX: 0.5, panY: 0.5)
            let wf = r.width / 1280, hf = r.height / 720, flip = ds.startSnap.design.flipped == true ? -1.0 : 1.0
            set("drag:picture") { s in
                s.design = ds.startSnap.design
                s.design.panX = min(1, max(0, (ds.startSnap.design.panX ?? 0.5) - flip * dx / wf)); s.design.panY = min(1, max(0, (ds.startSnap.design.panY ?? 0.5) - dy / hf))
            }
        case .resize:
            let f = ds.startFrame, startW = max(0.01, f.width), newW = max(0.02, p.x - f.minX)
            let ratio = min(4, max(0.2, newW / startW))
            set("drag:" + ds.id) { s in
                s.design = ds.startSnap.design
                switch ds.id {
                case "title", "badge", "line": var st = s.design.style(for: ds.id) ?? ThumbTextStyle(); st.size = min(4, max(0.2, (st.size ?? 1) * ratio)); s.design.setStyle(st, for: ds.id)
                case "logo": s.design.logo.size = min(4, max(0.2, (s.design.logo.size ?? 1) * ratio))
                default:
                    if let i = s.design.extras.firstIndex(where: { "text:" + $0.id == ds.id }) { var st = s.design.extras[i].style; st.size = min(4, max(0.2, (st.size ?? 1) * ratio)); s.design.extras[i].style = st }
                    if let i = s.design.stickers.firstIndex(where: { "sticker:" + $0.id == ds.id }) { s.design.stickers[i].width = min(1, max(0.03, s.design.stickers[i].width * ratio)) }
                }
            }
        case .move:
            var ddx = dx, ddy = dy
            var target = ds.startFrame.offsetBy(dx: ddx, dy: ddy)
            if snapOn {
                var ox: [Double] = [], oy: [Double] = []
                for (k, f) in frames where k != ds.id { ox += [f.minX, f.midX, f.maxX]; oy += [f.minY, f.midY, f.maxY] }
                let sn = ThumbnailSnap.snap(target, threshold: 6 / canvas.width, otherX: ox, otherY: oy)
                ddx += sn.dx; ddy += sn.dy; guides = (sn.xGuide, sn.yGuide)
                target = ds.startFrame.offsetBy(dx: ddx, dy: ddy)
            } else { guides = (nil, nil) }
            let c = ThumbnailSnap.clamped(target); ddx = c.minX - ds.startFrame.minX; ddy = c.minY - ds.startFrame.minY
            set("drag:" + ds.id) { s in
                s.design = ds.startSnap.design
                switch ds.id {
                case "title": s.design.title.dx = (s.design.title.dx ?? 0) + ddx; s.design.title.dy = (s.design.title.dy ?? 0) + ddy
                case "badge": s.design.badge.dx = (s.design.badge.dx ?? 0) + ddx; s.design.badge.dy = (s.design.badge.dy ?? 0) + ddy
                case "line": s.design.line.dx = (s.design.line.dx ?? 0) + ddx; s.design.line.dy = (s.design.line.dy ?? 0) + ddy
                case "logo": s.design.logo.dx = (s.design.logo.dx ?? 0) + ddx; s.design.logo.dy = (s.design.logo.dy ?? 0) + ddy
                default:
                    if let i = s.design.extras.firstIndex(where: { "text:" + $0.id == ds.id }) { s.design.extras[i].x += ddx; s.design.extras[i].y += ddy }
                    if let i = s.design.stickers.firstIndex(where: { "sticker:" + $0.id == ds.id }) { s.design.stickers[i].x += ddx; s.design.stickers[i].y += ddy }
                }
            }
        }
    }
    func endDrag() { drag = nil; guides = (nil, nil) }

    func scaleSelected(_ k: Double) {
        guard let id = selection else { return }
        edit("scale:" + id) { d in
            switch id {
            case "title", "badge", "line": var st = d.style(for: id) ?? ThumbTextStyle(); st.size = min(4, max(0.2, (st.size ?? 1) * k)); d.setStyle(st, for: id)
            case "logo": d.logo.size = min(4, max(0.2, (d.logo.size ?? 1) * k))
            default:
                if let i = d.extras.firstIndex(where: { "text:" + $0.id == id }) { d.extras[i].style.size = min(4, max(0.2, (d.extras[i].style.size ?? 1) * k)) }
                if let i = d.stickers.firstIndex(where: { "sticker:" + $0.id == id }) { d.stickers[i].width = min(1, max(0.03, d.stickers[i].width * k)) }
            }
        }
    }
    func fixReadability() {
        guard let o = output else { return }
        edit { $0 = ThumbnailChecks.clearOfDurationBadge(ThumbnailChecks.easierToRead($0), frames: o.frames) }
    }

    // MARK: the short demo (it uses the real editor on the practice picture, with a pretend pointer)
    private var demoTask: Task<Void, Never>?
    func cancelDemo() { demoTask?.cancel(); demoTask = nil; ghost = nil; demoCaption = nil }
    func runDemo() {
        cancelDemo(); if !practice { enterPractice() }
        startAgain()
        demoTask = Task { @MainActor [weak self] in
            guard let self else { return }
            func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            @MainActor func glide(from a: CGPoint, to b: CGPoint, steps: Int = 36, apply: (Double) -> Void) async {
                for i in 0...steps { if Task.isCancelled { return }; let t = smoothstep(Double(i) / Double(steps)); self.ghost = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t); apply(t); await pause(0.025) }
            }
            await pause(0.6)
            guard let f = self.output?.frames["title"] else { return }
            self.demoCaption = "Click the words, then drag them anywhere"
            let a = CGPoint(x: f.midX, y: f.midY)
            await glide(from: CGPoint(x: 0.9, y: 0.9), to: a, steps: 20) { _ in }
            self.selection = "title"; await pause(0.5)
            await glide(from: a, to: CGPoint(x: a.x + 0.12, y: a.y + 0.14)) { t in self.edit("demo") { $0.title.dx = 0.12 * t; $0.title.dy = 0.14 * t } }
            await pause(0.8)
            guard !Task.isCancelled, let g = self.output?.frames["title"] else { return }
            self.demoCaption = "Pull the round dot to make them bigger"
            let corner = CGPoint(x: g.maxX, y: g.maxY)
            await glide(from: self.ghost ?? a, to: corner, steps: 20) { _ in }
            await glide(from: corner, to: CGPoint(x: corner.x + 0.04, y: corner.y + 0.03), steps: 20) { t in self.edit("demo2") { $0.title.size = 1 + 0.25 * t } }
            await pause(0.8)
            self.demoCaption = "Click a look to try it. Undo takes it back."
            self.ghost = CGPoint(x: 1.1, y: 0.5); self.section = .look
            await pause(1.4)
            if let p = ThumbnailPresets.preset("yellow") { self.applyPreset(p) }
            await pause(1.2)
            self.demoCaption = "Your turn. Nothing here is saved."; self.ghost = nil
            await pause(2.5)
            self.demoCaption = nil
        }
    }

    // MARK: saved looks
    func saveLook(named n: String) { var l = looks; l.add(name: n, design: design); l.save(); looks = l; notice = "Saved. You will find it under “My saved looks”." }
    func useLook(_ l: SavedThumbLook) { edit { $0 = ThumbnailLooks.apply(l, to: $0) }; selection = nil }
    func deleteLook(_ id: String) { var l = looks; l.delete(id); l.save(); looks = l }
    func useForAll(_ id: String?) { var l = looks; l.defaultID = id; l.save(); looks = l; notice = id == nil ? "Your videos use the app's own look again." : "New thumbnails will use this look." }
}

/// A made-up picture to practise on (drawn in code: no file, no licence). Practice never saves anything.
enum ThumbnailPractice {
    static func picture() -> CGImage {
        let W = 1600, H = 900
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let w = Double(W), h = Double(H)
        let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(red: 0.98, green: 0.66, blue: 0.34, alpha: 1), CGColor(red: 0.30, green: 0.42, blue: 0.78, alpha: 1)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        ctx.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.7, alpha: 1)); ctx.fillEllipse(in: CGRect(x: w * 0.60, y: h * 0.50, width: h * 0.24, height: h * 0.24))
        ctx.setFillColor(CGColor(red: 0.16, green: 0.34, blue: 0.24, alpha: 1)); ctx.fillEllipse(in: CGRect(x: -w * 0.25, y: -h * 0.55, width: w * 0.95, height: h * 0.9))
        ctx.setFillColor(CGColor(red: 0.07, green: 0.22, blue: 0.14, alpha: 1)); ctx.fillEllipse(in: CGRect(x: w * 0.35, y: -h * 0.62, width: w * 0.95, height: h * 0.92))
        ctx.setFillColor(CGColor(gray: 0.08, alpha: 1)); ctx.fill(CGRect(x: w * 0.69, y: h * 0.27, width: w * 0.05, height: h * 0.26)); ctx.fillEllipse(in: CGRect(x: w * 0.685, y: h * 0.50, width: w * 0.06, height: w * 0.06))
        return ctx.makeImage()!
    }
}
