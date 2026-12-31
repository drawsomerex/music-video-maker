import XCTest
@testable import MVCore

final class StylePreviewTests: XCTestCase {
    func testNewStylesLeadTheListAndKeepTheirWords() {
        let shipped = StyleLibrary.shippedList()
        XCTAssertEqual(shipped.prefix(2).map(\.id), StyleLibrary.featured)
        XCTAssertEqual(shipped[0].id, StyleLibrary.defaultID)
        // the lighting filter must not eat the describing words
        XCTAssertTrue(shipped[0].prompt.contains("keeps detail in the brightest and darkest areas"))
        XCTAssertTrue(shipped[1].prompt.contains("Norman Rockwell"))
    }

    func testOnlyStylesWithoutAPictureAreOfferedForDrawing() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp); unsetenv("MV_STYLE_PREVIEWS") }
        setenv("MV_STYLE_PREVIEWS", tmp.path, 1)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let styles = [StyleLibrary.auto, StylePreset(id: "x", name: "X", prompt: "new words")]
        XCTAssertEqual(StylePreviews.missing(styles).map(\.id), ["x"])
        try Data([1]).write(to: tmp.appendingPathComponent("x.jpg"))
        try "new words".write(to: tmp.appendingPathComponent("x.txt"), atomically: true, encoding: .utf8)
        XCTAssertNotNil(StylePreviews.url(id: "x"))
        XCTAssertEqual(StylePreviews.missing(styles).count, 0)
        try "old words".write(to: tmp.appendingPathComponent("x.txt"), atomically: true, encoding: .utf8)
        XCTAssertEqual(StylePreviews.missing(styles).map(\.id), ["x"])
    }
}
