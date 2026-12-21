import SwiftUI

struct ContentView: View {
    @StateObject private var camera = CameraService()
    @StateObject private var library = PhotoLibrary()
    @StateObject private var scanCoach = ScanCoach()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("liveGuidance") private var scanGuidance = true
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("showLevel") private var showLevel = true
    @AppStorage("showReadout") private var showReadout = true
    @AppStorage("shutterHaptics") private var haptics = true
    @AppStorage("exposureBias") private var exposureBias = 0.0
    @AppStorage("tallPreview") private var tallPreview = true
    @State private var showViewer = false
    @State private var showSettings = false
    @State private var showLab = false
    @State private var showManual = false
    @State private var openLabAfterSettings = false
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
                    let width = geo.size.width
                    let exactHeight = width * 4 / 3
                    let roomLeft = geo.size.height - topBarHeight - minBottomHeight
                    let tallHeight = max(exactHeight, min(roomLeft, width * 3 / 2))
                    VStack(spacing: 0) {
                        topBar
                        previewArea
                            .frame(width: width, height: tallPreview ? tallHeight : exactHeight)
                        Spacer(minLength: 0)
                        bottomBar
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.easeInOut(duration: 0.3), value: tallPreview)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            camera.onFrame = { [scanCoach] buffer in
                scanCoach.process(buffer)
            }
            scanCoach.opticsProvider = { [weak camera] in
                camera?.currentOptics ?? .fallback
            }
            camera.start()
            camera.setExposureBias(exposureBias)
            library.requestAccessAndLoad()
            scanCoach.setEnabled(guidanceActive)
        }
        .onChange(of: guidanceActive) { _, isOn in
            scanCoach.setEnabled(isOn)
        }
        .onChange(of: exposureBias) { _, newValue in
            camera.setExposureBias(newValue)
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoViewer(library: library)
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            if openLabAfterSettings {
                openLabAfterSettings = false
                showLab = true
            }
        }) {
            SettingsView(onOpenLab: {
                openLabAfterSettings = true
                showSettings = false
            })
            .presentationDetents([.medium, .large])
            .presentationBackground(.ultraThinMaterial)
        }
        .fullScreenCover(isPresented: $showLab) {
            AILabView()
        }
    }

    private var menuOpen: Bool {
        showSettings || showViewer || showLab
    }

    private var guidanceActive: Bool {
        scanGuidance && !menuOpen && !camera.permissionDenied && scenePhase == .active
    }

    private let topBarHeight: CGFloat = 44
    private let minBottomHeight: CGFloat = 112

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
                    .blur(radius: 50)
                    .opacity(0.45)
                Color.black.opacity(0.35).ignoresSafeArea()
            }
        }
    }

    private var topBar: some View {
        ZStack {
            megapixelPicker

            HStack {
                settingsButton
                Spacer()
                // A fixed slot keeps the pill clear of the centered 12MP/48MP picker; its text shrinks to fit.
                ManualReadoutButton(camera: camera, showsValues: showReadout, exposureBias: exposureBias) {
                    showManual = true
                }
                .frame(width: 112, alignment: .trailing)
                .opacity(showManual ? 0 : 1)
                .allowsHitTesting(!showManual)
            }
            .padding(.horizontal, 16)
        }
        .frame(height: topBarHeight)
        .animation(.easeInOut(duration: 0.25), value: showReadout)
        .animation(.easeInOut(duration: 0.2), value: showManual)
    }

    private var previewArea: some View {
        CameraPreview(session: camera.session)
            .overlay {
                if showGrid { GridOverlay().transition(.opacity) }
            }
            .overlay {
                if showLevel && !menuOpen && !scanGuidance { LevelOverlay().transition(.opacity) }
            }
            .overlay {
                if scanGuidance && !menuOpen {
                    GuidanceOverlay(
                        ghost: scanCoach.ghost,
                        onSize: { scanCoach.setViewSize($0) }
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(flash ? 0.8 : 0))
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    zoomPicker
                    if showManual {
                        ManualControlsView(camera: camera) {
                            showManual = false
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, showManual ? 12 : 14)
            }
            .animation(.easeInOut(duration: 0.25), value: showGrid)
            .animation(.easeInOut(duration: 0.25), value: showLevel)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showManual)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStartZoom ?? camera.displayZoom
                        pinchStartZoom = start
                        camera.setZoom(start * value.magnification, animated: false)
                    }
                    .onEnded { _ in
                        pinchStartZoom = nil
                        camera.snapZoomToNearestStop()
                    }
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
        let activeIndex = camera.zoomOptions.lastIndex { $0 <= camera.displayZoom + 0.05 } ?? 0
        return HStack(spacing: 4) {
            ForEach(Array(camera.zoomOptions.enumerated()), id: \.offset) { index, option in
                let selected = index == activeIndex
                Button {
                    camera.setZoom(option)
                } label: {
                    Text(zoomLabel(selected ? camera.displayZoom : option))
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

    private func zoomLabel(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.05 {
            return String(format: "%g", value.rounded()) + "x"
        }
        return String(format: "%.1f", value) + "x"
    }

    private var bottomBar: some View {
        HStack {
            thumbnailButton
            Spacer()
            shutterButton
            Spacer()
            scanButton
        }
        .padding(.horizontal, 36)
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
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
            )
        }
    }

    private var settingsButton: some View {
        Image(systemName: "gearshape")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color.white)
            .frame(width: 36, height: 36)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
            .onTapGesture {
                showSettings = true
            }
            .onLongPressGesture(minimumDuration: 0.8) {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                showLab = true
            }
            .accessibilityLabel("Settings")
            .accessibilityHint("Touch and hold to open the AI Lab")
            .accessibilityAddTraits(.isButton)
    }

    // Same size as the thumbnail so the bottom row stays balanced.
    private var scanButton: some View {
        Button {
            scanCoach.scanTapped()
        } label: {
            ZStack {
                switch scanCoach.phase {
                case .idle:
                    Image(systemName: "viewfinder")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color.white)
                case .countingDown(let seconds):
                    Text("\(seconds)")
                        .font(.system(size: 20, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.yellow)
                        .contentTransition(.numericText())
                case .thinking:
                    ProgressView()
                        .tint(Color.yellow)
                case .guiding:
                    Image(systemName: "viewfinder")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color.yellow)
                }
            }
            .frame(width: 48, height: 48)
            .glassEffect(.regular.interactive(), in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(scanGuidance ? 1 : 0)
        .disabled(!scanGuidance)
        .animation(.easeOut(duration: 0.2), value: scanCoach.phase)
        .accessibilityLabel(scanLabel)
    }

    private var scanLabel: String {
        switch scanCoach.phase {
        case .idle: return "Scan"
        case .countingDown, .thinking: return "Cancel scan"
        case .guiding: return "Scan again"
        }
    }

    private var shutterButton: some View {
        Button {
            takePhoto()
        } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 68, height: 68)
                Circle().fill(Color.white).frame(width: 56, height: 56)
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
