import Foundation

struct CameraOptics {
    var fieldOfView: Double
    var zoomFactor: Double

    static let fallback = CameraOptics(fieldOfView: 70, zoomFactor: 1)
}
