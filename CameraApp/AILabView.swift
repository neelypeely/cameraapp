import SwiftUI
import PhotosUI

struct AILabView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AICoach.providerKey) private var providerRaw = AICoach.defaultProvider.rawValue
    @AppStorage("aiLabStep") private var labStep = ""
    @AppStorage(AICoach.instructionsKey) private var instructions = AICoach.defaultInstructions
    @AppStorage("aiSendFacts") private var sendFacts = true
    @AppStorage("aiShowOverlay") private var showOverlay = true

    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var prepared: CGImage?
    @State private var facts: SceneFacts?
    @State private var analyzing = false
    @State private var loadError: String?
    @State private var results: [Contestant: LabResult] = [:]
    @State private var running: Set<Contestant> = []
    @State private var crashNote: String?
    @State private var quotaRefresh = 0

    @AppStorage(ScanTuning.useAIKey) private var scanUseAI = true
    @AppStorage(ScanTuning.invertMotionKey) private var scanInvert = false
    @AppStorage(ScanTuning.debugKey) private var scanDebug = false
    @AppStorage(ScanTuning.motionAmountKey) private var scanMotionAmount = ScanTuning.defaultMotionAmount
    @AppStorage(ScanTuning.followSpeedKey) private var scanFollowSpeed = ScanTuning.defaultFollowSpeed
    @AppStorage(ScanTuning.timeLimitKey) private var scanTimeLimit = ScanTuning.defaultTimeLimit
    @State private var scanPlan: ScenePlan?
    @State private var scanResult: ScenePickResult?
    @State private var scanError: String?
    @State private var scanRunning = false

    private var provider: Binding<AIProvider> {
        Binding(
            get: { AIProvider(rawValue: providerRaw) ?? AICoach.defaultProvider },
            set: { providerRaw = $0.rawValue }
        )
    }

    private var currentProvider: AIProvider {
        AIProvider(rawValue: providerRaw) ?? AICoach.defaultProvider
    }

    private var canRun: Bool {
        prepared != nil && facts != nil && running.isEmpty
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(white: 0.14), Color(white: 0.07)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AI Lab")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Color.white)
                        Text("Pick a photo. Rules, the on-device model and the cloud model each suggest one move.")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    .padding(.top, 64)

                    if let crashNote {
                        Text(crashNote)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }

                    photoArea
                    factsSection
                    optionsSection
                    instructionsEditor
                    runButtons
                    resultsSection
                    scanSection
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
        .onAppear {
            if !labStep.isEmpty {
                crashNote = "The app closed unexpectedly last time while waiting on the \(labStep)."
                labStep = ""
            }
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
                        .aspectRatio(contentMode: .fit)
                        .overlay {
                            if showOverlay, let facts {
                                FactsOverlay(facts: facts)
                            }
                        }
                        .overlay {
                            if let scanPlan {
                                ScanPlanOverlay(plan: scanPlan, pick: scanResult?.crop)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 360)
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

    @ViewBuilder
    private var factsSection: some View {
        if analyzing {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Measuring the photo…")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let loadError {
            Text(loadError)
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let facts {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("What Vision measured")
                factRow("Subject", subjectText(facts))
                factRow("Faces", "\(facts.faceBoxes.count)")
                factRow("Horizon", horizonText(facts))
                factRow("Brightness", "\(SceneFacts.fmt(facts.brightness))  ·  black \(SceneFacts.percent(facts.shadowClipping))  ·  white \(SceneFacts.percent(facts.highlightClipping))")
                if let score = facts.qualityScore {
                    factRow("Quality score", "\(SceneFacts.fmt(score)) (−1 to 1)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Model")
            Picker("Model", selection: provider) {
                ForEach(AIProvider.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)

            CloudQuotaRow(refreshID: quotaRefresh)
                .padding(.vertical, 2)

            Toggle("Give models Vision's measurements", isOn: $sendFacts)
                .font(.system(size: 15))
                .tint(Color.yellow)
            Toggle("Show boxes and horizon on photo", isOn: $showOverlay)
                .font(.system(size: 15))
                .tint(Color.yellow)
        }
        .foregroundStyle(Color.white)
    }

    private var instructionsEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionLabel("Instructions")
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
                .frame(height: 180)
                .padding(10)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var runButtons: some View {
        HStack(spacing: 12) {
            actionButton(title: "Run \(currentProvider.title)", filled: true) {
                run([.rules, Contestant(currentProvider)])
            }
            actionButton(title: "Compare all", filled: false) {
                run(Contestant.allCases)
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
            ForEach(Contestant.allCases) { option in
                if results[option] != nil || running.contains(option) {
                    ResultCard(contestant: option,
                               result: results[option],
                               isRunning: running.contains(option))
                }
            }
        }
    }

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Scan tuning")

            VStack(alignment: .leading, spacing: 12) {
                Toggle("Use AI to pick (off = Vision only)", isOn: $scanUseAI)
                Toggle("Invert motion", isOn: $scanInvert)
                Toggle("Show debug numbers on camera", isOn: $scanDebug)
            }
            .font(.system(size: 15))
            .tint(Color.yellow)

            VStack(alignment: .leading, spacing: 12) {
                tuningSlider("Motion amount", value: $scanMotionAmount, range: 0.5...2,
                             text: String(format: "%.2f×", scanMotionAmount))
                tuningSlider("Follow speed", value: $scanFollowSpeed, range: 0.1...1,
                             text: String(format: "%.2f", scanFollowSpeed))
                tuningSlider("AI time limit", value: $scanTimeLimit, range: 2...10,
                             text: String(format: "%.0f s", scanTimeLimit))
            }

            Text("If the yellow frame moves the wrong way when you turn the phone, switch on Invert motion. If it moves the right way but too far or not far enough, change Motion amount. A lower follow speed is smoother but lags more.")
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.55))

            Button("Reset tuning") {
                scanUseAI = true
                scanInvert = false
                scanDebug = false
                scanMotionAmount = ScanTuning.defaultMotionAmount
                scanFollowSpeed = ScanTuning.defaultFollowSpeed
                scanTimeLimit = ScanTuning.defaultTimeLimit
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.yellow)

            let canScan = prepared != nil && !scanRunning
            Button {
                runScanTest()
            } label: {
                Text("Test Scan pick on this photo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.yellow)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canScan)
            .opacity(canScan ? 1 : 0.4)

            scanResultCard
        }
        .foregroundStyle(Color.white)
    }

    @ViewBuilder
    private var scanResultCard: some View {
        if scanRunning {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Scanning the photo…")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let scanResult {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(scanResult.source.rawValue) picked #\(scanResult.crop.candidateIndex + 1): \(scanResult.label)")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.yellow)
                Text("\(scanResult.crop.style.label.capitalized) · \(scanResult.crop.size.label) · \(String(format: "%.1fs", scanResult.seconds))")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                Text(scanResult.reason)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.8))
                if let note = scanResult.note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let scanError {
            Text(scanError)
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func tuningSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(text)
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            Slider(value: value, in: range)
                .tint(Color.yellow)
        }
        .font(.system(size: 15))
    }

    private func runScanTest() {
        guard let prepared, !scanRunning else { return }
        scanRunning = true
        scanPlan = nil
        scanResult = nil
        scanError = nil
        let useAI = scanUseAI
        let timeLimit = scanTimeLimit
        labStep = "scan pick"
        Task {
            let plan = await Task.detached(priority: .userInitiated) {
                ScenePlanner.plan(prepared)
            }.value
            scanPlan = plan
            let result = await AICoach.pickScene(plan: plan, image: prepared, timeout: timeLimit, useAI: useAI)
            scanResult = result
            if result == nil {
                scanError = "No clear subject found in this photo."
            }
            scanRunning = false
            labStep = ""
            quotaRefresh += 1
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.6))
    }

    private func factRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(Color.white.opacity(0.6))
                .frame(width: 104, alignment: .leading)
            Text(value)
                .foregroundStyle(Color.white.opacity(0.9))
                .monospacedDigit()
        }
        .font(.system(size: 14))
    }

    private func subjectText(_ facts: SceneFacts) -> String {
        guard let box = facts.mainSubject else { return "none found" }
        return "x \(SceneFacts.fmt(Double(box.midX))), y \(SceneFacts.fmt(Double(box.midY))), \(SceneFacts.percent(Double(box.width * box.height))) of frame"
    }

    private func horizonText(_ facts: SceneFacts) -> String {
        guard let tilt = facts.horizonDegrees else { return "none found" }
        if abs(tilt) < 0.5 { return "level" }
        return String(format: "%.1f° ", abs(tilt)) + (tilt > 0 ? "rising right" : "rising left")
    }

    private func loadPicked(_ item: PhotosPickerItem?) {
        guard let item else { return }
        results = [:]
        facts = nil
        prepared = nil
        loadError = nil
        scanPlan = nil
        scanResult = nil
        scanError = nil
        analyzing = true
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let loaded = UIImage(data: data),
                  let cgImage = AICoach.prepare(loaded) else {
                analyzing = false
                loadError = "Couldn't read that photo. Try another one."
                return
            }
            image = AICoach.prepare(loaded, maxSide: 2048).map { UIImage(cgImage: $0) } ?? loaded
            let measured = await Task.detached(priority: .userInitiated) {
                SceneAnalyzer.analyze(cgImage)
            }.value
            prepared = cgImage
            facts = measured
            analyzing = false
        }
    }

    private func run(_ contestants: [Contestant]) {
        guard let prepared, let facts, running.isEmpty else { return }
        results = [:]
        let text = instructions
        let factsForModel: SceneFacts? = sendFacts ? facts : nil
        Task {
            for contestant in contestants {
                running.insert(contestant)
                let result: LabResult
                if let provider = contestant.provider {
                    labStep = contestant.title
                    result = await AICoach.run(image: prepared,
                                               facts: factsForModel,
                                               provider: provider,
                                               instructions: text)
                } else {
                    let start = Date()
                    let answer = CompositionRules.advise(facts)
                    result = LabResult(answer: answer, error: nil, seconds: Date().timeIntervalSince(start))
                }
                results[contestant] = result
                running.remove(contestant)
                if contestant.provider != nil {
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            labStep = ""
            quotaRefresh += 1
        }
    }
}

struct CloudQuotaRow: View {
    var refreshID = 0

    @State private var state: CloudQuotaState = .unavailable
    @State private var canRaise = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: state.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(state.color)
            Text(state.label)
                .font(.system(size: 14))
                .foregroundStyle(Color.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if canRaise && state != .ok {
                Button("Get more") {
                    AICoach.showCloudLimitOptions()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.yellow)
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: refreshID) { _, _ in refresh() }
    }

    private func refresh() {
        state = AICoach.cloudQuota()
        canRaise = AICoach.canRaiseCloudLimit
    }
}

private struct FactsOverlay: View {
    let facts: SceneFacts

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .topLeading) {
                Path { path in
                    for i in 1...2 {
                        let x = w * CGFloat(i) / 3
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: h))
                        let y = h * CGFloat(i) / 3
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: w, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.3), lineWidth: 0.5)

                ForEach(Array(facts.otherSubjects.enumerated()), id: \.offset) { _, box in
                    boxShape(box, in: geo.size)
                        .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }

                if let main = facts.mainSubject {
                    boxShape(main, in: geo.size)
                        .stroke(Color.yellow, lineWidth: 2)
                }

                ForEach(Array(facts.faceBoxes.enumerated()), id: \.offset) { _, box in
                    boxShape(box, in: geo.size)
                        .stroke(Color.white, lineWidth: 1.5)
                }

                if let tilt = facts.horizonDegrees {
                    Capsule()
                        .fill(Color.cyan)
                        .frame(width: w * 0.8, height: 2)
                        .rotationEffect(.degrees(-tilt))
                        .position(x: w / 2, y: h / 2)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func boxShape(_ box: CGRect, in size: CGSize) -> Path {
        Path(roundedRect: CGRect(x: box.minX * size.width,
                                 y: box.minY * size.height,
                                 width: box.width * size.width,
                                 height: box.height * size.height),
             cornerRadius: 6)
    }
}

private struct ScanPlanOverlay: View {
    let plan: ScenePlan
    let pick: CropChoice?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                ForEach(Array(plan.candidates.enumerated()), id: \.offset) { index, candidate in
                    let rect = scaled(candidate.box, in: size)
                    Path(roundedRect: rect, cornerRadius: 4)
                        .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 4)
                        .background(Color.white)
                        .position(x: rect.minX + 8, y: rect.minY + 8)
                }

                if let pick {
                    Path(roundedRect: scaled(pick.rect, in: size), cornerRadius: 8)
                        .stroke(Color.yellow, lineWidth: 3)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func scaled(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width,
               y: box.minY * size.height,
               width: box.width * size.width,
               height: box.height * size.height)
    }
}

private struct ResultCard: View {
    let contestant: Contestant
    let result: LabResult?
    let isRunning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(contestant.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.6))
                Spacer()
                if isRunning {
                    ProgressView().tint(.white)
                } else if let result, result.answer != nil || result.error != nil {
                    Text(timeText(result.seconds))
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

            if let answer = result?.answer {
                Text("\(answer.move.label) · \(answer.amount.label)")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.yellow)

                Text("\(answer.problem.label) · \(answer.technique.label)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))

                Text(answer.reason)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.8))

                Text("Saw: \(answer.observation) (\(answer.subject))")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func timeText(_ seconds: Double) -> String {
        seconds < 0.1 ? "instant" : String(format: "%.1fs", seconds)
    }
}
