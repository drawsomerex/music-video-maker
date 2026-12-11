import XCTest
import CoreGraphics
import ImageIO
@testable import MVCore

/// A made-up picture (sky, hills, a bright sun and a dark figure on the right) so the thumbnail tests need no real media.
enum ThumbFixture {
    static func picture(width: Int = 1600, height: Int = 900) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let W = Double(width), H = Double(height)
        let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(red: 0.95, green: 0.62, blue: 0.3, alpha: 1), CGColor(red: 0.25, green: 0.4, blue: 0.75, alpha: 1)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H), options: [])
        ctx.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.7, alpha: 1)); ctx.fillEllipse(in: CGRect(x: W * 0.62, y: H * 0.55, width: H * 0.22, height: H * 0.22))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.3, blue: 0.2, alpha: 1)); ctx.fillEllipse(in: CGRect(x: -W * 0.2, y: -H * 0.5, width: W * 0.9, height: H * 0.85))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.2, blue: 0.12, alpha: 1)); ctx.fillEllipse(in: CGRect(x: W * 0.4, y: -H * 0.6, width: W * 0.9, height: H * 0.9))
        ctx.setFillColor(CGColor(gray: 0.08, alpha: 1)); ctx.fill(CGRect(x: W * 0.68, y: H * 0.25, width: W * 0.05, height: H * 0.3)); ctx.fillEllipse(in: CGRect(x: W * 0.675, y: H * 0.52, width: W * 0.06, height: W * 0.06))
        return ctx.makeImage()!
    }
    static func logo() -> CGImage {
        let ctx = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 100))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillEllipse(in: CGRect(x: 100, y: 20, width: 60, height: 60))
        return ctx.makeImage()!
    }
    static func write(_ img: CGImage, to url: URL, type: String = "public.png") {
        let d = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil)!
        CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
    }
    /// The picture fully decoded now (so the file can be deleted afterwards).
    static func read(_ url: URL) -> CGImage? {
        guard let img = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }),
              let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height)); return ctx.makeImage()
    }
    /// A small RGBA copy, for comparing pictures.
    static func pixels(_ img: CGImage, width: Int = 320, height: Int = 180) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        let ctx = CGContext(data: &px, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high; ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        return px
    }
    /// Mean absolute difference per channel, 0...255.
    static func difference(_ a: CGImage, _ b: CGImage) -> Double {
        let p = pixels(a), q = pixels(b); var s = 0.0, n = 0
        for i in stride(from: 0, to: p.count, by: 4) { for c in 0..<3 { s += abs(Double(p[i + c]) - Double(q[i + c])); n += 1 } }
        return s / Double(n)
    }
}
