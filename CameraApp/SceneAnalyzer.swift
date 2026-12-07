import Vision
import CoreGraphics
import Foundation

struct SceneFacts {
    var subjectBoxes: [CGRect] = []
    var faceBoxes: [CGRect] = []
    var horizonDegrees: Double?
    var brightness: Double = 0.5
    var shadowClipping: Double = 0
    var highlightClipping: Double = 0
    var blackPoint: Double = 0
    var whitePoint: Double = 1
    var qualityScore: Double?
    var isUtility = false

    var mainSubject: CGRect? {
        if !faceBoxes.isEmpty {
            return faceBoxes.dropFirst().reduce(faceBoxes[0]) { $0.union($1) }
        }
        return subjectBoxes.max { $0.width * $0.height < $1.width * $1.height }
    }

    var otherSubjects: [CGRect] {
        guard let main = mainSubject else { return subjectBoxes }
        return subjectBoxes.filter { !$0.intersects(main) }
    }

    var promptText: String {
        var lines = ["Measurements from the camera's vision system. Positions are fractions of the frame: x goes from 0 at the left edge to 1 at the right edge, y goes from 0 at the top to 1 at the bottom."]

        if let box = mainSubject {
            let kind = faceBoxes.isEmpty ? "Main subject" : "Faces (as a group)"
            lines.append("- \(kind): center at x \(Self.fmt(Double(box.midX))), y \(Self.fmt(Double(box.midY))); covers \(Self.percent(Double(box.width * box.height))) of the frame.")
        } else {
            lines.append("- No clear main subject was found.")
        }

        lines.append("- Faces found: \(faceBoxes.count).")

        if let h = horizonDegrees, abs(h) >= 0.5 {
            let side = h > 0 ? "rises toward the right" : "rises toward the left"
            lines.append("- Horizon: tilted \(String(format: "%.1f", abs(h))) degrees; it \(side).")
        } else if horizonDegrees != nil {
            lines.append("- Horizon: level.")
        } else {
            lines.append("- Horizon: none detected.")
        }

        lines.append("- Brightness: average \(Self.fmt(brightness)) on a 0 to 1 scale; \(Self.percent(shadowClipping)) of the photo is pure black and \(Self.percent(highlightClipping)) is pure white.")

        if let q = qualityScore {
            lines.append("- Apple photo quality score: \(Self.fmt(q)) on a scale from -1 (poor) to 1 (excellent).")
        }

        return lines.joined(separator: "\n")
    }

    static func fmt(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

enum SceneAnalyzer {
    static func analyze(_ image: CGImage, live: Bool = false) -> SceneFacts {
        var facts = SceneFacts()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])

        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        if (try? handler.perform([saliency])) != nil,
           let observation = saliency.results?.first as? VNSaliencyImageObservation {
            facts.subjectBoxes = (observation.salientObjects ?? []).map { topLeft($0.boundingBox) }
        }

        let faces = VNDetectFaceRectanglesRequest()
        if (try? handler.perform([faces])) != nil {
            let found = (faces.results ?? []).compactMap { $0 as? VNFaceObservation }
            facts.faceBoxes = found.map { topLeft($0.boundingBox) }
        }

        let horizon = VNDetectHorizonRequest()
        if !live, (try? handler.perform([horizon])) != nil,
           let observation = horizon.results?.first as? VNHorizonObservation {
            facts.horizonDegrees = Double(observation.angle) * 180 / .pi
        }

        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        if !live, (try? handler.perform([aesthetics])) != nil,
           let observation = aesthetics.results?.first as? VNImageAestheticsScoresObservation {
            facts.qualityScore = Double(observation.overallScore)
            facts.isUtility = observation.isUtility
        }

        measureLight(image, into: &facts)
        return facts
    }

    private static func topLeft(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    private static func measureLight(_ image: CGImage, into facts: inout SceneFacts) {
        let width = 128
        let height = max(1, Int(Double(image.height) / Double(max(image.width, 1)) * Double(width)))
        var histogram = [Int](repeating: 0, count: 256)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        let drew: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return }

        var total = 0.0
        let count = width * height
        for i in 0..<count {
            let r = Double(pixels[i * 4])
            let g = Double(pixels[i * 4 + 1])
            let b = Double(pixels[i * 4 + 2])
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            total += luma
            histogram[min(255, Int(luma))] += 1
        }

        let n = Double(count)
        facts.brightness = total / n / 255
        facts.shadowClipping = Double(histogram[0...4].reduce(0, +)) / n
        facts.highlightClipping = Double(histogram[251...255].reduce(0, +)) / n
        facts.blackPoint = percentile(histogram, total: count, fraction: 0.01)
        facts.whitePoint = percentile(histogram, total: count, fraction: 0.99)
    }

    private static func percentile(_ histogram: [Int], total: Int, fraction: Double) -> Double {
        let target = Int(Double(total) * fraction)
        var running = 0
        for (level, amount) in histogram.enumerated() {
            running += amount
            if running > target { return Double(level) / 255 }
        }
        return 1
    }
}
