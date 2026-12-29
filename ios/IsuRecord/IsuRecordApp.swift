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
            GeometryReader { geometry in
                if geometry.size.width > geometry.size.height && geometry.size.width >= 600 {
                    landscapeLayout(size: geometry.size)
                } else {
                    portraitLayout
                }
            }
            .navigationTitle("새 대국")
            .navigationBarTitleDisplayMode(.inline)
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

    private var portraitLayout: some View {
        GeometryReader { geometry in
            ScrollView {
                seatRows(availableHeight: geometry.size.height - 32)
                    .frame(maxWidth: 460)
                    .padding(16)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            scoreSummary
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(.background)
        }
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let summaryWidth = (size.width - 56) * 0.34

        return ScrollView {
            HStack(spacing: 24) {
                seatRows(availableHeight: size.height - 24)
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                scoreSummary
                    .frame(width: summaryWidth)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func seatRows(availableHeight: CGFloat) -> some View {
        let spacing: CGFloat = 8
        let rowHeight = max(72, (availableHeight - 2 * spacing) / 3)

        let columnSpacing: CGFloat = 12

        return GeometryReader { geometry in
            let cardWidth = min(224, max(0, (geometry.size.width - columnSpacing) / 2))

            VStack(spacing: spacing) {
                card(2)
                    .frame(width: cardWidth, height: rowHeight)
                HStack(spacing: columnSpacing) {
                    card(3)
                        .frame(width: cardWidth, height: rowHeight)
                    card(1)
                        .frame(width: cardWidth, height: rowHeight)
                }
                card(0)
                    .frame(width: cardWidth, height: rowHeight)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 3 * rowHeight + 2 * spacing)
    }

    private var scoreSummary: some View {
        VStack(spacing: 12) {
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
            .frame(maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: 224, maxHeight: .infinity)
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

#Preview("새 대국") {
    RecordView()
}
