import SwiftUI

struct SettingsView: View {
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("showLevel") private var showLevel = true
    @AppStorage("shutterHaptics") private var haptics = true
    @AppStorage("exposureBias") private var exposureBias = 0.0
    @AppStorage("liveGuidance") private var liveGuidance = true
    @AppStorage(ScanCoach.hapticsKey) private var guidanceHaptics = true
    @AppStorage(AICoach.providerKey) private var aiProvider = AICoach.defaultProvider.rawValue
    @AppStorage("tallPreview") private var tallPreview = true
    @Environment(\.dismiss) private var dismiss

    private let onOpenLab: () -> Void

    init(onOpenLab: @escaping () -> Void = {}) {
        self.onOpenLab = onOpenLab
    }

    private var exposureLabel: String {
        String(format: "%+.1f EV", exposureBias)
    }

    private var aiCaption: String {
        if aiProvider == AIProvider.cloud.rawValue {
            return "Photos are sent to Apple's Private Cloud Compute for stronger answers."
        }
        return "Everything stays on your iPhone."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Scan guidance", isOn: $liveGuidance)
                    Toggle("Guidance haptics", isOn: $guidanceHaptics)
                        .disabled(!liveGuidance)
                } header: {
                    Text("Coach")
                } footer: {
                    Text("Tap Scan (bottom right) and hold still for the countdown. The app picks the best subject and shows a yellow frame. Move your phone until the dot in the middle of the screen lines up with the + in the yellow frame and the level line turns yellow; the app taps when you hit the spot. The frame clears after you take a photo.")
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section("Guides") {
                    Toggle("Grid", isOn: $showGrid)
                    Toggle("Level", isOn: $showLevel)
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

                Section("Capture") {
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
                }
                .listRowBackground(Color.white.opacity(0.08))

                Section {
                    Picker("AI model", selection: $aiProvider) {
                        ForEach(AIProvider.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    CloudQuotaRow()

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
                    Text(aiCaption)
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
