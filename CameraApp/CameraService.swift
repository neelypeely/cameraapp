import AVFoundation
import Photos
import UIKit

final class CameraService: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let readout = LiveReadout()

    @Published var permissionDenied = false
    @Published var zoomOptions: [Double] = [1]
    @Published var displayZoom: Double = 1
    @Published var megapixelOptions: [Int] = []
    @Published var selectedMegapixels: Int = 48

    @Published var manualExposure = false
    @Published var iso: Float = 100
    @Published var shutterSeconds: Double = 1.0 / 60
    @Published var isoMin: Float = 25
    @Published var isoMax: Float = 3200
    @Published var shutterMin: Double = 1.0 / 8000
    @Published var shutterMax: Double = 1.0 / 3
    @Published var focusSupported = false
    @Published var manualFocus = false
    @Published var lensPosition: Float = 0.5
    @Published var whiteBalanceSupported = false
    @Published var manualWhiteBalance = false
    @Published var temperature: Float = 5000
    @Published var tint: Float = 0

    private struct ManualState {
        var exposure = false
        var iso: Float = 100
        var duration = 1.0 / 60
        var focus = false
        var lens: Float = 0.5
        var balance = false
        var temperature: Float = 5000
        var tint: Float = 0
    }

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let frameQueue = DispatchQueue(label: "camera.frame.queue", qos: .userInitiated)
    var onFrame: ((CVPixelBuffer) -> Void)?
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
    private var manual = ManualState()
    private var readoutTimer: DispatchSourceTimer?

    private let opticsLock = NSLock()
    private var opticsDevice: AVCaptureDevice?

    private static let longestShutter = 1.0
    private static let temperatureLimits: (low: Float, high: Float) = (2000, 10000)
    private static let tintLimit: Float = 150

    var shutterPosition: Double {
        guard shutterMax > shutterMin, shutterSeconds > 0 else { return 0 }
        let clamped = min(max(shutterSeconds, shutterMin), shutterMax)
        return log(clamped / shutterMin) / log(shutterMax / shutterMin)
    }

    var currentOptics: CameraOptics {
        opticsLock.lock()
        let device = opticsDevice
        opticsLock.unlock()
        guard let device else { return .fallback }
        return CameraOptics(fieldOfView: Double(device.activeFormat.videoFieldOfView),
                            zoomFactor: Double(device.videoZoomFactor))
    }

    private func publishDevice(_ device: AVCaptureDevice?) {
        opticsLock.lock()
        opticsDevice = device
        opticsLock.unlock()
    }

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
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }
        session.commitConfiguration()
        configureFrameConnection()

        virtualCamera = virtual
        mainCamera = main
        activeDevice = first
        publishDevice(first)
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
        startReadout()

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
            publishDevice(target)
        } else if let oldInput {
            session.addInput(oldInput)
        }
        session.commitConfiguration()
        configureFrameConnection()
    }

    private func configureFrameConnection() {
        guard let connection = videoOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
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

        configureZoom(for: camera)
        applyManualState()
        applyExposureBias()
    }

    private static let zoomStops: [Double] = [0.5, 1, 2, 5, 10]

    private func configureZoom(for camera: AVCaptureDevice) {
        let hasUltraWide = camera.constituentDevices.contains {
            $0.deviceType == .builtInUltraWideCamera
        }
        let switches = camera.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue }
        let multiplier = hasUltraWide ? (switches.first ?? 1) : 1

        let minZoom = camera.minAvailableVideoZoomFactor / multiplier
        let maxZoom = min(camera.maxAvailableVideoZoomFactor / multiplier, 10)
        let matching = Self.zoomStops.filter { $0 >= minZoom - 0.01 && $0 <= maxZoom + 0.01 }
        let zoomList = matching.isEmpty ? [1.0] : matching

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
        guard let device = activeDevice, !manual.exposure else { return }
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

    private func clampedDuration(_ seconds: Double, on device: AVCaptureDevice) -> CMTime {
        let format = device.activeFormat
        let low = format.minExposureDuration.seconds
        let high = min(format.maxExposureDuration.seconds, Self.longestShutter)
        let value = min(max(seconds, low), max(low, high))
        return CMTime(seconds: value, preferredTimescale: 1_000_000_000)
    }

    private func clampedGains(_ gains: AVCaptureDevice.WhiteBalanceGains,
                              on device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
        var result = gains
        let limit = device.maxWhiteBalanceGain
        result.redGain = min(max(result.redGain, 1), limit)
        result.greenGain = min(max(result.greenGain, 1), limit)
        result.blueGain = min(max(result.blueGain, 1), limit)
        return result
    }

    private func applyManualState() {
        guard let device = activeDevice else { return }
        let format = device.activeFormat

        let isoLow = format.minISO
        let isoHigh = max(format.maxISO, isoLow + 1)
        let shutterLow = format.minExposureDuration.seconds
        let shutterHigh = max(min(format.maxExposureDuration.seconds, Self.longestShutter), shutterLow * 2)
        let canFocus = device.isLockingFocusWithCustomLensPositionSupported
        let canBalance = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported

        if !canFocus { manual.focus = false }
        if !canBalance { manual.balance = false }

        if manual.exposure { applyCustomExposure() }
        if manual.focus { applyLensPosition() }
        if manual.balance { applyWhiteBalance() }

        let focusOn = manual.focus
        let balanceOn = manual.balance

        DispatchQueue.main.async {
            self.isoMin = isoLow
            self.isoMax = isoHigh
            self.shutterMin = shutterLow
            self.shutterMax = shutterHigh
            self.iso = min(max(self.iso, isoLow), isoHigh)
            self.shutterSeconds = min(max(self.shutterSeconds, shutterLow), shutterHigh)
            self.focusSupported = canFocus
            self.whiteBalanceSupported = canBalance
            self.manualFocus = focusOn
            self.manualWhiteBalance = balanceOn
        }
    }

    private func applyCustomExposure() {
        guard let device = activeDevice, device.isExposureModeSupported(.custom) else { return }
        let format = device.activeFormat
        let isoValue = min(max(manual.iso, format.minISO), format.maxISO)
        let duration = clampedDuration(manual.duration, on: device)
        do {
            try device.lockForConfiguration()
            device.setExposureModeCustom(duration: duration, iso: isoValue, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {}
    }

    func setManualExposure(_ on: Bool) {
        manualExposure = on
        sessionQueue.async {
            guard let device = self.activeDevice else { return }
            self.manual.exposure = on
            if on {
                let format = device.activeFormat
                let startISO = min(max(device.iso, format.minISO), format.maxISO)
                let startDuration = self.clampedDuration(device.exposureDuration.seconds, on: device)
                self.manual.iso = startISO
                self.manual.duration = startDuration.seconds
                DispatchQueue.main.async {
                    self.iso = startISO
                    self.shutterSeconds = startDuration.seconds
                }
                self.applyCustomExposure()
            } else {
                do {
                    try device.lockForConfiguration()
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    device.unlockForConfiguration()
                } catch {}
                self.applyExposureBias()
            }
        }
    }

    func setISO(_ value: Float) {
        iso = value
        sessionQueue.async {
            self.manual.iso = value
            if self.manual.exposure { self.applyCustomExposure() }
        }
    }

    func setShutterPosition(_ position: Double) {
        guard shutterMax > shutterMin else { return }
        let fraction = min(max(position, 0), 1)
        let seconds = shutterMin * pow(shutterMax / shutterMin, fraction)
        shutterSeconds = seconds
        sessionQueue.async {
            self.manual.duration = seconds
            if self.manual.exposure { self.applyCustomExposure() }
        }
    }

    private func applyLensPosition() {
        guard let device = activeDevice else { return }
        do {
            try device.lockForConfiguration()
            device.setFocusModeLocked(lensPosition: manual.lens, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {}
    }

    func setManualFocus(_ on: Bool) {
        manualFocus = on
        sessionQueue.async {
            guard let device = self.activeDevice,
                  device.isLockingFocusWithCustomLensPositionSupported else { return }
            self.manual.focus = on
            if on {
                let start = min(max(device.lensPosition, 0), 1)
                self.manual.lens = start
                DispatchQueue.main.async { self.lensPosition = start }
                self.applyLensPosition()
            } else {
                do {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    device.unlockForConfiguration()
                } catch {}
            }
        }
    }

    func setLensPosition(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        lensPosition = clamped
        sessionQueue.async {
            self.manual.lens = clamped
            if self.manual.focus { self.applyLensPosition() }
        }
    }

    private func applyWhiteBalance() {
        guard let device = activeDevice,
              device.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
        let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: manual.temperature,
                                                                          tint: manual.tint)
        let gains = clampedGains(device.deviceWhiteBalanceGains(for: values), on: device)
        do {
            try device.lockForConfiguration()
            device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            device.unlockForConfiguration()
        } catch {}
    }

    func setManualWhiteBalance(_ on: Bool) {
        manualWhiteBalance = on
        sessionQueue.async {
            guard let device = self.activeDevice,
                  device.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
            self.manual.balance = on
            if on {
                let gains = self.clampedGains(device.deviceWhiteBalanceGains, on: device)
                let values = device.temperatureAndTintValues(for: gains)
                let startTemperature = min(max(values.temperature, Self.temperatureLimits.low),
                                           Self.temperatureLimits.high)
                let startTint = min(max(values.tint, -Self.tintLimit), Self.tintLimit)
                self.manual.temperature = startTemperature
                self.manual.tint = startTint
                DispatchQueue.main.async {
                    self.temperature = startTemperature
                    self.tint = startTint
                }
                self.applyWhiteBalance()
            } else {
                do {
                    try device.lockForConfiguration()
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                    device.unlockForConfiguration()
                } catch {}
            }
        }
    }

    func setWhiteBalance(temperature newTemperature: Float, tint newTint: Float) {
        let clampedTemperature = min(max(newTemperature, Self.temperatureLimits.low), Self.temperatureLimits.high)
        let clampedTint = min(max(newTint, -Self.tintLimit), Self.tintLimit)
        temperature = clampedTemperature
        tint = clampedTint
        sessionQueue.async {
            self.manual.temperature = clampedTemperature
            self.manual.tint = clampedTint
            if self.manual.balance { self.applyWhiteBalance() }
        }
    }

    private func startReadout() {
        guard readoutTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            let isoNow = Int(device.iso.rounded())
            let secondsNow = device.exposureDuration.seconds
            let focusingNow = device.isAdjustingFocus
            DispatchQueue.main.async {
                if self.readout.iso != isoNow { self.readout.iso = isoNow }
                if self.readout.shutterSeconds != secondsNow { self.readout.shutterSeconds = secondsNow }
                if self.readout.isFocusing != focusingNow { self.readout.isFocusing = focusingNow }
            }
        }
        timer.resume()
        readoutTimer = timer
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

    func snapZoomToNearestStop() {
        guard let nearest = zoomOptions.min(by: { abs($0 - displayZoom) < abs($1 - displayZoom) }),
              abs(nearest - displayZoom) < 0.12,
              abs(nearest - displayZoom) > 0.005 else { return }
        setZoom(nearest)
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let handler = onFrame,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        handler(buffer)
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
