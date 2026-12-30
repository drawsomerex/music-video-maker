import XCTest
import AVFoundation
import CoreGraphics
import ImageIO
@testable import MVCore

/// A pretend Mac for the download tests.
final class FakeBackend: UpscaleModelBackend, @unchecked Sendable {
    let lock = NSLock()
    var reason: String?
    var raw: [UpscaleModelKind: UpscaleRawStatus] = [.image: .downloadRequired, .video: .downloadRequired]
    var pct: [UpscaleModelKind: Double] = [.image: 0, .video: 0]
    var error: Error?                     // what the download ends with
    var hold = false                      // true = never finishes on its own
    var finishers: [() -> Void] = []
    var unsupportedReason: String? { reason }
    func status(_ k: UpscaleModelKind) -> UpscaleRawStatus { lock.lock(); defer { lock.unlock() }; return raw[k]! }
    func percent(_ k: UpscaleModelKind) -> Double { lock.lock(); defer { lock.unlock() }; return pct[k]! }
    func startDownload(_ k: UpscaleModelKind, completion: @escaping @Sendable (Error?) -> Void) {
        lock.lock(); raw[k] = .downloading; lock.unlock()
        let finish = { [self] in
            lock.lock()
            if let e = error { raw[k] = .downloadRequired; lock.unlock(); completion(e) } else { raw[k] = .ready; pct[k] = 1; lock.unlock(); completion(nil) }
        }
        if hold { lock.lock(); finishers.append(finish); lock.unlock() }
        else { DispatchQueue.global().async { [self] in for i in 1...3 { lock.lock(); pct[k] = Double(i) / 3; lock.unlock(); Thread.sleep(forTimeInterval: 0.06) }; finish() } }
    }
}

final class UpscaleTests: XCTestCase {
    // MARK: path choice (the Mac is pretended)
    let mac26 = ClipUpscale.Capabilities(macOS26: true, lowLatencyFactors: { w, h in (w <= 960 && h <= 960 && w >= 96 && h >= 96) ? [2] : [] })
    let mac15 = ClipUpscale.Capabilities(macOS26: false, lowLatencyFactors: { _, _ in [] })

    func testSwitchedOffDoesNothing() {
        XCTAssertEqual(ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 1920, enabled: false, caps: mac26), .none)
    }
    func testBigEnoughClipIsLeftAlone() {
        XCTAssertEqual(ClipUpscale.choose(srcW: 1920, srcH: 1080, targetLong: 1920, enabled: true, caps: mac26), .none)
        XCTAssertEqual(ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 1280, enabled: true, caps: mac26), .none)       // a 720p export
    }
    func testMac26SmallClipUsesAppleTwoTimes() {
        XCTAssertEqual(ClipUpscale.choose(srcW: 960, srcH: 540, targetLong: 1920, enabled: true, caps: mac26), .lowLatency2x(preWidth: 960, preHeight: 540))
    }
    func testMac26BigClipIsReducedForAppleTwoTimes() {
        let p = ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 1920, enabled: true, caps: mac26)
        XCTAssertEqual(p, .lowLatency2x(preWidth: 960, preHeight: 540))
        XCTAssertEqual(ClipUpscale.outputSize(p, srcW: 1366, srcH: 768).0, 1920)
        XCTAssertEqual(ClipUpscale.outputSize(p, srcW: 1366, srcH: 768).1, 1080)
    }
    func testMac26WhenScalerRefusesFallsBackToLanczos() {
        let none = ClipUpscale.Capabilities(macOS26: true, lowLatencyFactors: { _, _ in [] })
        if case .lanczos(let w, let h) = ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 1920, enabled: true, caps: none) { XCTAssertEqual(w, 1920); XCTAssertEqual(h, 1080) } else { XCTFail("expected Lanczos") }
    }
    func testOlderMacUsesLanczosUpToTwoTimesFor1080pAndFourTimesFor4K() {
        if case .lanczos(let w, _) = ClipUpscale.choose(srcW: 1366, srcH: 768, targetLong: 3840, enabled: true, caps: mac15) { XCTAssertEqual(w, 3840) } else { XCTFail() }
        if case .lanczos(let w, let h) = ClipUpscale.choose(srcW: 960, srcH: 540, targetLong: 1920, enabled: true, caps: mac15) { XCTAssertEqual(w, 1920); XCTAssertEqual(h, 1080) } else { XCTFail() }
        if case .lanczos(let w, _) = ClipUpscale.choose(srcW: 640, srcH: 360, targetLong: 1920, enabled: true, caps: mac15) { XCTAssertEqual(w, 1280) } else { XCTFail() }
    }
    func testTallFramesNeedTheHeightTimesSixteenNinths() {
        XCTAssertEqual(ClipUpscale.targetLong(renderWidth: 1080, renderHeight: 1920), 3413)
        XCTAssertEqual(ClipUpscale.targetLong(renderWidth: 1920, renderHeight: 1080), 1920)
    }

    // MARK: the download state machine (mock)
    @MainActor func waitFor(_ m: UpscaleModelManager, timeout: Double = 5, _ ok: (UpscaleModelState) -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if ok(m.state) { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
        return ok(m.state)
    }
    @MainActor func testOlderMacSaysNotAvailable() {
        let b = FakeBackend(); b.reason = upscaleNeedsMac26
        let m = UpscaleModelManager(backend: b)
        XCTAssertEqual(m.state, .unsupported("Not available on this Mac (needs macOS 26)"))
        m.download()
        XCTAssertTrue(m.state.isUnsupported)
        XCTAssertFalse(b.status(.image) == .downloading)
    }
    @MainActor func testDownloadGoesToReadyWithProgress() async {
        let b = FakeBackend(), m = UpscaleModelManager(backend: b, pollSeconds: 0.02)
        XCTAssertEqual(m.state, .needsDownload)
        var seen: [Double] = []
        let c = m.objectWillChange.sink { _ in }
        m.download()
        XCTAssertTrue(m.state.isDownloading)
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 5, !m.state.isReady { if case .downloading(let f?) = m.state { seen.append(f) }; try? await Task.sleep(nanoseconds: 10_000_000) }
        c.cancel()
        XCTAssertEqual(m.state, .ready)
        XCTAssertTrue(seen.contains { $0 > 0 && $0 < 1 }, "the bar moved: \(seen)")
        XCTAssertEqual(seen, seen.sorted(), "the bar never goes backwards")
    }
    @MainActor func testOfflineFailureIsPlainAndRetryWorks() async {
        let b = FakeBackend(); b.error = URLError(.notConnectedToInternet)
        let m = UpscaleModelManager(backend: b, pollSeconds: 0.02)
        m.download()
        let failed = await waitFor(m) { if case .failed = $0 { return true }; return false }
        XCTAssertTrue(failed)
        XCTAssertTrue(m.state.sentence.contains("offline"), m.state.sentence)
        XCTAssertTrue(m.state.sentence.contains("Try again"))
        b.error = nil; m.download()                                 // "Try again"
        let ready = await waitFor(m) { $0.isReady }
        XCTAssertTrue(ready)
    }
    @MainActor func testCancelStopsWaitingAndIgnoresLateAnswer() async {
        let b = FakeBackend(); b.hold = true
        let m = UpscaleModelManager(backend: b, pollSeconds: 0.02)
        m.download()
        try? await Task.sleep(nanoseconds: 100_000_000)
        m.cancel()
        _ = await waitFor(m) { $0 == .needsDownload }
        XCTAssertEqual(m.state, .needsDownload)
        // a late finish of the cancelled download must not flip the screen into "failed"
        b.error = URLError(.timedOut); b.finishers.forEach { $0() }
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertFalse({ if case .failed = m.state { return true }; return false }())
    }
    @MainActor func testStalledDownloadFailsInsteadOfWaitingForever() async {
        let b = FakeBackend(); b.hold = true
        let m = UpscaleModelManager(backend: b, pollSeconds: 0.02, stallSeconds: 0.2)
        m.download()
        let failed = await waitFor(m) { if case .failed = $0 { return true }; return false }
        XCTAssertTrue(failed)
        XCTAssertTrue(m.state.sentence.contains("stopped moving"))
    }
    @MainActor func testSystemErrorButModelsArrivedCountsAsReady() async {
        let b = FakeBackend(); b.error = NSError(domain: "VTFrameProcessorErrorDomain", code: -19743)
        // the second download "fails" although the system already has everything
        final class Both: UpscaleModelBackend, @unchecked Sendable {
            let b: FakeBackend; init(_ b: FakeBackend) { self.b = b }
            var unsupportedReason: String? { nil }
            func status(_ k: UpscaleModelKind) -> UpscaleRawStatus { b.status(k) }
            func percent(_ k: UpscaleModelKind) -> Double { b.percent(k) }
            func startDownload(_ k: UpscaleModelKind, completion: @escaping @Sendable (Error?) -> Void) {
                b.lock.lock(); b.raw = [.image: .ready, .video: .ready]; b.lock.unlock()
                completion(NSError(domain: "VTFrameProcessorErrorDomain", code: -19743))
            }
        }
        let m = UpscaleModelManager(backend: Both(b), pollSeconds: 0.02)
        m.download()
        let ready = await waitFor(m) { $0.isReady }
        XCTAssertTrue(ready)
    }
    func testSentences() {
        XCTAssertEqual(UpscaleModelState.downloading(0.42).sentence, "Downloading Apple's sharpening… 42%")
        XCTAssertTrue(UpscaleModelState.ready.isReady)
    }

    // MARK: real clips
    /// A 768p clip with fine detail that moves (made here with AVAssetWriter).
    func makeClip(_ url: URL, w: Int = 1366, h: Int = 768, frames: Int = 36) throws {
        try? FileManager.default.removeItem(at: url)
        let wr = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let inp = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: inp, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        wr.add(inp); wr.startWriting(); wr.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !inp.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            var pb: CVPixelBuffer?; CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(CGColor(red: 0.95, green: 0.9, blue: 0.6, alpha: 1))
            for k in 0..<40 { ctx.fill(CGRect(x: (k * 37 + i * 9) % (w - 20), y: (k * 53) % (h - 6), width: 18, height: 3)) }
            CVPixelBufferUnlockBaseAddress(pb!, [])
            ad.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 24))
        }
        inp.markAsFinished()
        let d = DispatchSemaphore(value: 0); wr.finishWriting { d.signal() }; d.wait()
        XCTAssertEqual(wr.status, .completed)
    }
    func bytes(_ img: CGImage) -> Data { img.dataProvider!.data! as Data }

    func testClipFramesComeOutAtTheChosenSizeAndNothingPilesUp() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("upscale-test-768.mp4")
        try makeClip(u); defer { try? FileManager.default.removeItem(at: u) }
        let off = VideoClipSource(url: u, maxPixel: 3552)
        let plain = try XCTUnwrap(off.frame(at: 0.3))
        XCTAssertEqual(plain.width, 1366); XCTAssertEqual(off.upscalePath, .none)
        let on = VideoClipSource(url: u, maxPixel: 3552, sharpenFor: 1920)
        let (ew, eh) = ClipUpscale.outputSize(on.upscalePath, srcW: 1366, srcH: 768)
        XCTAssertEqual(ew, 1920); XCTAssertEqual(eh, 1080)
        var most = (0, 0)
        for k in 0..<36 {
            let img = try XCTUnwrap(on.frame(at: Double(k) / 24 + 0.001))
            XCTAssertEqual(img.width, 1920); XCTAssertEqual(img.height, 1080, "frame \(k)")
            let h = on.heldPictures; most = (max(most.0, h.decoded), max(most.1, h.enlarged))
        }
        XCTAssertEqual(on.sharpenedCount, 36 - 0, "each picture was enlarged once")
        if #available(macOS 26.0, *) { XCTAssertFalse(on.sharpenFellBack, "Apple's 2× scaler really ran"); if case .lowLatency2x = on.upscalePath {} else { XCTFail("expected Apple's 2× on macOS 26") } }
        XCTAssertLessThanOrEqual(most.1, VideoClipSource.enlargedKept, "never the whole clip")
        XCTAssertLessThanOrEqual(most.0, 40, "only about a second of decoded pictures is kept: \(most)")
    }
    func testSharpenedPictureIsSharperThanPlainScaling() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("upscale-test-sharp.mp4")
        try makeClip(u); defer { try? FileManager.default.removeItem(at: u) }
        func edge(_ img: CGImage) -> Double {          // mean absolute difference between neighbouring pixels, at 1920 wide
            let w = 1920, h = 1080; var px = [UInt8](repeating: 0, count: w * h)
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.interpolationQuality = .high; ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            var s = 0.0; for i in 0..<(w * h - 1) { s += abs(Double(px[i]) - Double(px[i + 1])) }; return s / Double(w * h)
        }
        let plain = edge(try XCTUnwrap(VideoClipSource(url: u, maxPixel: 3552).frame(at: 0.5)))
        let sharp = edge(try XCTUnwrap(VideoClipSource(url: u, maxPixel: 3552, sharpenFor: 1920).frame(at: 0.5)))
        XCTAssertGreaterThan(sharp, plain, "sharpened \(sharp) vs plain \(plain)")
    }
    func testFallbackPathOnAnOlderMacStillWorks() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("upscale-test-old.mp4")
        try makeClip(u); defer { try? FileManager.default.removeItem(at: u) }
        let s = VideoClipSource(url: u, maxPixel: 3552, sharpenFor: 1920, capabilities: mac15)
        guard case .lanczos = s.upscalePath else { return XCTFail("expected Lanczos on an older Mac") }
        let img = try XCTUnwrap(s.frame(at: 0.2)); XCTAssertEqual(img.width, 1920)
    }
    /// The loop's seam: the end of the clip and its beginning are read by two sources and must be sharpened identically and at the same size.
    func testLoopSeamStaysMatched() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("upscale-test-loop.mp4")
        try makeClip(u); defer { try? FileManager.default.removeItem(at: u) }
        let a = VideoClipSource(url: u, maxPixel: 3552, sharpenFor: 1920), b = VideoClipSource(url: u, maxPixel: 3552, sharpenFor: 1920)
        let x = try XCTUnwrap(a.frame(at: 0.6)), y = try XCTUnwrap(b.frame(at: 0.6))
        XCTAssertEqual(x.width, y.width); XCTAssertEqual(bytes(x), bytes(y), "the same moment looks the same from both sides of the seam")
        let m = a.looped(at: 1.45, sceneLength: 5, blend: 0.4)             // inside the dissolve
        if let main = m.main, let over = m.over { XCTAssertEqual(main.width, over.width); XCTAssertEqual(main.height, over.height) } else { XCTFail("expected a dissolve at the seam") }
    }
    /// Pictures: when Apple's model is on this Mac the 4× enlargement really produces a 3840-wide picture; when it isn't, it quietly does nothing.
    func testPictureEnlargementWorksOrStepsAside() async throws {
        let dir = FileManager.default.temporaryDirectory, input = dir.appendingPathComponent("sr-in.png"), output = dir.appendingPathComponent("sr-out.jpg")
        defer { try? FileManager.default.removeItem(at: input); try? FileManager.default.removeItem(at: output) }
        let ctx = CGContext(data: nil, width: 1400, height: 788, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        ctx.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.8, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1400, height: 788))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); for k in 0..<30 { ctx.fill(CGRect(x: k * 40, y: k * 20, width: 25, height: 4)) }
        let d = CGImageDestinationCreateWithURL(input as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
        let ok = await SuperRes.enlarge(input, to: output)
        if SuperRes.usable {
            XCTAssertTrue(ok)
            let src = CGImageSourceCreateWithURL(output as CFURL, nil)!, img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
            XCTAssertEqual(img.width, 3840)
        } else {
            XCTAssertFalse(ok, "without the model the picture is left as drawn")
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        }
    }
}
