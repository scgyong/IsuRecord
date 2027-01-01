import SwiftUI

struct ScoreEntryView: View {
    let name: String
    let wind: GameDraft.Wind
    let remainingScore: Int?
    let onCancel: () -> Void
    let onChangeEdits: (Bool) -> Void
    let initialScore: Int
    let onApply: (Int, Bool) -> Void
    let landscape: Bool

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var entry: ScoreEntry
    @State private var speech = PlayerSpeechInput()
    @State private var voiceAttempt: UUID?
    @State private var voiceMessage: String?
    @State private var voiceStartEntry: ScoreEntry?

    init(name: String, wind: GameDraft.Wind, score: Int, remainingScore: Int?, landscape: Bool = false,
         onCancel: @escaping () -> Void = {}, onChangeEdits: @escaping (Bool) -> Void = { _ in },
         onApply: @escaping (Int, Bool) -> Void) {
        self.name = name
        self.wind = wind
        self.remainingScore = remainingScore
        self.landscape = landscape
        self.onApply = onApply
        self.onCancel = onCancel
        self.onChangeEdits = onChangeEdits
        self.initialScore = score
        _entry = State(initialValue: ScoreEntry(score: score))
    }

    private var compactHeight: Bool { landscape || verticalSizeClass == .compact }
    private var contentSpacing: CGFloat { compactHeight ? 4 : 10 }
    private var verticalPadding: CGFloat { compactHeight ? 6 : 12 }
    private var headerHeight: CGFloat { compactHeight ? 44 : 54 }

    private var remainderTitle: String {
        guard let remainingScore, remainingScore != GameDraft.startingScore else { return "나머지" }
        return remainingScore.isMultiple(of: 100)
            ? String(remainingScore / 100)
            : "\(remainingScore.formatted())점"
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: contentSpacing) {
                    header
                    if landscape {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(spacing: 6) {
                                currentScore
                                wheels
                                voiceStatus
                            }
                            .frame(width: max(0, (geometry.size.width - 36) * 0.4))
                            keypad(keyHeight: max(36, (geometry.size.height - 2 * verticalPadding
                                - headerHeight - contentSpacing - 3 * contentSpacing) / 4))
                        }
                    } else {
                        currentScore
                        wheels
                        keypad()
                        voiceStatus
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, verticalPadding)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .task(id: voiceAttempt) {
            guard voiceAttempt != nil else { return }
            await speech.start(hints: ["일 이 공", "일칠팔", "만 이천", "만 칠천팔백"])
        }
        .onChange(of: speech.alternatives) { _, alternatives in
            guard voiceAttempt != nil, speech.listening || speech.finishing,
                  let value = alternatives.lazy.compactMap(SpokenScore.parsePartial).first else { return }
            entry.setScore(value)
        }
        .onChange(of: speech.listening || speech.finishing) { wasActive, active in
            guard wasActive, !active, voiceAttempt != nil, !speech.alternatives.isEmpty else { return }
            if let value = speech.alternatives.lazy.compactMap(SpokenScore.parse).first {
                entry.setScore(value)
                voiceMessage = "\(value.formatted())점"
            } else {
                if let voiceStartEntry { entry = voiceStartEntry }
                voiceMessage = "점수를 읽지 못했어요. 숫자로 다시 말해 주세요."
            }
            voiceStartEntry = nil
        }
        .onChange(of: entry.score != initialScore || (entry.score == 0 && entry.negative)) { _, changed in
            onChangeEdits(changed)
        }
        .onDisappear { stopVoice() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            SeatEditorCancelButton(action: onCancel)
            HStack(spacing: 4) {
                SeatWindBadge(wind: wind)
                Text(name).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)
            microphoneButton
        }
        .frame(minHeight: headerHeight)
    }

    private var currentScore: some View {
        Text("\(entry.score.formatted()) 점")
            .font(.title3.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("현재 점수 \(entry.score.formatted())점")
    }

    private var wheels: some View {
        HStack(spacing: 6) {
            Button(entry.negative ? "−" : "+") {
                stopVoice()
                entry.negative.toggle()
            }
            .frame(width: 36)
            .buttonStyle(.bordered)
            .accessibilityLabel(entry.negative ? "음수" : "양수")
            .accessibilityHint("탭하여 부호 변경")

            ForEach(ScoreEntry.Place.allCases, id: \.self) { place in
                digitWheel(place)
            }
            Text("00")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func keypad(keyHeight: CGFloat? = nil) -> some View {
        Grid(horizontalSpacing: 6, verticalSpacing: compactHeight ? 4 : 6) {
            ForEach([1, 4, 7], id: \.self) { start in
                GridRow {
                    ForEach(start..<(start + 3), id: \.self) { digit in
                        numberKey(digit, keyHeight: keyHeight)
                    }
                }
            }
            GridRow {
                numberKey(0, keyHeight: keyHeight)
                scoreKey(remainderTitle, prominent: true, height: keyHeight) {
                    guard let remainingScore else { return }
                    entry.setScore(remainingScore)
                    applyScore(usedRemainder: true)
                }
                .accessibilityLabel(remainingScore.map { "나머지 \($0.formatted())점 적용" } ?? "나머지")
                .disabled(remainingScore.map { !(-ScoreEntry.maximum...ScoreEntry.maximum).contains($0) } ?? true)

                scoreKey("입력", prominent: true, height: keyHeight) { applyScore() }
            }
        }
        .padding(.top, compactHeight ? 0 : 8)
    }

    @ViewBuilder private var voiceStatus: some View {
        if voiceAttempt != nil,
           let message = voiceMessage ?? speech.message?.replacingOccurrences(of: "이름", with: "점수") {
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        } else if speech.listening || speech.finishing {
            Text(speech.transcript.isEmpty ? "듣는 중…" : speech.transcript)
                .font(.subheadline)
                .foregroundStyle(.teal)
        }
    }

    private var microphoneButton: some View {
        SeatEditorMicrophoneButton(listening: speech.listening, label: "음성으로 점수 입력") {
            if speech.listening {
                speech.finishSpeaking()
            } else {
                voiceMessage = nil
                voiceStartEntry = entry
                voiceAttempt = UUID()
            }
        }
    }

    private func stopVoice() {
        voiceAttempt = nil
        voiceStartEntry = nil
        voiceMessage = nil
        speech.stop()
    }

    private func applyScore(usedRemainder: Bool = false) {
        stopVoice()
        onApply(entry.score, usedRemainder)
    }

    private func numberKey(_ value: Int, keyHeight: CGFloat?) -> some View {
        scoreKey(value.formatted(), height: keyHeight) {
            stopVoice()
            if entry.enter(value) { applyScore() }
        }
        .monospacedDigit()
    }

    @ViewBuilder
    private func scoreKey(_ title: String, prominent: Bool = false, height: CGFloat?, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) { ScoreEditorKeyLabel(title: title) }
        if let height {
            button.buttonStyle(LandscapeScoreKeyStyle(height: height, prominent: prominent))
        } else if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func digitWheel(_ place: ScoreEntry.Place) -> some View {
        DigitColumn(
            entry: entry,
            place: place,
            onFocus: {
                stopVoice()
                entry.focus = place
            },
            onStep: {
                stopVoice()
                entry.rotate(place, steps: $0)
            }
        )
    }
}

private struct LandscapeScoreKeyStyle: ButtonStyle {
    let height: CGFloat
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .foregroundStyle(prominent ? Color.white : Color.accentColor)
            .background(prominent ? Color.accentColor : Color.primary.opacity(0.09), in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

struct ScoreEditorKeyLabel: View {
    let title: String
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: verticalSizeClass == .compact ? 30 : 44)
    }
}

private struct DigitColumn: View {
    let entry: ScoreEntry
    let place: ScoreEntry.Place
    let onFocus: () -> Void
    let onStep: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var position = 0.0
    @State private var settlingEntry: ScoreEntry?
    private let rowHeight = 39.0

    private var focused: Bool { entry.focus == place }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        ZStack {
            shape.fill(.quaternary)
            Rectangle()
                .fill(focused ? Color.teal.opacity(0.23) : Color.primary.opacity(0.07))
                .frame(height: rowHeight)
            DigitTrack(entry: settlingEntry ?? entry, place: place, position: position, rowHeight: rowHeight)
        }
        .frame(height: 3 * rowHeight)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(focused ? Color.teal : Color.secondary.opacity(0.25),
                               lineWidth: focused ? 3 : 1)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { tap in
            let step = tap.location.y < rowHeight ? 1 : tap.location.y >= 2 * rowHeight ? -1 : 0
            onFocus()
            settle(to: Double(step))
        })
        .highPriorityGesture(
            DragGesture(minimumDistance: 3)
                .updating($dragging) { _, active, _ in active = true }
                .onChanged { value in
                    guard settlingEntry == nil else { return }
                    if !focused { onFocus() }
                    position = bounded(value.translation.height / rowHeight)
                }
                .onEnded { value in settle(to: value.translation.height / rowHeight) }
        )
        .onChange(of: dragging) { _, active in
            if !active, settlingEntry == nil, position != 0 { settle(to: 0) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.title)
        .accessibilityValue(entry.digit(place).formatted())
        .accessibilityAddTraits(focused ? [.isSelected] : [])
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: settle(to: 1)
            case .decrement: settle(to: -1)
            @unknown default: break
            }
        }
        .accessibilityAction { onFocus() }
    }

    private func bounded(_ travel: Double) -> Double {
        let range = entry.stepRange(for: place)
        return min(Double(range.upperBound), max(Double(range.lowerBound), travel))
    }

    private func settle(to travel: Double) {
        guard settlingEntry == nil else { return }
        let target = bounded(travel).rounded(.toNearestOrAwayFromZero)
        if reduceMotion || position == target {
            onStep(Int(target))
            position = 0
            return
        }

        settlingEntry = entry
        onStep(Int(target))
        withAnimation(.easeOut(duration: 0.18), completionCriteria: .logicallyComplete) {
            position = target
        } completion: {
            position = 0
            settlingEntry = nil
        }
    }
}

private struct DigitTrack: View, Animatable {
    let entry: ScoreEntry
    let place: ScoreEntry.Place
    var position: Double
    let rowHeight: Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let nearest = Int(position.rounded())
        ZStack {
            ForEach(-2...2, id: \.self) { row in
                let step = nearest + row
                let offset = position - Double(step)
                if let digit = entry.neighboringDigit(place, step: step) {
                    let prominence = max(0, 1 - abs(offset))
                    Text(digit.formatted())
                        .font(.largeTitle.weight(.semibold).monospacedDigit())
                        .scaleEffect(0.82 + prominence * 0.18)
                        .opacity(0.42 + prominence * 0.58)
                        .frame(height: rowHeight)
                        .offset(y: offset * rowHeight)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

#Preview {
    ScoreEntryView(name: "김기용", wind: .east, score: 25_000, remainingScore: 17_800) { _, _ in }
        .frame(width: 340)
}
