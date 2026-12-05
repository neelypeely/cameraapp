import AVFoundation
import Photos
import UIKit

final class CameraService: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()

    @Published var permissionDenied = false
    @Published var zoomOptions: [Double] = [1]
    @Published var displayZoom: Double = 1
    @Published var megapixelOptions: [Int] = []
    @Published var selectedMegapixels: Int = 48

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var virtualCamera: AVCaptureDevice?
    private var mainCamera: AVCaptureDevice?
    private var activeDevice: AVCaptureDevice?
    private var activeInput: AVCaptureDeviceInput?
    private var isConfigured = false
    private var zoomMultiplier: Double = 1
    private var minDisplayZoom: Double = 1
    private var maxDisplayZoom: Double = 1
    private var virtualSizes: [Int: CMVideoDimensions] = [:]
    private var mainSizes: [Int: CMVideoDimensions] = [:]
    private var chosenMegapixels = 48
    private var exposureBias: Float = 0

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

    private static func bestVirtualCamera() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera
        ]
        for type in types {
            if let camera = AVCaptureDevice.default(type, for: .video, position: .back) {
                return camera
            }
        }
        return nil
    }

    private static func megapixels(of dims: CMVideoDimensions) -> Int {
        Int(Double(Int(dims.width) * Int(dims.height)) / 1_000_000)
    }

    private static func isFourThree(_ dims: CMVideoDimensions) -> Bool {
        Int(dims.width) * 3 == Int(dims.height) * 4
    }

    private static func sizes(from list: [CMVideoDimensions]) -> [Int: CMVideoDimensions] {
        var map: [Int: CMVideoDimensions] = [:]
        for dims in list where isFourThree(dims) {
            let mp = megapixels(of: dims)
            if mp == 12 || mp == 48 { map[mp] = dims }
        }
        return map
    }

    private func dimensions(for megapixels: Int, on camera: AVCaptureDevice) -> CMVideoDimensions? {
        camera.activeFormat.supportedMaxPhotoDimensions.first {
            Self.isFourThree($0) && Self.megapixels(of: $0) == megapixels
        }
    }

    private func configure() {
        let virtual = Self.bestVirtualCamera()
        let main = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)

        guard let first = virtual ?? main,
              let input = try? AVCaptureDeviceInput(device: first) else { return }

        session.beginConfiguration()
        session.sessionPreset = .photo

        guard session.canAddInput(input), session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        session.addOutput(photoOutput)
        session.commitConfiguration()

        virtualCamera = virtual
        mainCamera = main
        activeDevice = first
        activeInput = input
        isConfigured = true

        if let virtual {
            virtualSizes = Self.sizes(from: virtual.activeFormat.supportedMaxPhotoDimensions)
        }
        if let main {
            mainSizes = Self.sizes(from: main.formats.flatMap { $0.supportedMaxPhotoDimensions })
        }

        let options = Set(virtualSizes.keys).union(mainSizes.keys).sorted()

        if options.contains(48) {
            chosenMegapixels = 48
        } else if options.contains(12) {
            chosenMegapixels = 12
        } else {
            chosenMegapixels = options.first ?? 12
        }

        if virtualSizes[chosenMegapixels] == nil, mainSizes[chosenMegapixels] != nil {
            switchDevice(toMain: true)
        }

        refreshForActiveDevice()

        let chosen = chosenMegapixels
        DispatchQueue.main.async {
            self.megapixelOptions = options
            self.selectedMegapixels = chosen
        }
    }

    private func switchDevice(toMain: Bool) {
        guard let target = toMain ? mainCamera : virtualCamera,
              let current = activeDevice,
              target !== current,
              let newInput = try? AVCaptureDeviceInput(device: target) else { return }

        if let safe = dimensions(for: 12, on: current) {
            photoOutput.maxPhotoDimensions = safe
        }

        let oldInput = activeInput
        session.beginConfiguration()
        if let oldInput { session.removeInput(oldInput) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            activeInput = newInput
            activeDevice = target
        } else if let oldInput {
            session.addInput(oldInput)
        }
        session.commitConfiguration()
    }

    private func refreshForActiveDevice() {
        guard let camera = activeDevice else { return }

        if dimensions(for: chosenMegapixels, on: camera) == nil {
            chosenMegapixels = 12
            DispatchQueue.main.async { self.selectedMegapixels = 12 }
        }

        if let dims = dimensions(for: chosenMegapixels, on: camera) {
            photoOutput.maxPhotoDimensions = dims
        }

        configureZoom(for: camera, lockToOneX: chosenMegapixels > 12)
        applyExposureBias()
    }

    private func configureZoom(for camera: AVCaptureDevice, lockToOneX: Bool) {
        let hasUltraWide = camera.constituentDevices.contains {
            $0.deviceType == .builtInUltraWideCamera
        }
        let switches = camera.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue }
        let multiplier = hasUltraWide ? (switches.first ?? 1) : 1
        let extraSwitches = hasUltraWide ? Array(switches.dropFirst()) : switches

        var minZoom = camera.minAvailableVideoZoomFactor / multiplier
        var maxZoom = min(camera.maxAvailableVideoZoomFactor / multiplier, 10)
        var zoomList: [Double]

        if lockToOneX {
            minZoom = 1
            maxZoom = 1
            zoomList = [1]
        } else {
            var options: Set<Double> = [1]
            if hasUltraWide { options.insert(0.5) }
            for factor in extraSwitches { options.insert((factor / multiplier).rounded()) }
            if maxZoom >= 2 { options.insert(2) }
            let low = minZoom
            let high = maxZoom
            zoomList = options.filter { $0 >= low - 0.01 && $0 <= high + 0.01 }.sorted()
        }

        do {
            try camera.lockForConfiguration()
            camera.videoZoomFactor = multiplier
            camera.unlockForConfiguration()
        } catch {}

        let finalMin = minZoom
        let finalMax = maxZoom
        let finalList = zoomList
        DispatchQueue.main.async {
            self.zoomMultiplier = multiplier
            self.minDisplayZoom = finalMin
            self.maxDisplayZoom = finalMax
            self.zoomOptions = finalList
            self.displayZoom = 1
        }
    }

    private func applyExposureBias() {
        guard let device = activeDevice else { return }
        let clamped = min(max(exposureBias, device.minExposureTargetBias), device.maxExposureTargetBias)
        do {
            try device.lockForConfiguration()
            device.setExposureTargetBias(clamped, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {}
    }

    func setExposureBias(_ value: Double) {
        sessionQueue.async {
            self.exposureBias = Float(value)
            self.applyExposureBias()
        }
    }

    func setZoom(_ requested: Double, animated: Bool = true) {
        let target = min(max(requested, minDisplayZoom), maxDisplayZoom)
        displayZoom = target
        let factor = target * zoomMultiplier

        sessionQueue.async {
            guard let device = self.activeDevice else { return }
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
        sessionQueue.async {
            self.chosenMegapixels = value
            let needsMain = self.virtualCamera == nil || self.virtualSizes[value] == nil
            self.switchDevice(toMain: needsMain)
            self.refreshForActiveDevice()
        }
    }

    func capturePhoto() {
        sessionQueue.async {
            guard let camera = self.activeDevice else { return }

            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }

            if let dims = self.dimensions(for: self.chosenMegapixels, on: camera) {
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
