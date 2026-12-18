import SwiftUI

/// The Tripola wordmark ("08 · Hidden jet", the promo films' logo, with a jet hidden in the letters), sized by height;
/// the width follows (about 3 : 1). The asset is the approved SVG unchanged: navy and blue, with the night colours in dark
/// appearance. The same in every language; VoiceOver reads "Tripola".
struct Wordmark: View {
    var height: CGFloat

    var body: some View {
        Image("Wordmark")
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityLabel(Text(verbatim: "Tripola"))
            .accessibilityIdentifier("wordmark")
    }
}
