import XCTest
@testable import MVCore

/// The thumbnail made with no design (what every existing project has) must keep looking as it did in version 2.0.15.
/// The pictures in Golden/ were drawn by the old drawing code. To redraw them on purpose: UPDATE_GOLDEN=1 swift test --filter ThumbnailGolden
final class ThumbnailGoldenTests: XCTestCase {
    static let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden")

    func exportAsToday(title: String?, badge: String?, line: String?, logo: Bool) throws -> CGImage {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("thumb-golden-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pic = dir.appendingPathComponent("p.png"), lg = dir.appendingPathComponent("logo.png"), out = dir.appendingPathComponent("t.jpg")
        ThumbFixture.write(ThumbFixture.picture(), to: pic); ThumbFixture.write(ThumbFixture.logo(), to: lg)
        try YouTubeKit.thumbnail(picture: pic, title: title, badge: badge, line: line, output: out, logo: logo ? lg : nil)
        return ThumbFixture.read(out)!
    }

    func check(_ name: String, _ img: CGImage, tolerance: Double = 2.5) throws {
        XCTAssertEqual(img.width, 1280); XCTAssertEqual(img.height, 720)
        let file = Self.golden.appendingPathComponent(name + ".png")
        if ProcessInfo.processInfo.environment["UPDATE_GOLDEN"] != nil {
            try FileManager.default.createDirectory(at: Self.golden, withIntermediateDirectories: true)
            let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.interpolationQuality = .high; ctx.draw(img, in: CGRect(x: 0, y: 0, width: 320, height: 180))
            ThumbFixture.write(ctx.makeImage()!, to: file); return
        }
        let g = try XCTUnwrap(ThumbFixture.read(file), "missing golden picture \(name)")
        let d = ThumbFixture.difference(img, g)
        XCTAssertLessThan(d, tolerance, "\(name) no longer looks like version 2.0.15 (average difference \(d))")
    }

    func testWithWordsAndLogo() throws { try check("default-words-logo", try exportAsToday(title: "Where the Bison Walk the Steam", badge: "Lyric video", line: "A song of the plains", logo: true)) }
    func testNoWordsHasNoShade() throws { try check("default-no-words", try exportAsToday(title: nil, badge: nil, line: nil, logo: false)) }
    func testTitleOnly() throws { try check("default-title-only", try exportAsToday(title: "Calm", badge: nil, line: nil, logo: false)) }
}
