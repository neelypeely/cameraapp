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
    case onDevice
    case cloud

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

struct LabResult {
    var answer: CoachAnswer?
    var error: String?
    var seconds: Double
}

enum AICoach {
    static let instructionsKey = "aiInstructionsV2"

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

    static func unavailableReason(for provider: AIProvider) -> String? {
        switch provider {
        case .onDevice:
            if case .available = SystemLanguageModel.default.availability { return nil }
            return "The on-device model isn't available. Check that Apple Intelligence is turned on in Settings."
        case .cloud:
            if case .available = PrivateCloudComputeLanguageModel().availability { return nil }
            return "Apple's cloud model isn't available right now."
        }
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

    static func run(image: CGImage, facts: SceneFacts?, provider: AIProvider, instructions: String) async -> LabResult {
        let start = Date()

        if let reason = unavailableReason(for: provider) {
            return LabResult(answer: nil, error: reason, seconds: 0)
        }

        let text = prompt(with: facts)

        do {
            let session: LanguageModelSession
            switch provider {
            case .onDevice:
                session = LanguageModelSession(instructions: instructions)
            case .cloud:
                session = LanguageModelSession(model: PrivateCloudComputeLanguageModel(),
                                               instructions: instructions)
            }

            let response = try await session.respond(
                generating: CompositionAdvice.self,
                options: GenerationOptions(samplingMode: .greedy)
            ) {
                text
                Attachment(image)
            }

            return LabResult(answer: CoachAnswer(response.content),
                             error: nil,
                             seconds: Date().timeIntervalSince(start))
        } catch {
            return LabResult(answer: nil,
                             error: error.localizedDescription,
                             seconds: Date().timeIntervalSince(start))
        }
    }
}
