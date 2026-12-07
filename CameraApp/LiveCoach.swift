import SwiftUI
import AVFoundation
import CoreImage
import CoreMotion
import UIKit

struct LiveGuidance: Equatable {
    var offsetX: Double = 0
    var offsetY: Double = 0
    var rotation: Double = 0
    var scale: Double = 0.72
    var isLocked = false
    var showsGhost = false
    var headline = ""
    var caption = ""
}

final class LiveCoach: ObservableObject {
    static let hapticsKey = "guidanceHaptics"

    @Published private(set) var guidance = LiveGuidance()

    private struct AnswerKey: Equatable {
        var problem: CoachProblem
        var move: CoachMove
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    private static let analysisWidth: CGFloat = 384

    private let analysisQueue = DispatchQueue(label: "coach.analysis.queue", qos: .userInitiated)
    private let stateLock = NSLock()
    private var enabledFlag = false
    private var viewAspect = 2.0 / 3.0
    private var busy = false
    private var lastStart: CFTimeInterval = 0
    private let minInterval: CFTimeInterval = 0.12

    private let motion = CMMotionManager()
    private var smoothedRoll = 0.0
    private var upright = false

    private var isOn = false
    private var smoothX = 0.0
    private var smoothY = 0.0
    private var hasSmoothed = false
    private var shownAnswer: CoachAnswer?
    private var shownKey: AnswerKey?
    private var candidateKey: AnswerKey?
    private var candidateCount = 0
    private var lockCandidateSince: Date?
    private var isLocked = false
    private var lastHaptic = Date.distantPast

    func setEnabled(_ on: Bool) {
        stateLock.lock()
        enabledFlag = on
        stateLock.unlock()

        guard on != isOn else { return }
        isOn = on
        if on {
            startMotion()
        } else {
            stopMotion()
            reset()
        }
    }

    func setViewSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        stateLock.lock()
        viewAspect = Double(size.width / size.height)
        stateLock.unlock()
    }

    func process(_ buffer: CVPixelBuffer) {
        let now = CACurrentMediaTime()
        stateLock.lock()
        let shouldRun = enabledFlag && !busy && now - lastStart >= minInterval
        let aspect = viewAspect
        if shouldRun {
            busy = true
            lastStart = now
        }
        stateLock.unlock()
        guard shouldRun else { return }

        analysisQueue.async { [weak self] in
            self?.analyze(buffer, aspect: aspect)
        }
    }

    private func analyze(_ buffer: CVPixelBuffer, aspect: Double) {
        defer {
            stateLock.lock()
            busy = false
            stateLock.unlock()
        }
        guard let image = Self.makeAnalysisImage(from: buffer, aspect: aspect) else { return }
        let facts = SceneAnalyzer.analyze(image, live: true)
        let result = CompositionRules.adviseWithShift(facts)
        DispatchQueue.main.async { [weak self] in
            self?.receive(result)
        }
    }

    private static func makeAnalysisImage(from buffer: CVPixelBuffer, aspect: Double) -> CGImage? {
        var image = CIImage(cvPixelBuffer: buffer)
        if image.extent.width > image.extent.height {
            image = image.oriented(.right)
        }
        image = normalized(image)

        let width = image.extent.width
        let height = image.extent.height
        guard width > 0, height > 0 else { return nil }

        let frameAspect = Double(width / height)
        var crop = image.extent
        if frameAspect > aspect {
            let newWidth = height * CGFloat(aspect)
            crop = CGRect(x: (width - newWidth) / 2, y: 0, width: newWidth, height: height)
        } else if frameAspect < aspect {
            let newHeight = width / CGFloat(aspect)
            crop = CGRect(x: 0, y: (height - newHeight) / 2, width: width, height: newHeight)
        }

        image = normalized(image.cropped(to: crop))
        let scale = analysisWidth / image.extent.width
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(image, from: image.extent)
    }

    private static func normalized(_ image: CIImage) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x,
                                                y: -image.extent.origin.y))
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let gravity = data?.gravity else { return }
            let angle = atan2(gravity.x, -gravity.y) * 180 / .pi
            let nowUpright = abs(gravity.z) < 0.7 && abs(angle) < 30
            if nowUpright && self.upright {
                self.smoothedRoll = self.smoothedRoll * 0.7 + angle * 0.3
            } else {
                self.smoothedRoll = angle
            }
            self.upright = nowUpright
            self.recompute()
        }
    }

    private func stopMotion() {
        motion.stopDeviceMotionUpdates()
    }

    private func reset() {
        smoothX = 0
        smoothY = 0
        hasSmoothed = false
        shownAnswer = nil
        shownKey = nil
        candidateKey = nil
        candidateCount = 0
        lockCandidateSince = nil
        isLocked = false
        guidance = LiveGuidance()
    }

    private func receive(_ result: RuleResult) {
        guard isOn else { return }

        let newX = Double(result.shift.dx)
        let newY = Double(result.shift.dy)
        if hasSmoothed {
            smoothX += (newX - smoothX) * 0.35
            smoothY += (newY - smoothY) * 0.35
        } else {
            smoothX = newX
            smoothY = newY
            hasSmoothed = true
        }

        let key = AnswerKey(problem: result.answer.problem, move: result.answer.move)
        if shownKey == nil {
            shownKey = key
            shownAnswer = result.answer
        } else if key == shownKey {
            shownAnswer = result.answer
            candidateKey = nil
            candidateCount = 0
        } else if key == candidateKey {
            candidateCount += 1
            if candidateCount >= 2 {
                shownKey = key
                shownAnswer = result.answer
                candidateKey = nil
                candidateCount = 0
            }
        } else {
            candidateKey = key
            candidateCount = 1
        }

        recompute()
    }

    private func recompute() {
        guard isOn else { return }

        let roll = upright ? smoothedRoll : 0
        let tiltLimit = isLocked ? 2.5 : CompositionRules.horizonTolerance
        let tilted = upright && abs(roll) >= tiltLimit

        var next = LiveGuidance()
        next.rotation = max(-30, min(30, -roll))

        if let answer = shownAnswer {
            if answer.problem == .noClearSubject {
                next.showsGhost = tilted
            } else {
                next.showsGhost = true
                next.offsetX = max(-0.4, min(0.4, -smoothX))
                next.offsetY = max(-0.4, min(0.4, -smoothY))
            }
            switch answer.move {
            case .stepCloser: next.scale = 0.5
            case .stepBack: next.scale = 0.9
            default: next.scale = 0.72
            }
        } else {
            next.showsGhost = tilted
        }

        let framingOK = shownAnswer?.move == .holdStill
        let meetsGoal = framingOK && !tilted
        let now = Date()
        if meetsGoal {
            if lockCandidateSince == nil { lockCandidateSince = now }
            if !isLocked, let since = lockCandidateSince, now.timeIntervalSince(since) >= 0.25 {
                isLocked = true
                fireLockHaptic(at: now)
            }
        } else {
            lockCandidateSince = nil
            isLocked = false
        }
        next.isLocked = isLocked

        if isLocked {
            next.offsetX = 0
            next.offsetY = 0
        }

        if tilted {
            next.headline = roll > 0 ? "Rotate counterclockwise" : "Rotate clockwise"
            next.caption = "Level horizon"
        } else if let answer = shownAnswer {
            next.headline = Self.headline(for: answer)
            next.caption = answer.problem == .noClearSubject
                ? "Get closer to what caught your eye"
                : answer.technique.label
        } else {
            next.headline = "Looking for a subject"
        }

        if next != guidance {
            guidance = next
        }
    }

    private func fireLockHaptic(at now: Date) {
        guard now.timeIntervalSince(lastHaptic) > 1.2 else { return }
        let enabled = UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true
        guard enabled else { return }
        lastHaptic = now
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func headline(for answer: CoachAnswer) -> String {
        switch answer.problem {
        case .tooDark: return "Raise exposure a little"
        case .tooBright: return "Lower exposure a little"
        case .noProblem: return "Looks good"
        case .noClearSubject: return "Find a subject"
        default: break
        }
        let size: String
        switch answer.amount {
        case .small: size = " a little"
        case .medium: size = ""
        case .large: size = " a lot"
        }
        return answer.move.label + size
    }
}
