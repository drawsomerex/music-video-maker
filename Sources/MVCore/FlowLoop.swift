// PROTOTYPE, not used by the app yet. A "flow loop" for things that only move one way (water over rocks): the last N seconds of the clip are
// dissolved over its first N seconds, so the motion never has to get back to where it started. The result is N seconds shorter than the clip.
import Foundation
import AVFoundation
import CoreGraphics

public enum FlowLoop {
    /// Which pictures make picture `i` of the loop. `head` is shown with weight `headWeight`, `tail` (nil outside the overlap) with the rest.
    public struct Step: Equatable { public var head: Int; public var tail: Int?; public var headWeight: Double }

    /// For a clip of `frames` pictures and an overlap of `overlap` pictures (at most half the clip): `frames - overlap` steps.
    /// Step 0 is exactly the picture that follows the last step in the clip, so coming round is ordinary motion.
    public static func plan(frames: Int, overlap: Int) -> [Step] {
        let n = max(0, min(overlap, frames / 2)), m = max(0, frames - n)
        return (0..<m).map { i in
            i < n ? Step(head: i, tail: m + i, headWeight: Double(i) / Double(n)) : Step(head: i, tail: nil, headWeight: 1)
        }
    }

    /// Writes one period of the flow loop at the clip's own size and frame rate (no sound). Returns the number of pictures written.
    @discardableResult
    public static func render(clip: URL, output: URL, overlapSeconds: Double) async throws -> Int {
        let asset = AVURLAsset(url: clip)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MVError("The clip has no picture.") }
        let rate = Double(try await track.load(.nominalFrameRate))
        let fps = rate > 0 ? rate : 24
        let size = try await track.load(.naturalSize)
        let W = Int(size.width), H = Int(size.height)

        func open() throws -> (AVAssetReader, AVAssetReaderTrackOutput) {
            let r = try AVAssetReader(asset: asset)
            let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            r.add(o)
            guard r.startReading() else { throw MVError("The clip could not be read.") }
            return (r, o)
        }
        func next(_ o: AVAssetReaderTrackOutput) -> CVPixelBuffer? {
            while let sb = o.copyNextSampleBuffer() { if let pb = CMSampleBufferGetImageBuffer(sb) { return pb } }
            return nil
        }

        var total = 0
        let counter = try open()
        while next(counter.1) != nil { total += 1 }
        let steps = plan(frames: total, overlap: Int((overlapSeconds * fps).rounded()))
        guard steps.count > 1 else { throw MVError("The clip is too short to loop.") }

        // two readers, each read in order: one from the start, one from where the overlapping tail begins
        let head = try open(), tail = try open()
        for _ in 0..<steps.count { _ = next(tail.1) }

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(8_000_000, W * H * 8)]])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MVError("The loop could not be written.") }
        writer.startSession(atSourceTime: .zero)

        for (i, s) in steps.enumerated() {
            try Task.checkCancellation()
            guard let a = next(head.1) else { throw MVError("The clip could not be read.") }
            var picture = a
            if s.tail != nil {
                var out: CVPixelBuffer?
                CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, nil, &out)
                guard let b = next(tail.1), let out else { throw MVError("The clip could not be read.") }
                blend(a, over: b, weight: s.headWeight, into: out)
                CVBufferPropagateAttachments(a, out)
                picture = out
            }
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            guard adaptor.append(picture, withPresentationTime: CMTime(seconds: Double(i) / fps, preferredTimescale: 12_000)) else {
                throw writer.error ?? MVError("The loop could not be written.")
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: Double(steps.count) / fps, preferredTimescale: 12_000))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? MVError("The loop could not be written.") }
        return steps.count
    }

    /// `top` shown with `weight` over `bottom` (all the same size, opaque).
    static func blend(_ top: CVPixelBuffer, over bottom: CVPixelBuffer, weight: Double, into out: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(top, .readOnly); CVPixelBufferLockBaseAddress(bottom, .readOnly); CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []); CVPixelBufferUnlockBaseAddress(bottom, .readOnly); CVPixelBufferUnlockBaseAddress(top, .readOnly) }
        let W = CVPixelBufferGetWidth(out), H = CVPixelBufferGetHeight(out), space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        func context(_ p: CVPixelBuffer) -> CGContext? {
            CGContext(data: CVPixelBufferGetBaseAddress(p), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(p), space: space, bitmapInfo: info)
        }
        guard let o = context(out), let t = context(top)?.makeImage(), let b = context(bottom)?.makeImage() else { return }
        let all = CGRect(x: 0, y: 0, width: W, height: H)
        o.setBlendMode(.copy); o.draw(b, in: all)
        o.setBlendMode(.normal); o.setAlpha(CGFloat(max(0, min(1, weight)))); o.draw(t, in: all)
    }
}
