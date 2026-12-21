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

    // HorizonLevel stops turning at 30°, so hide the line past that rather than show a wrong angle.
    private var visible: Bool { !level.isFlat && abs(level.roll) < 30 }
    private var isLevel: Bool { abs(level.roll) < 1 }

    var body: some View {
        HorizonLevel(showsLine: visible, roll: level.roll, isLevel: isLevel, isLocked: false, showsPlus: false)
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
