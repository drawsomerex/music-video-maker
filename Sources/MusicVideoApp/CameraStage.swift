// The live camera monitor and everything that feeds it: the picture on the graphics chip, the clock that plays the move, the animated move tiles, and the depth.
// The monitor draws through the same renderer that makes the saved clip (MVCore `CameraRenderer`), so what plays here is what the clip will show.
import SwiftUI
import MetalKit
import AppKit
import MVCore

/// Shared state of the monitor for one picture. The draw loop reads the plain properties; SwiftUI only sees the published ones.
@MainActor
final class CameraStage: ObservableObject {
    @Published var playing = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published var flatPreview = false              // the A/B check: show the same move without the 3D
    @Published var fast = false                     // watch 5 times faster
    @Published var joinMode = false                 // loop the last seconds into the first seconds, to look at the join
    @Published var ready = false                    // the picture is on the graphics chip
    @Published var failed = false
    @Published var depthImage: CGImage?             // a small grey picture of the depth, for the owner to see
    @Published var depthBusy = false
    @Published var depthKind = ""                   // "Quick 3D", "Better 3D" or the photo's own depth
    @Published var modelProgress: Double?           // while Better 3D downloads
    @Published var modelError: String?
    @Published var modelInstalled = DepthModel.isInstalled

    var shot = CameraShot.preset(.pushIn)           // set by the view on every change
    var scene: CameraScene?
    var depthMap: DepthMap?
    var pictureURL: URL?
    var tau = 0.0                                   // seconds into the loop
    private var lastTick: CFTimeInterval = 0
    private var joinClock = 0.0
    weak var mtk: MTKView?
    private var downloadTask: Task<Void, Never>?

    var period: Double { shot.repeatMode == .oneWayBlend ? max(1, shot.seconds - shot.blendSeconds) : shot.seconds }
    /// Where the playhead is, 0…1 of the shot (what the timeline draws).
    var playhead: Double { min(1, max(0, currentTau / max(1, shot.seconds))) }
    var currentTau: Double {
        if joinMode { let p = period; let t = (p - 2 + joinClock.truncatingRemainder(dividingBy: 4)); return t.truncatingRemainder(dividingBy: p) < 0 ? t + p : t.truncatingRemainder(dividingBy: p) }
        return tau
    }

    /// The layers to draw `t` seconds into the loop. A one-way move ends with the soft blend the long video makes: the end dissolving into the start.
    func layers(at t: Double) -> [CameraRenderer.Layer] {
        let rig = CameraRig(shot), secs = shot.seconds
        if shot.repeatMode == .oneWayBlend {
            let f = shot.blendSeconds, P = period
            var x = t.truncatingRemainder(dividingBy: P); if x < 0 { x += P }
            if x < f, f > 0 { let s = min(1, max(0, x / f)); return [.init(rig.frame(at: (P + x) / secs)), .init(rig.frame(at: x / secs), alpha: s * s * (3 - 2 * s))] }
            return [.init(rig.frame(at: x / secs))]
        }
        var x = t.truncatingRemainder(dividingBy: secs); if x < 0 { x += secs }
        return [.init(rig.frame(at: x / secs))]
    }

    func tick(now: CFTimeInterval) {
        defer { lastTick = now }
        guard playing, lastTick > 0 else { return }
        let dt = min(0.1, now - lastTick) * (fast ? 5 : 1)
        if joinMode { joinClock += dt } else { tau = (tau + dt).truncatingRemainder(dividingBy: period) }
    }
    func scrub(to u: Double) {
        joinMode = false
        tau = min(period - 0.001, max(0, u * shot.seconds)); requestDraw()
    }
    func requestDraw() { mtk?.setNeedsDisplay(mtk?.bounds ?? .zero); if mtk?.isPaused == true { mtk?.draw() } }
    func togglePlay() { playing.toggle(); lastTick = 0; mtk?.isPaused = !playing; mtk?.enableSetNeedsDisplay = !playing; requestDraw() }
    func playJoin(_ on: Bool) { joinMode = on; joinClock = 0; if on { playing = true; mtk?.isPaused = false; mtk?.enableSetNeedsDisplay = false }; lastTick = 0 }

    // MARK: picture and depth
    func load(picture url: URL, depthSettings: CameraDepth) async {
        if pictureURL == url, scene != nil { return }
        pictureURL = url; ready = false; failed = false
        let loaded: (CameraScene?, DepthMap?, CGImage?) = await Task.detached(priority: .userInitiated) { [url] in
            guard let r = CameraRenderer.shared, let img = loadPictureForMonitor(url) else { return (nil, nil, nil) }
            // the saved depth if it is still this picture's, else a quick guess kept in memory only (nothing is written until 3D is chosen)
            let map = CameraDepthStore.load(for: url, settings: depthSettings) ?? DepthEstimator.light(url)
            return (r.makeScene(image: img, depth: map, maxPixel: 2048), map, map.flatMap(depthPreview))
        }.value
        guard pictureURL == url else { return }
        scene = loaded.0; depthMap = loaded.1; depthImage = loaded.2
        depthKind = loaded.1 == nil ? "" : (depthSettings.source == "model" ? "Better 3D" : (depthSettings.source == "embedded" ? "the photo's own depth" : "Quick 3D"))
        ready = loaded.0 != nil; failed = loaded.0 == nil
        requestDraw()
    }
    /// Measures the depth again with the best way available (after Better 3D has been installed, or when asked) and keeps it. Returns the settings to store.
    func remeasureDepth(settings: CameraDepth, force: Bool) async -> CameraDepth? {
        guard let url = pictureURL else { return nil }
        depthBusy = true; defer { depthBusy = false }
        let result = await Task.detached(priority: .userInitiated) { DepthEstimator.ensure(picture: url, settings: settings, wantModel: true, force: force) }.value
        guard let (map, s) = result, pictureURL == url, let img = loadPictureForMonitor(url), let r = CameraRenderer.shared else { return nil }
        depthMap = map; depthImage = depthPreview(map)
        scene = r.makeScene(image: img, depth: map, maxPixel: 2048) ?? scene
        depthKind = s.source == "model" ? "Better 3D" : (s.source == "embedded" ? "the photo's own depth" : "Quick 3D")
        requestDraw()
        return s
    }
    func startModelDownload(then: @escaping () -> Void) {
        guard modelProgress == nil else { return }
        modelError = nil; modelProgress = 0
        downloadTask = Task { [weak self] in
            do {
                try await DepthModel.install { p in Task { @MainActor in self?.modelProgress = p } }
                self?.modelInstalled = true; self?.modelProgress = nil
                then()
            } catch is CancellationError { self?.modelProgress = nil }
            catch { self?.modelProgress = nil; self?.modelError = (error as? MVError)?.message ?? error.localizedDescription }
        }
    }
    func cancelDownload() { downloadTask?.cancel(); downloadTask = nil; modelProgress = nil }
}

func loadPictureForMonitor(_ url: URL) -> CGImage? { loadImagePreview(url) }
private func loadImagePreview(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2048, kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
}
func depthPreview(_ m: DepthMap) -> CGImage? {
    guard m.isValid, let prov = CGDataProvider(data: Data(m.pixels.map { UInt8($0 >> 8) }) as CFData) else { return nil }
    return CGImage(width: m.width, height: m.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: m.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}

// MARK: the live monitor

/// A Metal view that plays the camera move through the shared renderer.
struct CameraMonitor: NSViewRepresentable {
    @ObservedObject var stage: CameraStage
    var revision: Int                                // changes whenever the move changes, so the view draws again
    func makeCoordinator() -> Coordinator { Coordinator(stage) }
    func makeNSView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: CameraRenderer.shared?.metalDevice)
        v.colorPixelFormat = .bgra8Unorm; v.framebufferOnly = true; v.autoResizeDrawable = false; v.drawableSize = CGSize(width: 960, height: 540)
        v.preferredFramesPerSecond = 30; v.delegate = context.coordinator
        v.isPaused = !stage.playing; v.enableSetNeedsDisplay = !stage.playing
        (v.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.itur_709)
        v.setAccessibilityLabel("Live camera monitor")
        stage.mtk = v
        return v
    }
    func updateNSView(_ v: MTKView, context: Context) {
        v.isPaused = !stage.playing; v.enableSetNeedsDisplay = !stage.playing
        stage.mtk = v
        if !stage.playing { v.setNeedsDisplay(v.bounds) }
    }
    final class Coordinator: NSObject, MTKViewDelegate {
        let stage: CameraStage
        init(_ s: CameraStage) { stage = s }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                stage.tick(now: CACurrentMediaTime())
                guard let r = CameraRenderer.shared, let sc = stage.scene, let drawable = view.currentDrawable else { return }
                if r.draw(sc, depth: { var d = stage.shot.depth; if stage.flatPreview { d.strength = 0 }; return d }(), layers: stage.layers(at: stage.currentTau), target: drawable.texture) { r.present(drawable) }
            }
        }
    }
}

// MARK: the animated move tiles

/// Draws every ready-made move on the owner's own picture, over and over, small and cheap (about 12 pictures a second, only while the tiles are on screen).
@MainActor
final class CameraTileBoard: ObservableObject {
    @Published var images: [CameraPreset: CGImage] = [:]
    private var timer: Timer?
    private var t0 = CACurrentMediaTime()
    private let queue = DispatchQueue(label: "camera.tiles", qos: .utility)
    private var busy = false
    func start(stage: CameraStage, amount: @escaping () -> Double, smooth: @escaping () -> CameraEase, hover: @escaping () -> CameraPreset?) {
        stop()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || images.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.busy, let sc = stage.scene else { return }
                let now = CACurrentMediaTime() - self.t0, a = amount(), sm = smooth(), hot = hover()
                self.busy = true
                self.queue.async { [weak self] in
                    var out: [CameraPreset: CGImage] = [:]
                    if let r = CameraRenderer.shared {
                        for p in CameraPreset.allCases {
                            let shot = CameraShot.preset(p, amount: a, smooth: sm)
                            let cycle = p == hot ? 3.0 : 6.0                      // a tile under the pointer plays faster
                            let u = (now / cycle).truncatingRemainder(dividingBy: 1)
                            let rig = CameraRig(shot)
                            let depth = CameraDepth(strength: sc.hasDepth ? shot.depth.strength : 0, focus: 0.5)
                            if let img = r.image(sc, depth: depth, layers: [.init(rig.frame(at: shot.repeatMode == .oneWayBlend ? u : u))], width: 224, height: 126) { out[p] = img }
                        }
                    }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.images = out; self?.busy = false } }
                }
            }
        }
    }
    func stop() { timer?.invalidate(); timer = nil; busy = false }
}
