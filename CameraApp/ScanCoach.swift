import SwiftUI
import AVFoundation
import CoreImage
import CoreMotion
import simd
import UIKit

enum ScanTuning {
    static let invertMotionKey = "scanInvertMotion"
    static let motionAmountKey = "scanMotionAmount"
    static let followSpeedKey = "scanFollowSpeed"
    static let timeLimitKey = "scanTimeLimit"
    static let useAIKey = "scanUseAI"
    static let debugKey = "scanDebug"

    static let defaultMotionAmount = 1.0
    static let defaultFollowSpeed = 0.5
    static let defaultTimeLimit = 5.0

    static var invertMotion: Bool { UserDefaults.standard.bool(forKey: invertMotionKey) }
    static var motionAmount: Double { number(motionAmountKey, defaultMotionAmount) }
    static var followSpeed: Double { number(followSpeedKey, defaultFollowSpeed) }
    static var timeLimit: Double { number(timeLimitKey, defaultTimeLimit) }
    static var useAI: Bool { UserDefaults.standard.object(forKey: useAIKey) as? Bool ?? true }
    static var debug: Bool { UserDefaults.standard.bool(forKey: debugKey) }

    private static func number(_ key: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? fallback
    }
}

enum ScanPhase: Equatable {
    case idle
    case countingDown(Int)
    case thinking
    case guiding
}

struct GhostState: Equatable {
    var showsGhost = false
    var frameCenter: CGPoint = .zero
    var markCenter: CGPoint = .zero
    var ghostSize: CGSize = .zero
    var rotation: Double = 0
    var isLocked = false
    var showsLevel = false
    var levelRoll: Double = 0
    var isLevel = false
    var isOffscreen = false
    var arrowAngle: Double = 0
    var headline = ""
    var caption = ""
    var debugText = ""
}

// Updated up to 60 times a second; only the overlay watches it.
final class GhostModel: ObservableObject {
    @Published var state = GhostState()
}

final class ScanCoach: ObservableObject {
    static let hapticsKey = "guidanceHaptics"

    @Published private(set) var phase: ScanPhase = .idle
    let ghost = GhostModel()
    var opticsProvider: () -> CameraOptics = { CameraOptics(fieldOfView: 70, zoomFactor: 1) }

    private struct Target {
        var direction: simd_double3
        var size: CGSize
        var focal: Double
        var subject: String
        var reason: String
        var summary: String
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    private static let snapshotWidth: CGFloat = 1024
    private static let countdownSeconds = 3

    // Shared with the camera's frame queue; guarded by stateLock.
    private let stateLock = NSLock()
    private var sharedViewSize = CGSize(width: 390, height: 585)
    private var pendingSnapshotID: Int?
    private var sharedOrientation: simd_quatd?

    // Main thread only.
    private let motion = CMMotionManager()
    private var isOn = false
    private var viewSize = CGSize(width: 390, height: 585)
    private var orientation: simd_quatd?
    private var mapsReferenceToDevice: Bool?
    private var roll = 0.0
    private var upright = false
    private var isLevel = false
    private var hadLevelReading = false

    private var scanID = 0
    private var countdown = 0
    private var planFinished = false
    private var plannedResult: ScenePickResult?
    private var plannedCandidates = 0
    private var snapshotOrientation: simd_quatd?
    private var snapshotViewSize = CGSize.zero
    private var snapshotFocal = 0.0

    private var target: Target?
    private var smoothed: CGPoint?
    private var isLocked = false
    private var lockCandidateSince: Date?
    private var lastHaptic = Date.distantPast
    private var lastLevelHaptic = Date.distantPast
    private var message = ""

    // MARK: - Called by the views

    func setEnabled(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        if on {
            startMotion()
            recompute()
        } else {
            stopMotion()
            cancelScan(message: "")
            ghost.state = GhostState()
        }
    }

    func setViewSize(_ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        viewSize = size
        stateLock.lock()
        sharedViewSize = size
        stateLock.unlock()
    }

    func scanTapped() {
        guard isOn else { return }
        switch phase {
        case .countingDown, .thinking:
            cancelScan(message: "")
        case .idle, .guiding:
            startScan()
        }
    }

    func clearTarget() {
        guard phase != .idle || !message.isEmpty else { return }
        cancelScan(message: "")
    }

    // Called on the camera's frame queue for every frame. Does nothing unless a scan wants a snapshot.
    func process(_ buffer: CVPixelBuffer) {
        stateLock.lock()
        let id = pendingSnapshotID
        pendingSnapshotID = nil
        let size = sharedViewSize
        let orientationNow = sharedOrientation
        stateLock.unlock()
        guard let id else { return }

        let image = Self.makeSnapshot(from: buffer, aspect: Double(size.width / size.height))
        DispatchQueue.main.async { [weak self] in
            self?.receiveSnapshot(image, orientation: orientationNow, viewSize: size, id: id)
        }
    }

    // MARK: - Scan steps

    private func startScan() {
        scanID += 1
        let id = scanID
        resetTarget()
        message = ""
        planFinished = false
        plannedResult = nil
        plannedCandidates = 0
        countdown = Self.countdownSeconds
        setPhase(.countingDown(countdown))

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.scanID == id else { return }
            self.stateLock.lock()
            self.pendingSnapshotID = id
            self.stateLock.unlock()
        }
        scheduleTick(id)
    }

    private func scheduleTick(_ id: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.scanID == id else { return }
            self.countdown -= 1
            if self.countdown > 0 {
                self.setPhase(.countingDown(self.countdown))
                self.scheduleTick(id)
            } else {
                self.countdownEnded(id)
            }
        }
    }

    private func countdownEnded(_ id: Int) {
        if planFinished {
            showResult()
            return
        }
        setPhase(.thinking)
        let safety = ScanTuning.timeLimit + 5
        DispatchQueue.main.asyncAfter(deadline: .now() + safety) { [weak self] in
            guard let self, self.scanID == id, self.phase == .thinking else { return }
            self.cancelScan(message: "Scan took too long. Try again.")
        }
    }

    private func receiveSnapshot(_ image: CGImage?, orientation snapOrientation: simd_quatd?, viewSize size: CGSize, id: Int) {
        guard id == scanID, isOn else { return }
        guard let image, let snapOrientation else {
            cancelScan(message: "Couldn't read the camera. Try again.")
            return
        }
        snapshotOrientation = snapOrientation
        snapshotViewSize = size
        snapshotFocal = focalLength(for: size)

        let timeLimit = ScanTuning.timeLimit
        let useAI = ScanTuning.useAI
        let finish: (ScenePickResult?, Int) -> Void = { [weak self] result, candidates in
            DispatchQueue.main.async {
                self?.planReady(result, candidates: candidates, id: id)
            }
        }
        Task.detached(priority: .userInitiated) {
            let plan = ScenePlanner.plan(image)
            let result = await AICoach.pickScene(plan: plan, image: image, timeout: timeLimit, useAI: useAI)
            finish(result, plan.candidates.count)
        }
    }

    private func planReady(_ result: ScenePickResult?, candidates: Int, id: Int) {
        guard id == scanID, isOn else { return }
        planFinished = true
        plannedResult = result
        plannedCandidates = candidates
        if phase == .thinking {
            showResult()
        }
    }

    private func showResult() {
        guard let result = plannedResult, let snapOrientation = snapshotOrientation, snapshotFocal > 0 else {
            cancelScan(message: "No clear subject. Get closer and scan again.")
            return
        }
        let size = snapshotViewSize
        let crop = result.crop.rect
        let center = CGPoint(x: crop.midX * size.width, y: crop.midY * size.height)
        let local = cameraDirection(for: center, viewSize: size, focal: snapshotFocal)

        var summary = "\(result.source.rawValue) picked #\(result.crop.candidateIndex + 1) \(result.label) of \(plannedCandidates)"
        summary += " · \(result.crop.style.label), \(result.crop.size.label) · \(String(format: "%.1f", result.seconds))s"
        if let note = result.note {
            summary += "\n\(note)"
        }

        target = Target(direction: toWorld(local, snapOrientation),
                        size: CGSize(width: crop.width * size.width, height: crop.height * size.height),
                        focal: snapshotFocal,
                        subject: result.label,
                        reason: result.reason,
                        summary: summary)
        smoothed = nil
        isLocked = false
        lockCandidateSince = nil
        setPhase(.guiding)
    }

    private func lose() {
        cancelScan(message: "Target lost. Tap Scan again.")
    }

    private func cancelScan(message newMessage: String) {
        scanID += 1
        stateLock.lock()
        pendingSnapshotID = nil
        stateLock.unlock()
        planFinished = false
        plannedResult = nil
        resetTarget()
        message = newMessage
        setPhase(.idle)
    }

    private func resetTarget() {
        target = nil
        smoothed = nil
        isLocked = false
        lockCandidateSince = nil
    }

    private func setPhase(_ next: ScanPhase) {
        if phase != next {
            phase = next
        }
        recompute()
    }

    // MARK: - Motion

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60.0
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            self.handleMotion(data)
        }
    }

    private func stopMotion() {
        motion.stopDeviceMotionUpdates()
    }

    private func handleMotion(_ data: CMDeviceMotion) {
        let q = data.attitude.quaternion
        let now = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)
        orientation = now
        stateLock.lock()
        sharedOrientation = now
        stateLock.unlock()

        let gravity = data.gravity
        if mapsReferenceToDevice == nil {
            // Work out which way CoreMotion's orientation turns vectors by checking which
            // reading puts "down" where the phone says gravity is.
            let down = simd_double3(0, 0, -1)
            let measured = simd_double3(gravity.x, gravity.y, gravity.z)
            let a = simd_length(now.act(down) - measured)
            let b = simd_length(now.inverse.act(down) - measured)
            if abs(a - b) > 0.5 {
                mapsReferenceToDevice = a < b
            }
        }

        let angle = atan2(gravity.x, -gravity.y) * 180 / .pi
        let nowUpright = abs(gravity.z) < 0.7 && abs(angle) < 30
        if nowUpright && upright {
            roll = roll * 0.7 + angle * 0.3
        } else {
            roll = angle
        }
        upright = nowUpright
        recompute()
    }

    private var referenceToDevice: Bool {
        let detected = mapsReferenceToDevice ?? true
        return ScanTuning.invertMotion ? !detected : detected
    }

    private func toWorld(_ v: simd_double3, _ q: simd_quatd) -> simd_double3 {
        referenceToDevice ? q.inverse.act(v) : q.act(v)
    }

    private func toDevice(_ v: simd_double3, _ q: simd_quatd) -> simd_double3 {
        referenceToDevice ? q.act(v) : q.inverse.act(v)
    }

    // Focal length in screen points. Camera frames are 4:3 with the long side vertical in
    // portrait, and the preview fills the view (aspect-fill).
    private func focalLength(for size: CGSize) -> Double {
        let optics = opticsProvider()
        let zoom = max(optics.zoomFactor, 1)
        let halfAngle = max(10, min(150, optics.fieldOfView)) * .pi / 360
        let scale = max(Double(size.width) / 3, Double(size.height) / 4)
        let longSide = scale * 4
        return (longSide / 2) * zoom / tan(halfAngle) * ScanTuning.motionAmount
    }

    // The back camera looks along the phone's -Z axis; screen x is +X and screen up is +Y.
    private func cameraDirection(for point: CGPoint, viewSize size: CGSize, focal: Double) -> simd_double3 {
        let x = (Double(point.x) - Double(size.width) / 2) / focal
        let y = -(Double(point.y) - Double(size.height) / 2) / focal
        return simd_normalize(simd_double3(x, y, -1))
    }

    // MARK: - Drawing state

    private func recompute() {
        guard isOn else { return }
        let size = viewSize
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let levelRoll = upright ? roll : 0
        let usesLevel = upright && (UserDefaults.standard.object(forKey: "showLevel") as? Bool ?? true)
        updateLevel(usesLevel ? levelRoll : nil)
        let tilted = usesLevel && !isLevel

        var next = GhostState()
        next.rotation = max(-30, min(30, -levelRoll))
        next.showsLevel = usesLevel
        next.levelRoll = levelRoll
        next.isLevel = isLevel
        var debugLines: [String] = []

        switch phase {
        case .idle:
            next.headline = message

        case .countingDown(let seconds):
            next.headline = "Hold still… \(seconds)"
            next.caption = "Looking for the best subject"

        case .thinking:
            next.headline = "Thinking…"
            next.caption = "Choosing the best frame"

        case .guiding:
            guard let target, let current = orientation else { break }
            let focal = focalLength(for: size)
            let local = toDevice(target.direction, current)
            let length = max(simd_length(local), 0.0001)
            let degreesAway = acos(max(-1, min(1, -local.z / length))) * 180 / .pi
            if local.z > -0.05 || degreesAway > 50 {
                lose()
                return
            }

            let raw = CGPoint(x: middle.x + CGFloat(focal * local.x / -local.z),
                              y: middle.y - CGFloat(focal * local.y / -local.z))
            let speed = CGFloat(max(0.05, min(1, ScanTuning.followSpeed)))
            let point: CGPoint
            if let previous = smoothed {
                point = CGPoint(x: previous.x + (raw.x - previous.x) * speed,
                                y: previous.y + (raw.y - previous.y) * speed)
            } else {
                point = raw
            }
            smoothed = point

            let growth = CGFloat(target.focal > 0 ? focal / target.focal : 1)
            let inset: CGFloat = 26
            let mark = CGPoint(x: min(max(point.x, inset), size.width - inset),
                               y: min(max(point.y, inset), size.height - inset))

            next.showsGhost = true
            next.frameCenter = point
            next.markCenter = mark
            next.ghostSize = CGSize(width: target.size.width * growth, height: target.size.height * growth)
            next.isOffscreen = mark != point
            next.arrowAngle = atan2(Double(point.y - middle.y), Double(point.x - middle.x))

            let dx = point.x - middle.x
            let dy = point.y - middle.y
            let distance = hypot(dx, dy) / max(size.width, 1)
            let close = isLocked ? distance < 0.07 : distance < 0.04
            updateLock(close && !tilted)
            next.isLocked = isLocked

            if close && tilted {
                // Aimed but not level: the white horizon line is the hint, so the pill stays empty.
            } else if isLocked {
                next.headline = "Take the shot"
                next.caption = target.subject.capitalized
            } else {
                if abs(dx) >= abs(dy) {
                    next.headline = dx > 0 ? "Turn right" : "Turn left"
                } else {
                    next.headline = dy < 0 ? "Tilt up" : "Tilt down"
                }
                next.caption = target.reason
            }

            debugLines.append(target.summary)
            debugLines.append(String(format: "%.0f° from target · zoom %.2f · f %.0f pt", degreesAway, opticsProvider().zoomFactor, focal))
        }

        if ScanTuning.debug {
            let optics = opticsProvider()
            let motionMode = (referenceToDevice ? "A" : "B") + (mapsReferenceToDevice == nil ? "?" : "")
            debugLines.append(String(format: "roll %.1f°", levelRoll) + (isLevel ? " level" : "") + String(format: " · fov %.1f°", optics.fieldOfView) + " · motion " + motionMode)
            next.debugText = debugLines.joined(separator: "\n")
        }

        if next != ghost.state {
            ghost.state = next
        }
    }

    // One level reading for both the horizon line and the lock: level below 1.5°,
    // and it stays level until the tilt passes 3° so the line doesn't flicker.
    private func updateLevel(_ roll: Double?) {
        guard let roll else {
            isLevel = false
            hadLevelReading = false
            return
        }
        let wasLevel = isLevel
        let hadReading = hadLevelReading
        hadLevelReading = true
        isLevel = abs(roll) < (wasLevel ? 3 : 1.5)
        if isLevel && !wasLevel && hadReading && phase != .guiding {
            fireLevelHaptic()
        }
    }

    private func fireLevelHaptic() {
        let now = Date()
        guard now.timeIntervalSince(lastLevelHaptic) > 1.2 else { return }
        let enabled = UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true
        guard enabled else { return }
        lastLevelHaptic = now
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func updateLock(_ meetsGoal: Bool) {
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
    }

    private func fireLockHaptic(at now: Date) {
        guard now.timeIntervalSince(lastHaptic) > 1.2 else { return }
        let enabled = UserDefaults.standard.object(forKey: Self.hapticsKey) as? Bool ?? true
        guard enabled else { return }
        lastHaptic = now
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Snapshot

    private static func makeSnapshot(from buffer: CVPixelBuffer, aspect: Double) -> CGImage? {
        var image = CIImage(cvPixelBuffer: buffer)
        if image.extent.width > image.extent.height {
            image = image.oriented(.right)
        }
        image = normalized(image)

        let width = image.extent.width
        let height = image.extent.height
        guard width > 0, height > 0, aspect > 0 else { return nil }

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
        let scale = min(1, snapshotWidth / image.extent.width)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(image, from: image.extent)
    }

    private static func normalized(_ image: CIImage) -> CIImage {
        image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x,
                                                y: -image.extent.origin.y))
    }
}
