import CoreGraphics
import Foundation

struct RuleResult {
    var answer: CoachAnswer
    var shift: CGVector
}

enum CompositionRules {
    static let horizonTolerance = 1.5
    static let placementTolerance = 0.07
    static let edgeMargin = 0.02

    static func advise(_ facts: SceneFacts) -> CoachAnswer {
        adviseWithShift(facts).answer
    }

    static func adviseWithShift(_ facts: SceneFacts) -> RuleResult {
        let subjectLabel = subjectName(facts)
        let observation = describe(facts)

        func make(_ problem: CoachProblem,
                  _ technique: CoachTechnique,
                  _ move: CoachMove,
                  _ amount: CoachAmount,
                  _ reason: String,
                  shift: CGVector = .zero) -> RuleResult {
            let answer = CoachAnswer(observation: observation,
                                     subject: subjectLabel,
                                     problem: problem,
                                     technique: technique,
                                     move: move,
                                     amount: amount,
                                     reason: reason)
            return RuleResult(answer: answer, shift: shift)
        }

        if let tilt = facts.horizonDegrees, abs(tilt) >= horizonTolerance, abs(tilt) <= 20 {
            let move: CoachMove = tilt > 0 ? .rotateCounterclockwise : .rotateClockwise
            let amount: CoachAmount = abs(tilt) < 3 ? .small : (abs(tilt) < 6 ? .medium : .large)
            return make(.crookedHorizon, .levelHorizon, move, amount,
                        "The horizon is off by \(String(format: "%.1f", abs(tilt)))°, and a level horizon makes the whole photo feel calmer.")
        }

        guard let subject = facts.mainSubject else {
            return make(.noClearSubject, .fillTheFrame, .stepCloser, .medium,
                        "Nothing stands out yet, so get closer to whatever caught your eye.")
        }

        let area = Double(subject.width * subject.height)
        let hasFaces = !facts.faceBoxes.isEmpty

        if hasFaces, Double(subject.minY) < 0.03 {
            return make(.noHeadroom, .headroom, .tiltUp, .small,
                        "The head is touching the top edge; a little space above it looks more natural.",
                        shift: CGVector(dx: 0, dy: 0.08))
        }

        if edgesTouched(subject) >= 3 || area > 0.8 {
            return make(.subjectCutOff, .fillTheFrame, .stepBack, .small,
                        "The subject is pressed against the edges, so give it a little room.")
        }

        if !hasFaces, area < 0.02 {
            let amount: CoachAmount = area < 0.006 ? .large : (area < 0.012 ? .medium : .small)
            return make(.tooMuchEmptySpace, .fillTheFrame, .stepCloser, amount,
                        "The subject is tiny in the frame; getting closer makes it the star.")
        }

        let center = CGPoint(x: subject.midX, y: subject.midY)
        let anchorY = hasFaces ? Double(subject.minY + subject.height * 0.4) : Double(center.y)

        let dx = subject.width < 0.5 ? offset(Double(center.x), targets: [1.0 / 3, 0.5, 2.0 / 3]) : 0
        let dy: Double
        if hasFaces {
            dy = 1.0 / 3 - anchorY
        } else if subject.height < 0.5 {
            dy = offset(Double(center.y), targets: [1.0 / 3, 0.5, 2.0 / 3])
        } else {
            dy = 0
        }

        if max(abs(dx), abs(dy)) >= placementTolerance {
            let technique: CoachTechnique = hasFaces && abs(dy) >= abs(dx) ? .headroom : .ruleOfThirds
            let shift = CGVector(dx: dx, dy: dy)
            if abs(dx) >= abs(dy) {
                let move: CoachMove = dx > 0 ? .panLeft : .panRight
                return make(.subjectPlacement, technique, move, amountFor(dx),
                            "Shifting the subject onto a strong line of the frame gives the photo more balance.",
                            shift: shift)
            } else {
                let move: CoachMove = dy > 0 ? .tiltUp : .tiltDown
                let reason = hasFaces
                    ? "Putting the eyes near the upper third line gives the face the right amount of headroom."
                    : "Moving the subject onto a strong line of the frame gives the photo more balance."
                return make(.subjectPlacement, technique, move, amountFor(dy), reason, shift: shift)
            }
        }

        if let clutter = facts.otherSubjects.first(where: { Double($0.width * $0.height) < 0.05 && edgesTouched($0) > 0 }) {
            let move: CoachMove
            let nudge: CGVector
            if Double(clutter.minX) < edgeMargin {
                move = .panRight
                nudge = CGVector(dx: -0.06, dy: 0)
            } else if Double(clutter.maxX) > 1 - edgeMargin {
                move = .panLeft
                nudge = CGVector(dx: 0.06, dy: 0)
            } else if Double(clutter.minY) < edgeMargin {
                move = .tiltDown
                nudge = CGVector(dx: 0, dy: -0.06)
            } else {
                move = .tiltUp
                nudge = CGVector(dx: 0, dy: 0.06)
            }
            return make(.edgeClutter, .negativeSpace, move, .small,
                        "Something small at the edge pulls the eye away; nudge the frame to drop it.",
                        shift: nudge)
        }

        if facts.brightness < 0.18 || facts.shadowClipping > 0.25 {
            return make(.tooDark, techniqueThatFits(facts), .holdStill, .small,
                        "The framing works, but the photo is dark; try raising exposure a little.")
        }

        if facts.brightness > 0.82 || facts.highlightClipping > 0.15 {
            return make(.tooBright, techniqueThatFits(facts), .holdStill, .small,
                        "The framing works, but bright areas are blowing out; try lowering exposure a little.")
        }

        return make(.noProblem, techniqueThatFits(facts), .holdStill, .small,
                    "The subject sits well and the frame is balanced, so take the shot.")
    }

    private static func offset(_ value: Double, targets: [Double]) -> Double {
        let nearest = targets.min { abs($0 - value) < abs($1 - value) } ?? 0.5
        return nearest - value
    }

    private static func amountFor(_ distance: Double) -> CoachAmount {
        let size = abs(distance)
        if size < 0.12 { return .small }
        if size < 0.2 { return .medium }
        return .large
    }

    private static func edgesTouched(_ box: CGRect) -> Int {
        var count = 0
        if Double(box.minX) < edgeMargin { count += 1 }
        if Double(box.maxX) > 1 - edgeMargin { count += 1 }
        if Double(box.minY) < edgeMargin { count += 1 }
        if Double(box.maxY) > 1 - edgeMargin { count += 1 }
        return count
    }

    private static func techniqueThatFits(_ facts: SceneFacts) -> CoachTechnique {
        guard let subject = facts.mainSubject else { return .fillTheFrame }
        let area = Double(subject.width * subject.height)
        if area < 0.06 { return .negativeSpace }
        if area > 0.5 { return .fillTheFrame }
        if abs(Double(subject.midX) - 0.5) < 0.06 { return .centeredSymmetry }
        if !facts.faceBoxes.isEmpty { return .headroom }
        return .ruleOfThirds
    }

    private static func subjectName(_ facts: SceneFacts) -> String {
        switch facts.faceBoxes.count {
        case 0: return facts.mainSubject == nil ? "unclear" : "main subject"
        case 1: return "person"
        default: return "people"
        }
    }

    private static func describe(_ facts: SceneFacts) -> String {
        var parts: [String] = []
        if let subject = facts.mainSubject {
            parts.append("Subject at x \(SceneFacts.fmt(Double(subject.midX))), y \(SceneFacts.fmt(Double(subject.midY)))")
        } else {
            parts.append("No clear subject")
        }
        if let tilt = facts.horizonDegrees {
            parts.append("horizon \(String(format: "%+.1f", tilt))°")
        }
        parts.append("brightness \(SceneFacts.fmt(facts.brightness))")
        return parts.joined(separator: ", ")
    }
}
