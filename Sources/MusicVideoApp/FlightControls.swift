// "Fly from one spot to another": the same controls under a music-video picture and in a looping video.
import SwiftUI
import MVCore

struct FlightControls: View {
    @Binding var on: Bool
    @Binding var words: String
    let start: URL?                 // the picture the clip starts from
    let landing: URL?               // the landing picture, once made
    let busy: Bool
    let draw: (CGPoint, CGPoint?) -> Void
    let chooseOwn: () -> Void
    @State private var bird: CGPoint?
    @State private var spot: CGPoint?
    @State private var startImage: NSImage?
    @State private var landingImage: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Fly from one spot to another (a bird or an animal)", isOn: $on).disabled(busy)
                .help("Makes a second picture with the bird at its new spot, then a clip that flies from one to the other.")
            if on {
                Text(bird == nil ? "Step 1: click on the bird in the picture." : (spot == nil ? "Step 2: click where it should land." : "Step 3: press “Draw the landing picture”."))
                    .font(.callout.weight(.semibold))
                if let startImage {
                    Image(nsImage: startImage).resizable().aspectRatio(16.0 / 9, contentMode: .fit)
                        .overlay { GeometryReader { g in
                            Color.clear.contentShape(Rectangle())
                                .gesture(SpatialTapGesture().onEnded { tap in
                                    let p = CGPoint(x: tap.location.x / max(1, g.size.width), y: tap.location.y / max(1, g.size.height))
                                    if bird == nil || spot != nil { bird = p; spot = nil } else { spot = p }
                                })
                            marker("Bird", at: bird, in: g.size); marker("Lands", at: spot, in: g.size)
                        } }
                        .frame(maxWidth: 480).accessibilityLabel("Click the bird, then where it should land")
                }
                TextField("Where should it fly to? (optional words, e.g. the branch on the right)", text: $words).textFieldStyle(.roundedBorder).disabled(busy)
                HStack(spacing: 8) {
                    Button("Draw the landing picture (≈ \(OpenRouter.formatUSD(OpenRouter.defaultEditCostEstimate)))") { if let bird { draw(bird, spot) } }
                        .disabled(busy || bird == nil)
                    Button("Use my own landing picture…", action: chooseOwn).disabled(busy)
                        .help("A picture of the same scene with the bird already at its new spot.")
                }
                if let landingImage {
                    Text("It will land like this. Check there is only one bird before you make the clip.").font(.callout)
                    Image(nsImage: landingImage).resizable().scaledToFit().frame(maxWidth: 480).accessibilityLabel("The landing picture")
                }
            }
        }
        .task(id: start) { bird = nil; spot = nil; startImage = await load(start) }
        .task(id: landing) { landingImage = await load(landing) }
    }

    @ViewBuilder func marker(_ name: String, at p: CGPoint?, in size: CGSize) -> some View {
        if let p {
            Text(name).font(.caption.weight(.bold)).padding(4).background(.black.opacity(0.7)).foregroundStyle(.white).clipShape(Capsule())
                .position(x: p.x * size.width, y: p.y * size.height).allowsHitTesting(false)
        }
    }
    func load(_ url: URL?) async -> NSImage? {
        guard let url else { return nil }
        let data = await Task.detached(priority: .utility) { Pipeline.firstFrameJPEG(file: url) }.value
        return data.flatMap(NSImage.init(data:))
    }
}
