import SwiftUI

struct ImageAttachmentStrip: View {
    @Binding var images: [PastedImage]
    var thumbnailSize: CGFloat = 88

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(images) { image in
                    Image(nsImage: image.preview)
                        .resizable().scaledToFill()
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
                        .overlay(alignment: .topTrailing) {
                            Button("Remove image", systemImage: "xmark.circle.fill") {
                                images.removeAll { $0.id == image.id }
                            }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                            .scaledFont(.title3).foregroundStyle(.white, .black.opacity(0.7))
                            .padding(4)
                        }
                        .accessibilityLabel("Attached image")
                }
            }.padding(1)
        }.scrollIndicators(.hidden)
    }
}
