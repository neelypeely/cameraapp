import AVFoundation
import Photos
import UIKit

final class LiveReadout: ObservableObject {
    @Published var iso = 0.0
    @Published var shutterSeconds = 0.0
    @Published var isFocusing = false
    @Published var lensPosition = 0.5
    @Published var temperature = 5000.0
    @Published var tint = 0.0
}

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
    @Published var isoStops = CameraStops.isoStops(lowest: 50, highest: 3200)
    @Published var shutterStops = CameraStops.shutterStops(shortest: 1.0 / 8000, longest: 1.0 / 3)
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

    private static func stops(for device: AVCaptureDevice) -> (iso: [CameraStop], shutter: [CameraStop]) {
        let format = device.activeFormat
        let iso = CameraStops.isoStops(lowest: Double(format.minISO), highest: Double(format.maxISO))
        let shutter = CameraStops.shutterStops(shortest: format.minExposureDuration.seconds,
                                               longest: min(format.maxExposureDuration.seconds, longestShutter))
        return (iso, shutter)
    }

    private static func snappedISO(_ value: Double, in stops: [CameraStop]) -> Float {
        Float(CameraStops.nearest(value, in: stops.map(\.value)))
    }

    private static func snappedShutter(_ seconds: Double, in stops: [CameraStop]) -> Double {
        CameraStops.nearest(seconds, in: stops.map(\.value))
    }

    private static func snappedTemperature(_ value: Float) -> Float {
        Float(CameraStops.kelvinValues[CameraStops.nearestKelvinIndex(Double(value))])
    }

    private static func snappedTint(_ value: Float) -> Float {
        Float(CameraStops.tintValues[CameraStops.nearestTintIndex(Double(value))])
    }

    private static func snappedLens(_ value: Float) -> Float {
        let steps = Float(CameraStops.focusSteps)
        return (min(max(value, 0), 1) * steps).rounded() / steps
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
        let stops = Self.stops(for: device)
        manual.iso = Self.snappedISO(Double(manual.iso), in: stops.iso)
        manual.duration = Self.snappedShutter(manual.duration, in: stops.shutter)
        let canFocus = device.isLockingFocusWithCustomLensPositionSupported
        let canBalance = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported

        if !canFocus { manual.focus = false }
        if !canBalance { manual.balance = false }

        if manual.exposure { applyCustomExposure() }
        if manual.focus { applyLensPosition() }
        if manual.balance { applyWhiteBalance() }

        let focusOn = manual.focus
        let balanceOn = manual.balance
        let isoNow = manual.iso
        let durationNow = manual.duration

        DispatchQueue.main.async {
            self.isoStops = stops.iso
            self.shutterStops = stops.shutter
            self.iso = isoNow
            self.shutterSeconds = durationNow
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

    // Manual starts from the values the dials show, so a quick second drag can't be overwritten.
    func setManualExposure(_ on: Bool, iso startISO: Double, shutter startShutter: Double) {
        manualExposure = on
        let isoValue = Self.snappedISO(startISO, in: isoStops)
        let duration = Self.snappedShutter(startShutter, in: shutterStops)
        if on {
            iso = isoValue
            shutterSeconds = duration
        }
        sessionQueue.async {
            guard let device = self.activeDevice else { return }
            self.manual.exposure = on
            if on {
                self.manual.iso = isoValue
                self.manual.duration = duration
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

    func setISO(_ value: Double) {
        let snapped = Self.snappedISO(value, in: isoStops)
        iso = snapped
        sessionQueue.async {
            self.manual.iso = snapped
            if self.manual.exposure { self.applyCustomExposure() }
        }
    }

    func setShutter(_ value: Double) {
        let seconds = Self.snappedShutter(value, in: shutterStops)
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

    func setManualFocus(_ on: Bool, lens startLens: Double) {
        manualFocus = on
        let start = Self.snappedLens(Float(startLens))
        if on { lensPosition = start }
        sessionQueue.async {
            guard let device = self.activeDevice,
                  device.isLockingFocusWithCustomLensPositionSupported else { return }
            self.manual.focus = on
            if on {
                self.manual.lens = start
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
        let clamped = Self.snappedLens(value)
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

    func setManualWhiteBalance(_ on: Bool, temperature startTemperature: Double, tint startTint: Double) {
        manualWhiteBalance = on
        let kelvin = Self.snappedTemperature(Float(startTemperature))
        let tintValue = Self.snappedTint(Float(startTint))
        if on {
            temperature = kelvin
            tint = tintValue
        }
        sessionQueue.async {
            guard let device = self.activeDevice,
                  device.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
            self.manual.balance = on
            if on {
                self.manual.temperature = kelvin
                self.manual.tint = tintValue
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
        let clampedTemperature = Self.snappedTemperature(newTemperature)
        let clampedTint = Self.snappedTint(newTint)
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
            let isoNow = Double(device.iso)
            let secondsNow = device.exposureDuration.seconds
            let focusingNow = device.isAdjustingFocus
            let lensNow = Double(device.lensPosition)
            let balance = device.temperatureAndTintValues(for: self.clampedGains(device.deviceWhiteBalanceGains, on: device))
            let temperatureNow = Double(balance.temperature)
            let tintNow = Double(balance.tint)
            DispatchQueue.main.async {
                let r = self.readout
                if r.iso != isoNow { r.iso = isoNow }
                if r.shutterSeconds != secondsNow { r.shutterSeconds = secondsNow }
                if r.isFocusing != focusingNow { r.isFocusing = focusingNow }
                if abs(r.lensPosition - lensNow) > 0.004 { r.lensPosition = lensNow }
                if abs(r.temperature - temperatureNow) > 25 { r.temperature = temperatureNow }
                if abs(r.tint - tintNow) > 2 { r.tint = tintNow }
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
