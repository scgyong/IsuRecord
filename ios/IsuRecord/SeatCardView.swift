import SwiftUI

struct SeatCardView: View {
    let player: GameDraft.Player
    let wind: GameDraft.Wind
    let onSetEast: () -> Void
    let onScore: () -> Void
    var onExtras: () -> Void = {}
    var onTouch: AnyGesture<DragGesture.Value>?
    var onNameTouch: AnyGesture<DragGesture.Value>?
    var onName: (PlayerPickerMode) -> Void = { _ in }
    var isLifted = false
    var isSwapCandidate = false
    var adjustmentFlash: UUID? = nil
    var hasDuplicateName = false
    @State private var adjustmentHighlighted = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let controlHeight: CGFloat = 36
    private static let rowSpacing: CGFloat = 3
    private static let contentPadding: CGFloat = 6

    static var minimumHeight: CGFloat {
        3 * controlHeight + 2 * rowSpacing + 2 * contentPadding
    }

    private let controlInk = Color(red: 0.04, green: 0.32, blue: 0.27)

    var body: some View {
        interactiveFace
            .overlay {
                VStack(spacing: Self.rowSpacing) {
                    HStack(alignment: .center, spacing: 8) {
                        windButton
                        Button(action: onScore) {
                            Text(player.score.map { $0.formatted() } ?? "—")
                                .font(.title3.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: Self.controlHeight)
                                .background(controlInk.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("점수 조정")
                    }
                    nameRow.frame(maxHeight: .infinity)
                    Button(action: onExtras) {
                        HStack(spacing: 4) {
                            Text("별 \(player.stars)")
                            Spacer(minLength: 0)
                            Text(player.extrasLabel)
                        }
                        .padding(.horizontal, 5)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.controlHeight)
                        .background(controlInk.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(controlInk)
                    .buttonStyle(.plain)
                }
                .padding(Self.contentPadding)
            }
            .shadow(color: .black.opacity(isLifted ? 0.23 : 0), radius: 10, y: 5)
            .keyframeAnimator(initialValue: 0.0, trigger: isLifted && !reduceMotion) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                if isLifted && !reduceMotion {
                    LinearKeyframe(5, duration: 0.07)
                    LinearKeyframe(-5, duration: 0.09)
                    LinearKeyframe(0, duration: 0.09)
                } else {
                    LinearKeyframe(0, duration: 0.01)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.yellow.opacity(adjustmentHighlighted ? 0.22 : 0))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color.orange.opacity(adjustmentHighlighted ? 1 : 0), lineWidth: 4)
                    }
                    .allowsHitTesting(false)
            }
            .keyframeAnimator(initialValue: 0.0, trigger: adjustmentFlash) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                if adjustmentFlash != nil && !reduceMotion {
                    LinearKeyframe(5, duration: 0.07)
                    LinearKeyframe(-5, duration: 0.09)
                    LinearKeyframe(0, duration: 0.09)
                } else {
                    LinearKeyframe(0, duration: 0.01)
                }
            }
            .task(id: adjustmentFlash) {
                adjustmentHighlighted = adjustmentFlash != nil
                guard adjustmentHighlighted else { return }
                do { try await Task.sleep(for: .milliseconds(250)) }
                catch { return }
                withAnimation(.easeOut(duration: 0.2)) { adjustmentHighlighted = false }
            }
    }

    @ViewBuilder
    private var interactiveFace: some View {
        if let onTouch {
            cardFace
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onName(.recent) }
                .gesture(onTouch)
        } else {
            Button { onName(.recent) } label: { cardFace }
                .buttonStyle(.plain)
        }
    }

    private var cardFace: some View {
        Color.clear
        .padding(10)
        .frame(maxWidth: 224, maxHeight: .infinity)
        .background((hasDuplicateName ? Color(red: 1, green: 0.84, blue: 0.84) : Color.white).opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
        .environment(\.colorScheme, .light)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isLifted || isSwapCandidate ? Color.teal : (hasDuplicateName ? Color.red : Color(white: 0.72)),
                    lineWidth: isLifted || hasDuplicateName ? 3 : (isSwapCandidate ? 2 : 1)
                )
        }
        .contentShape(Rectangle())
        .accessibilityLabel(hasDuplicateName ? "\(wind.rawValue) 작사 검색, 중복 작사" : "\(wind.rawValue) 작사 검색")
        .accessibilityValue("\(player.name.isEmpty ? "작사 미선택" : player.name), 점수 \(player.score.map(String.init) ?? "미입력")")
    }

    private var displayName: String {
        player.name.isEmpty ? wind.seatName : player.name
    }

    private var nameRow: some View {
        HStack(spacing: 3) {
            Button { onName(.voice) } label: {
                Image(systemName: "mic")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: Self.controlHeight)
                    .background(controlInk.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("음성으로 작사 찾기")

            if let onNameTouch {
                Text(displayName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: Self.controlHeight)
                    .contentShape(Rectangle())
                    .gesture(onNameTouch)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { onName(.recent) }
            } else {
                Button(displayName) { onName(.recent) }
                    .font(.title3.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: Self.controlHeight)
            }


        }
        .buttonStyle(.plain)
        .font(.body.weight(.semibold))
        .foregroundStyle(controlInk)
    }

    private var windButton: some View {
        Button(action: onSetEast) {
            Text(wind.rawValue)
                .font(.title3.weight(.semibold))
                .frame(width: 29, height: 29)
                .foregroundStyle(wind == .east ? Color.white : controlInk)
                .background(wind == .east ? controlInk : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(controlInk, lineWidth: 1.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(wind.rawValue) 자리")
        .accessibilityHint("이 자리를 동가로 지정")
    }
}

#Preview("동가 카드") {
    SeatCardView(
        player: GameDraft.Player(name: "작사 예시", score: 25_800),
        wind: .east,
        onSetEast: {},
        onScore: {}
    )
    .frame(width: 164, height: SeatCardView.minimumHeight)
    .padding()
}
