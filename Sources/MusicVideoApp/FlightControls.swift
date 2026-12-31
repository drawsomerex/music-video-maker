// "Something moves from one spot to another", and falling snow, glitter and rays of sun: the same controls under a music-video picture and in a looping video.
import SwiftUI
import MVCore

struct FlightControls: View {
    @Binding var on: Bool
    @Binding var words: String
    @Binding var mover: String
    @Binding var effects: [ClipEffect]
    let busy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Something moves from one spot to another", isOn: $on).disabled(busy)
                .help("A bird, butterfly, deer, squirrel and so on goes across the picture. The camera stays still.")
            if on {
                Text("What moves?").font(.callout.weight(.semibold))
                TextField("bird", text: $mover).textFieldStyle(.roundedBorder).disabled(busy)
                    .help("Pick one below or type your own. Left empty, it means a bird.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(Flight.quickMovers, id: \.self) { m in Button(m.capitalized) { mover = m }.disabled(busy) }
                }
                Text("Where to?").font(.callout.weight(.semibold))
                TextField("e.g. to the far side of the picture, on the right", text: $words).textFieldStyle(.roundedBorder).disabled(busy)
            }
            Text("Also add (these move where they are):").font(.callout.weight(.semibold))
            ForEach(ClipEffect.allCases) { e in
                Toggle(e.label, isOn: Binding(get: { effects.contains(e) },
                                              set: { v in effects = ClipEffect.allCases.filter { $0 == e ? v : effects.contains($0) } }))
                    .toggleStyle(.checkbox).disabled(busy)
                    .help("Goes into the next clip you make. A clip you already have does not change.")
            }
        }
    }
}
