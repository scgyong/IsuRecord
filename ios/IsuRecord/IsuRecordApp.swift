import SwiftUI

@main
struct IsuRecordApp: App {
    var body: some Scene {
        WindowGroup {
            RecordView()
        }
    }
}

private struct RecordView: View {
    // Physical positions in order from the near edge toward the right.
    private let winds = ["東", "南", "西", "北"]
    @State private var players = Array(repeating: Player(), count: 4)
    @State private var east = 0
    @State private var deposit = 0
    @State private var editing: Int?
    @State private var name = ""
    @State private var score = ""

    private struct Player {
        var name = ""
        var score: Int?
    }

    private var total: Int? {
        let scores = players.compactMap(\.score)
        return scores.count == players.count ? scores.reduce(0, +) : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    card(2)
                    HStack(spacing: 12) {
                        card(3)
                        card(1)
                    }
                    card(0)

                    Divider().padding(.top, 8)
                    LabeledContent("점수 합계") {
                        Text(total.map { $0.formatted() } ?? "—")
                    }
                    HStack {
                        Text("공탁금")
                        Spacer()
                        Button { deposit -= 1_000 } label: {
                            Image(systemName: "minus")
                        }
                        .accessibilityLabel("공탁금 1,000점 빼기")
                        .disabled(deposit == 0)
                        Text(deposit.formatted()).monospacedDigit()
                        Button { deposit += 1_000 } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("공탁금 1,000점 더하기")
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: 460)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("새 대국")
            .sheet(isPresented: Binding(
                get: { editing != nil },
                set: { if !$0 { editing = nil } }
            )) {
                NavigationStack {
                    Form {
                        TextField("작사 이름", text: $name)
                        TextField("점수 (100점 단위)", text: $score)
                            .keyboardType(.numbersAndPunctuation)
                        if let value = parsedScore {
                            LabeledContent("입력 점수", value: value.formatted())
                        }
                    }
                    .navigationTitle("작사 편집")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("취소") { editing = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("완료", action: applyEdit)
                                .disabled(!score.isEmpty && parsedScore == nil)
                        }
                    }
                }
            }
        }
    }

    private func card(_ position: Int) -> some View {
        let wind = winds[(position - east + winds.count) % winds.count]
        let player = players[position]

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    east = position
                } label: {
                    Text(wind)
                        .frame(width: 27, height: 27)
                        .foregroundStyle(position == east ? Color.white : Color.teal)
                        .background(position == east ? Color.teal : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.teal)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(wind) 자리")
                .accessibilityHint("이 자리를 동가로 지정")

                Button {
                    edit(position)
                } label: {
                    Text(player.score.map { $0.formatted() } ?? "—")
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(wind) 점수 \(player.score.map(String.init) ?? "미입력")")
            }

            Button(player.name.isEmpty ? "작사 선택" : player.name) {
                edit(position)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.teal)
        }
        .padding(10)
        .frame(maxWidth: 224)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary)
        }
    }

    private var parsedScore: Int? {
        guard let units = Int(score), (-9_999...9_999).contains(units) else { return nil }
        return units * 100
    }

    private func edit(_ position: Int) {
        name = players[position].name
        score = players[position].score.map { String($0 / 100) } ?? ""
        editing = position
    }

    private func applyEdit() {
        guard let editing else { return }
        players[editing] = Player(name: name.trimmingCharacters(in: .whitespacesAndNewlines), score: parsedScore)
        self.editing = nil
    }
}
