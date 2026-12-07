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

struct GuidanceOverlay: View {
    @ObservedObject var coach: LiveCoach

    private let edgeInset: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let g = coach.guidance
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let ghostX = min(max(middle.x + CGFloat(g.offsetX) * size.width, edgeInset), size.width - edgeInset)
            let ghostY = min(max(middle.y + CGFloat(g.offsetY) * size.height, edgeInset), size.height - edgeInset)
            let ghostCenter = CGPoint(x: ghostX, y: ghostY)

            ZStack {
                if g.showsGhost {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            Color.yellow.opacity(g.isLocked ? 0.9 : 0.55),
                            style: StrokeStyle(lineWidth: 1.5, dash: g.isLocked ? [] : [7, 6])
                        )
                        .frame(width: size.width * CGFloat(g.scale),
                               height: size.height * CGFloat(g.scale))
                        .rotationEffect(.degrees(g.rotation))
                        .position(ghostCenter)

                    PlusMark()
                        .foregroundStyle(Color.yellow)
                        .position(ghostCenter)
                }

                PlusMark()
                    .foregroundStyle(g.isLocked ? Color.yellow : Color.white.opacity(0.9))
                    .position(middle)

                VStack {
                    hintPill(g)
                    Spacer()
                }
                .padding(.top, 14)
            }
            .frame(width: size.width, height: size.height)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: g)
            .onAppear { coach.setViewSize(size) }
            .onChange(of: size) { _, newSize in coach.setViewSize(newSize) }
        }
        .allowsHitTesting(false)
    }

    private func hintPill(_ g: LiveGuidance) -> some View {
        VStack(spacing: 2) {
            Text(g.headline)
                .font(.system(size: 14, weight: .semibold))
            if !g.caption.isEmpty {
                Text(g.caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
        }
        .foregroundStyle(g.isLocked ? Color.yellow : Color.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(g.headline.isEmpty ? 0 : 1)
    }
}
