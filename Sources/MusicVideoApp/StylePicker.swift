// Style cards with a sample picture, used wherever a look is chosen.
import SwiftUI
import MVCore

/// Draws the sample pictures, a few at a time. It carries on if the window is closed.
@MainActor final class StylePreviewMaker: ObservableObject {
    static let shared = StylePreviewMaker()
    @Published var version = 0                         // changes whenever a picture is new, so cards redraw
    @Published private(set) var running = false
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var stopping = false
    @Published private(set) var error: String?

    /// Stops starting new pictures; the ones already being drawn (and paid for) are still kept.
    func stop() { stopping = true }

    func drawAll(_ styles: [StylePreset], apiKey: String) {
        guard !running, !styles.isEmpty else { return }
        running = true; stopping = false; error = nil; done = 0; total = styles.count
        var waiting = styles[...]
        // three at a time, all on the main actor (the drawing itself waits off it)
        let workers = (0..<3).map { _ in
            Task { @MainActor in
                while !stopping, error == nil, let s = waiting.popFirst() {
                    do { try await StylePreviews.make(id: s.id, style: s.prompt, apiKey: apiKey); done += 1; version += 1 }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
        Task { for w in workers { await w.value }; running = false }
    }
}

/// The sample picture for a style (or a plain panel with an icon when there is none yet).
struct StyleThumb: View {
    let style: StylePreset
    @ObservedObject private var maker = StylePreviewMaker.shared
    private static let cache = NSCache<NSString, NSImage>()

    private var image: NSImage? {
        guard let url = StylePreviews.url(id: style.id) else { return nil }
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate?.timeIntervalSince1970) ?? 0
        let key = "\(url.path)|\(stamp)" as NSString
        if let hit = StyleThumb.cache.object(forKey: key) { return hit }
        guard let made = NSImage(contentsOf: url) else { return nil }
        StyleThumb.cache.setObject(made, forKey: key)
        return made
    }

    var body: some View {
        Color.gray.opacity(0.12).aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
                else { Image(systemName: style.id == StylePreset.autoID ? "wand.and.stars" : "photo").font(.title2).foregroundStyle(.secondary) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .id(maker.version)
    }
}

/// A style's picture with its name under it.
struct StyleCard: View {
    let style: StylePreset
    let on: Bool
    var mark: String? = nil                            // a small icon beside the name (your own style, or one you changed)
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                StyleThumb(style: style)
                HStack(spacing: 4) {
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                    Text(style.name).font(.caption.weight(on ? .semibold : .regular)).lineLimit(1)
                    if let mark { Image(systemName: mark).font(.caption2).foregroundStyle(.orange) }
                }
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.accentColor.opacity(0.14) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Color.accentColor : Color.gray.opacity(0.25), lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(style.prompt.isEmpty ? "Lets the app choose a style that fits your song." : style.prompt)
        .accessibilityLabel(style.name)
    }
}
