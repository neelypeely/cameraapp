import SwiftUI
import CoreMotion

final class LevelService: ObservableObject {
    @Published var roll: Double = 0
    @Published var isFlat = false

    private let motion = CMMotionManager()
    private var smoothed: Double = 0

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let g = data?.gravity else { return }
            let angle = atan2(g.x, -g.y) * 180 / .pi
            self.smoothed = self.smoothed * 0.8 + angle * 0.2
            self.roll = self.smoothed
            self.isFlat = abs(g.z) > 0.85
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }
}

struct LevelOverlay: View {
    @StateObject private var level = LevelService()
    @AppStorage("shutterHaptics") private var haptics = true

    private var visible: Bool { !level.isFlat && abs(level.roll) < 45 }
    private var isLevel: Bool { abs(level.roll) < 1 }

    var body: some View {
        HStack(spacing: 8) {
            Capsule().frame(width: 24, height: 2)
            Capsule()
                .frame(width: 96, height: 2)
                .rotationEffect(.degrees(-level.roll))
            Capsule().frame(width: 24, height: 2)
        }
        .foregroundStyle(isLevel ? Color.yellow : Color.white.opacity(0.85))
        .shadow(color: Color.black.opacity(0.25), radius: 2)
        .opacity(visible ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: isLevel)
        .animation(.easeOut(duration: 0.15), value: visible)
        .allowsHitTesting(false)
        .onAppear { level.start() }
        .onDisappear { level.stop() }
        .onChange(of: isLevel) { _, nowLevel in
            if nowLevel && haptics && visible {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }
}
