import SwiftUI

// What the exposure dials and chips show: the manual value, or what auto is doing, rounded to a real stop.
enum ExposureText {
    static func iso(_ camera: CameraService, _ readout: LiveReadout) -> String {
        camera.manualExposure ? CameraStops.isoText(Double(camera.iso)) : CameraStops.displayISO(readout.iso)
    }

    static func shutter(_ camera: CameraService, _ readout: LiveReadout) -> String {
        camera.manualExposure ? CameraStops.shutterText(camera.shutterSeconds) : CameraStops.displayShutter(readout.shutterSeconds)
    }
}

struct AutoBadge: View {
    var body: some View {
        Text("A")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(Color.black)
            .frame(width: 13, height: 13)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.white.opacity(0.85)))
    }
}

// Shown in the top bar while the strip is closed. Tapping it opens the strip.
struct ManualReadoutButton: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var readout: LiveReadout
    var showsValues: Bool
    var exposureBias: Double
    var action: () -> Void

    init(camera: CameraService, showsValues: Bool, exposureBias: Double, action: @escaping () -> Void) {
        self.camera = camera
        self.readout = camera.readout
        self.showsValues = showsValues
        self.exposureBias = exposureBias
        self.action = action
    }

    private var anyManual: Bool {
        camera.manualExposure || camera.manualFocus || camera.manualWhiteBalance
    }

    private var showsBias: Bool {
        !camera.manualExposure && abs(exposureBias) > 0.05
    }

    // One Text so the whole line shrinks evenly if the top bar is tight.
    private var valuesText: Text {
        var text = Text("ISO ").font(.system(size: 9, weight: .semibold))
            + Text(ExposureText.iso(camera, readout))
            + Text("  " + ExposureText.shutter(camera, readout))
        if showsBias {
            text = text + Text(String(format: "  %+.1f", exposureBias)).foregroundStyle(Color.yellow)
        }
        return text
    }

    var body: some View {
        Button(action: action) {
            if showsValues && readout.iso > 0 {
                HStack(spacing: 5) {
                    valuesText
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(camera.manualExposure ? Color.yellow : Color.white)
                    if !camera.manualExposure {
                        AutoBadge()
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 36)
                .glassEffect(.regular.interactive(), in: Capsule())
                .contentShape(Capsule())
            } else {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(anyManual || showsBias ? Color.yellow : Color.white)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Camera controls")
        .accessibilityValue(showsValues ? "ISO \(ExposureText.iso(camera, readout)), \(ExposureText.shutter(camera, readout))" : "")
    }
}

// The strip that slides up from the bottom of the preview: one dial at a time, with chips to switch.
struct ManualControlsView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var readout: LiveReadout
    var onClose: () -> Void

    @State private var tab: ManualTab = .exposure
    @State private var exposureDial: ExposureDial = .shutter
    @State private var balanceDial: BalanceDial = .temperature

    enum ManualTab: CaseIterable {
        case exposure
        case focus
        case balance
    }

    enum ExposureDial {
        case iso
        case shutter
    }

    enum BalanceDial {
        case temperature
        case tint
    }

    init(camera: CameraService, onClose: @escaping () -> Void) {
        self.camera = camera
        self.readout = camera.readout
        self.onClose = onClose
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
        VStack(spacing: 8) {
            header(active)
            dial(active)
            chips(active)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: - Header: Auto on the left, the dial switch in the middle, close on the right

    private func header(_ active: ManualTab) -> some View {
        HStack(spacing: 0) {
            autoButton(active)
                .frame(width: 64, alignment: .leading)
            Spacer(minLength: 0)
            switch active {
            case .exposure:
                dialSwitch(["ISO", "SHUTTER"], selected: exposureDial == .iso ? 0 : 1) {
                    exposureDial = $0 == 0 ? .iso : .shutter
                }
            case .focus:
                Text("FOCUS")
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(0.6)
                    .foregroundStyle(Color.white)
            case .balance:
                dialSwitch(["TEMP", "TINT"], selected: balanceDial == .temperature ? 0 : 1) {
                    balanceDial = $0 == 0 ? .temperature : .tint
                }
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close camera controls")
            .frame(width: 64, alignment: .trailing)
        }
        .frame(height: 30)
    }

    private func isManual(_ tab: ManualTab) -> Bool {
        switch tab {
        case .exposure: return camera.manualExposure
        case .focus: return camera.manualFocus
        case .balance: return camera.manualWhiteBalance
        }
    }

    private func autoButton(_ active: ManualTab) -> some View {
        let manual = isManual(active)
        return Button {
            setManual(!manual, for: active)
        } label: {
            Text("AUTO")
                .font(.system(size: 11, weight: .bold))
                .kerning(0.4)
                .foregroundStyle(manual ? Color.white.opacity(0.75) : Color.black)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(manual ? Color.clear : Color.white.opacity(0.9)))
                .overlay(Capsule().stroke(Color.white.opacity(manual ? 0.4 : 0), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Auto")
        .accessibilityValue(manual ? "Off" : "On")
    }

    private func dialSwitch(_ titles: [String], selected: Int, onPick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 14) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, title in
                Button {
                    onPick(i)
                } label: {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(0.6)
                        .foregroundStyle(i == selected ? Color.white : Color.white.opacity(0.45))
                        .frame(height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(i == selected ? .isSelected : [])
            }
        }
    }

    // Leaving auto starts from exactly what the dials were showing.
    private func setManual(_ on: Bool, for tab: ManualTab) {
        switch tab {
        case .exposure:
            camera.setManualExposure(on, iso: isoValues[isoIndex], shutter: shutterValues[shutterIndex])
        case .focus:
            camera.setManualFocus(on, lens: Double(focusIndex) / Double(CameraStops.focusSteps))
        case .balance:
            camera.setManualWhiteBalance(on,
                                         temperature: Double(CameraStops.kelvinValues[kelvinIndex]),
                                         tint: Double(CameraStops.tintValues[tintIndex]))
        }
    }

    // MARK: - Dials

    @ViewBuilder
    private func dial(_ active: ManualTab) -> some View {
        switch active {
        case .exposure:
            if exposureDial == .iso { isoDial } else { shutterDial }
        case .focus:
            focusDial
        case .balance:
            if balanceDial == .temperature { kelvinDial } else { tintDial }
        }
    }

    private var isoValues: [Double] { camera.isoStops.map(\.value) }
    private var shutterValues: [Double] { camera.shutterStops.map(\.value) }

    private var isoIndex: Int {
        CameraStops.nearestIndex(to: camera.manualExposure ? Double(camera.iso) : readout.iso, in: isoValues)
    }

    private var shutterIndex: Int {
        CameraStops.nearestIndex(to: camera.manualExposure ? camera.shutterSeconds : readout.shutterSeconds, in: shutterValues)
    }

    private var focusIndex: Int {
        let lens = camera.manualFocus ? Double(camera.lensPosition) : readout.lensPosition
        return Int((min(max(lens, 0), 1) * Double(CameraStops.focusSteps)).rounded())
    }

    private var kelvinIndex: Int {
        CameraStops.nearestKelvinIndex(camera.manualWhiteBalance ? Double(camera.temperature) : readout.temperature)
    }

    private var tintIndex: Int {
        CameraStops.nearestTintIndex(camera.manualWhiteBalance ? Double(camera.tint) : readout.tint)
    }

    private var isoDial: some View {
        let stops = camera.isoStops
        return DialPicker(
            title: "ISO",
            count: stops.count,
            index: isoIndex,
            value: "ISO " + CameraStops.isoText(isoValues.isEmpty ? 0 : isoValues[isoIndex]),
            isManual: camera.manualExposure,
            isMajor: { stops[$0].isFullStop },
            label: { stops[$0].isFullStop ? CameraStops.isoText(stops[$0].value) : nil },
            onSelect: { i in
                if camera.manualExposure {
                    camera.setISO(stops[i].value)
                } else {
                    camera.setManualExposure(true, iso: stops[i].value, shutter: shutterValues[shutterIndex])
                }
            }
        )
    }

    private var shutterDial: some View {
        let stops = camera.shutterStops
        return DialPicker(
            title: "Shutter speed",
            count: stops.count,
            index: shutterIndex,
            value: CameraStops.shutterText(shutterValues.isEmpty ? 0 : shutterValues[shutterIndex]),
            isManual: camera.manualExposure,
            isMajor: { stops[$0].isFullStop },
            label: { stops[$0].isFullStop ? CameraStops.shutterText(stops[$0].value) : nil },
            spacing: 12,
            onSelect: { i in
                if camera.manualExposure {
                    camera.setShutter(stops[i].value)
                } else {
                    camera.setManualExposure(true, iso: isoValues[isoIndex], shutter: stops[i].value)
                }
            }
        )
    }

    private var focusDial: some View {
        DialPicker(
            title: "Focus",
            count: CameraStops.focusSteps + 1,
            index: focusIndex,
            value: camera.manualFocus ? "MF" : "AF",
            caption: !camera.manualFocus && readout.isFocusing ? "Focusing" : "",
            isManual: camera.manualFocus,
            isMajor: { $0 % 10 == 0 },
            leadingEnd: .symbol("camera.macro"),
            trailingEnd: .symbol("mountain.2"),
            spacing: 6,
            onSelect: { i in
                let lens = Double(i) / Double(CameraStops.focusSteps)
                if camera.manualFocus {
                    camera.setLensPosition(Float(lens))
                } else {
                    camera.setManualFocus(true, lens: lens)
                }
            }
        )
    }

    private var kelvinDial: some View {
        let values = CameraStops.kelvinValues
        let kelvin = values[kelvinIndex]
        return DialPicker(
            title: "White balance temperature",
            count: values.count,
            index: kelvinIndex,
            value: CameraStops.kelvinText(kelvin),
            caption: CameraStops.preset(at: kelvin)?.name ?? "",
            isManual: camera.manualWhiteBalance,
            isMajor: { values[$0] % 500 == 0 || CameraStops.preset(at: values[$0]) != nil },
            label: { values[$0] % 1000 == 0 ? "\(values[$0] / 1000)K" : nil },
            symbol: { CameraStops.preset(at: values[$0])?.symbol },
            magnets: CameraStops.presets.map { CameraStops.nearestKelvinIndex(Double($0.kelvin)) },
            magnetReach: 2,
            onSelect: { i in
                if camera.manualWhiteBalance {
                    camera.setWhiteBalance(temperature: Float(values[i]), tint: camera.tint)
                } else {
                    camera.setManualWhiteBalance(true,
                                                 temperature: Double(values[i]),
                                                 tint: Double(CameraStops.tintValues[tintIndex]))
                }
            }
        )
    }

    private var tintDial: some View {
        let values = CameraStops.tintValues
        let zero = CameraStops.nearestTintIndex(0)
        return DialPicker(
            title: "White balance tint",
            count: values.count,
            index: tintIndex,
            value: CameraStops.tintText(values[tintIndex]),
            isManual: camera.manualWhiteBalance,
            isMajor: { values[$0] % 50 == 0 },
            label: { values[$0] == 0 ? "0" : nil },
            magnets: [zero],
            magnetReach: 2,
            leadingEnd: .text("G"),
            trailingEnd: .text("M"),
            onSelect: { i in
                if camera.manualWhiteBalance {
                    camera.setWhiteBalance(temperature: camera.temperature, tint: Float(values[i]))
                } else {
                    camera.setManualWhiteBalance(true,
                                                 temperature: Double(CameraStops.kelvinValues[kelvinIndex]),
                                                 tint: Double(values[i]))
                }
            }
        )
    }

    // MARK: - Chips

    private func chips(_ active: ManualTab) -> some View {
        HStack(spacing: 6) {
            ForEach(tabs, id: \.self) { option in
                chip(option, selected: option == active)
            }
        }
    }

    private func chip(_ option: ManualTab, selected: Bool) -> some View {
        let manual = isManual(option)
        return Button {
            tab = option
        } label: {
            HStack(spacing: 5) {
                chipText(option)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !manual {
                    AutoBadge()
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(manual ? Color.yellow : Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(Capsule().fill(Color.white.opacity(selected ? 0.18 : 0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func chipText(_ option: ManualTab) -> some View {
        switch option {
        case .exposure:
            Text("ISO \(ExposureText.iso(camera, readout))  \(ExposureText.shutter(camera, readout))")
        case .focus:
            Text("Focus")
        case .balance:
            Text(camera.manualWhiteBalance ? CameraStops.kelvinText(CameraStops.kelvinValues[kelvinIndex]) : "WB")
        }
    }
}
