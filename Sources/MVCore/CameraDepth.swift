// Depth for the camera director's 3D look. Near things move more than far things when the camera drifts, so the picture needs to know what is near.
// The best guess comes from Depth Anything V2 Small (Apache-2.0), a small Core ML model downloaded once when the owner asks for "Better 3D" (about 50 MB, never
// bundled). Without it the app uses Apple's own tools (the photo's own depth, the subject Vision finds, or a landscape rule: the ground is near, the sky far),
// which need no download. The depth is kept beside the picture as a small grey PNG together with a fingerprint of the picture, so a changed picture is measured again.
import Foundation
import CoreGraphics
import CoreML
import Vision
import ImageIO
import AVFoundation
import CryptoKit

public enum DepthSourceKind: String, Codable { case embedded, model, light
    public var title: String { switch self { case .embedded: "the photo's own depth"; case .model: "Better 3D"; case .light: "Quick 3D" } }
    /// Which tier to use: the photo's own depth when it has some, the model when it is installed and wanted, else the free built-in guess.
    public static func choose(hasEmbedded: Bool, modelInstalled: Bool, wantModel: Bool = true) -> DepthSourceKind {
        if hasEmbedded { return .embedded }
        return modelInstalled && wantModel ? .model : .light
    }
}

extension DepthMap {
    /// Values 0…1 (near = 1) stretched to the full range, softened a little at the edges so near things do not tear away from far ones.
    public static func normalized(_ v: [Float], width: Int, height: Int, soften: Int = 2) -> DepthMap? {
        guard width > 1, height > 1, v.count == width * height else { return nil }
        var f = v.map { $0.isFinite ? $0 : 0 }
        if soften > 0 { for _ in 0..<2 { f = boxBlur(f, width, height, soften) } }
        let sorted = f.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.01)], hi = sorted[Int(Double(sorted.count - 1) * 0.99)]
        let span = hi - lo
        let px = f.map { v -> UInt16 in span < 1e-6 ? 32768 : UInt16(max(0, min(65535, ((v - lo) / span) * 65535))) }
        return DepthMap(width: width, height: height, pixels: px)
    }
    static func boxBlur(_ a: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] {
        var tmp = [Float](repeating: 0, count: a.count), out = tmp
        for y in 0..<h { for x in 0..<w {
            var s: Float = 0, n: Float = 0
            for k in max(0, x - r)...min(w - 1, x + r) { s += a[y * w + k]; n += 1 }
            tmp[y * w + x] = s / n } }
        for y in 0..<h { for x in 0..<w {
            var s: Float = 0, n: Float = 0
            for k in max(0, y - r)...min(h - 1, y + r) { s += tmp[k * w + x]; n += 1 }
            out[y * w + x] = s / n } }
        return out
    }
    /// The average nearness 0…1 (a flat map is near 0.5).
    public var mean: Double { pixels.isEmpty ? 0 : Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count) / 65535 }
}

/// Where a picture's depth is kept and how it is recognised.
public enum CameraDepthStore {
    /// "depth-<picture name>.png", beside the picture in the project folder.
    public static func sidecar(for picture: URL) -> URL {
        picture.deletingLastPathComponent().appendingPathComponent("depth-" + picture.deletingPathExtension().lastPathComponent + ".png")
    }
    /// A fingerprint of the picture's bytes: a changed, fixed or sharpened picture gets a different one.
    public static func hash(of picture: URL) -> String? {
        guard let d = try? Data(contentsOf: picture, options: .mappedIfSafe) else { return nil }
        return SHA256.hash(data: d).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
    @discardableResult
    public static func save(_ map: DepthMap, for picture: URL) -> String? {
        guard map.isValid, let h = hash(of: picture) else { return nil }
        let bytes = map.pixels.map { UInt8($0 >> 8) }
        guard let prov = CGDataProvider(data: Data(bytes) as CFData),
              let img = CGImage(width: map.width, height: map.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: map.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(sidecar(for: picture) as CFURL, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest) ? h : nil
    }
    /// The saved depth, but only when it was measured from this very picture.
    public static func load(for picture: URL, settings: CameraDepth) -> DepthMap? {
        guard settings.source != "none", let want = settings.hash, hash(of: picture) == want else { return nil }
        return read(sidecar(for: picture))
    }
    public static func read(_ url: URL) -> DepthMap? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        guard w > 1, h > 1, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.assumingMemoryBound(to: UInt8.self)
        return DepthMap(width: w, height: h, pixels: (0..<(w * h)).map { UInt16(p[$0]) * 257 })
    }
}

/// Makes a depth picture for a picture, with the best way available.
public enum DepthEstimator {
    /// The depth already inside a photo (an iPhone portrait or a depth photo), if it has some.
    public static func embedded(_ picture: URL) -> DepthMap? {
        guard let src = CGImageSourceCreateWithURL(picture as CFURL, nil),
              let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeDisparity) as? [AnyHashable: Any],
              let dd = try? AVDepthData(fromDictionaryRepresentation: info) else { return nil }
        let f = dd.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32).depthDataMap
        CVPixelBufferLockBaseAddress(f, .readOnly); defer { CVPixelBufferUnlockBaseAddress(f, .readOnly) }
        let w = CVPixelBufferGetWidth(f), h = CVPixelBufferGetHeight(f), bpr = CVPixelBufferGetBytesPerRow(f)
        guard let base = CVPixelBufferGetBaseAddress(f) else { return nil }
        var v = [Float](repeating: 0, count: w * h)
        for y in 0..<h { let row = base.advanced(by: y * bpr).assumingMemoryBound(to: Float.self); for x in 0..<w { v[y * w + x] = row[x] } }
        return DepthMap.normalized(v, width: w, height: h)
    }

    /// The built-in guess: the subject Apple's Vision finds is near, and the ground is nearer than the sky.
    public static func light(_ picture: URL) -> DepthMap? {
        guard let img = loadImage(picture, maxPixel: 512) else { return nil }
        let W = 256, H = max(64, Int((256.0 * Double(img.height) / Double(img.width)).rounded()))
        var mask = [Float](repeating: 0, count: W * H)
        if let m = foregroundMask(img, width: W, height: H) { mask = m }
        var v = [Float](repeating: 0, count: W * H)
        for y in 0..<H {
            let t = Float(y) / Float(H - 1)
            let s = max(0, min(1, (t - 0.2) / 0.8)), ramp = 0.1 + 0.55 * s * s * (3 - 2 * s)         // the sky (top) is far, the ground (bottom) is near
            for x in 0..<W { let m = mask[y * W + x]; v[y * W + x] = ramp * (1 - m) + m * (0.7 + 0.3 * ramp) }
        }
        return DepthMap.normalized(v, width: W, height: H, soften: 3)
    }
    static func foregroundMask(_ img: CGImage, width W: Int, height H: Int) -> [Float]? {
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        let req = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([req])) != nil, let obs = req.results?.first, !obs.allInstances.isEmpty,
              let buf = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) else { return nil }
        CVPixelBufferLockBaseAddress(buf, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        let bw = CVPixelBufferGetWidth(buf), bh = CVPixelBufferGetHeight(buf), bpr = CVPixelBufferGetBytesPerRow(buf)
        guard let base = CVPixelBufferGetBaseAddress(buf), bw > 0, bh > 0 else { return nil }
        let is32 = CVPixelBufferGetPixelFormatType(buf) == kCVPixelFormatType_OneComponent32Float
        var out = [Float](repeating: 0, count: W * H)
        for y in 0..<H { for x in 0..<W {
            let sx = min(bw - 1, x * bw / W), sy = min(bh - 1, y * bh / H)
            out[y * W + x] = is32 ? base.advanced(by: sy * bpr).assumingMemoryBound(to: Float.self)[sx] : Float(base.advanced(by: sy * bpr).assumingMemoryBound(to: UInt8.self)[sx]) / 255
        } }
        return out
    }

    /// Depth Anything V2 Small on this Mac. nil if the model is not installed or fails (the caller falls back to the built-in guess).
    public static func model(_ picture: URL) -> DepthMap? {
        guard let compiled = DepthModel.compiledURL, let img = loadImage(picture, maxPixel: 1024) else { return nil }
        let cfg = MLModelConfiguration(); cfg.computeUnits = .cpuAndNeuralEngine
        guard let ml = try? MLModel(contentsOf: compiled, configuration: cfg), let vm = try? VNCoreMLModel(for: ml) else { return nil }
        let req = VNCoreMLRequest(model: vm); req.imageCropAndScaleOption = .scaleFill
        guard (try? VNImageRequestHandler(cgImage: img, options: [:]).perform([req])) != nil, let r = req.results?.first else { return nil }
        if let px = r as? VNPixelBufferObservation { return fromBuffer(px.pixelBuffer) }
        if let fv = r as? VNCoreMLFeatureValueObservation {
            if let buf = fv.featureValue.imageBufferValue { return fromBuffer(buf) }
            if let arr = fv.featureValue.multiArrayValue {
                let shape = arr.shape.map(\.intValue), h = shape[shape.count - 2], w = shape[shape.count - 1]
                let n = w * h
                guard n > 0, arr.count >= n else { return nil }
                var v = [Float](repeating: 0, count: n)
                for i in 0..<n { v[i] = arr[arr.count - n + i].floatValue }
                return DepthMap.normalized(v, width: w, height: h, soften: 1)
            }
        }
        return nil
    }
    static func fromBuffer(_ buf: CVPixelBuffer) -> DepthMap? {
        CVPixelBufferLockBaseAddress(buf, .readOnly); defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        let w = CVPixelBufferGetWidth(buf), h = CVPixelBufferGetHeight(buf), bpr = CVPixelBufferGetBytesPerRow(buf)
        guard let base = CVPixelBufferGetBaseAddress(buf) else { return nil }
        var v = [Float](repeating: 0, count: w * h)
        switch CVPixelBufferGetPixelFormatType(buf) {
        case kCVPixelFormatType_OneComponent8: for y in 0..<h { let r = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self); for x in 0..<w { v[y * w + x] = Float(r[x]) } }
        case kCVPixelFormatType_OneComponent16Half: for y in 0..<h { let r = base.advanced(by: y * bpr).assumingMemoryBound(to: Float16.self); for x in 0..<w { v[y * w + x] = Float(r[x]) } }
        case kCVPixelFormatType_OneComponent32Float, kCVPixelFormatType_DepthFloat32, kCVPixelFormatType_DisparityFloat32: for y in 0..<h { let r = base.advanced(by: y * bpr).assumingMemoryBound(to: Float.self); for x in 0..<w { v[y * w + x] = r[x] } }
        default: return nil
        }
        return DepthMap.normalized(v, width: w, height: h, soften: 1)
    }

    /// The saved depth for a picture if it is still the right one; else measured now with the best way available and saved. Returns the settings to store.
    public static func ensure(picture: URL, settings: CameraDepth, wantModel: Bool = true, force: Bool = false) -> (DepthMap, CameraDepth)? {
        var s = settings
        if !force, let m = CameraDepthStore.load(for: picture, settings: s), !(wantModel && s.source == "light" && DepthModel.isInstalled) { return (m, s) }
        let kind = DepthSourceKind.choose(hasEmbedded: embedded(picture) != nil, modelInstalled: DepthModel.isInstalled, wantModel: wantModel)
        var map: DepthMap? = nil, used = kind
        if kind == .embedded { map = embedded(picture) }
        if map == nil && kind != .light { map = model(picture); used = .model }
        if map == nil { map = light(picture); used = .light }
        guard let m = map, let h = CameraDepthStore.save(m, for: picture) else { return nil }
        s.source = used.rawValue; s.hash = h
        return (m, s)
    }
}

/// The one-time download of Depth Anything V2 Small (Core ML, Apple's conversion on Hugging Face, Apache-2.0).
public enum DepthModel {
    public static let repo = "apple/coreml-depth-anything-v2-small"
    public static let package = "DepthAnythingV2SmallF16.mlpackage"
    public static let approximateMegabytes = 50
    /// Where the model is kept: `MV_DEPTH_MODEL_DIR` for tests, else the app's own support folder.
    public static var directory: URL {
        if let d = ProcessInfo.processInfo.environment["MV_DEPTH_MODEL_DIR"] { return URL(fileURLWithPath: d) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MusicVideo/models/depth-anything-v2-small")
    }
    public static var compiledURL: URL? {
        let u = directory.appendingPathComponent("model.mlmodelc")
        return FileManager.default.fileExists(atPath: u.appendingPathComponent("coremldata.bin").path) ? u : nil
    }
    public static var isInstalled: Bool { compiledURL != nil }
    /// The server the files come from (Hugging Face; a test can point it at a local one).
    public static var host: String { ProcessInfo.processInfo.environment["MV_DEPTH_MODEL_HOST"] ?? "https://huggingface.co" }

    public struct Item: Equatable { public var path: String; public var size: Int64; public var sha256: String? }
    /// The files of the package with their sizes and the checksums the server states for them.
    public static func parseListing(_ data: Data) -> [Item]? {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        let items = arr.compactMap { e -> Item? in
            guard e["type"] as? String == "file", let p = e["path"] as? String, p.hasPrefix(package + "/") else { return nil }
            let size = (e["size"] as? NSNumber)?.int64Value ?? 0
            let oid = (e["lfs"] as? [String: Any])?["oid"] as? String
            return Item(path: p, size: size, sha256: oid)
        }
        return items.isEmpty ? nil : items
    }
    public static func sha256(of file: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Downloads, checks (size and sha-256 of every file against what the server states) and prepares the model. `progress` runs 0…1. Throws a plain-English error; a
    /// retry starts again from the files not yet complete.
    public static func install(progress: @escaping (Double) -> Void) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let listURL = URL(string: "\(host)/api/models/\(repo)/tree/main?recursive=true") else { throw MVError("The 3D model address is not valid.") }
        let (listData, resp) = try await URLSession.shared.data(from: listURL)
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let items = parseListing(listData) else { throw MVError("The 3D model list could not be read. Check the internet connection and try again.") }
        let total = max(1, items.reduce(0) { $0 + $1.size }); var done: Int64 = 0
        let pkg = directory.appendingPathComponent(package)
        for it in items {
            try Task.checkCancellation()
            let dest = directory.appendingPathComponent(it.path)
            if fm.fileExists(atPath: dest.path), (try? fm.attributesOfItem(atPath: dest.path)[.size] as? Int64) == it.size, it.sha256 == nil || sha256(of: dest) == it.sha256 { done += it.size; progress(Double(done) / Double(total)); continue }
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let url = URL(string: "\(host)/\(repo)/resolve/main/\(it.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? it.path)") else { throw MVError("The 3D model address is not valid.") }
            let base = done
            let tmp = try await Downloader.download(url) { got in progress(min(0.98, Double(base + got) / Double(total))) }
            defer { try? fm.removeItem(at: tmp) }
            let size = (try? fm.attributesOfItem(atPath: tmp.path)[.size] as? Int64) ?? 0
            if it.size > 0 && size != it.size { throw MVError("The 3D model download came out the wrong size (the connection may have dropped). Try again.") }
            if let want = it.sha256, sha256(of: tmp) != want { throw MVError("The 3D model download did not pass its safety check, so it was not used. Try again.") }
            try? fm.removeItem(at: dest); try fm.moveItem(at: tmp, to: dest)
            done += it.size; progress(min(0.98, Double(done) / Double(total)))
        }
        let compiledTmp = try await MLModel.compileModel(at: pkg)
        let final = directory.appendingPathComponent("model.mlmodelc")
        try? fm.removeItem(at: final); try fm.moveItem(at: compiledTmp, to: final)
        try? fm.removeItem(at: pkg)                                          // the compiled copy is all that is needed (saves about 50 MB)
        progress(1)
    }
    public static func remove() { try? FileManager.default.removeItem(at: directory) }

    /// A plain download with progress.
    final class Downloader: NSObject, URLSessionDownloadDelegate {
        private var cont: CheckedContinuation<URL, Error>?
        private var onProgress: ((Int64) -> Void)?
        private var session: URLSession?
        static func download(_ url: URL, progress: @escaping (Int64) -> Void) async throws -> URL {
            let d = Downloader()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c in
                    d.cont = c; d.onProgress = progress
                    d.session = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
                    d.session?.downloadTask(with: url).resume()
                }
            } onCancel: { d.session?.invalidateAndCancel() }
        }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData b: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) { onProgress?(w) }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            let keep = FileManager.default.temporaryDirectory.appendingPathComponent("mvdepth-\(UUID().uuidString)")
            if let code = (downloadTask.response as? HTTPURLResponse)?.statusCode, code != 200 { cont?.resume(throwing: MVError("The 3D model server answered with an error (\(code)). Try again later.")); cont = nil; s.finishTasksAndInvalidate(); return }
            do { try FileManager.default.moveItem(at: location, to: keep); cont?.resume(returning: keep) } catch { cont?.resume(throwing: error) }
            cont = nil; s.finishTasksAndInvalidate()
        }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let e = error, let c = cont { c.resume(throwing: MVError("The 3D model could not be downloaded: \(e.localizedDescription)")); cont = nil }
            s.finishTasksAndInvalidate()
        }
    }
}
