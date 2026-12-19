import SwiftUI

struct SettingsView: View {
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("showLevel") private var showLevel = true
    @AppStorage("showReadout") private var showReadout = true
    @AppStorage("shutterHaptics") private var haptics = true
    @AppStorage("exposureBias") private var exposureBias = 0.0
    @AppStorage("liveGuidance") private var scanGuidance = true
    @AppStorage(ScanCoach.hapticsKey) private var guidanceHaptics = true
    @AppStorage("tallPreview") private var tallPreview = true
    @Environment(\.dismiss) private var dismiss

    private let onOpenLab: () -> Void

    init(onOpenLab: @escaping () -> Void = {}) {
        self.onOpenLab = onOpenLab
    }

    private var exposureLabel: String {
        String(format: "%+.1f EV", exposureBias)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Scan guidance", isOn: $scanGuidance)
                    Toggle("Guidance haptics", isOn: $guidanceHaptics)
                        .disabled(!scanGuidance)
                } header: {
                    Text("Scan guidance")
                } footer: {
                    Text("Tap Scan to choose a subject, then move your phone until the center mark lines up with the yellow frame. The horizon guide helps you level the shot, and the app taps when you reach the target.")
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section("Guides") {
                    Toggle("Grid", isOn: $showGrid)
                    Toggle("Level", isOn: $showLevel)
                    Toggle("Live readout", isOn: $showReadout)
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section {
                    Toggle("Taller preview", isOn: $tallPreview)
                } header: {
                    Text("Camera view")
                } footer: {
                    Text(tallPreview
                         ? "Fills more of the screen. The preview trims the sides slightly, so photos capture a bit more than you see."
                         : "Shows exactly what the photo will capture.")
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section {
                    Toggle("Haptics", isOn: $haptics)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Exposure")
                            Spacer()
                            Text(exposureLabel)
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.6))
                        }
                        Slider(value: $exposureBias, in: -2...2, step: 0.1)
                            .tint(Color.yellow)
                    }
                    .padding(.vertical, 4)

                    if abs(exposureBias) > 0.05 {
                        Button("Reset exposure") {
                            exposureBias = 0
                        }
                    }
                } header: {
                    Text("Capture")
                } footer: {
                    Text("The exposure slider only applies in Auto. In Manual, use the ISO and shutter speed controls on the camera screen.")
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section {
                    Button {
                        onOpenLab()
                    } label: {
                        HStack {
                            Label("Open AI Lab", systemImage: "sparkles")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.4))
                        }
                    }
                    .foregroundStyle(Color.white)
                } header: {
                    Text("AI")
                } footer: {
                    Text("Everything stays on your iPhone.")
                }
                .listRowBackground(Color.white.opacity(0.08))
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
