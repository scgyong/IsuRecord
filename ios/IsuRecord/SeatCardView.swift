import SwiftUI

struct SeatCardView: View {
    let player: GameDraft.Player
    let wind: GameDraft.Wind
    let onSetEast: () -> Void
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    onSetEast()
                } label: {
                    Text(wind.rawValue)
                        .frame(width: 27, height: 27)
                        .foregroundStyle(wind == .east ? Color.white : Color.teal)
                        .background(wind == .east ? Color.teal : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.teal)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(wind.rawValue) 자리")
                .accessibilityHint("이 자리를 동가로 지정")

                Button {
                    onEdit()
                } label: {
                    Text(player.score.map { $0.formatted() } ?? "—")
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(wind.rawValue) 점수 \(player.score.map(String.init) ?? "미입력")")
            }

            Button(player.name.isEmpty ? "작사 선택" : player.name) {
                onEdit()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.teal)
            .frame(maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: 224, maxHeight: .infinity)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary)
        }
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
