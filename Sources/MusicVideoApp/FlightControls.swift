// "Fly from one spot to another": the same controls under a music-video picture and in a looping video.
import SwiftUI
import MVCore

struct FlightControls: View {
    @Binding var on: Bool
    @Binding var words: String
    let busy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Fly from one spot to another (a bird)", isOn: $on).disabled(busy)
                .help("The clip's instructions say where the bird flies. The camera stays still.")
            if on {
                TextField("Where should it fly? (e.g. to the bare branch on the right)", text: $words).textFieldStyle(.roundedBorder).disabled(busy)
            }
        }
    }
}
