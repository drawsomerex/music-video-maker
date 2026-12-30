// "Sharpen video clips": while a video is being made, every picture of a HeyGen / loop clip is enlarged one at a time before it is drawn
// (the clip file on disk is never changed, and nothing is kept except the few pictures being drawn).
//
// Chosen by measurement (M1 Pro, 768p clip, 96 pictures; see CHANGELOG and the benchmark notes):
//   Apple's quality 4× scaler: 0.98 s a picture and 3.4 GB of memory from 768p (0.32 s and 1.2 GB from 540p): too slow and too big.
//   Apple's low-latency 2× scaler (macOS 26): 0.014 s a picture and ~50 MB, crisper than plain scaling. Takes pictures up to 960 wide only,
//     so a bigger clip is first reduced to 960 wide (still 1920 after the 2×).
//   High-quality Lanczos + a mild sharpen (every macOS): 0.009 s, ~45 MB.
import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import VideoToolbox

public enum ClipUpscale {
    public enum Path: Equatable, Sendable {
        case none                                        // not needed (or switched off): the clip is drawn as it is
        case lowLatency2x(preWidth: Int, preHeight: Int) // reduce to this size (may equal the clip), then Apple's 2× scaler
        case lanczos(outWidth: Int, outHeight: Int)      // high-quality scaling + a mild sharpen
        /// The one line for the screen while a video is made.
        public var sentence: String {
            switch self {
            case .none: return ""
            case .lowLatency2x: return "Sharpening video clips with Apple's sharpening"
            case .lanczos: return "Sharpening video clips"
            }
        }
    }

    /// What this Mac can do (injectable so tests can pretend to be another macOS).
    public struct Capabilities: Sendable {
        public var macOS26: Bool
        /// The scale factors the low-latency scaler offers for a picture this size (empty = it can't take that size).
        public var lowLatencyFactors: @Sendable (Int, Int) -> [Float]
        public init(macOS26: Bool, lowLatencyFactors: @escaping @Sendable (Int, Int) -> [Float]) { self.macOS26 = macOS26; self.lowLatencyFactors = lowLatencyFactors }
        public static var current: Capabilities {
            if #available(macOS 26.0, *), VTLowLatencySuperResolutionScalerConfiguration.isSupported {
                return Capabilities(macOS26: true, lowLatencyFactors: { w, h in VTLowLatencySuperResolutionScalerConfiguration.supportedScaleFactors(frameWidth: w, frameHeight: h) })
            }
            return Capabilities(macOS26: false, lowLatencyFactors: { _, _ in [] })
        }
    }

    static func even(_ v: Double) -> Int { max(2, Int((v / 2).rounded()) * 2) }

    /// Which way to enlarge a clip of `srcW`×`srcH` that will be drawn about `targetLong` pixels on its long side.
    public static func choose(srcW: Int, srcH: Int, targetLong: Int, enabled: Bool, caps: Capabilities = .current) -> Path {
        guard enabled, srcW > 0, srcH > 0 else { return .none }
        let long = max(srcW, srcH)
        guard long < targetLong else { return .none }              // already as big as it will be shown
        if caps.macOS26 {
            // For 1080p/2K targets use Apple's 2× low-latency scaler when it reaches the target; for 4K targets allow Lanczos to hit full width cleanly.
            if targetLong <= 2560 {
                if caps.lowLatencyFactors(srcW, srcH).contains(2) { return .lowLatency2x(preWidth: srcW, preHeight: srcH) }
                let k = 960.0 / Double(long)
                let w = even(Double(srcW) * k), h = even(Double(srcH) * k)
                if caps.lowLatencyFactors(w, h).contains(2) { return .lowLatency2x(preWidth: w, preHeight: h) }
            }
        }
        let maxFactor = targetLong >= 3000 ? 4.0 : 2.0
        let k = min(maxFactor, Double(targetLong) / Double(long))
        return .lanczos(outWidth: even(Double(srcW) * k), outHeight: even(Double(srcH) * k))
    }

    /// The size of the picture `path` produces from a clip of `srcW`×`srcH`.
    public static func outputSize(_ path: Path, srcW: Int, srcH: Int) -> (Int, Int) {
        switch path {
        case .none: return (srcW, srcH)
        case .lowLatency2x(let w, let h): return (w * 2, h * 2)
        case .lanczos(let w, let h): return (w, h)
        }
    }

    /// The long side a clip should reach for a render of `width`×`height` (a clip shown in a tall frame is cropped, so it needs its height × 16/9).
    public static func targetLong(renderWidth: Int, renderHeight: Int) -> Int {
        renderHeight > renderWidth ? Int(Double(renderHeight) * 16.0 / 9.0) : renderWidth
    }
}

/// Enlarges pictures one at a time along a chosen path. Not thread safe: the caller (VideoClipSource) holds its lock.
final class ClipUpscaler: @unchecked Sendable {
    let path: ClipUpscale.Path
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private var session: Any?               // VTFrameProcessor (macOS 26)
    private var config: Any?
    private var failed = false
    private var bufs: (CVPixelBuffer, CVPixelBuffer)?
    private(set) var usedFallback = false   // the 2× scaler was wanted but failed: plain Lanczos was used instead
    private(set) var count = 0

    init(path: ClipUpscale.Path) { self.path = path }
    private let gate = NSLock()
    /// One scaler (and one Apple session) is shared by every clip reader that needs the same path: a second session costs a lot of memory.
    private static let sharedLock = NSLock()
    nonisolated(unsafe) private static var sharedByPath: [String: ClipUpscaler] = [:]
    static func shared(_ path: ClipUpscale.Path) -> ClipUpscaler {
        sharedLock.lock(); defer { sharedLock.unlock() }
        let key = "\(path)"
        if let s = sharedByPath[key] { return s }
        let s = ClipUpscaler(path: path); sharedByPath[key] = s; return s
    }
    /// Frees the shared sessions (when a video is finished).
    static func releaseShared() { sharedLock.lock(); sharedByPath = [:]; sharedLock.unlock() }
    deinit { if #available(macOS 26.0, *), let s = session as? VTFrameProcessor { s.endSession() } }

    /// The enlarged picture (nil = leave the picture as it is).
    func enlarge(_ img: CGImage) -> CGImage? {
        gate.lock(); defer { gate.unlock() }
        // Core Image hands back many temporary objects; without this pool they pile up (measured: +1.8 GB over a 16-second clip) until the whole video is drawn.
        return autoreleasepool { () -> CGImage? in
            switch path {
            case .none: return nil
            case .lanczos(let w, let h): count += 1; return lanczos(img, w, h)
            case .lowLatency2x(let pw, let ph):
                if #available(macOS 26.0, *), !failed, let out = lowLatency(img, pw, ph) { count += 1; return out }
                failed = true; usedFallback = true; count += 1
                return lanczos(img, pw * 2, ph * 2)
            }
        }
    }

    private func lanczos(_ img: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        let space = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        var c = CIImage(cgImage: img)
        let k = Double(w) / Double(img.width)
        c = c.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: Double(h) / Double(img.height) / k])
        c = c.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.35])
        return plainImage(c.cropped(to: CGRect(x: 0, y: 0, width: w, height: h)), space)
    }

    @available(macOS 26.0, *)
    private func lowLatency(_ img: CGImage, _ pw: Int, _ ph: Int) -> CGImage? {
        let space = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if session == nil {
            let cfg = VTLowLatencySuperResolutionScalerConfiguration(frameWidth: pw, frameHeight: ph, scaleFactor: 2)
            let p = VTFrameProcessor()
            do { try p.startSession(configuration: cfg) } catch { return nil }
            config = cfg; session = p
        }
        guard let cfg = config as? VTLowLatencySuperResolutionScalerConfiguration, let proc = session as? VTFrameProcessor else { return nil }
        func buffer(_ attrs: [String: Any], _ w: Int, _ h: Int) -> CVPixelBuffer? {
            var a = attrs; a[kCVPixelBufferWidthKey as String] = w; a[kCVPixelBufferHeightKey as String] = h
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, (a[kCVPixelBufferPixelFormatTypeKey as String] as? NSNumber)?.uint32Value ?? kCVPixelFormatType_32BGRA, a as CFDictionary, &pb)
            return pb
        }
        // the same two buffers every time (new ones for every picture pile up in the graphics memory)
        if bufs == nil { if let a = buffer(cfg.sourcePixelBufferAttributes, pw, ph), let b = buffer(cfg.destinationPixelBufferAttributes, pw * 2, ph * 2) { bufs = (a, b) } }
        guard let (inPB, outPB) = bufs else { return nil }
        var src = CIImage(cgImage: img)
        if img.width != pw || img.height != ph {                       // reduce first (a clip bigger than the scaler takes)
            let k = Double(pw) / Double(img.width)
            src = src.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: Double(ph) / Double(img.height) / k])
        }
        ci.render(src, to: inPB, bounds: CGRect(x: 0, y: 0, width: pw, height: ph), colorSpace: space)
        let t = CMTime(value: CMTimeValue(count), timescale: 30)
        guard let sf = VTFrameProcessorFrame(buffer: inPB, presentationTimeStamp: t), let df = VTFrameProcessorFrame(buffer: outPB, presentationTimeStamp: t) else { return nil }
        let params = VTLowLatencySuperResolutionScalerParameters(sourceFrame: sf, destinationFrame: df)
        let done = DispatchSemaphore(value: 0)
        let box = ResultBox()
        Task.detached { do { try await proc.process(parameters: params); box.ok = true } catch { box.ok = false }; done.signal() }
        done.wait()
        guard box.ok else { return nil }
        let out = CIImage(cvPixelBuffer: outPB, options: [.colorSpace: space])
        return plainImage(out, space)
    }

    /// A picture held in ordinary memory (not graphics memory), so many of them in flight never pile up as GPU surfaces.
    private func plainImage(_ c: CIImage, _ space: CGColorSpace) -> CGImage? {
        let w = Int(c.extent.width), h = Int(c.extent.height), bpr = w * 4
        var bytes = Data(count: bpr * h)
        bytes.withUnsafeMutableBytes { ci.render(c, toBitmap: $0.baseAddress!, rowBytes: bpr, bounds: c.extent, format: .BGRA8, colorSpace: space) }
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    private final class ResultBox: @unchecked Sendable { var ok = false }
}
