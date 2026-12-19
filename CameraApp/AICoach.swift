import SwiftUI
import FoundationModels
import UIKit

enum AIProvider: String, CaseIterable, Identifiable {
    case onDevice
    case cloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onDevice: return "On-device"
        case .cloud: return "Apple cloud"
        }
    }
}

enum Contestant: String, CaseIterable, Identifiable {
    case rules
    case cloud
    case onDevice

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rules: return "Rules (no AI)"
        case .onDevice: return "On-device model"
        case .cloud: return "Apple cloud model"
        }
    }

    init(_ provider: AIProvider) {
        switch provider {
        case .onDevice: self = .onDevice
        case .cloud: self = .cloud
        }
    }

    var provider: AIProvider? {
        switch self {
        case .rules: return nil
        case .onDevice: return .onDevice
        case .cloud: return .cloud
        }
    }
}

@Generable
enum CoachMove {
    case panLeft
    case panRight
    case tiltUp
    case tiltDown
    case rotateClockwise
    case rotateCounterclockwise
    case stepCloser
    case stepBack
    case holdStill

    var label: String {
        switch self {
        case .panLeft: return "Pan left"
        case .panRight: return "Pan right"
        case .tiltUp: return "Tilt up"
        case .tiltDown: return "Tilt down"
        case .rotateClockwise: return "Rotate clockwise"
        case .rotateCounterclockwise: return "Rotate counterclockwise"
        case .stepCloser: return "Step closer"
        case .stepBack: return "Step back"
        case .holdStill: return "Hold still"
        }
    }
}

@Generable
enum CoachAmount {
    case small
    case medium
    case large

    var label: String {
        switch self {
        case .small: return "small"
        case .medium: return "medium"
        case .large: return "large"
        }
    }
}

@Generable
enum CoachProblem {
    case noProblem
    case subjectPlacement
    case crookedHorizon
    case tooMuchEmptySpace
    case subjectCutOff
    case noHeadroom
    case edgeClutter
    case tooDark
    case tooBright
    case noClearSubject

    var label: String {
        switch self {
        case .noProblem: return "No problem"
        case .subjectPlacement: return "Subject placement"
        case .crookedHorizon: return "Crooked horizon"
        case .tooMuchEmptySpace: return "Too much empty space"
        case .subjectCutOff: return "Subject cut off"
        case .noHeadroom: return "No headroom"
        case .edgeClutter: return "Clutter at the edge"
        case .tooDark: return "Too dark"
        case .tooBright: return "Too bright"
        case .noClearSubject: return "No clear subject"
        }
    }
}

@Generable
enum CoachTechnique {
    case ruleOfThirds
    case centeredSymmetry
    case leadingLines
    case negativeSpace
    case headroom
    case naturalFrame
    case fillTheFrame
    case levelHorizon

    var label: String {
        switch self {
        case .ruleOfThirds: return "Rule of thirds"
        case .centeredSymmetry: return "Centered symmetry"
        case .leadingLines: return "Leading lines"
        case .negativeSpace: return "Negative space"
        case .headroom: return "Headroom"
        case .naturalFrame: return "Natural frame"
        case .fillTheFrame: return "Fill the frame"
        case .levelHorizon: return "Level horizon"
        }
    }
}

@Generable
struct CompositionAdvice {
    @Guide(description: "What you see in the photo, in under 15 words")
    var observation: String

    @Guide(description: "A short label for the main subject, such as person, dog, building, or sunset")
    var subject: String

    var problem: CoachProblem

    var technique: CoachTechnique

    var move: CoachMove

    var amount: CoachAmount

    @Guide(description: "One short, friendly sentence explaining why this move helps")
    var reason: String
}

struct CoachAnswer {
    var observation: String
    var subject: String
    var problem: CoachProblem
    var technique: CoachTechnique
    var move: CoachMove
    var amount: CoachAmount
    var reason: String

    init(observation: String,
         subject: String,
         problem: CoachProblem,
         technique: CoachTechnique,
         move: CoachMove,
         amount: CoachAmount,
         reason: String) {
        self.observation = observation
        self.subject = subject
        self.problem = problem
        self.technique = technique
        self.move = move
        self.amount = amount
        self.reason = reason
    }

    init(_ advice: CompositionAdvice) {
        self.init(observation: advice.observation,
                  subject: advice.subject,
                  problem: advice.problem,
                  technique: advice.technique,
                  move: advice.move,
                  amount: advice.amount,
                  reason: advice.reason)
    }
}

@Generable
enum CandidateNumber {
    case one
    case two
    case three
    case four
    case five

    var index: Int {
        switch self {
        case .one: return 0
        case .two: return 1
        case .three: return 2
        case .four: return 3
        case .five: return 4
        }
    }
}

@Generable
enum FramingChoice {
    case leftThird
    case centered
    case rightThird

    var style: CropStyle {
        switch self {
        case .leftThird: return .leftThird
        case .centered: return .centered
        case .rightThird: return .rightThird
        }
    }
}

@Generable
enum SizeChoice {
    case tight
    case medium
    case wide

    var size: CropSize {
        switch self {
        case .tight: return .tight
        case .medium: return .medium
        case .wide: return .wide
        }
    }
}

@Generable
struct ScenePick {
    var subject: CandidateNumber

    var framing: FramingChoice

    var size: SizeChoice

    @Guide(description: "One short, friendly sentence on why this subject and framing look good")
    var reason: String
}

enum PickSource: String {
    case cloud = "Apple cloud"
    case onDevice = "On-device"
    case vision = "Vision"
}

struct ScenePickResult {
    var crop: CropChoice
    var label: String
    var source: PickSource
    var reason: String
    var seconds: Double
    var note: String?
}

private enum Timed<T> {
    case finished(T?)
    case timedOut
}

private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

struct LabResult {
    var answer: CoachAnswer?
    var error: String?
    var seconds: Double
    var session: LanguageModelSession?
}

enum CloudQuotaState {
    case unavailable
    case ok
    case approaching
    case reached

    var label: String {
        switch self {
        case .unavailable: return "Cloud model not available"
        case .ok: return "Plenty of cloud requests left today"
        case .approaching: return "Getting close to today's cloud limit"
        case .reached: return "Today's cloud limit is used up. It resets around midnight."
        }
    }

    var symbol: String {
        switch self {
        case .unavailable: return "icloud.slash"
        case .ok: return "checkmark.icloud"
        case .approaching: return "exclamationmark.icloud"
        case .reached: return "xmark.icloud"
        }
    }

    var color: Color {
        switch self {
        case .unavailable: return Color.white.opacity(0.5)
        case .ok: return Color.green
        case .approaching: return Color.orange
        case .reached: return Color.red
        }
    }
}

enum AICoach {
    static let instructionsKey = "aiInstructionsV2"
    static let providerKey = "aiModel"
    static let defaultProvider = AIProvider.cloud

    // Apple's cloud model must only be created and read on the main thread.
    @MainActor static let cloudModel = PrivateCloudComputeLanguageModel()

    @MainActor static func warmUp() {
        _ = cloudModel
    }

    static let defaultInstructions = """
    You are a friendly, expert photography coach. You are shown one photo. Give exactly one change that would most improve its framing.

    Work in order: describe what you see, name the main problem, pick the composition idea that fits, then choose the move.

    Moves describe what the photographer does with the phone:
    - panLeft or panRight: turn the phone left or right. Turning left makes everything in the frame slide to the right.
    - tiltUp or tiltDown: point the phone up or down. Tilting up makes everything in the frame slide down.
    - rotateClockwise or rotateCounterclockwise: turn the phone like a steering wheel to level a crooked horizon.
    - stepCloser or stepBack: walk toward or away from the subject.
    - holdStill: the framing already works.

    If the photo already works, choose holdStill and problem noProblem. Do not invent problems. \
    If measurements are provided, trust them over your own guess about positions and angles. \
    Keep the reason to one short sentence.
    """

    @MainActor static func unavailableReason(for provider: AIProvider) -> String? {
        switch provider {
        case .onDevice:
            if case .available = SystemLanguageModel.default.availability { return nil }
            return "The on-device model isn't available. Check that Apple Intelligence is turned on in Settings."
        case .cloud:
            if cloudModel.quotaUsage.isLimitReached {
                return CloudQuotaState.reached.label
            }
            if case .available = cloudModel.availability { return nil }
            return "Apple's cloud model isn't available right now. Check your internet connection and that Apple Intelligence is on."
        }
    }

    @MainActor static func cloudQuota() -> CloudQuotaState {
        let usage = cloudModel.quotaUsage
        if usage.isLimitReached { return .reached }
        if case .belowLimit(let info) = usage.status, info.isApproachingLimit { return .approaching }
        if case .available = cloudModel.availability { return .ok }
        return .unavailable
    }

    @MainActor static var canRaiseCloudLimit: Bool {
        cloudModel.quotaUsage.limitIncreaseSuggestion != nil
    }

    @MainActor static func showCloudLimitOptions() {
        cloudModel.quotaUsage.limitIncreaseSuggestion?.show()
    }

    static func prepare(_ image: UIImage, maxSide: CGFloat = 1024) -> CGImage? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxSide / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let redrawn = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return redrawn.cgImage
    }

    static func prompt(with facts: SceneFacts?) -> String {
        var text = "Critique the framing of this photo and suggest one move."
        if let facts {
            text += "\n\n" + facts.promptText
        }
        return text
    }

    @MainActor static func run(image: CGImage, facts: SceneFacts?, provider: AIProvider, instructions: String) async -> LabResult {
        let start = Date()

        if let reason = unavailableReason(for: provider) {
            return LabResult(answer: nil, error: reason, seconds: 0)
        }

        let text = prompt(with: facts)

        let session: LanguageModelSession
        switch provider {
        case .onDevice:
            session = LanguageModelSession(instructions: instructions)
        case .cloud:
            session = LanguageModelSession(model: cloudModel,
                                           instructions: instructions)
        }

        do {
            let response = try await session.respond(
                generating: CompositionAdvice.self,
                options: GenerationOptions(samplingMode: .greedy)
            ) {
                text
                Attachment(image)
            }

            return LabResult(answer: CoachAnswer(response.content),
                             error: nil,
                             seconds: Date().timeIntervalSince(start),
                             session: session)
        } catch {
            let message = cloudModel.quotaUsage.isLimitReached && provider == .cloud
                ? CloudQuotaState.reached.label
                : error.localizedDescription
            return LabResult(answer: nil,
                             error: message,
                             seconds: Date().timeIntervalSince(start),
                             session: session)
        }
    }

    // MARK: - Scan: choosing a subject and a frame

    static let sceneInstructions = """
    You are an expert photographer helping someone aim their camera. You see one photo with numbered yellow boxes around possible subjects.

    Choose the subject that would make the most beautiful, interesting photo. Then choose where it should sit in the new frame and how much room to leave around it.

    Framing: leftThird puts the subject on the left third line, rightThird on the right third line, centered in the middle. Centered suits symmetry and large subjects. The thirds suit most other shots; leave open space on the side the subject faces.
    Size: tight fills the frame with the subject, medium keeps some surroundings, wide shows the subject within its scene.

    Only choose a number that has a box on the photo. Keep the reason to one short sentence.
    """

    static func scenePrompt(_ plan: ScenePlan) -> String {
        var lines = ["Numbered subjects. Positions are fractions of the photo: x from the left edge, y from the top."]
        for (i, candidate) in plan.candidates.enumerated() {
            let box = candidate.box
            lines.append("\(i + 1). \(candidate.label): center x \(SceneFacts.fmt(Double(box.midX))), y \(SceneFacts.fmt(Double(box.midY))); covers \(SceneFacts.percent(Double(box.width * box.height))) of the photo.")
        }
        if !plan.sceneLabels.isEmpty {
            lines.append("The scene looks like: \(plan.sceneLabels.joined(separator: ", ")).")
        }
        lines.append("Pick one subject number, a framing and a size.")
        return lines.joined(separator: "\n")
    }

    static func pickScene(plan: ScenePlan, image: CGImage, timeout: Double, useAI: Bool) async -> ScenePickResult? {
        let start = Date()
        guard let visionPick = plan.visionPick else { return nil }

        var fallback = ScenePickResult(crop: visionPick,
                                       label: label(for: visionPick, in: plan),
                                       source: .vision,
                                       reason: visionReason(for: visionPick),
                                       seconds: 0,
                                       note: nil)
        guard useAI else { return fallback }

        let preferred = AIProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? "") ?? defaultProvider
        let order: [AIProvider] = preferred == .cloud ? [.cloud, .onDevice] : [.onDevice]

        guard let labeled = ScenePlanner.labeledImage(image, candidates: plan.candidates) else {
            fallback.note = "Couldn't prepare the photo for the AI"
            return fallback
        }
        let text = scenePrompt(plan)
        let deadline = start.addingTimeInterval(timeout)
        var notes: [String] = []

        for provider in order {
            if let reason = await unavailableReason(for: provider) {
                notes.append("\(provider.title): \(reason)")
                continue
            }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0.3 else {
                notes.append("Out of time")
                break
            }
            guard await claimModel() else {
                notes.append("The last AI request is still running")
                break
            }
            let answer = await withTimeout(remaining, { await AICoach.askModel(provider, image: labeled, text: text) })
            guard case .finished(let finished) = answer else {
                notes.append("\(provider.title) didn't answer in time")
                break
            }
            guard let pick = finished else {
                notes.append("\(provider.title) couldn't answer")
                continue
            }
            let index = pick.subject.index
            guard plan.candidates.indices.contains(index) else {
                notes.append("\(provider.title) picked a number that isn't on the photo")
                continue
            }

            var chosen = ScenePlanner.crop(for: index, in: plan.candidates, style: pick.framing.style, size: pick.size.size)
            if let crop = chosen, crop.score < -0.8 {
                chosen = ScenePlanner.bestCrop(for: index, in: plan.candidates)
            }
            guard let crop = chosen else { continue }

            return ScenePickResult(crop: crop,
                                   label: label(for: crop, in: plan),
                                   source: provider == .cloud ? .cloud : .onDevice,
                                   reason: pick.reason,
                                   seconds: Date().timeIntervalSince(start),
                                   note: notes.isEmpty ? nil : notes.joined(separator: " · "))
        }

        fallback.seconds = Date().timeIntervalSince(start)
        fallback.note = notes.isEmpty ? nil : notes.joined(separator: " · ")
        return fallback
    }

    // True while a Scan request is still running, including one we stopped waiting for.
    @MainActor private static var modelBusy = false

    @MainActor private static func claimModel() -> Bool {
        guard !modelBusy else { return false }
        modelBusy = true
        return true
    }

    // Call only after claimModel() returned true.
    @MainActor private static func askModel(_ provider: AIProvider, image: CGImage, text: String) async -> ScenePick? {
        defer { modelBusy = false }
        let session: LanguageModelSession
        switch provider {
        case .onDevice:
            session = LanguageModelSession(instructions: sceneInstructions)
        case .cloud:
            session = LanguageModelSession(model: cloudModel,
                                           instructions: sceneInstructions)
        }

        do {
            let response = try await session.respond(
                generating: ScenePick.self,
                options: GenerationOptions(samplingMode: .greedy)
            ) {
                text
                Attachment(image)
            }
            return response.content
        } catch {
            return nil
        }
    }

    // The work is never cancelled: FoundationModels crashes if a cloud request is cancelled
    // mid-flight, so a late request is left to finish in the background and its answer is ignored.
    private static func withTimeout<T>(_ seconds: Double, _ work: @escaping () async -> T?) async -> Timed<T> {
        await withCheckedContinuation { (continuation: CheckedContinuation<Timed<T>, Never>) in
            let once = ResumeOnce<Timed<T>>(continuation)
            let timer = Task {
                try? await Task.sleep(for: .seconds(seconds))
                once.resume(.timedOut)
            }
            Task {
                let value = await work()
                timer.cancel()
                once.resume(.finished(value))
            }
        }
    }

    private static func label(for crop: CropChoice, in plan: ScenePlan) -> String {
        guard plan.candidates.indices.contains(crop.candidateIndex) else { return "subject" }
        return plan.candidates[crop.candidateIndex].label
    }

    private static func visionReason(for crop: CropChoice) -> String {
        switch crop.style {
        case .centered: return "A centered frame gives this subject a calm, balanced look."
        case .leftThird, .rightThird: return "Placing the subject on a third line gives the photo more balance."
        }
    }
}
