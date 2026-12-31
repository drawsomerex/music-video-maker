// Waiting for an export to finish without hanging. When writing fails (a full disk, a drive pulled out), AVAssetWriter simply stops asking
// for more pictures and sound, so waiting for both tracks to finish would wait for ever. This also watches the writer, the free space and
// whether anything is still happening.
import Foundation
import AVFoundation

final class ExportWait: @unchecked Sendable {
    private let lock = NSLock()
    private var left: Set<String>
    private var last = Date()
    init(tracks: [String]) { left = Set(tracks) }

    /// A track is complete (safe to call more than once).
    func finish(_ track: String) { lock.lock(); left.remove(track); lock.unlock() }
    /// Something was written.
    func alive() { lock.lock(); last = Date(); lock.unlock() }
    private var state: (done: Bool, quiet: Double) { lock.lock(); defer { lock.unlock() }; return (left.isEmpty, -last.timeIntervalSinceNow) }

    static let diskFull = "The video could not be saved: the disk is full or the drive stopped responding. Free some space, then make the video again."

    /// Waits for every track. Throws a plain sentence when the writer fails, the disk runs out, or nothing happens for `stall` seconds;
    /// throws CancellationError when stopped. `free` is for tests.
    func wait(writer: AVAssetWriter, output: URL, stall: Double = 180, free: ((URL) -> Int64?)? = nil) async throws {
        let space = free ?? { url in (try? url.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity.map(Int64.init) }
        var ticks = 0
        while true {
            try Task.checkCancellation()
            if writer.status == .failed { throw MVError(Self.diskFull + " (\(writer.error?.localizedDescription ?? "unknown"))") }
            let s = state
            if s.done { return }
            if ticks % 20 == 0, let f = space(output), f < 100_000_000 { throw MVError(Self.diskFull) }
            if s.quiet > stall { throw MVError("The video stopped being written and was given up. " + Self.diskFull) }
            ticks += 1
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }
}
