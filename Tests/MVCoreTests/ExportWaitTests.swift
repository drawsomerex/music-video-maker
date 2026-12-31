import XCTest
import AVFoundation
@testable import MVCore

final class ExportWaitTests: XCTestCase {
    private func writer() throws -> (AVAssetWriter, URL) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("wait-" + UUID().uuidString + ".mp4")
        return (try AVAssetWriter(outputURL: u, fileType: .mp4), u)
    }
    func testAFullDiskOrAStallEndsWithAPlainMessageInsteadOfHanging() async throws {
        let (w, u) = try writer()
        for (stall, free) in [(60.0, Int64(1000)), (0.2, Int64(1) << 40)] {
            do { try await ExportWait(tracks: ["video"]).wait(writer: w, output: u, stall: stall, free: { _ in free }); XCTFail("should give up") }
            catch { XCTAssertTrue(error.localizedDescription.contains("disk is full"), error.localizedDescription) }
        }
        let done = ExportWait(tracks: ["video"]); done.finish("video"); done.finish("video")
        try await done.wait(writer: w, output: u)
    }
}
