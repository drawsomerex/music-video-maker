// A small sample picture for each style, so you can see a look before choosing it. The ready-made ones come with the app;
// a preview you make yourself (for your own style, or one you changed) is kept in Application Support and wins.
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum StylePreviews {
    /// The same scene for every style, so they can be compared.
    public static let scene = "A grandfather and a young child fishing from a small wooden dock on a calm lake, a yellow dog sitting beside them, a red barn and green hills behind, blue sky with a few white clouds."
    public static let estimate = PictureQuality.medium.estimate

    public static var userFolder: URL {
        if let d = ProcessInfo.processInfo.environment["MV_STYLE_PREVIEWS"] { return URL(fileURLWithPath: d) }      // tests
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MusicVideo/style-previews")
    }

    public static func prompt(for style: String) -> String { scene + StylePreset.styleClause(style) }

    /// Your own preview if there is one, otherwise the one that came with the app.
    public static func url(id: String, bundled: URL? = Bundle.main.resourceURL?.appendingPathComponent("StylePreviews")) -> URL? {
        for dir in [userFolder, bundled].compactMap({ $0 }) {
            let u = dir.appendingPathComponent("\(id).jpg")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// True when your preview was made from other words than the style has now.
    public static func isOutOfDate(id: String, style: String) -> Bool {
        guard let made = try? String(contentsOf: userFolder.appendingPathComponent("\(id).txt"), encoding: .utf8) else { return false }
        return made != style
    }

    /// Draws the sample scene in this style (one paid picture) and keeps it as a small JPEG. Returns the cost.
    @discardableResult
    public static func make(id: String, style: String, apiKey: String, into folder: URL = userFolder) async throws -> Double {
        let picture = try await OpenRouter.generateImage(prompt: prompt(for: style), apiKey: apiKey, fallbackCostEstimate: estimate, quality: .medium)
        try save(picture.data, id: id, style: style, into: folder)
        return picture.costUSD
    }

    static func save(_ data: Data, id: String, style: String, into folder: URL) throws {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 480]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw MVError("The preview picture could not be read.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let out = folder.appendingPathComponent("\(id).jpg")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw MVError("The preview picture could not be saved.") }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw MVError("The preview picture could not be saved.") }
        try style.write(to: folder.appendingPathComponent("\(id).txt"), atomically: true, encoding: .utf8)
    }
}
