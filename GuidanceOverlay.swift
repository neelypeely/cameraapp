import SwiftUI

struct PlusMark: View {
    var length: CGFloat = 18
    var thickness: CGFloat = 2

    var body: some View {
        ZStack {
            Capsule().frame(width: length, height: thickness)
            Capsule().frame(width: thickness, height: length)
        }
        .shadow(color: Color.black.opacity(0.35), radius: 2)
        .frame(width: length, height: length)
    }
}

// A small level around the center plus: the short outer ticks stay put, the inner pieces turn
// with the phone, and the line turns yellow when level. The plus turns yellow on lock.
struct HorizonLevel: View {
    var showsLine: Bool
    var roll: Double
    var isLevel: Bool
    var isLocked: Bool
    var showsPlus = true

    var body: some View {
        ZStack {
            if showsLine {
                ZStack {
                    HStack(spacing: 72) {
                        Capsule().frame(width: 8, height: 1)
                        Capsule().frame(width: 8, height: 1)
                    }
                    HStack(spacing: 24) {
                        Capsule().frame(width: 20, height: 1)
                        Capsule().frame(width: 20, height: 1)
                    }
                    .rotationEffect(.degrees(isLevel ? 0 : max(-30, min(30, -roll))))
                }
                .foregroundStyle(isLevel ? Color.yellow : Color.white.opacity(0.8))
                .shadow(color: Color.black.opacity(0.35), radius: 1.5)
                .transition(.opacity)
            }
            if showsPlus {
                PlusMark(length: 16, thickness: 1.5)
                    .foregroundStyle(isLocked ? Color.yellow : Color.white.opacity(0.9))
            }
        }
        .animation(.easeOut(duration: 0.15), value: isLevel)
        .animation(.easeOut(duration: 0.15), value: isLocked)
        .animation(.easeOut(duration: 0.2), value: showsLine)
    }
}

struct GuidanceOverlay: View {
    @ObservedObject var ghost: GhostModel
    var onSize: (CGSize) -> Void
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

                VStack {
                    hintPill(g)
                    Spacer()
                }
                .padding(.top, 14)
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.2), value: g.isLocked)
            .animation(.easeOut(duration: 0.2), value: g.showsGhost)
            .onAppear { onSize(size) }
            .onChange(of: size) { _, newSize in onSize(newSize) }
        }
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
