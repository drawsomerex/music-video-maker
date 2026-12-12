// The one renderer for the camera director: the live monitor, the move tiles, the join check and the saved clip all draw through here, so what you see is what
// you get. It draws the picture as a fine mesh (a grid of small triangles) seen through a camera: a flat picture is just a flat mesh; with a depth map the mesh is
// pushed apart in depth, so a camera that turns, drifts or "dollies" shows near things moving more than far ones. It runs on the graphics chip (Metal, compiled
// from the text below when first needed, so it works in every build). If Metal is not available, `CameraFlat` draws the flat move with Core Graphics.
import Foundation
import CoreGraphics
import CoreVideo
import AVFoundation
import Metal

/// A depth picture: one value per pixel, 0 = farthest … 65535 = nearest.
public struct DepthMap: Equatable {
    public var width: Int, height: Int
    public var pixels: [UInt16]
    public init(width: Int, height: Int, pixels: [UInt16]) { self.width = width; self.height = height; self.pixels = pixels }
    public var isValid: Bool { width > 1 && height > 1 && pixels.count == width * height }
}

/// A picture ready to draw: its textures on the graphics chip and where it sits on the 1920×1080 canvas.
public final class CameraScene {
    let color: MTLTexture
    let depth: MTLTexture?
    public let canvasW: Double, canvasH: Double
    public let fit: CGRect                       // where the picture sits on the canvas (a square cover is shown whole with black bars; a wide picture fills it)
    public var hasDepth: Bool { depth != nil }
    init(color: MTLTexture, depth: MTLTexture?, canvasW: Double, canvasH: Double, fit: CGRect) { self.color = color; self.depth = depth; self.canvasW = canvasW; self.canvasH = canvasH; self.fit = fit }
    /// The rectangle the picture covers on a canvas, the same fit the still and older Ken Burns clips use.
    public static func fitRect(imageW iw: Double, imageH ih: Double, canvasW W: Double, canvasH H: Double, cover: Bool = false) -> CGRect {
        let target = W / H
        let fit = !cover && abs(iw / ih / target - 1) > PictureFit.tolerance ? min(W / iw, H / ih) : max(W / iw, H / ih)
        let w = iw * fit, h = ih * fit
        return CGRect(x: (W - w) / 2, y: (H - h) / 2, width: w, height: h)
    }
}

public final class CameraRenderer {
    /// nil when this Mac cannot draw with Metal (the flat Core Graphics path is used then).
    public static let shared: CameraRenderer? = CameraRenderer()

    private let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState, depthState: MTLDepthStencilState
    private let colorSampler: MTLSamplerState, depthSampler: MTLSamplerState
    private var textureCache: CVMetalTextureCache?
    private var depthTargets: [Int: MTLTexture] = [:]
    private let lock = NSLock()
    static let gridW = 160, gridH = 90

    struct Uniforms {
        var canvas: SIMD2<Float>, fitOrigin: SIMD2<Float>
        var fitSize: SIMD2<Float>, center: SIMD2<Float>
        var zoom: Float, roll: Float, yaw: Float, pitch: Float
        var D: Float, zScale: Float, focus: Float, alpha: Float
        var grid: SIMD2<Float>, hasDepth: Float, pad: Float
    }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float2 canvas; float2 fitOrigin; float2 fitSize; float2 center; float zoom; float roll; float yaw; float pitch;
               float D; float zScale; float focus; float alpha; float2 grid; float hasDepth; float pad; };
    struct VOut { float4 pos [[position]]; float2 uv; };
    vertex VOut cam_vertex(uint vid [[vertex_id]], constant U& u [[buffer(0)]], texture2d<float> depthTex [[texture(1)]], sampler ds [[sampler(1)]]) {
        const uint2 off[6] = { uint2(0,0), uint2(1,0), uint2(0,1), uint2(1,0), uint2(1,1), uint2(0,1) };
        uint gx = (uint)u.grid.x, gy = (uint)u.grid.y;
        uint cell = vid / 6, corner = vid % 6;
        float2 uv = float2(float(cell % gx + off[corner].x), float(cell / gx + off[corner].y)) / float2(float(gx), float(gy));
        float d = u.focus;
        if (u.hasDepth > 0.5) d = depthTex.sample(ds, uv, level(0)).r;
        float Z = (d - u.focus) * u.zScale;
        float2 P = u.fitOrigin + uv * u.fitSize - u.center;
        float cy = cos(u.yaw), sy = sin(u.yaw), cp = cos(u.pitch), sp = sin(u.pitch);
        float X1 = P.x * cy + Z * sy, Z1 = -P.x * sy + Z * cy;
        float Y2 = P.y * cp - Z1 * sp, Z2 = P.y * sp + Z1 * cp;
        float s = u.D / (u.D - Z2);
        float s0 = (6.0 * u.canvas.x) / (6.0 * u.canvas.x - Z);          // how the resting picture is seen from the usual distance: with no turn it is drawn exactly flat
        float2 q = P + float2(X1, Y2) * s - P * s0;
        float cr = cos(u.roll), sr = sin(u.roll);
        float2 r = float2(cr * q.x + sr * q.y, -sr * q.x + cr * q.y);
        float2 scr = r * u.zoom + u.canvas * 0.5;
        VOut o;
        o.pos = float4(scr.x / u.canvas.x * 2.0 - 1.0, 1.0 - scr.y / u.canvas.y * 2.0, clamp(0.5 - Z2 / (2.0 * u.canvas.x), 0.0, 1.0), 1.0);
        o.uv = uv;
        return o;
    }
    fragment float4 cam_fragment(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]], constant U& u [[buffer(0)]]) {
        float4 c = tex.sample(s, in.uv);
        return float4(c.rgb, u.alpha);
    }
    """

    private init?() {
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue(),
              let lib = try? dev.makeLibrary(source: Self.source, options: nil),
              let vf = lib.makeFunction(name: "cam_vertex"), let ff = lib.makeFunction(name: "cam_fragment") else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vf; d.fragmentFunction = ff
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        d.colorAttachments[0].isBlendingEnabled = true
        d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha; d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        d.colorAttachments[0].sourceAlphaBlendFactor = .one; d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        d.depthAttachmentPixelFormat = .depth32Float
        guard let ps = try? dev.makeRenderPipelineState(descriptor: d) else { return nil }
        let dd = MTLDepthStencilDescriptor(); dd.depthCompareFunction = .less; dd.isDepthWriteEnabled = true
        guard let dss = dev.makeDepthStencilState(descriptor: dd) else { return nil }
        let cs = MTLSamplerDescriptor(); cs.minFilter = .linear; cs.magFilter = .linear; cs.mipFilter = .linear; cs.sAddressMode = .clampToEdge; cs.tAddressMode = .clampToEdge; cs.maxAnisotropy = 4
        let ds = MTLSamplerDescriptor(); ds.minFilter = .linear; ds.magFilter = .linear; ds.sAddressMode = .clampToEdge; ds.tAddressMode = .clampToEdge
        guard let csState = dev.makeSamplerState(descriptor: cs), let dsState = dev.makeSamplerState(descriptor: ds) else { return nil }
        device = dev; queue = q; pipeline = ps; depthState = dss; colorSampler = csState; depthSampler = dsState
        CVMetalTextureCacheCreate(nil, nil, dev, nil, &textureCache)
    }

    // MARK: scenes
    /// Puts a picture (and its depth, if any) on the graphics chip. `maxPixel` keeps the memory modest (the saved clip uses 3840, the monitor less).
    public func makeScene(image: CGImage, depth: DepthMap? = nil, canvasW: Int = 1920, canvasH: Int = 1080, maxPixel: Int = 3840) -> CameraScene? {
        var img = image
        let longest = max(image.width, image.height)
        if longest > maxPixel {
            let k = Double(maxPixel) / Double(longest)
            let w = max(2, Int(Double(image.width) * k)), h = max(2, Int(Double(image.height) * k))
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: exportColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let small = c.makeImage() else { return nil }
            img = small
        }
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: exportColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let data = ctx.data else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: true)
        td.usage = [.shaderRead]; td.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: td) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() { blit.generateMipmaps(for: tex); blit.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
        var dtex: MTLTexture? = nil
        if let dm = depth, dm.isValid {
            let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Unorm, width: dm.width, height: dm.height, mipmapped: false)
            dd.usage = [.shaderRead]; dd.storageMode = .shared
            dtex = device.makeTexture(descriptor: dd)
            dm.pixels.withUnsafeBytes { dtex?.replace(region: MTLRegionMake2D(0, 0, dm.width, dm.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: dm.width * 2) }
        }
        let fit = CameraScene.fitRect(imageW: Double(image.width), imageH: Double(image.height), canvasW: Double(canvasW), canvasH: Double(canvasH))
        return CameraScene(color: tex, depth: dtex, canvasW: Double(canvasW), canvasH: Double(canvasH), fit: fit)
    }

    // MARK: drawing
    /// One thing to draw: a camera moment and how solidly it is laid over what is already there.
    public struct Layer { public var frame: CameraFrame; public var alpha: Double
        public init(_ frame: CameraFrame, alpha: Double = 1) { self.frame = frame; self.alpha = alpha } }

    private func depthTarget(_ w: Int, _ h: Int) -> MTLTexture? {
        let key = w << 20 | h
        if let t = depthTargets[key] { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        if depthTargets.count > 4 { depthTargets.removeAll() }
        depthTargets[key] = t
        return t
    }

    /// Draws `layers` (the first one over black) into `target` (a `bgra8Unorm` texture) and waits until it is done.
    @discardableResult
    public func draw(_ scene: CameraScene, depth s: CameraDepth, layers: [Layer], target: MTLTexture) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let dt = depthTarget(target.width, target.height), let cb = queue.makeCommandBuffer() else { return false }
        for (i, layer) in layers.enumerated() {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = i == 0 ? .clear : .load; pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            pass.depthAttachment.texture = dt; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
            guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return false }
            let W = scene.canvasW, H = scene.canvasH
            let strength = scene.hasDepth ? s.strength * layer.frame.depthAmount : 0
            let v = layer.frame.view(w: W, h: H, depthStrength: strength, focus: s.focus)
            let dolly = layer.frame.dolly * (scene.hasDepth ? 1 : 0)
            var u = Uniforms(canvas: SIMD2(Float(W), Float(H)), fitOrigin: SIMD2(Float(scene.fit.minX), Float(scene.fit.minY)), fitSize: SIMD2(Float(scene.fit.width), Float(scene.fit.height)),
                             center: SIMD2(Float(v.cx), Float(v.cy)), zoom: Float(v.zoom), roll: Float(layer.frame.roll * .pi / 180), yaw: Float(layer.frame.yaw * .pi / 180), pitch: Float(layer.frame.pitch * .pi / 180),
                             D: Float(W * (6 - 4.5 * dolly)), zScale: Float(strength * 0.4 * W), focus: Float(s.focus), alpha: Float(layer.alpha),
                             grid: SIMD2(Float(Self.gridW), Float(Self.gridH)), hasDepth: scene.hasDepth ? 1 : 0, pad: 0)
            enc.setRenderPipelineState(pipeline); enc.setDepthStencilState(depthState)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.size, index: 0); enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.size, index: 0)
            if let d = scene.depth { enc.setVertexTexture(d, index: 1); enc.setVertexSamplerState(depthSampler, index: 1) }
            enc.setFragmentTexture(scene.color, index: 0); enc.setFragmentSamplerState(colorSampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Self.gridW * Self.gridH * 6)
            enc.endEncoding()
        }
        cb.commit(); cb.waitUntilCompleted()
        return cb.status == .completed
    }

    /// Draws into a pixel buffer (the saved clip). The buffer must be 32BGRA and backed by an IOSurface.
    @discardableResult
    public func draw(_ scene: CameraScene, depth s: CameraDepth, layers: [Layer], into pb: CVPixelBuffer) -> Bool {
        guard let cache = textureCache else { return false }
        var cvTex: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &cvTex) == kCVReturnSuccess,
              let ct = cvTex, let tex = CVMetalTextureGetTexture(ct) else { return false }
        let ok = draw(scene, depth: s, layers: layers, target: tex)
        CVMetalTextureCacheFlush(cache, 0)
        return ok
    }

    /// The frame as plain bytes (BGRA, top row first), `width` × `height`. Used for the move tiles, the join check and the tests.
    public func pixels(_ scene: CameraScene, depth s: CameraDepth, layers: [Layer], width: Int, height: Int) -> [UInt8]? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: d), draw(scene, depth: s, layers: layers, target: tex) else { return nil }
        var out = [UInt8](repeating: 0, count: width * height * 4)
        tex.getBytes(&out, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return out
    }
    public func image(_ scene: CameraScene, depth s: CameraDepth, layers: [Layer], width: Int, height: Int) -> CGImage? {
        guard let px = pixels(scene, depth: s, layers: layers, width: width, height: height), let prov = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: exportColorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    /// The graphics chip, for a view that shows the live monitor.
    public var metalDevice: MTLDevice { device }
    /// Puts a finished frame on screen.
    public func present(_ drawable: MTLDrawable) {
        guard let cb = queue.makeCommandBuffer() else { return }
        cb.present(drawable); cb.commit()
    }
}

/// The flat move drawn with Core Graphics: the same camera maths without the 3D, for a Mac that cannot use Metal.
public enum CameraFlat {
    public static func draw(_ ctx: CGContext, image img: CGImage, frame: CameraFrame, canvasW W: Double, canvasH H: Double, alpha: Double = 1, cover: Bool = false) {
        let fit = CameraScene.fitRect(imageW: Double(img.width), imageH: Double(img.height), canvasW: W, canvasH: H, cover: cover)
        let v = frame.view(w: W, h: H)
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.interpolationQuality = .high
        ctx.translateBy(x: W / 2, y: H / 2)
        ctx.rotate(by: CGFloat(frame.roll * .pi / 180))                      // the picture turns the other way from the view (y runs up here)
        ctx.scaleBy(x: v.zoom, y: v.zoom)
        ctx.translateBy(x: -v.cx, y: -(H - v.cy))
        ctx.draw(img, in: CGRect(x: fit.minX, y: H - fit.maxY, width: fit.width, height: fit.height))
        ctx.restoreGState()
    }
}

extension LoopVideo {
    /// Saves a camera move on a picture as a 1080p clip of one full round (one steady move for "one way"). Uses the graphics chip when there is one.
    /// A picture that is not widescreen keeps its black bars. The camera never looks past the edge of the picture.
    public static func makeCameraClip(shot: CameraShot, picture: URL, depth: DepthMap? = nil, output: URL, width: Int = 1920, height: Int = 1080, progress: ((Double) -> Void)? = nil) async throws {
        guard let img = loadImage(picture, maxPixel: 3840) else { throw MVError("That picture could not be read.") }
        let rig = CameraRig(shot)
        let frames = rig.frameCount(fps: fps)
        let scene = CameraRenderer.shared.flatMap { $0.makeScene(image: img, depth: depth, canvasW: width, canvasH: height) }
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: scene?.hasDepth == true ? 9_000_000 : 6_000_000, AVVideoMaxKeyFrameIntervalKey: fps, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:], kCVPixelBufferMetalCompatibilityKey as String: true])
        writer.add(input)
        guard writer.startWriting() else { throw MVError("The camera move could not be started: \(writer.error?.localizedDescription ?? "unknown")") }
        writer.startSession(atSourceTime: .zero)
        for f in 0..<frames {
            try Task.checkCancellation()
            let cam = rig.frame(at: rig.u(forFrame: f, of: frames))
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var pbOut: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut) }
            guard let pb = pbOut ?? pixelBuffer(width, height) else { throw MVError("Not enough memory to make the camera move.") }
            if let r = CameraRenderer.shared, let sc = scene, r.draw(sc, depth: rig.shot.depth, layers: [.init(cam)], into: pb) {
            } else {
                paint(pb) { ctx in
                    ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    CameraFlat.draw(ctx, image: img, frame: cam, canvasW: Double(width), canvasH: Double(height))
                }
            }
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
            if f % 30 == 0 { progress?(Double(f) / Double(frames)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw MVError("The camera move could not be saved: \(writer.error?.localizedDescription ?? "unknown")") }
    }
}

/// "Check the join": does the end of the clip meet its start without a jump the viewer would notice?
public struct CameraSeamReport: Equatable {
    public var ok: Bool
    public var jump: Double, step: Double          // the picture change across the join, and across an ordinary step (0…1, share of full brightness)
    public var message: String
}
public enum CameraSeam {
    public static func check(shot: CameraShot, scene: CameraScene, renderer: CameraRenderer) -> CameraSeamReport {
        let rig = CameraRig(shot), n = rig.frameCount(fps: LoopVideo.fps)
        func px(_ f: Int) -> [UInt8]? { renderer.pixels(scene, depth: rig.shot.depth, layers: [.init(rig.frame(at: rig.u(forFrame: min(max(0, f), n - 1), of: n)))], width: 160, height: 90) }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double {
            var s = 0.0; var c = 0.0
            for i in stride(from: 0, to: a.count, by: 4) { for k in 0..<3 { s += abs(Double(a[i + k]) - Double(b[i + k])); c += 1 } }
            return s / max(1, c) / 255
        }
        guard let last = px(n - 1), let first = px(0) else { return CameraSeamReport(ok: true, jump: 0, step: 0, message: "The join could not be checked on this Mac.") }
        var step = 0.0
        for k in [n / 5, n / 2, (4 * n) / 5] { if let a = px(k), let b = px(k + 1) { step = max(step, diff(a, b)) } }
        let jump = diff(last, first)
        let soft = shot.repeatMode == .oneWayBlend && shot.blendSeconds >= 0.8
        if soft { return CameraSeamReport(ok: true, jump: jump, step: step, message: "Seamless. At the end the picture softly dissolves back to the start, so you will not see a jump.") }
        if jump <= max(step * 2.5, 0.004) { return CameraSeamReport(ok: true, jump: jump, step: step, message: shot.repeatMode == .endless ? "Seamless. The drift is a smooth loop with nothing to hide." : "Seamless. The camera comes back to where it began.") }
        return CameraSeamReport(ok: false, jump: jump, step: step, message: "You will notice a jump where the clip starts again. “Fix it” makes the picture softly dissolve from the end back to the start.")
    }
}
