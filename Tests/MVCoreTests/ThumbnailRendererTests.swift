import XCTest
@testable import MVCore

final class ThumbnailRendererTests: XCTestCase {
    let pic = ThumbFixture.picture()
    let words = ThumbnailWords(title: "Where the Bison Walk the Steam", badge: "Lyric video", line: "A song of the plains")
    func render(_ d: ThumbnailDesign?, words w: ThumbnailWords? = nil, logo: Bool = false, width: Int = 1280) -> ThumbnailRenderer.Output {
        ThumbnailRenderer.render(source: pic, design: d, words: w ?? words, logo: logo ? ThumbFixture.logo() : nil, subjects: [CGPoint(x: 0.72, y: 0.5)], width: width)
    }

    func testIsExactlyAThumbnailSizeAndUnderTwoMegabytes() throws {
        let o = render(nil, logo: true)
        XCTAssertEqual(o.image.width, 1280); XCTAssertEqual(o.image.height, 720)
        XCTAssertLessThan(try ThumbnailRenderer.jpegData(o.image).count, 2_000_000)
        XCTAssertEqual(render(nil, width: 640).image.height, 360)
    }
    func testEveryLookDrawsWithLongAndForeignTitlesAndKeepsWordsOutOfTheLengthLabel() throws {
        let titles = ["A Very Long Title That Goes On and On and On About Many Many Things In The World Today", "Ὁ Κύριος ποιμαίνει με", "שלום עולם", "夜明けの歌 静かな朝", "اغنية الصباح"]
        for p in ThumbnailPresets.all {
            let d = p.applied(to: ThumbnailDesign())
            for t in titles {
                let o = render(d, words: ThumbnailWords(title: t, badge: "8 Hours", line: "Study · Focus · Relax"))
                XCTAssertEqual(o.image.width, 1280)
                for id in ["title", "badge", "line"] { if let f = o.frames[id] {
                    XCTAssertTrue(f.minX >= -0.01 && f.maxX <= 1.01 && f.minY >= -0.01 && f.maxY <= 1.01, "\(p.id)/\(t): \(id) inside the picture \(f)")
                    XCTAssertFalse(f.intersects(ThumbnailGuides.durationBadge), "\(p.id)/\(t): \(id) is over the length label \(f)")
                } }
            }
        }
    }
    func testNoWordsMeansNoShade() {
        let a = render(nil, words: ThumbnailWords()), b = render(nil, words: ThumbnailWords(title: "Hi"))
        XCTAssertGreaterThan(ThumbFixture.difference(a.image, b.image), 0.3)
        XCTAssertNotNil(b.frames["title"]); XCTAssertNil(a.frames["title"])
    }
    func testMovingAndResizingChangesTheFrame() {
        let base = render(nil)
        var d = ThumbnailDesign(); d.title.dx = 0.1; d.title.dy = 0.05
        let moved = render(d).frames["title"]!, was = base.frames["title"]!
        XCTAssertEqual(moved.minX - was.minX, 0.1, accuracy: 0.002); XCTAssertEqual(moved.minY - was.minY, 0.05, accuracy: 0.002)
        d = ThumbnailDesign(); d.title.size = 0.6
        XCTAssertLessThan(render(d).frames["title"]!.width, was.width)
        XCTAssertEqual(render(d).textPx["title"]! / base.textPx["title"]!, 0.6, accuracy: 0.1)
    }
    func testEveryPieceCanBeMovedWithItsFrameReported() {
        var d = ThumbnailDesign(); d.extras = [ThumbExtraText(id: "e", text: "NEW", x: 0.7, y: 0.3)]; d.stickers = [ThumbSticker(id: "s", kind: "ring", x: 0.3, y: 0.7)]
        let o = render(d, logo: true)
        for id in ["title", "badge", "line", "logo", "text:e", "sticker:s"] { XCTAssertNotNil(o.frames[id], id) }
        XCTAssertEqual(o.frames["text:e"]!.midX, 0.7, accuracy: 0.01); XCTAssertEqual(o.frames["sticker:s"]!.midY, 0.7, accuracy: 0.01)
        d.logo.dx = -0.2; XCTAssertEqual(render(d, logo: true).frames["logo"]!.minX, o.frames["logo"]!.minX - 0.2, accuracy: 0.002)
        d.logo.show = false; XCTAssertNil(render(d, logo: true).frames["logo"])
    }
    func testPictureControlsAndLightChangeThePicture() {
        let plain = render(nil, words: ThumbnailWords()).image
        var d = ThumbnailDesign(); d.zoom = 2.5; d.panX = 0.7; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 3)
        d = ThumbnailDesign(); d.flipped = true; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 3)
        d = ThumbnailDesign(); d.look.brightness = 0.3; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 10)
        d = ThumbnailDesign(); d.look.saturation = 0; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 5)
        d = ThumbnailDesign(); d.look.blur = 1; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 0.2)
        d = ThumbnailDesign(); d.look.vignette = 0; XCTAssertGreaterThan(ThumbFixture.difference(plain, render(d, words: ThumbnailWords()).image), 0.5)
    }
    func testThePreviewIsTheSavedFile() throws {
        var d = ThumbnailDesign(); d.layout = "band"; d.title.look = "glow"; d.extras = [ThumbExtraText(text: "NEW")]; d.stickers = [ThumbSticker(kind: "star")]
        let o = render(d, logo: true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("prev-\(UUID().uuidString).jpg"); defer { try? FileManager.default.removeItem(at: url) }
        try ThumbnailRenderer.writeJPEG(o.image, to: url)
        XCTAssertLessThan(ThumbFixture.difference(o.image, ThumbFixture.read(url)!), 1.2)          // only the JPEG's own rounding differs
        XCTAssertEqual(ThumbFixture.difference(o.image, render(d, logo: true).image), 0)           // and drawing twice gives the same picture
    }
    func testThePictureLaidOnAndTheDesignsOwnPictureAreFound() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("thumb-assets-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("thumbnail-extras"), withIntermediateDirectories: true)
        ThumbFixture.write(ThumbFixture.logo(), to: dir.appendingPathComponent("thumbnail-extras/a.png")); ThumbFixture.write(ThumbFixture.picture(), to: dir.appendingPathComponent("mine.png"))
        var d = ThumbnailDesign(); d.stickers = [ThumbSticker(id: "p", kind: "picture", file: "a.png")]; d.pictureFile = "mine.png"
        XCTAssertNotNil(ThumbnailRenderer.loadAssets(d, dir: dir)["a.png"])
        let fallback = URL(fileURLWithPath: "/nowhere.jpg")
        XCTAssertEqual(ThumbnailRenderer.pictureURL(d, fallback: fallback, dir: dir).lastPathComponent, "mine.png")
        d.pictureFile = "gone.png"; XCTAssertEqual(ThumbnailRenderer.pictureURL(d, fallback: fallback, dir: dir), fallback)       // a missing choice falls back to the automatic picture
        let out = dir.appendingPathComponent("t.jpg")
        d.pictureFile = "mine.png"
        try YouTubeKit.thumbnail(picture: fallback, title: "Hi", badge: nil, line: nil, output: out, logo: nil, design: d, assetsDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
    }
    func testReadabilityCheckFlagsTinyAndBlendedWords() {
        var d = ThumbnailDesign(); d.title.size = 0.2
        XCTAssertTrue(ThumbnailChecks.problems(render(d), design: d).contains { $0.element == "title" })
        XCTAssertFalse(ThumbnailChecks.problems(render(nil), design: nil).contains { $0.element == "title" })
        d = ThumbnailDesign(); d.title.color = "#E8A860"; d.look.shade = 0                      // words the colour of the sky, with no shade
        XCTAssertTrue(ThumbnailChecks.problems(render(d), design: d).contains { $0.element == "title" })
        let fixed = ThumbnailChecks.easierToRead(d); XCTAssertEqual(fixed.title.look, "outline"); XCTAssertGreaterThan(fixed.look.shade ?? 0, 0.1)
        var low = ThumbnailDesign(); low.title.dy = 0.45; low.title.dx = 0.4
        let o = render(low), cleared = ThumbnailChecks.clearOfDurationBadge(low, frames: o.frames)
        XCTAssertFalse(render(cleared).frames["title"]!.intersects(ThumbnailGuides.durationBadge))
    }
}
