import SwiftUI
import UIKit

enum DialEnd {
    case symbol(String)
    case text(String)
}

// A horizontal ruler you drag under a fixed center marker. It moves one stop at a time,
// ticks with a haptic on every stop, and snaps when you let go.
struct DialPicker: View {
    let title: String
    let count: Int
    let index: Int
    var value: String
    var caption: String = ""
    var isManual: Bool
    var isMajor: (Int) -> Bool
    var label: (Int) -> String? = { _ in nil }
    var symbol: (Int) -> String? = { _ in nil }
    // Named points (like Daylight) pull the dial in when you let go nearby.
    var magnets: [Int] = []
    var magnetReach = 0
    var leadingEnd: DialEnd?
    var trailingEnd: DialEnd?
    var spacing: CGFloat = 10
    var onSelect: (Int) -> Void

    @AppStorage("shutterHaptics") private var haptics = true
    @State private var dragStart: Int?
    @State private var position: Double?
    @State private var lastSent: Int?
    @State private var selectionFeedback = UISelectionFeedbackGenerator()
    @State private var detentFeedback = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isManual ? Color.yellow : Color.white)
                    .contentTransition(.numericText())
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }
            .frame(height: 28)

            HStack(spacing: 8) {
                endView(leadingEnd)
                ruler
                endView(trailingEnd)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(caption.isEmpty ? value : "\(value), \(caption)")
        .accessibilityAdjustableAction { direction in
            if direction == .increment {
                commit(clamp(index + 1))
            } else if direction == .decrement {
                commit(clamp(index - 1))
            }
        }
    }

    private var ruler: some View {
        GeometryReader { geo in
            let shown = position ?? Double(clamp(index))
            HStack(spacing: 0) {
                ForEach(0..<max(count, 0), id: \.self) { i in
                    tick(i).frame(width: spacing)
                }
            }
            .fixedSize()
            .offset(x: geo.size.width / 2 - spacing / 2 - CGFloat(shown) * spacing)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.18),
                    .init(color: .black, location: 0.82),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
            )
            .overlay {
                Capsule()
                    .fill(Color.yellow)
                    .frame(width: 2, height: 22)
                    .position(x: geo.size.width / 2, y: 11)
            }
            .contentShape(Rectangle())
            .gesture(drag)
            .animation(position == nil ? .easeOut(duration: 0.2) : nil, value: index)
        }
        .frame(height: 40)
    }

    private func tick(_ i: Int) -> some View {
        let major = isMajor(i)
        return VStack(spacing: 4) {
            Capsule()
                .frame(width: major ? 1.5 : 1, height: major ? 16 : 9)
                .foregroundStyle(Color.white.opacity(major ? 0.9 : 0.45))
                .frame(height: 22)
            Group {
                if let name = symbol(i) {
                    Image(systemName: name)
                        .font(.system(size: 10, weight: .semibold))
                } else if let text = label(i) {
                    Text(text)
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(Color.white.opacity(0.7))
            .fixedSize()
            .frame(height: 12)
        }
    }

    @ViewBuilder
    private func endView(_ end: DialEnd?) -> some View {
        switch end {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(width: 22)
        case .text(let text):
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(width: 22)
        case nil:
            EmptyView()
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { gesture in
                let start = dragStart ?? clamp(index)
                if dragStart == nil {
                    dragStart = start
                    lastSent = start
                    selectionFeedback.prepare()
                }
                let raw = Double(start) - Double(gesture.translation.width / spacing)
                position = rubberBand(raw)
                send(clamp(Int(raw.rounded())))
            }
            .onEnded { gesture in
                let start = dragStart ?? clamp(index)
                let raw = Double(start) - Double(gesture.translation.width / spacing)
                let predicted = Double(start) - Double(gesture.predictedEndTranslation.width / spacing)
                let target = magnet(clamp(Int((raw + (predicted - raw) * 0.4).rounded())))
                send(target)
                dragStart = nil
                lastSent = nil
                withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
                    position = nil
                }
            }
    }

    private func send(_ i: Int) {
        guard i != lastSent else { return }
        lastSent = i
        feedback(for: i)
        onSelect(i)
    }

    private func commit(_ i: Int) {
        guard i != clamp(index) else { return }
        feedback(for: i)
        onSelect(i)
    }

    private func feedback(for i: Int) {
        guard haptics else { return }
        if magnets.contains(i) {
            detentFeedback.impactOccurred()
        } else {
            selectionFeedback.selectionChanged()
        }
    }

    private func magnet(_ i: Int) -> Int {
        guard magnetReach > 0,
              let closest = magnets.min(by: { abs($0 - i) < abs($1 - i) }),
              abs(closest - i) <= magnetReach else { return i }
        return closest
    }

    private func clamp(_ i: Int) -> Int {
        min(max(i, 0), max(count - 1, 0))
    }

    private func rubberBand(_ raw: Double) -> Double {
        let last = Double(max(count - 1, 0))
        if raw < 0 { return raw * 0.3 }
        if raw > last { return last + (raw - last) * 0.3 }
        return raw
    }
}
