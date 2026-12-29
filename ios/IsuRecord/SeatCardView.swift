import SwiftUI

struct SeatCardView: View {
    let player: GameDraft.Player
    let wind: GameDraft.Wind
    let onSetEast: () -> Void
    let onEdit: () -> Void
    var onTouch: AnyGesture<DragGesture.Value>?
    var isLifted = false
    var isSwapCandidate = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        interactiveFace
            .overlay(alignment: .topLeading) {
                windButton.padding(10)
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
    }

    @ViewBuilder
    private var interactiveFace: some View {
        if let onTouch {
            cardFace
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onEdit() }
                .gesture(onTouch)
        } else {
            Button(action: onEdit) { cardFace }
                .buttonStyle(.plain)
        }
    }

    private var cardFace: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Color.clear.frame(width: 27, height: 27)
                Text(player.score.map { $0.formatted() } ?? "—")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .frame(maxWidth: .infinity)
            }

            Text(player.name.isEmpty ? wind.seatName : player.name)
                .foregroundStyle(.teal)
                .frame(maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: 224, maxHeight: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isLifted || isSwapCandidate ? AnyShapeStyle(Color.teal) : AnyShapeStyle(.quaternary),
                    lineWidth: isLifted ? 3 : (isSwapCandidate ? 2 : 1)
                )
        }
        .contentShape(Rectangle())
        .accessibilityLabel("\(wind.rawValue) 작사 편집")
        .accessibilityValue("\(player.name.isEmpty ? "작사 미선택" : player.name), 점수 \(player.score.map(String.init) ?? "미입력")")
    }

    private var windButton: some View {
        Button(action: onSetEast) {
            Text(wind.rawValue)
                .frame(width: 27, height: 27)
                .foregroundStyle(wind == .east ? Color.white : Color.teal)
                .background(wind == .east ? Color.teal : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.teal)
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
        onEdit: {}
    )
    .frame(width: 164, height: 120)
    .padding()
}
