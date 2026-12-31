// What an automatic director run will actually make. The price shown before you press the button and the run itself both use these lists,
// so "keep existing images" costs what it says and keeps what it says.
import Foundation

public struct LoopSceneJob: Equatable, Sendable {
    public var draw: Bool               // draw a new picture (false: animate the picture you already have)
}

public enum DirectorWork {
    /// The pictures a music-video run draws (-1 is the title card).
    public static func songTargets(_ p: Plan, redraw: Bool) -> [Int] {
        let all = Array((p.showTitleCard ? -1 : 0)..<p.sections.count)
        return redraw ? all : all.filter { ($0 < 0 ? p.intro : p.sections[$0]).selectedCandidate?.fullFile == nil }
    }
    /// The scenes a looping run makes. Keeping what you have: your clips stay and only the missing number of scenes is made;
    /// with a picture but no clip yet, that picture becomes the first scene.
    public static func loopJobs(_ p: LoopProject, scenes: Int, redraw: Bool) -> [LoopSceneJob] {
        let n = max(0, scenes)
        if redraw { return Array(repeating: LoopSceneJob(draw: true), count: n) }
        let have = p.clips.isEmpty ? 0 : LoopVideo.sceneClips(p).count
        if have > 0 { return Array(repeating: LoopSceneJob(draw: true), count: max(0, n - have)) }
        return (0..<n).map { LoopSceneJob(draw: $0 > 0 || p.picture == nil) }
    }
}
