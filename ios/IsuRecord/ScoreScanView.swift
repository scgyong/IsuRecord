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
    @State private var corrected: CGImage?
    @State private var correctionCount = 0
    @State private var detections = ScoreDetections()
    @State private var currentStable: [OCRScore?] = []
    @State private var cameraError: String?
    @State private var focusMarker: FocusMarker?

    private struct FocusMarker: Identifiable {
        let id = UUID()
        let point: CGPoint
    }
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
            let fillAspect = wide || paneHeight == 0 ? nil : paneWidth / paneHeight

            layout {
                cameraPane(fill: !wide)
                    .frame(width: paneWidth, height: paneHeight)
                results
                    .frame(width: paneWidth, height: paneHeight)
            }
            .task(id: captureID) { await capture(fillAspect: fillAspect) }
            .onChange(of: fillAspect) { _, _ in
                if table == .jpColor && !stopped { restartCapture() }
            }
        }
        .background {
            ScoreScanInterfaceOrientation { newOrientation in
                guard newOrientation != orientation else { return }
                orientation = newOrientation
                focusMarker = nil
                detections = ScoreDetections()
                frame = nil
                corrected = nil
                if !stopped { restartCapture(resetRecognition: false) }
            }
        }
        .task(id: focusMarker?.id) {
            guard let id = focusMarker?.id else { return }
            do {
                try await Task.sleep(for: .milliseconds(800))
                if focusMarker?.id == id { focusMarker = nil }
            } catch {}
        }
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
        .onChange(of: deposit) { _, _ in applyIfComplete() }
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

    private func applyIfComplete() {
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
        corrected = nil
        correctionCount = 0
        if resetRecognition || table == .jpColor {
            recognizedPositions = []
            scores = initialScores
        }
        detections = ScoreDetections()
        currentStable = []
        cameraError = nil
        stopped = false
        captureID = UUID()
    }

    private func capture(fillAspect: CGFloat?) async {
        guard scenePhase == .active && !stopped else { return }
        let id = captureID
        do {
            try await camera.start(id: id, table: table, orientation: orientation, fillAspect: fillAspect) { image, result, count, id in
                guard captureID == id, !stopped else { return }
                frame = image
                corrected = result
                if table != .jpColor, correctionCount == PanelCorrection.window, count < PanelCorrection.window {
                    detections = ScoreDetections()
                    currentStable = []
                    scores = initialScores
                    recognizedPositions = []
                }
                correctionCount = count
            } onScores: { result, stable, id in
                guard captureID == id, !stopped else { return }
                detections = result
                currentStable = stable
                if table == .jpColor && stable.contains(nil) {
                    scores = initialScores
                    recognizedPositions = []
                    return
                }
                for (seat, reading) in stable.enumerated() {
                    guard let reading else { continue }
                    scores[seat] = reading.value
                    recognizedPositions.insert(seat)
                }
                applyIfComplete()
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

    @ViewBuilder private func cameraPane(fill: Bool) -> some View {
        if table == .jpColor {
            preview(fill: fill)
        } else {
            GeometryReader { geometry in
                let half = geometry.size.height / 2
                VStack(spacing: 0) {
                    preview(fill: fill)
                        .frame(height: half)
                    ZStack {
                        Color(white: 0.09)
                        if let corrected {
                            Image(decorative: corrected, scale: 1)
                                .resizable()
                                .scaledToFit()
                                .overlay { numberBoxes }
                                .accessibilityLabel("손떨림과 깜빡임을 보정한 점수판")
                        } else if frame != nil && cameraError == nil {
                            Text("점수판을 맞춰 주세요")
                                .font(.footnote)
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(height: half)
                    .overlay(alignment: .topLeading) {
                        if corrected != nil {
                            Text(correctionCount < PanelCorrection.window ? "보정 중  \(correctionCount)/\(PanelCorrection.window)" : "보정")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                                .padding(6)
                        }
                    }
                    .overlay(alignment: .top) { Color.white.opacity(0.6).frame(height: 1) }
                }
            }
        }
    }

    private var numberBoxes: some View {
        GeometryReader { geometry in
            ForEach(detections.numberRects.indices, id: \.self) { index in
                let rect = detections.numberRects[index]
                RoundedRectangle(cornerRadius: 3)
                    .stroke(.green, lineWidth: 2)
                    .frame(width: rect.width * geometry.size.width, height: rect.height * geometry.size.height)
                    .position(x: rect.midX * geometry.size.width, y: rect.midY * geometry.size.height)
            }
        }
        .allowsHitTesting(false)
    }

    private func preview(fill: Bool) -> some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.09)
                if let frame {
                    let widthScale = geometry.size.width / CGFloat(frame.width)
                    let heightScale = geometry.size.height / CGFloat(frame.height)
                    let scale = table == .jpColor
                        ? (fill ? max(widthScale, heightScale) : min(widthScale, heightScale))
                        : min(widthScale, geometry.size.height / (CGFloat(frame.width) * 0.4))
                    let width = CGFloat(frame.width) * scale
                    let height = CGFloat(frame.height) * scale
                    ZStack(alignment: .topLeading) {
                        Image(decorative: frame, scale: 1)
                            .resizable()
                            .frame(width: width, height: height)
                        if table == .jpColor {
                            numberBoxes
                        } else {
                            ScorePanelGuide(rex: table == .rex)
                                .frame(width: width, height: height)
                                .allowsHitTesting(false)
                        }
                        if let focusMarker {
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(.yellow, lineWidth: 2)
                                .frame(width: 44, height: 44)
                                .position(focusMarker.point)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: width, height: height)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard !stopped, width > 0, height > 0 else { return }
                        let point = tap.location
                        let normalized = CGPoint(x: min(1, max(0, point.x / width)),
                                                 y: min(1, max(0, point.y / height)))
                        focusMarker = FocusMarker(point: point)
                        camera.focus(at: normalized, id: captureID)
                    })
                } else {
                    Text(cameraError ?? "카메라를 여는 중…")
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .contentShape(Rectangle())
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
                Button("닫기") {
                    stopped = true
                    dismiss()
                }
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
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    ScoreSummaryView(total: confirmedTotal, deposit: $deposit, isScan: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    Text(table == .jpColor
                         ? "점수 네 개가 모두 보이게 해 주세요. 흐리면 조금 떨어져 점수판을 탭해 주세요."
                         : "위 화면의 흰 선에 점수판을 맞춰 주세요. 아래 보정 화면에서 읽은 숫자를 초록색으로 표시합니다.")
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

// This overlay is drawn only on the live preview, never into the OCR buffer.
private struct ScorePanelGuide: View {
    let rex: Bool

    // Both platforms draw the faceplates in a 1000 × 180 coordinate system.
    private static let rexOutline = Path { path in
        path.move(to: CGPoint(x: 0, y: 180))
        path.addQuadCurve(to: CGPoint(x: 170, y: 12), control: CGPoint(x: 23, y: 18))
        path.addQuadCurve(to: CGPoint(x: 830, y: 12), control: CGPoint(x: 500, y: -12))
        path.addQuadCurve(to: CGPoint(x: 1000, y: 180), control: CGPoint(x: 977, y: 18))
        path.closeSubpath()
    }
    private static let rexWindows = Path { path in
        for rect in [
            CGRect(x: 174, y: 47, width: 200, height: 60),
            CGRect(x: 400, y: 10, width: 200, height: 55),
            CGRect(x: 626, y: 47, width: 200, height: 60),
            CGRect(x: 382, y: 73, width: 236, height: 63)
        ] {
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: 5, height: 5))
        }
        path.addEllipse(in: CGRect(x: 137, y: 47, width: 18, height: 18))
    }

    private static let chinaOutline = Path { path in
        path.move(to: CGPoint(x: 0, y: 180))
        path.addLine(to: CGPoint(x: 0, y: 95))
        path.addQuadCurve(to: CGPoint(x: 95, y: 0), control: .zero)
        path.addLine(to: CGPoint(x: 905, y: 0))
        path.addQuadCurve(to: CGPoint(x: 1000, y: 95), control: CGPoint(x: 1000, y: 0))
        path.addLine(to: CGPoint(x: 1000, y: 180))
        path.closeSubpath()
    }
    private static let chinaWindows = Path { path in
        let size = CGSize(width: 5, height: 5)
        for x: CGFloat in [164, 396, 597] {
            path.addRoundedRect(in: CGRect(x: x, y: 100, width: 140, height: 56), cornerSize: size)
        }
        path.addRoundedRect(in: CGRect(x: 396, y: 18, width: 140, height: 56), cornerSize: size)
    }
    private static let chinaControls = Path { path in
        path.addRoundedRect(in: CGRect(x: 68, y: 48, width: 32, height: 78),
                            cornerSize: CGSize(width: 6, height: 6))
        path.addRoundedRect(in: CGRect(x: 790, y: 88, width: 184, height: 74),
                            cornerSize: CGSize(width: 8, height: 8))
        path.move(to: CGPoint(x: 882, y: 88))
        path.addLine(to: CGPoint(x: 882, y: 162))
        path.move(to: CGPoint(x: 790, y: 125))
        path.addLine(to: CGPoint(x: 974, y: 125))
    }

    var body: some View {
        Canvas { context, size in
            // On REX, frame the span from the left edge of CHECK to the M of AMOS.
            // Center the Chinese table's two middle scores, with the slot at the left edge.
            let visibleWidth: CGFloat = rex ? 740 : 800
            let centerX: CGFloat = rex ? 480 : 466
            let scale = size.width / visibleWidth
            guard scale > 0 else { return }
            context.translateBy(x: size.width / 2 - centerX * scale, y: size.height / 2 - 90 * scale)
            context.scaleBy(x: scale, y: scale)
            let outline = rex ? Self.rexOutline : Self.chinaOutline
            var shade = Path(CGRect(x: centerX - visibleWidth / 2, y: 90 - size.height / (2 * scale),
                                    width: visibleWidth, height: size.height / scale))
            shade.addPath(outline)
            context.fill(shade, with: .color(.black.opacity(0.17)), style: FillStyle(eoFill: true))
            context.stroke(outline, with: .color(.black.opacity(0.24)), lineWidth: 3 / scale)
            context.stroke(outline, with: .color(.white.opacity(0.85)), lineWidth: 1.5 / scale)
            context.stroke(rex ? Self.rexWindows : Self.chinaWindows,
                           with: .color(.white.opacity(0.78)), lineWidth: 1 / scale)
            let ink = Color.white.opacity(0.87)
            func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ fontSize: CGFloat) {
                context.draw(Text(verbatim: text).font(.system(size: fontSize, weight: .bold))
                    .foregroundColor(ink), at: CGPoint(x: x, y: y))
            }
            if !rex {
                // Leave the green player indicator and the total outside all four score boxes.
                context.stroke(Self.chinaControls, with: .color(.white.opacity(0.60)), lineWidth: 0.8 / scale)
                label("選手番号カード", 88, 149, 17)
                label("選手", 363, 94, 19)
                label("本家持点", 466, 168, 18)
                label("TOTAL SCORE", 865, 21, 17)
                label("得点差", 836, 106, 17)
                label("選手", 928, 106, 17)
                label("リセット", 836, 143, 16)
                label("成績", 928, 143, 17)
                return
            }
            label("CHECK", 146, 32, 18)
            label("順位", 358, 164, 20)
            label("万", 500, 149, 19)
            label("千", 560, 149, 19)
            label("百", 620, 149, 19)
            context.draw(Text(verbatim: "AMOS").font(.system(size: 26, weight: .black)).italic()
                .foregroundColor(ink), at: CGPoint(x: 850, y: 148))
            for i in 0..<4 {
                var arrow = context
                arrow.translateBy(x: 410 + CGFloat(i) * 60, y: 165)
                arrow.rotate(by: .degrees(Double(i) * 90))
                arrow.fill(Path { path in
                    path.move(to: CGPoint(x: -9, y: -7))
                    path.addLine(to: CGPoint(x: 9, y: -7))
                    path.addLine(to: CGPoint(x: 0, y: 9))
                    path.closeSubpath()
                }, with: .color(ink))
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

#Preview("REX-III 가이드") {
    ScorePanelGuide(rex: true)
        .aspectRatio(2.5, contentMode: .fit)
        .background(Color(white: 0.15))
}

#Preview("중국탁 가이드") {
    ScorePanelGuide(rex: false)
        .aspectRatio(2.5, contentMode: .fit)
        .background(Color(white: 0.15))
}

#Preview {
    ScoreScanView(draft: GameDraft())
}
