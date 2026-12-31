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

    func testYourOwnPreviewWinsOverTheShippedOne() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mine = tmp.appendingPathComponent("mine"), shipped = tmp.appendingPathComponent("shipped")
        defer { try? FileManager.default.removeItem(at: tmp); unsetenv("MV_STYLE_PREVIEWS") }
        setenv("MV_STYLE_PREVIEWS", mine.path, 1)
        try FileManager.default.createDirectory(at: shipped, withIntermediateDirectories: true)
        XCTAssertNil(StylePreviews.url(id: "x", bundled: shipped))
        try Data([1]).write(to: shipped.appendingPathComponent("x.jpg"))
        XCTAssertEqual(StylePreviews.url(id: "x", bundled: shipped)?.deletingLastPathComponent().lastPathComponent, "shipped")
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        try Data([2]).write(to: mine.appendingPathComponent("x.jpg"))
        try "old words".write(to: mine.appendingPathComponent("x.txt"), atomically: true, encoding: .utf8)
        XCTAssertEqual(StylePreviews.url(id: "x", bundled: shipped)?.deletingLastPathComponent().lastPathComponent, "mine")
        XCTAssertTrue(StylePreviews.isOutOfDate(id: "x", style: "new words"))
        XCTAssertFalse(StylePreviews.isOutOfDate(id: "x", style: "old words"))
    }

    /// Paid: draws the sample pictures that ship with the app. Only runs when asked for.
    func testMakeShippedPreviews() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["MV_MAKE_PREVIEWS"] == "1", "paid; set MV_MAKE_PREVIEWS=1")
        let key = env["OPENROUTER_API_KEY"] ?? Config.load().openRouterKey
        let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/StylePreviews").standardizedFileURL
        var spent = 0.0
        for style in StyleLibrary.shippedList() where !FileManager.default.fileExists(atPath: out.appendingPathComponent("\(style.id).jpg").path) {
            guard spent + StylePreviews.estimate <= 1.20 else { return XCTFail("spending limit reached at \(spent)") }
            spent += try await StylePreviews.make(id: style.id, style: style.prompt, apiKey: key, into: out)
            try? FileManager.default.removeItem(at: out.appendingPathComponent("\(style.id).txt"))
            print("PREVIEW \(style.id) total=\(spent)")
        }
    }
}
