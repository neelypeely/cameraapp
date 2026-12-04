import SwiftUI
import Photos

struct PhotoViewer: View {
    @ObservedObject var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var selection = 0
    @State private var didSetStart = false

    var body: some View {
        let items = Array(library.assets.reversed())

        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            if items.isEmpty {
                Text("No photos yet")
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TabView(selection: $selection) {
                    ForEach(Array(items.enumerated()), id: \.element.localIdentifier) { index, asset in
                        PhotoPage(asset: asset, library: library).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
        }
        .onAppear {
            if !didSetStart {
                selection = max(items.count - 1, 0)
                didSetStart = true
            }
        }
    }
}

private struct PhotoPage: View {
    let asset: PHAsset
    let library: PhotoLibrary
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: asset.localIdentifier) {
            library.loadImage(asset, size: CGSize(width: 1600, height: 1600), contentMode: .aspectFit) { loaded in
                DispatchQueue.main.async { image = loaded }
            }
        }
    }
}
