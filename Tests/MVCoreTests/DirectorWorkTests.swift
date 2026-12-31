import XCTest
@testable import MVCore

final class DirectorWorkTests: XCTestCase {
    func testKeepExistingMakesOnlyWhatIsMissing() {
        var p = LoopProject()
        XCTAssertEqual(DirectorWork.loopJobs(p, scenes: 2, redraw: false).map(\.draw), [true, true])
        p.pictures = ["a.jpg"]; p.picture = "a.jpg"
        XCTAssertEqual(DirectorWork.loopJobs(p, scenes: 2, redraw: false).map(\.draw), [false, true], "your picture is animated, not replaced")
        XCTAssertEqual(DirectorWork.loopJobs(p, scenes: 2, redraw: true).map(\.draw), [true, true])
        p.clips = ["c.mp4"]; p.clip = "c.mp4"
        XCTAssertEqual(DirectorWork.loopJobs(p, scenes: 3, redraw: false).count, 2)
        XCTAssertEqual(DirectorWork.loopJobs(p, scenes: 1, redraw: false).count, 0)
    }
    func testKeptMusicPicturesAreNotDrawnAgain() {
        var drawn = PhotoSection(id: 0, start: 0, end: 5, lineIDs: [], queries: [], candidates: [ImageCandidate(id: "a", provider: "", thumbURL: "", fullURL: "", pageURL: "", width: 1, height: 1, credit: "", query: "", rank: 0)], selected: 0, seed: 0)
        drawn.candidates[0].fullFile = "x.jpg"
        let empty = PhotoSection(id: 1, start: 5, end: 10, lineIDs: [], queries: [], candidates: [], selected: -1, seed: 0)
        var p = Plan(title: "T", subject: "", audioPath: "", audioFile: "", songDuration: 10, lines: [], intro: empty, sections: [drawn, empty], description: "", style: "", introDuration: 0, audioOffset: 0, alignmentCoverage: 1); p.showTitleCard = false
        XCTAssertEqual(DirectorWork.songTargets(p, redraw: false), [1])
        XCTAssertEqual(DirectorWork.songTargets(p, redraw: true), [0, 1])
    }
}
