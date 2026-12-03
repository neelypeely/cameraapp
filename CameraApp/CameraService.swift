import AVFoundation
import Photos
import UIKit

final class CameraService: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()

    @Published var permissionDenied = false
    @Published var zoomOptions: [Double] = [1]
    @Published var displayZoom: Double = 1
    @Published var megapixelOptions: [Int] = []
    @Published var selectedMegapixels: Int = 12

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var device: AVCaptureDevice?
    private var isConfigured = false
    private var zoomMultiplier: Double = 1
    private var minDisplayZoom: Double = 1
    private var maxDisplayZoom: Double = 1
    private var dimensionsByMegapixels: [Int: CMVideoDimensions] = [:]
    private var chosenMegapixels = 12

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { self.permissionDenied = !granted }
                if granted { self.run() }
            }
        default:
            permissionDenied = true
        }
    }

    private func run() {
        sessionQueue.async {
            if !self.isConfigured { self.configure() }
            if self.isConfigured && !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private static func bestBackCamera() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        for type in types {
            if let camera = AVCaptureDevice.default(type, for: .video, position: .back) {
                return camera
            }
        }
        return nil
    }

    private func configure() {
        guard let camera = Self.bestBackCamera(),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard session.canAddInput(input), session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        session.addOutput(photoOutput)
        session.commitConfiguration()

        device = camera
        isConfigured = true
        readCapabilities(of: camera)
    }

    private func readCapabilities(of camera: AVCaptureDevice) {
        let supported = camera.activeFormat.supportedMaxPhotoDimensions

        var map: [Int: CMVideoDimensions] = [:]
        for dims in supported {
            let megapixels = Int(Double(Int(dims.width) * Int(dims.height)) / 1_000_000)
            if megapixels >= 8 { map[megapixels] = dims }
        }
        dimensionsByMegapixels = map

        if let biggest = supported.max(by: {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }) {
            photoOutput.maxPhotoDimensions = biggest
        }

        let megapixelList = map.keys.sorted()
        let defaultMegapixels = megapixelList.contains(12) ? 12 : (megapixelList.first ?? 12)
        chosenMegapixels = defaultMegapixels

        let hasUltraWide = camera.constituentDevices.contains {
            $0.deviceType == .builtInUltraWideCamera
        }
        let switches = camera.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue }
        let multiplier = hasUltraWide ? (switches.first ?? 1) : 1
        let minZoom = camera.minAvailableVideoZoomFactor / multiplier
        let maxZoom = min(camera.maxAvailableVideoZoomFactor / multiplier, 10)

        var options: Set<Double> = [1]
        if hasUltraWide { options.insert(0.5) }
        for factor in switches.dropFirst() { options.insert((factor / multiplier).rounded()) }
        if maxZoom >= 2 { options.insert(2) }
        let zoomList = options.filter { $0 >= minZoom - 0.01 && $0 <= maxZoom + 0.01 }.sorted()

        do {
            try camera.lockForConfiguration()
            camera.videoZoomFactor = multiplier
            camera.unlockForConfiguration()
        } catch {}

        DispatchQueue.main.async {
            self.zoomMultiplier = multiplier
            self.minDisplayZoom = minZoom
            self.maxDisplayZoom = maxZoom
            self.zoomOptions = zoomList
            self.displayZoom = 1
            self.megapixelOptions = megapixelList
            self.selectedMegapixels = defaultMegapixels
        }
    }

    func setZoom(_ requested: Double, animated: Bool = true) {
        let target = min(max(requested, minDisplayZoom), maxDisplayZoom)
        displayZoom = target
        let factor = target * zoomMultiplier

        sessionQueue.async {
            guard let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                if animated {
                    device.ramp(toVideoZoomFactor: factor, withRate: 6)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = factor
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func setMegapixels(_ value: Int) {
        selectedMegapixels = value
        sessionQueue.async { self.chosenMegapixels = value }
    }

    func capturePhoto() {
        sessionQueue.async {
            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }

            if let dims = self.dimensionsByMegapixels[self.chosenMegapixels] {
                settings.maxPhotoDimensions = dims
            }

            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }

            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else { return }

        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }, completionHandler: nil)
    }
}
