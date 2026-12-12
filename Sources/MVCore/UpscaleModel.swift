// Apple's own sharpening models (macOS 26 and later) are downloaded once by the system. This is the one place that knows whether they are
// there, starts the download, reports honest progress, and never fails silently: every state has a plain-English sentence for the screen.
import Foundation
import VideoToolbox

/// What the sharpening models are doing right now.
public enum UpscaleModelState: Equatable, Sendable {
    case unsupported(String)          // this Mac can't (older macOS, or a Mac without the needed chip); the text says why
    case needsDownload                // supported, not on this Mac yet
    case downloading(Double?)         // 0...1 (nil = started, no figure yet)
    case ready
    case failed(String)               // a plain sentence that says what to do

    public var isReady: Bool { if case .ready = self { return true }; return false }
    public var isDownloading: Bool { if case .downloading = self { return true }; return false }
    public var isUnsupported: Bool { if case .unsupported = self { return true }; return false }

    /// The one line shown beside the progress bar / button, the same wording everywhere.
    public var sentence: String {
        switch self {
        case .unsupported(let why): return why
        case .needsDownload: return "Apple's sharpening isn't on this Mac yet. It is a one-time free download."
        case .downloading(let f): return f.map { "Downloading Apple's sharpening… \(Int(($0 * 100).rounded()))%" } ?? "Downloading Apple's sharpening… starting"
        case .ready: return "Apple's sharpening is ready on this Mac."
        case .failed(let why): return why
        }
    }
}

/// Which of Apple's two models: one for single pictures, one for video frames.
public enum UpscaleModelKind: String, Sendable, CaseIterable { case image, video }

/// The raw answer of the system (so tests can stand in for it).
public enum UpscaleRawStatus: Sendable, Equatable { case downloadRequired, downloading, ready }

public protocol UpscaleModelBackend: Sendable {
    /// nil = supported; otherwise the plain-English reason this Mac can't.
    var unsupportedReason: String? { get }
    func status(_ kind: UpscaleModelKind) -> UpscaleRawStatus
    /// 0...1
    func percent(_ kind: UpscaleModelKind) -> Double
    func startDownload(_ kind: UpscaleModelKind, completion: @escaping @Sendable (Error?) -> Void)
}

public let upscaleNeedsMac26 = "Not available on this Mac (needs macOS 26)"

/// The real system.
public struct VTUpscaleModelBackend: UpscaleModelBackend {
    public init() {}
    public var unsupportedReason: String? {
        guard #available(macOS 26.0, *) else { return upscaleNeedsMac26 }
        guard VTSuperResolutionScalerConfiguration.isSupported else { return "Not available on this Mac (its chip can't do it)" }
        return nil
    }
    @available(macOS 26.0, *)
    private func config(_ kind: UpscaleModelKind) -> VTSuperResolutionScalerConfiguration? {
        let (w, h, t): (Int, Int, VTSuperResolutionScalerConfiguration.InputType) = kind == .image ? (1024, 1024, .image) : (1366, 768, .video)
        return VTSuperResolutionScalerConfiguration(frameWidth: w, frameHeight: h, scaleFactor: 4, inputType: t, usePrecomputedFlow: false,
                                                    qualityPrioritization: .normal, revision: VTSuperResolutionScalerConfiguration.defaultRevision)
    }
    public func status(_ kind: UpscaleModelKind) -> UpscaleRawStatus {
        guard #available(macOS 26.0, *), let c = config(kind) else { return .downloadRequired }
        switch c.configurationModelStatus { case .ready: return .ready; case .downloading: return .downloading; default: return .downloadRequired }
    }
    public func percent(_ kind: UpscaleModelKind) -> Double {
        guard #available(macOS 26.0, *), let c = config(kind) else { return 0 }
        return Double(c.configurationModelPercentageAvailable) / (c.configurationModelPercentageAvailable > 1 ? 100 : 1)
    }
    public func startDownload(_ kind: UpscaleModelKind, completion: @escaping @Sendable (Error?) -> Void) {
        guard #available(macOS 26.0, *), let c = config(kind) else { completion(NSError(domain: "MV", code: 1, userInfo: [NSLocalizedDescriptionKey: upscaleNeedsMac26])); return }
        c.downloadConfigurationModel { completion($0) }
    }
}

/// Keeps the state, polls the progress, and offers download / stop / try again. One shared instance serves the whole app.
public final class UpscaleModelManager: ObservableObject, @unchecked Sendable {
    /// The one the whole app uses. Test hook: `MV_UPSCALE_SIM=slow|fail|old` pretends the models are missing (slow download, one failure then success, or an older Mac)
    /// so the screens can be checked without removing Apple's real files.
    public static let shared: UpscaleModelManager = {
        if let sim = ProcessInfo.processInfo.environment["MV_UPSCALE_SIM"] { return UpscaleModelManager(backend: SimulatedUpscaleBackend(sim)) }
        return UpscaleModelManager()
    }()

    @Published public private(set) var state: UpscaleModelState
    private let backend: UpscaleModelBackend
    private let pollSeconds: Double, stallSeconds: Double
    private let lock = NSLock()
    private var generation = 0                 // a stopped or replaced download's late answer is ignored
    private var poller: Task<Void, Never>?

    public init(backend: UpscaleModelBackend = VTUpscaleModelBackend(), pollSeconds: Double = 0.5, stallSeconds: Double = 120) {
        self.backend = backend; self.pollSeconds = pollSeconds; self.stallSeconds = stallSeconds
        state = .needsDownload
        state = Self.read(backend)
    }

    /// The state as the system reports it right now (never starts anything).
    static func read(_ b: UpscaleModelBackend) -> UpscaleModelState {
        if let why = b.unsupportedReason { return .unsupported(why) }
        let s = UpscaleModelKind.allCases.map { b.status($0) }
        if s.allSatisfy({ $0 == .ready }) { return .ready }
        if s.contains(.downloading) { return .downloading(fraction(b)) }
        return .needsDownload
    }
    /// Both models count equally.
    static func fraction(_ b: UpscaleModelBackend) -> Double {
        let all = UpscaleModelKind.allCases
        return all.map { b.status($0) == .ready ? 1 : min(1, max(0, b.percent($0))) }.reduce(0, +) / Double(all.count)
    }

    /// True when pictures and clips can be sharpened with Apple's models right now.
    public var isReady: Bool { state.isReady }

    private func set(_ s: UpscaleModelState) {
        if Thread.isMainThread { state = s } else { DispatchQueue.main.async { [weak self] in self?.state = s } }
    }

    /// Looks again (after a download finished somewhere else, or when a screen appears).
    public func refresh() {
        lock.lock(); let busy = poller != nil; lock.unlock()
        if busy { return }
        set(Self.read(backend))
    }

    /// Starts the one-time download of both models. Safe to call again (it does nothing while a download is running).
    public func download() {
        lock.lock()
        if poller != nil { lock.unlock(); return }
        if let why = backend.unsupportedReason { lock.unlock(); set(.unsupported(why)); return }
        if Self.read(backend).isReady { lock.unlock(); set(.ready); return }
        generation += 1; let mine = generation
        let b = backend, poll = pollSeconds, stall = stallSeconds
        lock.unlock()
        set(.downloading(nil))
        let t = Task.detached { [weak self] in
            // one model after the other, so the bar moves steadily
            var failure: Error?
            for kind in UpscaleModelKind.allCases where b.status(kind) != .ready {
                let done = DownloadWaiter()
                b.startDownload(kind) { done.finish($0) }
                var last = -1.0, lastMove = Date()
                while !done.isFinished {
                    try? await Task.sleep(nanoseconds: UInt64(poll * 1_000_000_000))
                    guard let me = self, me.isCurrent(mine) else { return }
                    let f = Self.fraction(b)
                    if f != last { last = f; lastMove = Date() }
                    if Date().timeIntervalSince(lastMove) > stall {
                        me.finish(mine, .failed("The download stopped moving. Check your internet connection, then press Try again."))
                        return
                    }
                    me.set(.downloading(f))
                }
                // (Measured: the system can report an error for the second model even though everything arrived. Trust what is on disk.)
                if let e = done.error, b.status(kind) != .ready { failure = e; break }
            }
            guard let me = self, me.isCurrent(mine) else { return }
            if let e = failure, !Self.read(b).isReady { me.finish(mine, .failed(Self.explain(e))); return }
            let after = Self.read(b)
            me.finish(mine, after.isReady ? .ready : .failed("The download finished but Apple's sharpening still isn't ready. Press Try again."))
        }
        lock.lock(); poller = t; lock.unlock()
    }

    /// Stops waiting for the download. (macOS decides whether it carries on in the background; the bar goes away and "Download now" comes back.)
    public func cancel() {
        lock.lock(); generation += 1; let p = poller; poller = nil; lock.unlock()
        p?.cancel()
        set(Self.read(backend).isDownloading ? .needsDownload : Self.read(backend))
    }

    private func isCurrent(_ g: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return g == generation }
    private func finish(_ g: Int, _ s: UpscaleModelState) {
        lock.lock()
        guard g == generation else { lock.unlock(); return }
        poller = nil; lock.unlock()
        set(s)
    }

    /// A plain sentence for a failed download.
    public static func explain(_ e: Error) -> String {
        let ns = e as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDataNotAllowed, NSURLErrorTimedOut:
                return "Couldn't download Apple's sharpening: this Mac seems to be offline. Connect to the internet, then press Try again."
            default: break
            }
        }
        let d = ns.localizedDescription
        return "Couldn't download Apple's sharpening (\(d.isEmpty ? "unknown reason" : d)). Press Try again; pictures and clips look normal until then."
    }
}

/// Carries one download's finish across threads.
final class DownloadWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false, err: Error?
    func finish(_ e: Error?) { lock.lock(); done = true; err = e; lock.unlock() }
    var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return done }
    var error: Error? { lock.lock(); defer { lock.unlock() }; return err }
}

/// For checking the screens only (see `MV_UPSCALE_SIM`).
final class SimulatedUpscaleBackend: UpscaleModelBackend, @unchecked Sendable {
    let mode: String
    private let lock = NSLock()
    private var started: [UpscaleModelKind: Date] = [:], done: Set<UpscaleModelKind> = [], tries = 0
    init(_ mode: String) { self.mode = mode }
    var unsupportedReason: String? { mode == "old" ? upscaleNeedsMac26 : nil }
    private func fraction(_ k: UpscaleModelKind) -> Double {
        guard let t = started[k] else { return 0 }
        return min(1, Date().timeIntervalSince(t) / 12)               // 12 seconds per model
    }
    func status(_ k: UpscaleModelKind) -> UpscaleRawStatus {
        lock.lock(); defer { lock.unlock() }
        if done.contains(k) { return .ready }
        return started[k] != nil ? .downloading : .downloadRequired
    }
    func percent(_ k: UpscaleModelKind) -> Double { lock.lock(); defer { lock.unlock() }; return done.contains(k) ? 1 : fraction(k) }
    func startDownload(_ k: UpscaleModelKind, completion: @escaping @Sendable (Error?) -> Void) {
        lock.lock(); started[k] = Date(); let attempt = tries; if k == .image { tries += 1 }; lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + (mode == "fail" && attempt == 0 ? 5 : 12)) { [self] in
            lock.lock()
            if mode == "fail" && attempt == 0 { started[k] = nil; lock.unlock(); completion(URLError(.notConnectedToInternet)); return }
            done.insert(k); lock.unlock(); completion(nil)
        }
    }
}
