import SwiftUI
import PhotosUI

struct AILabView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("aiProvider") private var providerRaw = AIProvider.onDevice.rawValue
    @AppStorage("aiInstructions") private var instructions = AICoach.defaultInstructions

    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var results: [AIProvider: LabResult] = [:]
    @State private var running: Set<AIProvider> = []

    private var provider: Binding<AIProvider> {
        Binding(
            get: { AIProvider(rawValue: providerRaw) ?? .onDevice },
            set: { providerRaw = $0.rawValue }
        )
    }

    private var currentProvider: AIProvider {
        AIProvider(rawValue: providerRaw) ?? .onDevice
    }

    private var canRun: Bool {
        image != nil && running.isEmpty
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(white: 0.12), Color(white: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("AI Lab")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.top, 64)

                    photoArea
                    providerPicker
                    instructionsEditor
                    runButtons
                    resultsSection
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)

            closeButton
        }
        .preferredColorScheme(.dark)
        .onChange(of: pickerItem) { _, item in
            loadPicked(item)
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(16)
    }

    private var photoArea: some View {
        PhotosPicker(selection: $pickerItem, matching: .images) {
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 320)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 28, weight: .medium))
                        Text("Choose a photo")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: 180)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var providerPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Model")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))

            Picker("Model", selection: provider) {
                ForEach(AIProvider.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var instructionsEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Instructions")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.6))
                Spacer()
                if instructions != AICoach.defaultInstructions {
                    Button("Reset") {
                        instructions = AICoach.defaultInstructions
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.yellow)
                }
            }

            TextEditor(text: $instructions)
                .scrollContentBackground(.hidden)
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.9))
                .frame(height: 150)
                .padding(10)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var runButtons: some View {
        HStack(spacing: 12) {
            actionButton(title: "Run \(currentProvider.title)", filled: true) {
                run([currentProvider])
            }
            actionButton(title: "Compare both", filled: false) {
                run(AIProvider.allCases)
            }
        }
    }

    private func actionButton(title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(filled ? Color.yellow : Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .glassEffect(.regular.interactive(), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canRun)
        .opacity(canRun ? 1 : 0.4)
    }

    private var resultsSection: some View {
        VStack(spacing: 12) {
            ForEach(AIProvider.allCases) { option in
                if results[option] != nil || running.contains(option) {
                    ResultCard(provider: option,
                               result: results[option],
                               isRunning: running.contains(option))
                }
            }
        }
    }

    private func loadPicked(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let loaded = UIImage(data: data) {
                image = loaded
                results = [:]
            }
        }
    }

    private func run(_ providers: [AIProvider]) {
        guard let image, running.isEmpty else { return }
        results = [:]
        let text = instructions
        Task {
            for option in providers {
                running.insert(option)
                let result = await AICoach.run(image: image, provider: option, instructions: text)
                results[option] = result
                running.remove(option)
            }
        }
    }
}

private struct ResultCard: View {
    let provider: AIProvider
    let result: LabResult?
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(provider.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.6))
                Spacer()
                if isRunning {
                    ProgressView().tint(.white)
                } else if let result, result.seconds > 0 {
                    Text(String(format: "%.1fs", result.seconds))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }

            if let error = result?.error {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.8))
            }

            if let advice = result?.advice {
                Text("\(advice.move.label) · \(advice.amount.label)")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.yellow)

                Text("\(advice.technique) · \(advice.subject)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))

                Text(advice.reason)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
