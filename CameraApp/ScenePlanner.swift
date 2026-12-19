import Foundation
import Vision
import CoreGraphics
import CoreText

enum CandidateKind {
    case faces
    case animal
    case body
    case object

    var priority: Double {
        switch self {
        case .faces: return 3
        case .animal: return 2.5
        case .body: return 2
        case .object: return 1
        }
    }
}

struct SceneCandidate {
    var box: CGRect
    var kind: CandidateKind
    var label: String
    var faceBox: CGRect?
}

enum CropStyle: CaseIterable {
    case leftThird
    case centered
    case rightThird

    var label: String {
        switch self {
        case .leftThird: return "left third"
        case .centered: return "centered"
        case .rightThird: return "right third"
        }
    }
}

enum CropSize: CaseIterable {
    case tight
    case medium
    case wide

    var label: String {
        switch self {
        case .tight: return "tight"
        case .medium: return "medium"
        case .wide: return "wide"
        }
    }
}

struct CropChoice {
    // Fractions of the scanned image, top-left origin. The crop has the same shape as the
    // image, so its width and height as fractions are always equal.
    var rect: CGRect
    var candidateIndex: Int
    var style: CropStyle
    var size: CropSize
    var score: Double
}

struct ScenePlan {
    var candidates: [SceneCandidate] = []
    var sceneLabels: [String] = []
    var visionPick: CropChoice?
}

enum ScenePlanner {
    static let maxCandidates = 5
    static let minCropSide = 0.55
    static let maxCropSide = 0.9
    static let allowedOverflow = 0.12

    static func plan(_ image: CGImage) -> ScenePlan {
        var plan = ScenePlan()
        plan.candidates = findCandidates(image)
        plan.sceneLabels = sceneLabels(image)

        var crops: [CropChoice] = []
        for index in plan.candidates.indices {
            for style in CropStyle.allCases {
                for size in CropSize.allCases {
                    if let crop = crop(for: index, in: plan.candidates, style: style, size: size) {
                        crops.append(crop)
                    }
                }
            }
        }
        crops.sort { $0.score > $1.score }

        var finalists = Array(crops.prefix(6))
        for i in finalists.indices {
            if let beauty = aestheticsScore(image, finalists[i].rect) {
                finalists[i].score += 0.8 * beauty
            }
        }
        plan.visionPick = finalists.max { $0.score < $1.score }
        return plan
    }

    static func bestCrop(for index: Int, in candidates: [SceneCandidate]) -> CropChoice? {
        var best: CropChoice?
        for style in CropStyle.allCases {
            for size in CropSize.allCases {
                if let crop = crop(for: index, in: candidates, style: style, size: size),
                   crop.score > (best?.score ?? -Double.infinity) {
                    best = crop
                }
            }
        }
        return best
    }

    static func crop(for index: Int, in candidates: [SceneCandidate], style: CropStyle, size: CropSize) -> CropChoice? {
        guard candidates.indices.contains(index) else { return nil }
        let candidate = candidates[index]
        let subject = candidate.box
        let faceOnly = candidate.kind == .faces && candidate.faceBox == subject

        let fill: Double
        switch size {
        case .tight: fill = faceOnly ? 0.3 : 0.75
        case .medium: fill = faceOnly ? 0.18 : 0.55
        case .wide: fill = faceOnly ? 0.1 : 0.38
        }
        let biggest = Double(max(subject.width, subject.height))
        let side = min(maxCropSide, max(minCropSide, biggest / fill))
        let s = CGFloat(side)

        var x: CGFloat
        switch style {
        case .leftThird: x = subject.midX - s / 3
        case .centered: x = subject.midX - s / 2
        case .rightThird: x = subject.midX - s * 2 / 3
        }

        var y: CGFloat
        if let face = candidate.faceBox {
            let eyes = face.minY + face.height * 0.4
            y = eyes - s / 3
        } else {
            y = subject.midY - s / 2
        }

        let limit = CGFloat(allowedOverflow) * s
        x = min(max(x, -limit), 1 - s + limit)
        y = min(max(y, -limit), 1 - s + limit)
        let rect = CGRect(x: x, y: y, width: s, height: s)

        var score = candidate.kind.priority * 0.3

        let visible = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let visibleArea = visible.isNull ? 0 : Double(visible.width * visible.height)
        score -= (1 - visibleArea / Double(s * s)) * 2

        if !rect.insetBy(dx: -0.005, dy: -0.005).contains(subject) {
            score -= 1
        }

        for (i, other) in candidates.enumerated() where i != index {
            if rect.intersects(other.box) && !rect.contains(other.box) {
                score -= 0.25
            }
        }

        let relativeWidth = Double(subject.width / s)
        if style == .centered {
            score += relativeWidth > 0.4 ? 0.2 : -0.1
        } else if relativeWidth > 0.5 {
            score -= 0.3
        }

        if let face = candidate.faceBox, Double(face.minY - rect.minY) < 0.05 * side {
            score -= 0.6
        }

        let move = hypot(Double(rect.midX) - 0.5, Double(rect.midY) - 0.5)
        score -= move * 0.6
        score += (side - minCropSide) * 0.3

        return CropChoice(rect: rect, candidateIndex: index, style: style, size: size, score: score)
    }

    // MARK: - Finding subjects

    static func findCandidates(_ image: CGImage) -> [SceneCandidate] {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        var found: [SceneCandidate] = []

        var faceBoxes: [CGRect] = []
        let faces = VNDetectFaceRectanglesRequest()
        if (try? handler.perform([faces])) != nil {
            faceBoxes = (faces.results ?? [])
                .compactMap { $0 as? VNFaceObservation }
                .map { topLeft($0.boundingBox) }
        }
        if let largest = faceBoxes.map({ $0.width * $0.height }).max() {
            faceBoxes = faceBoxes.filter { $0.width * $0.height >= largest * 0.15 }
        }

        var bodyBoxes: [CGRect] = []
        let humans = VNDetectHumanRectanglesRequest()
        humans.upperBodyOnly = false
        if (try? handler.perform([humans])) != nil {
            bodyBoxes = (humans.results ?? [])
                .compactMap { $0 as? VNDetectedObjectObservation }
                .map { topLeft($0.boundingBox) }
        }

        if let firstFace = faceBoxes.first {
            let faceUnion = faceBoxes.dropFirst().reduce(firstFace) { $0.union($1) }
            let bodies = bodyBoxes.filter { body in
                faceBoxes.contains { body.contains(CGPoint(x: $0.midX, y: $0.midY)) }
            }
            var box = faceUnion
            if let firstBody = bodies.first {
                box = bodies.dropFirst().reduce(firstBody) { $0.union($1) }.union(faceUnion)
            }
            let label = faceBoxes.count == 1 ? "person" : "\(faceBoxes.count) people"
            found.append(SceneCandidate(box: box, kind: .faces, label: label, faceBox: faceUnion))
        }

        for body in bodyBoxes where !found.contains(where: { overlaps($0.box, body) }) {
            found.append(SceneCandidate(box: body, kind: .body, label: "person", faceBox: nil))
        }

        let animals = VNRecognizeAnimalsRequest()
        if (try? handler.perform([animals])) != nil {
            for observation in (animals.results ?? []).compactMap({ $0 as? VNRecognizedObjectObservation }) {
                let label = observation.labels.first?.identifier.lowercased() ?? "animal"
                found.append(SceneCandidate(box: topLeft(observation.boundingBox), kind: .animal, label: label, faceBox: nil))
            }
        }

        let objects = VNGenerateObjectnessBasedSaliencyImageRequest()
        if (try? handler.perform([objects])) != nil,
           let observation = objects.results?.first as? VNSaliencyImageObservation {
            for salient in observation.salientObjects ?? [] {
                found.append(SceneCandidate(box: topLeft(salient.boundingBox), kind: .object, label: "object", faceBox: nil))
            }
        }

        if found.isEmpty {
            let attention = VNGenerateAttentionBasedSaliencyImageRequest()
            if (try? handler.perform([attention])) != nil,
               let observation = attention.results?.first as? VNSaliencyImageObservation {
                for salient in observation.salientObjects ?? [] {
                    found.append(SceneCandidate(box: topLeft(salient.boundingBox), kind: .object, label: "area that stands out", faceBox: nil))
                }
            }
        }

        let usable = found.filter {
            let area = $0.box.width * $0.box.height
            return area >= 0.003 && area <= 0.9
        }
        let ranked = usable.sorted { rank($0) > rank($1) }

        var kept: [SceneCandidate] = []
        for candidate in ranked where kept.count < maxCandidates {
            if !kept.contains(where: { overlaps($0.box, candidate.box) }) {
                kept.append(candidate)
            }
        }
        return kept
    }

    static func sceneLabels(_ image: CGImage) -> [String] {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        let classify = VNClassifyImageRequest()
        guard (try? handler.perform([classify])) != nil else { return [] }
        let observations = (classify.results ?? []).compactMap { $0 as? VNClassificationObservation }
        return observations
            .filter { $0.confidence > 0.3 }
            .prefix(4)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    static func aestheticsScore(_ image: CGImage, _ rect: CGRect) -> Double? {
        let visible = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !visible.isNull, visible.width > 0.1, visible.height > 0.1 else { return nil }
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixels = CGRect(x: visible.minX * width,
                            y: visible.minY * height,
                            width: visible.width * width,
                            height: visible.height * height).integral
        guard let cropped = image.cropping(to: pixels) else { return nil }

        let handler = VNImageRequestHandler(cgImage: cropped, orientation: .up, options: [:])
        let request = VNCalculateImageAestheticsScoresRequest()
        guard (try? handler.perform([request])) != nil,
              let observation = request.results?.first as? VNImageAestheticsScoresObservation else { return nil }
        return Double(observation.overallScore)
    }

    // MARK: - Image for the AI model

    // Uses Core Graphics and Core Text only, so it is safe on a background thread.
    static func labeledImage(_ image: CGImage, candidates: [SceneCandidate]) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        let w = CGFloat(width)
        let h = CGFloat(height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let yellow = CGColor(red: 1, green: 0.84, blue: 0, alpha: 1)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, max(18, w / 28), nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]

        for (i, candidate) in candidates.enumerated() {
            // Candidate boxes use a top-left origin; Core Graphics uses bottom-left.
            let box = CGRect(x: candidate.box.minX * w,
                             y: (1 - candidate.box.maxY) * h,
                             width: candidate.box.width * w,
                             height: candidate.box.height * h)
            context.setStrokeColor(yellow)
            context.setLineWidth(max(2, w / 300))
            context.stroke(box)

            let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(i + 1)", attributes: attributes))
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
            let tag = CGRect(x: box.minX,
                             y: box.maxY - (ascent + descent + 4),
                             width: textWidth + 10,
                             height: ascent + descent + 4)
            context.setFillColor(yellow)
            context.fill(tag)
            context.textPosition = CGPoint(x: tag.minX + 5, y: tag.minY + 2 + descent)
            CTLineDraw(line, context)
        }
        return context.makeImage()
    }

    // MARK: - Helpers

    private static func rank(_ candidate: SceneCandidate) -> Double {
        let area = Double(candidate.box.width * candidate.box.height)
        let offCenter = hypot(Double(candidate.box.midX) - 0.5, Double(candidate.box.midY) - 0.5)
        return candidate.kind.priority + min(area, 0.3) * 2 - offCenter * 0.5
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        guard !shared.isNull else { return false }
        let sharedArea = shared.width * shared.height
        let smaller = min(a.width * a.height, b.width * b.height)
        let union = a.width * a.height + b.width * b.height - sharedArea
        return (union > 0 && sharedArea / union > 0.5) || (smaller > 0 && sharedArea / smaller > 0.8)
    }

    private static func topLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
}
