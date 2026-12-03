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
                    megapixelBar
                    previewArea
                    Spacer(minLength: 0)
                    zoomBar
                    bottomBar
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

    private var megapixelBar: some View {
        HStack(spacing: 8) {
            ForEach(camera.megapixelOptions, id: \.self) { value in
                let selected = camera.selectedMegapixels == value
                Button {
                    camera.setMegapixels(value)
                } label: {
                    Text("\(value)MP")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(selected ? Color.white : Color.white.opacity(0.12))
                        )
                }
            }
        }
        .frame(height: 44)
    }

    private var previewArea: some View {
        CameraPreview(session: camera.session)
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(flash ? 0.8 : 0))
                    .allowsHitTesting(false)
            )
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

    private var zoomBar: some View {
        HStack(spacing: 10) {
            ForEach(camera.zoomOptions, id: \.self) { option in
                let selected = abs(camera.displayZoom - option) < 0.05
                Button {
                    camera.setZoom(option)
                } label: {
                    Text(String(format: "%g", option) + "x")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.8))
                        .frame(width: 44, height: 32)
                        .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.12)))
                }
            }
        }
        .padding(.bottom, 20)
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
        .padding(.bottom, 24)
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
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
