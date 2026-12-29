import AVFoundation
import Observation
import Speech

@MainActor
@Observable
final class PlayerSpeechInput {
    private(set) var transcript = ""
    private(set) var alternatives: [String] = []
    private(set) var listening = false
    private(set) var finishing = false
    private(set) var message: String?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var sessionID: UUID?
    private var hasTap = false
    private var audioActive = false

    func start(hints: [String]) async {
        stop()
        transcript = ""
        alternatives = []
        message = nil
        let id = UUID()
        sessionID = id

        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            message = "이 기기에서는 한국어 오프라인 음성 인식을 사용할 수 없어요."
            return
        }

        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard sessionID == id, !Task.isCancelled else { return }
        guard authorization == .authorized else {
            message = "음성 인식 권한이 필요해요."
            return
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard sessionID == id, !Task.isCancelled else { return }
        guard microphone else {
            message = "마이크 권한이 필요해요."
            return
        }

        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement)
            try audio.setActive(true)
            audioActive = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                throw CocoaError(.featureUnsupported)
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.contextualStrings = Array(hints.prefix(60))
            self.request = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            hasTap = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let texts = result?.transcriptions.prefix(5).map(\.formattedString) ?? []
                let finished = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.sessionID == id else { return }
                    if let first = texts.first {
                        self.transcript = first
                        self.alternatives = texts
                    }
                    if failed || finished {
                        if self.transcript.isEmpty { self.message = "이름을 인식하지 못했어요." }
                        self.stop()
                    }
                }
            }
            engine.prepare()
            try engine.start()
            listening = true
            timeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                self?.finishSpeaking()
            }
        } catch {
            stop()
            message = "음성 인식을 시작할 수 없어요. 이름이나 초성으로 검색해 주세요."
        }
    }

    func finishSpeaking() {
        guard listening else { return }
        listening = false
        finishing = true
        let id = sessionID
        stopAudio()
        request?.endAudio()
        timeout?.cancel()
        timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.sessionID == id else { return }
            if self.transcript.isEmpty { self.message = "이름을 인식하지 못했어요." }
            self.stop()
        }
    }

    func stop() {
        sessionID = nil
        timeout?.cancel()
        timeout = nil
        stopAudio()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
        finishing = false
    }

    private func stopAudio() {
        engine.stop()
        if hasTap {
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false)
            audioActive = false
        }
    }
}
