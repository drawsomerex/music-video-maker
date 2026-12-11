import XCTest
@testable import MVCore

final class ThumbnailDesignCodingTests: XCTestCase {
    func samplePlan() -> Plan {
        let s = PhotoSection(id: -1, start: 0, end: 4, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 0)
        return Plan(title: "Song", subject: "", audioPath: "", audioFile: "", songDuration: 20, lines: [], intro: s, sections: [s], description: "", style: "", introDuration: 4, audioOffset: 0, alignmentCoverage: 1)
    }
    func busyDesign() -> ThumbnailDesign {
        var d = ThumbnailDesign(); d.layout = "band"; d.zoom = 1.6; d.panX = 0.3; d.flipped = true; d.pictureFile = "pic.jpg"
        d.title.font = "poster"; d.title.dx = 0.05; d.title.look = "glow"; d.look.blur = 0.4; d.logo.show = false
        d.extras = [ThumbExtraText(id: "e1", text: "NEW", x: 0.7, y: 0.2)]; d.stickers = [ThumbSticker(id: "s1", kind: "star", x: 0.2, y: 0.8)]
        return d
    }

    func testAnOldProjectWithNoDesignOpensWithTheAppsOwn() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(samplePlan())) as! [String: Any]
        json.removeValue(forKey: "thumbDesign"); json.removeValue(forKey: "thumbText")
        let p = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(p.thumbDesign); XCTAssertEqual(p.thumbText, ThumbnailText())
        var lj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LoopProject())) as! [String: Any]
        lj.removeValue(forKey: "thumbDesign")
        XCTAssertNil(try JSONDecoder().decode(LoopProject.self, from: JSONSerialization.data(withJSONObject: lj)).thumbDesign)
    }
    func testTheDesignSurvivesSavingInBothKindsOfProject() throws {      // guards the hand-written CodingKeys lists
        var p = samplePlan(); p.thumbDesign = busyDesign(); p.thumbText.title = "My words"
        let back = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.thumbDesign, busyDesign()); XCTAssertEqual(back.thumbText.title, "My words")
        var l = LoopProject(); l.thumbDesign = busyDesign()
        XCTAssertEqual(try JSONDecoder().decode(LoopProject.self, from: JSONEncoder().encode(l)).thumbDesign, busyDesign())
    }
    func testPartialAndFutureJSONNeverFailsToLoad() throws {
        let d = try JSONDecoder().decode(ThumbnailDesign.self, from: Data(#"{"layout":"left","title":{"size":1.2},"somethingNew":{"a":1},"extras":[{"text":"Hi"}],"stickers":[{"kind":"ring"}]}"#.utf8))
        XCTAssertEqual(d.layout, "left"); XCTAssertEqual(d.title.size, 1.2); XCTAssertEqual(d.extras.first?.text, "Hi"); XCTAssertEqual(d.stickers.first?.kind, "ring")
        XCTAssertEqual(d.extras.first?.x, 0.5)
        XCTAssertEqual(try JSONDecoder().decode(ThumbnailDesign.self, from: Data("{}".utf8)), ThumbnailDesign())
    }
    func testOnlyWhatWasChangedIsStored() throws {
        let s = String(data: try JSONEncoder().encode(ThumbnailDesign()), encoding: .utf8)!
        XCTAssertFalse(s.contains("font")); XCTAssertFalse(s.contains("layout")); XCTAssertTrue(ThumbnailDesign().isDefault)
    }
    func testResetThisPutsOnePieceBack() {
        var d = busyDesign(); d.reset("title"); XCTAssertNil(d.title.dx); XCTAssertNil(d.title.font)
        d.reset("picture"); XCTAssertNil(d.zoom); XCTAssertNil(d.flipped); XCTAssertEqual(d.layout, "band")
        d.extras[0].x = 0.9; d.reset("text:e1"); XCTAssertEqual(d.extras[0].x, 0.5)
    }
    func testUnknownLayoutFallsBackToAuto() { var d = ThumbnailDesign(); d.layout = "sideways"; XCTAssertEqual(d.layoutID, "auto") }
}

final class ThumbnailLogicTests: XCTestCase {
    func testCropAlwaysCoversTheFrame() {
        var rng = SeededRNG(7)
        for _ in 0..<2000 {
            let iw = Double.random(in: 200...4000, using: &rng), ih = Double.random(in: 200...4000, using: &rng)
            let z = Double.random(in: 0.2...6, using: &rng), px = Double.random(in: -1...2, using: &rng), py = Double.random(in: -1...2, using: &rng)
            let r = ThumbnailCrop.rect(imageW: iw, imageH: ih, frameW: 1280, frameH: 720, zoom: z, panX: px, panY: py)
            XCTAssertLessThanOrEqual(r.minX, 0.0001); XCTAssertLessThanOrEqual(r.minY, 0.0001)
            XCTAssertGreaterThanOrEqual(r.maxX, 1279.999); XCTAssertGreaterThanOrEqual(r.maxY, 719.999)
        }
        let c = ThumbnailCrop.rect(imageW: 1600, imageH: 900, frameW: 1280, frameH: 720, zoom: 1, panX: 0.5, panY: 0.5)
        XCTAssertEqual(c, CGRect(x: 0, y: 0, width: 1280, height: 720))
        XCTAssertEqual(ThumbnailCrop.rect(imageW: 1, imageH: 1, frameW: 1280, frameH: 720, zoom: .nan, panX: .nan, panY: .infinity).width, 1280)
    }
    func testSnapsToTheMiddleAndThirdsAndSafeEdges() {
        let r = ThumbnailSnap.snap(CGRect(x: 0.40, y: 0.30, width: 0.205, height: 0.1), threshold: 0.01)     // centre x = 0.5025
        XCTAssertEqual(r.xGuide, 0.5); XCTAssertEqual(r.dx, -0.0025, accuracy: 1e-9)
        XCTAssertNil(ThumbnailSnap.snap(CGRect(x: 0.12, y: 0.12, width: 0.1, height: 0.1), threshold: 0.005).xGuide)
        let s = ThumbnailSnap.snap(CGRect(x: 0.048, y: 0.6, width: 0.1, height: 0.1), threshold: 0.01)
        XCTAssertEqual(s.xGuide, ThumbnailGuides.safeInset)
        let o = ThumbnailSnap.snap(CGRect(x: 0.2, y: 0.12, width: 0.1, height: 0.1), threshold: 0.01, otherX: [0.205])
        XCTAssertEqual(o.xGuide, 0.205)                                      // lines up with another piece
        XCTAssertEqual(ThumbnailSnap.clamped(CGRect(x: 0.95, y: -0.2, width: 0.2, height: 0.1)), CGRect(x: 0.8, y: 0, width: 0.2, height: 0.1))
    }
    func testClickingPicksTheSmallestPieceUnderTheFinger() {
        let frames = ["title": CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.4), "badge": CGRect(x: 0.12, y: 0.12, width: 0.1, height: 0.05)]
        XCTAssertEqual(ThumbnailSnap.hit(CGPoint(x: 0.13, y: 0.13), frames: frames, among: ["title", "badge"]), "badge")
        XCTAssertEqual(ThumbnailSnap.hit(CGPoint(x: 0.4, y: 0.4), frames: frames, among: ["title", "badge"]), "title")
        XCTAssertNil(ThumbnailSnap.hit(CGPoint(x: 0.9, y: 0.9), frames: frames, among: ["title", "badge"]))
    }
    func testUndoRedoAndOneStepPerDrag() {
        var h = ThumbnailHistory(ThumbnailDesign()); let t0 = Date()
        var d = h.current; d.layout = "left"; h.set(d)
        for i in 1...20 { d.title.dx = Double(i) / 100; h.set(d, group: "drag:title", now: t0.addingTimeInterval(Double(i) * 0.02)) }
        XCTAssertTrue(h.canUndo)
        h.undo(); XCTAssertEqual(h.current.layout, "left"); XCTAssertNil(h.current.title.dx)            // the whole drag was one step
        h.undo(); XCTAssertEqual(h.current, ThumbnailDesign()); XCTAssertFalse(h.canUndo)
        h.redo(); h.redo(); XCTAssertEqual(h.current.title.dx, 0.2); XCTAssertFalse(h.canRedo)
        var e = h.current; e.layout = "right"; h.set(e); h.undo(); XCTAssertTrue(h.canRedo)
        var f = h.current; f.layout = "center"; h.set(f); XCTAssertFalse(h.canRedo)                      // a new change drops "redo"
    }
    func testPresetsKeepYourPictureWordsLogoAndExtras() {
        var d = ThumbnailDesign(); d.pictureFile = "mine.jpg"; d.zoom = 2; d.extras = [ThumbExtraText(id: "x", text: "NEW")]; d.logo.show = false; d.title.dx = 0.3; d.look.brightness = 0.1
        for p in ThumbnailPresets.all {
            let o = p.applied(to: d)
            XCTAssertEqual(o.pictureFile, "mine.jpg", p.id); XCTAssertEqual(o.zoom, 2); XCTAssertEqual(o.extras.count, 1); XCTAssertEqual(o.logo.show, false); XCTAssertEqual(o.look.brightness, 0.1)
            XCTAssertNil(o.title.dx, "\(p.id) puts the words where the look wants them")
            XCTAssertTrue(ThumbLayout.ids.contains(o.layoutID))
            for f in [o.title.font, o.line.font, o.badge.font] { if let f { XCTAssertTrue(ThumbFonts.all.contains { $0.id == f }, p.id) } }
        }
        XCTAssertEqual(ThumbnailPresets.preset("band")?.applied(to: d).layout, "band")
    }
    func testSavedLooksSaveApplyDeleteAndNeverKeepThePicture() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("looks-\(UUID().uuidString)/looks.json"); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var d = ThumbnailDesign(); d.layout = "bottom"; d.title.color = "#FFD633"; d.pictureFile = "mine.jpg"; d.extras = [ThumbExtraText(text: "NEW")]; d.stickers = [ThumbSticker(kind: "star"), ThumbSticker(kind: "picture", file: "a.png")]
        var store = ThumbnailLooks(); let l = store.add(name: "  Gold  ", design: d); store.defaultID = l.id; store.save(to: url)
        let back = ThumbnailLooks.load(from: url)
        XCTAssertEqual(back.looks.count, 1); XCTAssertEqual(back.looks[0].name, "Gold"); XCTAssertNil(back.looks[0].design.pictureFile); XCTAssertTrue(back.looks[0].design.extras.isEmpty)
        XCTAssertEqual(back.looks[0].design.stickers.map(\.kind), ["star"]); XCTAssertEqual(back.defaultDesign?.layout, "bottom")
        var mine = ThumbnailDesign(); mine.pictureFile = "other.jpg"; mine.extras = [ThumbExtraText(text: "Mine")]
        let applied = ThumbnailLooks.apply(back.looks[0], to: mine)
        XCTAssertEqual(applied.layout, "bottom"); XCTAssertEqual(applied.pictureFile, "other.jpg"); XCTAssertEqual(applied.extras.first?.text, "Mine")
        var s2 = back; s2.delete(l.id); XCTAssertTrue(s2.looks.isEmpty); XCTAssertNil(s2.defaultID)
        XCTAssertTrue(ThumbnailLooks.load(from: url.deletingLastPathComponent().appendingPathComponent("none.json")).looks.isEmpty)
    }
    func testContrastCheck() {
        XCTAssertEqual(ThumbnailChecks.contrast((1, 1, 1), (1, 1, 1)), 1, accuracy: 0.001)
        XCTAssertGreaterThan(ThumbnailChecks.contrast((1, 1, 1), (0, 0, 0)), 20)
        XCTAssertLessThan(ThumbnailChecks.contrast((1, 1, 1), (0.95, 0.95, 0.9)), 1.3)
    }
}
