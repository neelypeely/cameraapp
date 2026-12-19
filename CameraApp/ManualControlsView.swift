import SwiftUI

enum ShutterFormat {
    static func text(_ seconds: Double) -> String {
        guard seconds > 0 else { return "--" }
        if seconds >= 0.95 {
            return String(format: "%.0fs", seconds)
        }
        if seconds >= 0.4 {
            return String(format: "%.1fs", seconds)
        }
        return "1/\(Int((1 / seconds).rounded()))"
    }
}

final class LiveReadout: ObservableObject {
    @Published var iso = 0
    @Published var shutterSeconds = 0.0
    @Published var isFocusing = false
}

struct ReadoutPill: View {
    @ObservedObject var readout: LiveReadout

    var body: some View {
        HStack(spacing: 6) {
            Text("ISO \(readout.iso)")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(ShutterFormat.text(readout.shutterSeconds))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassEffect(.regular, in: Capsule())
        .opacity(readout.iso > 0 ? 1 : 0)
    }
}

private struct FocusStatus: View {
    @ObservedObject var readout: LiveReadout

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(readout.isFocusing ? Color.white.opacity(0.4) : Color.green)
                .frame(width: 8, height: 8)
            Text(readout.isFocusing ? "Focusing" : "Focus settled")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 30)
    }
}

struct ManualControlsView: View {
    @ObservedObject var camera: CameraService
    @State private var tab: ManualTab = .exposure

    enum ManualTab: CaseIterable {
        case exposure
        case focus
        case balance

        var title: String {
            switch self {
            case .exposure: return "Exposure"
            case .focus: return "Focus"
            case .balance: return "WB"
            }
        }
    }

    private var tabs: [ManualTab] {
        ManualTab.allCases.filter { option in
            switch option {
            case .exposure: return true
            case .focus: return camera.focusSupported
            case .balance: return camera.whiteBalanceSupported
            }
        }
    }

    var body: some View {
        let active = tabs.contains(tab) ? tab : ManualTab.exposure
        VStack(spacing: 12) {
            tabRow(active)
            switch active {
            case .exposure: exposureContent
            case .focus: focusContent
            case .balance: balanceContent
            }
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tabRow(_ active: ManualTab) -> some View {
        HStack(spacing: 4) {
            ForEach(tabs, id: \.self) { option in
                let selected = option == active
                Button {
                    tab = option
                } label: {
                    Text(option.title)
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
    }

    private func modeToggle(isManual: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 4) {
            ForEach([false, true], id: \.self) { value in
                let selected = isManual == value
                Button {
                    onChange(value)
                } label: {
                    Text(value ? "Manual" : "Auto")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Color.yellow : Color.white.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(Capsule().fill(selected ? Color.white.opacity(0.2) : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func sliderRow<Content: View>(_ title: String,
                                          value: String,
                                          @ViewBuilder slider: () -> Content) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .foregroundStyle(Color.white.opacity(0.6))
                Spacer()
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
            }
            .font(.system(size: 13, weight: .semibold))

            slider()
                .tint(Color.yellow)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.6))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
    }

    private var exposureContent: some View {
        VStack(spacing: 10) {
            modeToggle(isManual: camera.manualExposure) { camera.setManualExposure($0) }

            if camera.manualExposure {
                sliderRow("ISO", value: "\(Int(camera.iso.rounded()))") {
                    Slider(
                        value: Binding(
                            get: { Double(camera.iso) },
                            set: { camera.setISO(Float($0)) }
                        ),
                        in: Double(camera.isoMin)...Double(camera.isoMax)
                    )
                }

                sliderRow("Shutter speed", value: ShutterFormat.text(camera.shutterSeconds)) {
                    Slider(
                        value: Binding(
                            get: { camera.shutterPosition },
                            set: { camera.setShutterPosition($0) }
                        ),
                        in: 0...1
                    )
                }
            } else {
                caption("The camera picks ISO and shutter speed.")
            }
        }
    }

    private var focusContent: some View {
        VStack(spacing: 10) {
            modeToggle(isManual: camera.manualFocus) { camera.setManualFocus($0) }

            if camera.manualFocus {
                HStack(spacing: 10) {
                    Text("Near")
                    Slider(
                        value: Binding(
                            get: { Double(camera.lensPosition) },
                            set: { camera.setLensPosition(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(Color.yellow)
                    Text("Far")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))
            } else {
                FocusStatus(readout: camera.readout)
            }
        }
    }

    private var balanceContent: some View {
        VStack(spacing: 10) {
            modeToggle(isManual: camera.manualWhiteBalance) { camera.setManualWhiteBalance($0) }

            if camera.manualWhiteBalance {
                sliderRow("Temperature", value: "\(Int(camera.temperature.rounded()))K") {
                    Slider(
                        value: Binding(
                            get: { Double(camera.temperature) },
                            set: { camera.setWhiteBalance(temperature: Float($0), tint: camera.tint) }
                        ),
                        in: 2000...10000
                    )
                }

                sliderRow("Tint", value: "\(Int(camera.tint.rounded()))") {
                    Slider(
                        value: Binding(
                            get: { Double(camera.tint) },
                            set: { camera.setWhiteBalance(temperature: camera.temperature, tint: Float($0)) }
                        ),
                        in: -150...150
                    )
                }
            } else {
                caption("The camera balances colors automatically.")
            }
        }
    }
}
