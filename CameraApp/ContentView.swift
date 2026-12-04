import SwiftUI

struct ContentView: View {
    @StateObject private var camera = CameraService()
    @StateObject private var library = PhotoLibrary()
    @State private var showViewer = false
    @State private var flash = false
    @State private var pinchStartZoom: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if camera.permissionDenied {
                Text("Camera access is off.\nTurn it on in Settings.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.7))
            } else {
                VStack(spacing: 0) {
                    previewArea
                    bottomBar
                        .frame(maxHeight: .infinity)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            camera.start()
            library.requestAccessAndLoad()
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoViewer(library: library)
        }
    }

    private var previewArea: some View {
        CameraPreview(session: camera.session)
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.white.opacity(flash ? 0.8 : 0))
                    .allowsHitTesting(false)
            )
            .overlay(alignment: .top) {
                megapixelPicker.padding(.top, 14)
            }
            .overlay(alignment: .bottom) {
                zoomPicker.padding(.bottom, 14)
            }
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStartZoom ?? camera.displayZoom
                        pinchStartZoom = start
                        camera.setZoom(start * value.magnification, animated: false)
                    }
                    .onEnded { _ in pinchStartZoom = nil }
            )
    }

    private var megapixelPicker: some View {
        HStack(spacing: 4) {
            ForEach(camera.megapixelOptions, id: \.self) { value in
                let selected = camera.selectedMegapixels == value
                Button {
                    camera.setMegapixels(value)
                } label: {
                    Text("\(value)MP")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.yellow : Color.white)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(selected ? Color.white.opacity(0.2) : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glassEffect(.regular, in: Capsule())
    }

    private var zoomPicker: some View {
        HStack(spacing: 4) {
            ForEach(camera.zoomOptions, id: \.self) { option in
                let selected = abs(camera.displayZoom - option) < 0.05
                Button {
                    camera.setZoom(option)
                } label: {
                    Text(String(format: "%g", option) + "x")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.yellow : Color.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(selected ? Color.white.opacity(0.2) : Color.clear))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glassEffect(.regular, in: Capsule())
    }

    private var bottomBar: some View {
        HStack {
            thumbnailButton
            Spacer()
            shutterButton
            Spacer()
            Color.clear.frame(width: 56, height: 56)
        }
        .padding(.horizontal, 32)
    }

    private var thumbnailButton: some View {
        Button {
            showViewer = true
        } label: {
            ZStack {
                if let image = library.latestThumbnail {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.white.opacity(0.1)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
            )
        }
    }

    private var shutterButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.easeOut(duration: 0.08)) { flash = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.easeIn(duration: 0.2)) { flash = false }
            }
            camera.capturePhoto()
        } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 76, height: 76)
                Circle().fill(Color.white).frame(width: 62, height: 62)
            }
        }
    }
}
