import ImageIO
import SwiftUI

struct ScoreScanView: View {
    private let winds: [GameDraft.Wind]
    private let initialScores: [Int?]
    private let onApply: ([Int?], Int) -> Void
    @State private var deposit: Int
    private let inactivityTimeoutEnabled: Bool
    @State private var scores: [Int?]
    @State private var recognizedPositions: Set<Int> = []
    @State private var camera = ScoreScanCamera()
    @AppStorage("scoreScan.lastTable") private var table = ScoreTable.rex
    @State private var orientation: CGImagePropertyOrientation = .right
    @State private var captureID = UUID()
    @State private var frame: CGImage?
    @State private var boxes: [OCRScore?] = []
    @State private var currentStable: [OCRScore?] = []
    @State private var cameraError: String?
    @State private var stopped = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(draft: GameDraft, inactivityTimeoutEnabled: Bool = false,
         onApply: @escaping ([Int?], Int) -> Void = { _, _ in }) {
        self.inactivityTimeoutEnabled = inactivityTimeoutEnabled
        self.onApply = onApply
        winds = draft.players.indices.map { draft.wind(at: $0) }
        _deposit = State(initialValue: draft.deposit)
        let originals = draft.players.map(\.score)
        initialScores = originals
        _scores = State(initialValue: originals)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            let paneWidth = geometry.size.width / (wide ? 2 : 1)
            let paneHeight = geometry.size.height / (wide ? 1 : 2)

            layout {
                preview
                    .frame(width: paneWidth, height: paneHeight)
                results
                    .frame(width: paneWidth, height: paneHeight)
            }
        }
        .background {
            ScoreScanInterfaceOrientation { newOrientation in
                guard newOrientation != orientation else { return }
                orientation = newOrientation
                boxes = []
                frame = nil
                if !stopped { restartCapture(resetRecognition: false) }
            }
        }
        .task(id: captureID) { await capture() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                camera.stop(id: captureID)
                dismiss()
            case .inactive:
                camera.stop(id: captureID)
                if !stopped { currentStable = [] }
            case .active:
                if !stopped { restartCapture(resetRecognition: false) }
            @unknown default:
                break
            }
        }
        .onChange(of: table) { _, _ in restartCapture() }
        .onChange(of: deposit) { _, _ in stopIfComplete() }
        .onDisappear { camera.stop(id: captureID) }
        .task(id: recognizedPositions) {
            guard inactivityTimeoutEnabled, recognizedPositions.count < scores.count else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                dismiss()
            } catch {
                // New recognition progress or closing the scan cancels the wait.
            }
        }
    }

    private var confirmedTotal: Int? {
        let stableScores = currentStable.compactMap { $0?.value }
        guard stableScores.count == scores.count else { return nil }
        return stableScores.reduce(deposit, +)
    }

    private func stopIfComplete() {
        guard scenePhase == .active, confirmedTotal == GameDraft.requiredTotal else { return }
        applyAndClose(currentStable.map { $0?.value })
    }

    private func applyAndClose(_ readings: [Int?]) {
        guard !stopped else { return }
        stopped = true
        camera.stop(id: captureID)
        onApply(readings, deposit)
        dismiss()
    }

    private func restartCapture(resetRecognition: Bool = true) {
        camera.stop(id: captureID)
        if resetRecognition {
            recognizedPositions = []
            scores = initialScores
        }
        boxes = []
        currentStable = []
        cameraError = nil
        stopped = false
        captureID = UUID()
    }

    private func capture() async {
        guard scenePhase == .active && !stopped else { return }
        let id = captureID
        do {
            try await camera.start(id: id, table: table, orientation: orientation) { image, id in
                guard captureID == id, !stopped else { return }
                frame = image
            } onScores: { detections, stable, id in
                guard captureID == id, !stopped else { return }
                boxes = detections
                currentStable = stable
                for (seat, reading) in stable.enumerated() {
                    guard let reading else { continue }
                    scores[seat] = reading.value
                    recognizedPositions.insert(seat)
                }
                stopIfComplete()
            }
        } catch is CancellationError {
            return
        } catch {
            guard id == captureID else { return }
            cameraError = (error as? ScoreScanCamera.Failure) == .permission
                ? "설정에서 카메라 접근을 허용해 주세요."
                : "후면 카메라를 사용할 수 없어요."
        }
    }

    private var preview: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.09)
                if let frame {
                    let scale = min(geometry.size.width / CGFloat(frame.width), geometry.size.height / CGFloat(frame.height))
                    let width = CGFloat(frame.width) * scale
                    let height = CGFloat(frame.height) * scale
                    ZStack(alignment: .topLeading) {
                        Image(decorative: frame, scale: 1)
                            .resizable()
                            .frame(width: width, height: height)
                        ForEach(ScoreTable.guides.indices, id: \.self) { seat in
                            let detection = boxes.indices.contains(seat) ? boxes[seat] : nil
                            let rect = detection?.rect ?? ScoreTable.guides[seat]
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(detection == nil ? Color.white.opacity(0.65) : .green,
                                        style: StrokeStyle(lineWidth: 2, dash: detection == nil ? [5, 4] : []))
                                .frame(width: rect.width * width, height: rect.height * height)
                                .position(x: rect.midX * width, y: rect.midY * height)
                        }
                    }
                    .frame(width: width, height: height)
                    .clipped()
                } else {
                    Text(cameraError ?? "카메라를 여는 중…")
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .accessibilityLabel("점수판 카메라 프리뷰")
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack {
                Text("점수 스캔")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("닫기") { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ScrollView {
                VStack(spacing: 8) {
                    score(2)
                    HStack(spacing: 12) {
                        score(3)
                        Spacer(minLength: 0)
                        score(1)
                    }
                    score(0)
                    Divider()
                    Picker("탁자", selection: $table) {
                        ForEach(ScoreTable.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    ScoreSummaryView(total: confirmedTotal, deposit: $deposit)
                    Text("점수창을 사각형 안에 맞춰 주세요.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack {
                        if !recognizedPositions.isEmpty { Button("다시 스캔") { restartCapture() } }
                        Button("점수 적용") {
                            let readings = scores.indices.map { recognizedPositions.contains($0) ? scores[$0] : nil }
                            applyAndClose(readings)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(recognizedPositions.isEmpty)
                    }
                }
                .frame(maxWidth: 320)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.background)
    }

    private func score(_ position: Int) -> some View {
        HStack(spacing: 6) {
            Text(winds[position].rawValue)
                .foregroundStyle(.secondary)
            Text(scores[position].map { $0.formatted() } ?? "—")
                .fontWeight(.semibold)
                .foregroundStyle(recognizedPositions.contains(position) ? Color.teal : Color.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScoreScanView(draft: GameDraft())
}
