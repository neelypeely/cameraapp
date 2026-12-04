import SwiftUI

struct SettingsView: View {
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("showLevel") private var showLevel = true
    @AppStorage("shutterHaptics") private var haptics = true
    @AppStorage("exposureBias") private var exposureBias = 0.0
    @Environment(\.dismiss) private var dismiss

    private var exposureLabel: String {
        String(format: "%+.1f EV", exposureBias)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Guides") {
                    Toggle("Grid", isOn: $showGrid)
                    Toggle("Level", isOn: $showLevel)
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
