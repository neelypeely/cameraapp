import SwiftUI

struct PlusMark: View {
    var length: CGFloat = 18

    var body: some View {
        ZStack {
            Capsule().frame(width: length, height: 2)
            Capsule().frame(width: 2, height: length)
        }
        .shadow(color: Color.black.opacity(0.35), radius: 2)
        .frame(width: length, height: length)
    }
}

// Apple-style level: the outer pieces stay put, the middle pieces turn with the phone,
// and everything turns yellow when level. The dot is the aim point the ghost frame lines up with.
struct HorizonLevel: View {
    var showsLine: Bool
    var roll: Double
    var isLevel: Bool
    var isLocked: Bool

    var body: some View {
        ZStack {
            if showsLine {
                HStack(spacing: 64) {
                    Capsule().frame(width: 26, height: 1.5)
                    Capsule().frame(width: 26, height: 1.5)
                }
                HStack(spacing: 14) {
                    Capsule().frame(width: 25, height: 1.5)
                    Capsule().frame(width: 25, height: 1.5)
                }
                .rotationEffect(.degrees(isLevel ? 0 : max(-30, min(30, -roll))))
            }
            Circle()
                .frame(width: 6, height: 6)
                .foregroundStyle(isLocked ? Color.yellow : Color.white.opacity(0.9))
        }
        .foregroundStyle(isLevel ? Color.yellow : Color.white.opacity(0.9))
        .shadow(color: Color.black.opacity(0.35), radius: 2)
        .animation(.easeOut(duration: 0.15), value: isLevel)
        .animation(.easeOut(duration: 0.15), value: isLocked)
        .animation(.easeOut(duration: 0.2), value: showsLine)
    }
}

struct GuidanceOverlay: View {
    @ObservedObject var ghost: GhostModel
    let phase: ScanPhase
    var onSize: (CGSize) -> Void
    var onScan: () -> Void
    @AppStorage(ScanTuning.debugKey) private var showDebug = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let g = ghost.state
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)

            ZStack {
                ZStack {
                    if g.showsGhost {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.yellow.opacity(g.isLocked ? 1 : 0.85),
                                          lineWidth: g.isLocked ? 3 : 2)
                            .frame(width: max(g.ghostSize.width, 1), height: max(g.ghostSize.height, 1))
                            .rotationEffect(.degrees(g.rotation))
                            .position(g.frameCenter)

                        if !g.isLocked {
                            Path { path in
                                path.move(to: middle)
                                path.addLine(to: g.markCenter)
                            }
                            .stroke(Color.yellow.opacity(0.85),
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 6]))
                            .shadow(color: Color.black.opacity(0.35), radius: 1)
                        }

                        if g.isOffscreen {
                            Image(systemName: "arrowtriangle.right.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color.yellow)
                                .shadow(color: Color.black.opacity(0.35), radius: 2)
                                .rotationEffect(.radians(g.arrowAngle))
                                .position(g.markCenter)
                        } else {
                            PlusMark()
                                .foregroundStyle(Color.yellow)
                                .position(g.markCenter)
                        }
                    }

                    HorizonLevel(showsLine: g.showsLevel, roll: g.levelRoll, isLevel: g.isLevel, isLocked: g.isLocked)
                        .position(middle)

                    if showDebug && !g.debugText.isEmpty {
                        VStack {
                            Spacer()
                            Text(g.debugText)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white)
                                .multilineTextAlignment(.leading)
                                .padding(8)
                                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .padding(.horizontal, 12)
                        }
                        .padding(.bottom, 72)
                    }
                }
                .allowsHitTesting(false)

                VStack(spacing: 8) {
                    hintPill(g)
                    scanButton
                    Spacer()
                }
                .padding(.top, 14)
            }
            .frame(width: size.width, height: size.height)
            .animation(.easeOut(duration: 0.2), value: g.isLocked)
            .animation(.easeOut(duration: 0.2), value: g.showsGhost)
            .onAppear { onSize(size) }
            .onChange(of: size) { _, newSize in onSize(newSize) }
        }
    }

    private var scanButton: some View {
        let isBusy: Bool
        let title: String
        switch phase {
        case .idle:
            isBusy = false
            title = "Scan"
        case .countingDown, .thinking:
            isBusy = true
            title = "Cancel scan"
        case .guiding:
            isBusy = false
            title = "Scan again"
        }

        return Button(action: onScan) {
            Label(title, systemImage: isBusy ? "xmark" : "viewfinder")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .glassEffect(.regular.interactive(), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func hintPill(_ g: GhostState) -> some View {
        VStack(spacing: 2) {
            Text(g.headline)
                .font(.system(size: 14, weight: .semibold))
            if !g.caption.isEmpty {
                Text(g.caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .lineLimit(2)
            }
        }
        .foregroundStyle(g.isLocked ? Color.yellow : Color.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 24)
        .opacity(g.headline.isEmpty ? 0 : 1)
    }
}
