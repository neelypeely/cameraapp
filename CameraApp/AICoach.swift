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

@Generable
enum CoachMove {
    case moveLeft
    case moveRight
    case moveUp
    case moveDown
    case tiltLeft
    case tiltRight
    case stepBack
    case stepCloser
    case holdStill

    var label: String {
        switch self {
        case .moveLeft: return "Move left"
        case .moveRight: return "Move right"
        case .moveUp: return "Move up"
        case .moveDown: return "Move down"
        case .tiltLeft: return "Tilt left"
        case .tiltRight: return "Tilt right"
        case .stepBack: return "Step back"
        case .stepCloser: return "Step closer"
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
struct CompositionAdvice {
    @Guide(description: "A short label for the main subject, such as person, building, or landscape")
    var subject: String

    @Guide(description: "The composition idea used, such as rule of thirds, leading lines, symmetry, negative space, headroom, or framing")
    var technique: String

    var move: CoachMove

    var amount: CoachAmount

    @Guide(description: "One short, friendly sentence explaining the advice")
    var reason: String
}

struct LabResult {
    var advice: CompositionAdvice?
    var error: String?
    var seconds: Double
}

enum AICoach {
    static let defaultInstructions = """
    You are a friendly photography coach. You are shown one photo. Judge its composition and give exactly one suggestion for how the photographer should change the framing. \
    Directions describe what the photographer does with the camera: moving left means panning the camera to the left, so everything in the frame shifts to the right. \
    Prefer small adjustments. If the framing is already good, choose hold still. \
    Name the composition idea you used, such as rule of thirds, leading lines, symmetry, negative space, headroom, or framing. \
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

    static func run(image: UIImage, provider: AIProvider, instructions: String) async -> LabResult {
        let start = Date()

        guard let cgImage = prepare(image) else {
            return LabResult(advice: nil, error: "Couldn't read that photo.", seconds: 0)
        }

        if let reason = unavailableReason(for: provider) {
            return LabResult(advice: nil, error: reason, seconds: 0)
        }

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
                "Critique the composition of this photo and suggest one move."
                Attachment(cgImage)
            }

            return LabResult(advice: response.content,
                             error: nil,
                             seconds: Date().timeIntervalSince(start))
        } catch {
            return LabResult(advice: nil,
                             error: error.localizedDescription,
                             seconds: Date().timeIntervalSince(start))
        }
    }
}
