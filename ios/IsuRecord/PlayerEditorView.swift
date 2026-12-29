import SwiftUI

struct PlayerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var score: String

    @State private var query = ""
    @State private var choosingName = false
    @State private var recentNames: [String]?
    @State private var members: [MavelyClient.Member]?
    @State private var recentFailed = false
    @State private var membersFailed = false

    private let client: MavelyClient?
    let onSave: (GameDraft.Player) -> Void

    init(
        player: GameDraft.Player,
        client: MavelyClient? = .shared,
        onSave: @escaping (GameDraft.Player) -> Void
    ) {
        self.client = client
        _name = State(initialValue: player.name)
        _score = State(initialValue: player.score.map { String($0 / 100) } ?? "")
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Button {
                    choosingName = true
                } label: {
                    LabeledContent("작사 이름", value: name.isEmpty ? "선택" : name)
                }
                TextField("점수 (100점 단위)", text: $score)
                    .keyboardType(.numbersAndPunctuation)
                if let value = parsedScore {
                    LabeledContent("입력 점수", value: value.formatted())
                }
            }
            .navigationDestination(isPresented: $choosingName) { namePicker }
            .task { await loadRecentNames() }
            .task { await loadMembers() }
            .navigationTitle("작사 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onSave(GameDraft.Player(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            score: parsedScore
                        ))
                    }
                    .disabled(!score.isEmpty && parsedScore == nil)
                }
            }
        }
    }

    private var namePicker: some View {
        List {
            Section("직접 입력") {
                TextField("작사 이름", text: $name)
            }
            Section("최근 작사") {
                if recentFailed {
                    Button("최근 작사 다시 불러오기") { Task { await loadRecentNames() } }
                } else if let recentNames {
                    let matches = recentNames.filter(matchesQuery)
                    if matches.isEmpty {
                        Text("표시할 최근 작사가 없어요").foregroundStyle(.secondary)
                    }
                    ForEach(matches, id: \.self) { candidate in
                        nameChoice(candidate)
                    }
                } else {
                    ProgressView()
                }
            }
            Section("전체 작사") {
                if membersFailed {
                    Button("전체 작사 다시 불러오기") { Task { await loadMembers() } }
                } else if let members {
                    let matches = members.filter { matchesQuery($0.name) }
                    if matches.isEmpty {
                        Text("표시할 작사가 없어요").foregroundStyle(.secondary)
                    }
                    ForEach(matches) { member in
                        nameChoice(member.name)
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle("작사 선택")
        .searchable(text: $query, prompt: "작사 검색")
    }

    private func nameChoice(_ candidate: String) -> some View {
        Button {
            name = candidate
            choosingName = false
        } label: {
            HStack {
                Text(candidate)
                Spacer()
                if name == candidate {
                    Image(systemName: "checkmark")
                }
            }
        }
    }

    private func matchesQuery(_ candidate: String) -> Bool {
        query.isEmpty || candidate.localizedCaseInsensitiveContains(query)
    }

    private func loadRecentNames() async {
        guard let client else {
            recentNames = ["작사 예시"]
            return
        }
        recentFailed = false
        do {
            let games = try await client.fetchRecentGames()
            var seen = Set<String>()
            recentNames = games.flatMap(\.seats).compactMap { seat in
                guard let name = seat.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty, seen.insert(name).inserted else { return nil }
                return name
            }
        } catch {
            if !Task.isCancelled { recentFailed = true }
        }
    }

    private func loadMembers() async {
        guard let client else {
            members = [.init(id: 1, name: "작사 예시")]
            return
        }
        membersFailed = false
        do {
            members = try await client.fetchMembers().sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        } catch {
            if !Task.isCancelled { membersFailed = true }
        }
    }

    private var parsedScore: Int? {
        guard let units = Int(score), (-9_999...9_999).contains(units) else { return nil }
        return units * 100
    }
}

#Preview("작사 편집") {
    PlayerEditorView(
        player: GameDraft.Player(name: "작사 예시", score: 25_800),
        client: nil,
        onSave: { _ in }
    )
}
