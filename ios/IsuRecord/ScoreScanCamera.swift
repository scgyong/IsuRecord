import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UIKit

/// Produces the displayed image and OCR coordinates from the same oriented pixels.
final class ScoreScanCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Failure: Error {
        case permission, unavailable
    }

    typealias FrameHandler = @MainActor @Sendable (CGImage, CGImage?, Int, UUID) -> Void
    typealias ScoreHandler = @MainActor @Sendable (ScoreDetections, [OCRScore?], UUID) -> Void

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.isugame.isurecord.capture")
    private let analysisQueue = DispatchQueue(label: "com.isugame.isurecord.scoreOCR", qos: .userInitiated)
    private let context = CIContext()
    private var configured = false
    private var captureDevice: AVCaptureDevice?
    private var activeLens: AVCaptureDevice.DeviceType?
    private var runningID: UUID?
    private var orientation: CGImagePropertyOrientation = .right
    private var table = ScoreTable.rex
    private var fillAspect: CGFloat?
    private var lastFrame = 0.0
    private var lastAnalysis = 0.0
    private var analysisBusy = false
    private var panelRevision = 0
    private var observations = ScoreObservations()
    private var correction: PanelCorrection?
    private var onFrame: FrameHandler?
    private var onScores: ScoreHandler?

    func start(
        id: UUID,
        table: ScoreTable,
        orientation: CGImagePropertyOrientation,
        fillAspect: CGFloat?,
        onFrame: @escaping FrameHandler,
        onScores: @escaping ScoreHandler
    ) async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.permission }
        } else if status != .authorized {
            throw Failure.permission
        }
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configure()
                    self.runningID = id
                    self.table = table
                    self.orientation = orientation
                    self.fillAspect = fillAspect
                    self.activeLens = nil
                    self.observations = ScoreObservations()
                    self.correction = nil
                    self.lastFrame = 0
                    self.lastAnalysis = 0
                    self.onFrame = onFrame
                    self.onScores = onScores
                    if !self.session.isRunning { self.session.startRunning() }
                    guard self.session.isRunning else { throw Failure.unavailable }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        if Task.isCancelled {
            stop(id: id)
            throw CancellationError()
        }
    }

    func stop(id: UUID) {
        queue.async {
            guard self.runningID == id else { return }
            self.runningID = nil
            self.onFrame = nil
            self.onScores = nil
            self.correction = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func focus(at point: CGPoint, id: UUID) {
        queue.async {
            guard self.runningID == id, let device = self.captureDevice else { return }
            let sensorPoint: CGPoint = switch self.orientation {
            case .right: CGPoint(x: point.y, y: 1 - point.x)
            case .left: CGPoint(x: 1 - point.y, y: point.x)
            case .down: CGPoint(x: 1 - point.x, y: 1 - point.y)
            default: point
            }
            self.configureFocus(device, at: sensorPoint)
        }
    }

    private func configureFocus(_ device: AVCaptureDevice, at point: CGPoint) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            // A point only takes effect after the corresponding mode is set.
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = point }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            } else if device.isFocusModeSupported(.autoFocus) {
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = point }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
        } catch {
            print("[ScoreScan] 카메라 초점 설정 실패: \(error.localizedDescription)")
        }
    }

    private func addBackCamera() throws -> AVCaptureDevice {
        let wide = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        var choices: [AVCaptureDevice] = []
        if let ultra = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back),
           ultra.isFocusModeSupported(.continuousAutoFocus) || ultra.isFocusModeSupported(.autoFocus) {
            // A fixed-focus ultra-wide lens on older phones cannot provide macro focus.
            // Prefer a virtual device so AVFoundation can return to the main lens at a distance.
            for type in [AVCaptureDevice.DeviceType.builtInDualWideCamera, .builtInTripleCamera] {
                guard let camera = AVCaptureDevice.default(type, for: .video, position: .back),
                      camera.primaryConstituentDeviceSwitchingBehavior != .unsupported,
                      camera.supportedFallbackPrimaryConstituentDevices.contains(where: {
                          $0.deviceType == .builtInUltraWideCamera
                      }) else { continue }
                choices.append(camera)
            }
            choices.append(ultra)
        }
        if let wide { choices.append(wide) }
        for device in choices {
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { continue }
            session.addInput(input)
            return device
        }
        throw Failure.unavailable
    }

    private func configureLens(_ device: AVCaptureDevice) throws {
        guard device.isVirtualDevice, device.primaryConstituentDeviceSwitchingBehavior != .unsupported else { return }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
        // The first switch-over is the main camera's 1× field of view on dual-wide and triple cameras.
        if let factor = device.virtualDeviceSwitchOverVideoZoomFactors.first {
            device.videoZoomFactor = min(device.maxAvailableVideoZoomFactor,
                                         max(device.minAvailableVideoZoomFactor, CGFloat(truncating: factor)))
        }
    }

    private func configure() throws {
        guard !configured else { return }
        let output = AVCaptureVideoDataOutput()
        session.beginConfiguration()
        let device: AVCaptureDevice
        do {
            defer { session.commitConfiguration() }
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            guard session.canAddOutput(output) else { throw Failure.unavailable }
            device = try addBackCamera()
            session.addOutput(output)
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
        }
        captureDevice = device
        do {
            try configureLens(device)
        } catch {
            print("[ScoreScan] 자동 렌즈 전환 설정 실패: \(error.localizedDescription)")
        }
        configureFocus(device, at: CGPoint(x: 0.5, y: 0.5))
        configured = true
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        let time = ProcessInfo.processInfo.systemUptime
        guard let id = runningID, table != .jpColor || time - lastFrame >= 0.05,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if time - lastFrame > 0.25 { correction = nil }
        lastFrame = time
        let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        guard let frame = context.createCGImage(image, from: image.extent) else { return }
        if let lens = captureDevice?.activePrimaryConstituent ?? captureDevice, activeLens != lens.deviceType {
            activeLens = lens.deviceType
            observations = ScoreObservations()
            correction = nil
            let distance = lens.minimumFocusDistance
            let focus = distance < 0 ? "알 수 없음" : "\(distance) mm"
            print("[ScoreScan] 사용 렌즈 \(lens.deviceType.rawValue), 최소 초점 거리 \(focus)")
        }
        if table != .jpColor, correction?.width != min(800, frame.width) {
            correction = PanelCorrection(width: min(800, frame.width), table: table)
        }
        let (corrected, count) = correction?.process(frame) ?? (nil, 0)
        if let onFrame { Task { @MainActor in onFrame(frame, corrected, count, id) } }
        let input: CGImage
        if table == .jpColor {
            input = frame
        } else {
            // A new reference (including a CHECK change) invalidates in-flight
            // results and all votes from the previous panel.
            guard count == PanelCorrection.window, let corrected else {
                panelRevision &+= 1
                observations = ScoreObservations()
                return
            }
            input = corrected
        }
        guard !analysisBusy, time - lastAnalysis >= (table == .jpColor ? 0.18 : 0.08) else { return }
        let revision = panelRevision
        lastAnalysis = time
        analysisBusy = true
        let currentTable = table
        let lens = activeLens
        let aspect = fillAspect
        analysisQueue.async {
            let result = (try? ScoreOCR().read(input, table: currentTable, fillAspect: aspect)) ?? ScoreDetections()
            self.queue.async {
                self.analysisBusy = false
                guard self.runningID == id, self.activeLens == lens,
                      self.panelRevision == revision, let onScores = self.onScores else { return }
                let stable = self.observations.update(result.scores, table: currentTable)
                Task { @MainActor in onScores(result, stable, id) }
            }
        }
    }
}

struct ScoreScanInterfaceOrientation: UIViewControllerRepresentable {
    var onChange: (CGImagePropertyOrientation) -> Void

    func makeUIViewController(context: Context) -> Observer { Observer() }

    func updateUIViewController(_ controller: Observer, context: Context) {
        controller.onChange = onChange
        controller.reportOrientation()
    }

    final class Observer: UIViewController {
        var onChange: ((CGImagePropertyOrientation) -> Void)?
        private var last: UIInterfaceOrientation?

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            reportOrientation()
        }

        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.reportOrientation()
            }
        }

        func reportOrientation() {
            guard let orientation = viewIfLoaded?.window?.windowScene?.interfaceOrientation,
                  orientation != .unknown, orientation != last else { return }
            last = orientation
            let transform: CGImagePropertyOrientation = switch orientation {
            case .landscapeLeft: .down
            case .landscapeRight: .up
            case .portraitUpsideDown: .left
            default: .right
            }
            DispatchQueue.main.async { [weak self] in self?.onChange?(transform) }
        }
    }
}
