import SwiftUI

// An image from the web that fills whatever frame it's given, cropping the edges if the shapes
// differ, with a flat colour while it loads. It never changes the size of the layout around it.
struct RemoteImage: View {
    let url: URL?
    var placeholder: Color = Color(hex: 0x1F1F23)

    var body: some View {
        placeholder
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholder
                }
            }
            .clipped()
    }
}
