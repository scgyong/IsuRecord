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

    typealias FrameHandler = @MainActor @Sendable (CGImage, UUID) -> Void
    typealias ScoreHandler = @MainActor @Sendable ([OCRScore?], [OCRScore?], UUID) -> Void

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.isugame.isurecord.capture")
    private let analysisQueue = DispatchQueue(label: "com.isugame.isurecord.scoreOCR", qos: .userInitiated)
    private let context = CIContext()
    private var configured = false
    private var runningID: UUID?
    private var orientation: CGImagePropertyOrientation = .right
    private var table = ScoreTable.rex
    private var lastFrame = 0.0
    private var lastAnalysis = 0.0
    private var analysisBusy = false
    private var observations = ScoreObservations()
    private var onFrame: FrameHandler?
    private var onScores: ScoreHandler?

    func start(
        id: UUID,
        table: ScoreTable,
        orientation: CGImagePropertyOrientation,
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
                    self.observations = ScoreObservations()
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
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() throws {
        guard !configured else { return }
        let output = AVCaptureVideoDataOutput()
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw Failure.unavailable
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.unavailable }
        session.addInput(input)
        session.addOutput(output)
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        configured = true
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        let time = ProcessInfo.processInfo.systemUptime
        guard let id = runningID, time - lastFrame >= 0.05,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = time
        let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        guard let frame = context.createCGImage(image, from: image.extent) else { return }
        if let onFrame { Task { @MainActor in onFrame(frame, id) } }

        guard !analysisBusy, time - lastAnalysis >= 0.18 else { return }
        lastAnalysis = time
        analysisBusy = true
        let currentTable = table
        analysisQueue.async {
            let result = try? ScoreOCR().read(frame, table: currentTable)
            self.queue.async {
                self.analysisBusy = false
                guard self.runningID == id, let result, let onScores = self.onScores else { return }
                let stable = self.observations.update(result)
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
