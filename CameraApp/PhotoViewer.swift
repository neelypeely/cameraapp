import SwiftUI
import Photos

private struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PhotoViewer: View {
    @ObservedObject var library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String
    @State private var lastIndex = 0
    @State private var showChrome = true
    @State private var dragY: CGFloat = 0
    @State private var showInfo = false
    @State private var shareItem: ShareItem?
    @State private var isExporting = false

    init(library: PhotoLibrary) {
        _library = ObservedObject(wrappedValue: library)
        _selectedID = State(initialValue: library.assets.first?.localIdentifier ?? "")
    }

    private var items: [PHAsset] {
        Array(library.assets.reversed())
    }

    private var currentAsset: PHAsset? {
        library.assets.first { $0.localIdentifier == selectedID }
    }

    private var chromeVisible: Bool {
        showChrome && dragY < 4
    }

    var body: some View {
        let list = items

        ZStack {
            LinearGradient(
                colors: [Color(white: 0.12), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(1 - min(dragY / 500, 0.5))
            .ignoresSafeArea()

            if list.isEmpty {
                Text("No photos yet")
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pager(list)
            }

            chrome(list)
        }
        .onAppear {
            lastIndex = list.firstIndex(where: { $0.localIdentifier == selectedID }) ?? 0
        }
        .onChange(of: selectedID) { _, newID in
            if let index = items.firstIndex(where: { $0.localIdentifier == newID }) {
                lastIndex = index
            }
        }
        .onChange(of: library.assets.map(\.localIdentifier)) { _, newIDs in
            guard !newIDs.isEmpty, !newIDs.contains(selectedID) else { return }
            let ordered = Array(newIDs.reversed())
            selectedID = ordered[min(lastIndex, ordered.count - 1)]
        }
        .sheet(isPresented: $showInfo) {
            if let asset = currentAsset {
                InfoSheet(asset: asset, library: library)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(.ultraThinMaterial)
            }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
                .presentationDetents([.medium, .large])
        }
    }

    private func pager(_ list: [PHAsset]) -> some View {
        TabView(selection: $selectedID) {
            ForEach(list, id: \.localIdentifier) { asset in
                PhotoPage(
                    asset: asset,
                    library: library,
                    onSingleTap: {
                        withAnimation(.easeInOut(duration: 0.2)) { showChrome.toggle() }
                    },
                    onDismissDrag: { dragY = $0 },
                    onDismissEnd: { translation, velocity in
                        finishDrag(translation: translation, velocity: velocity)
                    }
                )
                .tag(asset.localIdentifier)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .offset(y: dragY)
        .scaleEffect(1 - min(dragY / 1200, 0.12))
    }

    private func finishDrag(translation: CGFloat, velocity: CGFloat) {
        if translation > 140 || velocity > 900 {
            dismiss()
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { dragY = 0 }
        }
    }

    private func chrome(_ list: [PHAsset]) -> some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            if !list.isEmpty {
                VStack(spacing: 14) {
                    ThumbnailStrip(items: list, selectedID: $selectedID, library: library)
                    actionBar
                }
                .padding(.bottom, 12)
            }
        }
        .opacity(chromeVisible ? 1 : 0)
        .allowsHitTesting(chromeVisible)
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
    }

    private var topBar: some View {
        HStack {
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

            Spacer()

            if let date = currentAsset?.creationDate {
                VStack(spacing: 1) {
                    Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(.system(size: 13, weight: .semibold))
                    Text(date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .glassEffect(.regular, in: Capsule())
            }

            Spacer()

            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var actionBar: some View {
        let isFavorite = currentAsset?.isFavorite ?? false

        return HStack(spacing: 20) {
            actionButton("square.and.arrow.up", tint: Color.white) {
                share()
            }
            actionButton(isFavorite ? "heart.fill" : "heart",
                         tint: isFavorite ? Color.yellow : Color.white) {
                if let asset = currentAsset { library.toggleFavorite(asset) }
            }
            actionButton("info.circle", tint: Color.white) {
                showInfo = true
            }
            actionButton("trash", tint: Color.red.opacity(0.9)) {
                if let asset = currentAsset { library.delete(asset) }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .glassEffect(.regular, in: Capsule())
    }

    private func actionButton(_ systemName: String,
                              tint: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func share() {
        guard let asset = currentAsset, !isExporting else { return }
        isExporting = true
        library.exportFile(for: asset) { url in
            isExporting = false
            if let url { shareItem = ShareItem(url: url) }
        }
    }
}

private struct PhotoPage: View {
    let asset: PHAsset
    let library: PhotoLibrary
    let onSingleTap: () -> Void
    let onDismissDrag: (CGFloat) -> Void
    let onDismissEnd: (CGFloat, CGFloat) -> Void

    @State private var image: UIImage?
    @State private var loadedFull = false

    var body: some View {
        ZStack {
            if let image {
                ZoomableImageView(
                    image: image,
                    onSingleTap: onSingleTap,
                    onZoomed: loadFullResolution,
                    onDismissDrag: onDismissDrag,
                    onDismissEnd: onDismissEnd
                )
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: asset.localIdentifier) {
            library.loadImage(asset, size: CGSize(width: 1600, height: 1600), contentMode: .aspectFit) { loaded in
                DispatchQueue.main.async {
                    if !loadedFull { image = loaded }
                }
            }
        }
    }

    private func loadFullResolution() {
        guard !loadedFull else { return }
        loadedFull = true
        library.loadImage(asset, size: CGSize(width: 4096, height: 4096), contentMode: .aspectFit) { loaded in
            DispatchQueue.main.async {
                if let loaded { image = loaded }
            }
        }
    }
}

private struct ThumbnailStrip: View {
    let items: [PHAsset]
    @Binding var selectedID: String
    let library: PhotoLibrary

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(items, id: \.localIdentifier) { asset in
                        let selected = asset.localIdentifier == selectedID
                        StripThumb(asset: asset, library: library, width: selected ? 44 : 30)
                            .id(asset.localIdentifier)
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    selectedID = asset.localIdentifier
                                }
                            }
                    }
                }
                .padding(.horizontal, 20)
                .animation(.easeInOut(duration: 0.2), value: selectedID)
            }
            .frame(height: 48)
            .onChange(of: selectedID) { _, newID in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(selectedID, anchor: .center)
            }
        }
    }
}

private struct StripThumb: View {
    let asset: PHAsset
    let library: PhotoLibrary
    let width: CGFloat

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.white.opacity(0.1)
            }
        }
        .frame(width: width, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .task(id: asset.localIdentifier) {
            library.loadImage(asset, size: CGSize(width: 120, height: 132), contentMode: .aspectFill) { loaded in
                DispatchQueue.main.async { image = loaded }
            }
        }
    }
}

private struct InfoSheet: View {
    let asset: PHAsset
    let library: PhotoLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var metadata: PhotoMetadata?

    private var megapixels: String {
        "\(Int(Double(asset.pixelWidth * asset.pixelHeight) / 1_000_000)) MP"
    }

    private var fileName: String? {
        PHAssetResource.assetResources(for: asset).first?.originalFilename
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Photo") {
                    if let date = asset.creationDate {
                        LabeledContent("Taken", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent("Size", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                    LabeledContent("Resolution", value: megapixels)
                    if let fileName {
                        LabeledContent("File", value: fileName)
                    }
                }
                .listRowBackground(Color.white.opacity(0.08))

                if let metadata, !metadata.isEmpty {
                    Section("Camera") {
                        if let camera = metadata.camera { LabeledContent("Camera", value: camera) }
                        if let lens = metadata.lens { LabeledContent("Lens", value: lens) }
                        if let iso = metadata.iso { LabeledContent("ISO", value: iso) }
                        if let shutter = metadata.shutter { LabeledContent("Shutter", value: shutter) }
                        if let aperture = metadata.aperture { LabeledContent("Aperture", value: aperture) }
                        if let focal = metadata.focalLength { LabeledContent("Focal length", value: focal) }
                    }
                    .listRowBackground(Color.white.opacity(0.08))
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            library.loadMetadata(asset) { metadata = $0 }
        }
    }
}
