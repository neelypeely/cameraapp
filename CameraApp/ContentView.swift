import SwiftUI

struct ContentView: View {
    @StateObject private var camera = CameraService()
    @StateObject private var library = PhotoLibrary()
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("showLevel") private var showLevel = true
    @AppStorage("shutterHaptics") private var haptics = true
    @AppStorage("exposureBias") private var exposureBias = 0.0
    @State private var showViewer = false
    @State private var showSettings = false
    @State private var flash = false
    @State private var pinchStartZoom: Double?

    var body: some View {
        ZStack {
            background

            if camera.permissionDenied {
                Text("Camera access is off.\nTurn it on in Settings.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.7))
            } else {
                GeometryReader { geo in
                    let width = geo.size.width - 24
                    VStack(spacing: 0) {
                        previewArea
                            .frame(width: width, height: width * 4 / 3)
                            .padding(.top, 8)
                        Spacer(minLength: 0)
                        bottomBar
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            camera.start()
            camera.setExposureBias(exposureBias)
            library.requestAccessAndLoad()
        }
        .onChange(of: exposureBias) { _, newValue in
            camera.setExposureBias(newValue)
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoViewer(library: library)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .presentationDetents([.medium])
                .presentationBackground(.ultraThinMaterial)
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.12), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if !camera.permissionDenied {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                Color.black.opacity(0.2).ignoresSafeArea()
            }
        }
    }

    private var previewArea: some View {
        CameraPreview(session: camera.session)
            .overlay {
                if showGrid { GridOverlay().transition(.opacity) }
            }
            .overlay {
                if showLevel { LevelOverlay().transition(.opacity) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.white.opacity(flash ? 0.8 : 0))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .overlay(alignment: .top) {
                megapixelPicker.padding(.top, 14)
            }
            .overlay(alignment: .topLeading) {
                if abs(exposureBias) > 0.05 {
                    exposureBadge
                        .padding(.top, 14)
                        .padding(.leading, 14)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                zoomPicker.padding(.bottom, 14)
            }
            .animation(.easeInOut(duration: 0.25), value: showGrid)
            .animation(.easeInOut(duration: 0.25), value: showLevel)
            .animation(.easeInOut(duration: 0.25), value: abs(exposureBias) > 0.05)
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

    private var exposureBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "sun.max")
                .font(.system(size: 11, weight: .semibold))
            Text(String(format: "%+.1f", exposureBias))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(Color.yellow)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassEffect(.regular, in: Capsule())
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
            settingsButton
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

    private var settingsButton: some View {
        Button {
            showSettings = true
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.white)
                .frame(width: 56, height: 56)
                .glassEffect(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var shutterButton: some View {
        Button {
            takePhoto()
        } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 76, height: 76)
                Circle().fill(Color.white).frame(width: 62, height: 62)
            }
        }
    }

    private func takePhoto() {
        if haptics {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        withAnimation(.easeOut(duration: 0.08)) { flash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeIn(duration: 0.2)) { flash = false }
        }
        camera.capturePhoto()
    }
}
