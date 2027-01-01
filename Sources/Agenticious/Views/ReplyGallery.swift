import QuickLook
import SwiftUI

struct ReplyGallery: View {
    let images: [ReplyImage]
    @State private var selection: URL?
    @State private var available = Set<URL>()
    @State private var failure: String?

    private var columns: [GridItem] {
        switch images.count {
        case 1: [GridItem(.flexible())]
        case 2: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
        default: [GridItem(.adaptive(minimum: 180), spacing: 12)]
        }
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(images.indices, id: \.self) { index in
                let image = images[index]
                ReplyThumbnail(image: image, single: images.count == 1, available: $available) {
                    selection = image.url
                }
                .contextMenu {
                    if available.contains(image.url) {
                        Button("Copy Image") { copy(image) }
                        Button("Save Image As…") { save(image) }
                        Button("Show in Finder") { SafeLink.reveal(image.url.path) }
                    }
                }
            }
        }
        .quickLookPreview($selection, in: images.map(\.url).filter(available.contains))
        .alert("Image unavailable", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private func copy(_ image: ReplyImage) {
        Task {
            do {
                try await image.copy(to: .general)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func save(_ image: ReplyImage) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = image.url.lastPathComponent
        panel.allowedContentTypes = [image.type]
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            Task {
                do {
                    try await image.save(to: destination)
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
    }
}

private struct ReplyThumbnail: View {
    let image: ReplyImage
    let single: Bool
    @Binding var available: Set<URL>
    let open: () -> Void
    @State private var thumbnail: CGImage?
    @State private var missing = false

    private var height: CGFloat { single ? 380 : 180 }

    var body: some View {
        Group {
            if let thumbnail {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(decorative: thumbnail, scale: 1)
                            .resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: height)
                            .background(AgenticiousStyle.sunken, in: RoundedRectangle(cornerRadius: 8))
                        Text(image.caption).scaledFont(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).linkCursor()
                .accessibilityLabel(image.caption)
                .help("Preview \(image.url.lastPathComponent)")
            } else if missing {
                Label("\(image.caption) — Image unavailable", systemImage: "photo")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small).frame(height: height)
            }
        }
        .task(id: image.url) {
            guard thumbnail == nil else { return }
            let preview = await image.thumbnail(maxPixels: single ? 1600 : 800)
            guard !Task.isCancelled else { return }
            thumbnail = preview
            missing = preview == nil
            if preview != nil { available.insert(image.url) }
        }
    }
}
