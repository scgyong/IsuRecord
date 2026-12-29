import SwiftUI

struct PlayerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var name: String
    @State private var score: String

    @State private var query = ""
    @State private var choosingName = false
    @State private var recentNames: [String]?
    @State private var members: [MavelyClient.Member]?
    @State private var recentFailed = false
    @State private var membersFailed = false
    @State private var latestGameDates: [String: String] = [:]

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
            .task(id: scenePhase) {
                guard scenePhase == .active || client == nil else { return }
                await loadRecentNames()
            }
            .task { await loadMembers() }
            .navigationTitle("작사 편집")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        onSave(GameDraft.Player(
                            name: name,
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
            if search.isEmpty {
                recentSection
            }
            Section("전체 작사") {
                if membersFailed {
                    Button("전체 작사 다시 불러오기") { Task { await loadMembers() } }
                } else if members != nil {
                    if matchingMembers.isEmpty {
                        Text("표시할 작사가 없어요").foregroundStyle(.secondary)
                    }
                    ForEach(matchingMembers) { member in
                        nameChoice(member.name)
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle("작사 선택")
        .searchable(text: $query, prompt: "이름 또는 초성 검색")
        .task(id: latestLookupNames) {
            let names = latestLookupNames
            latestGameDates = [:]
            guard !names.isEmpty, let client else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
                let dates = await client.latestGameDates(for: names)
                try Task.checkCancellation()
                latestGameDates = dates
            } catch {
                // A new query replaced these candidates.
            }
        }
    }

    private var recentSection: some View {
        Section("최근 작사") {
            if recentFailed {
                Button("최근 작사 다시 불러오기") { Task { await loadRecentNames() } }
            } else if let recentNames, let members {
                let rosterNames = Set(members.map(\.name))
                let matches = recentNames.filter { rosterNames.contains($0) }
                if matches.isEmpty {
                    Text("표시할 최근 작사가 없어요").foregroundStyle(.secondary)
                }
                ForEach(matches, id: \.self) { candidate in
                    nameChoice(candidate)
                }
            } else if membersFailed {
                Text("전체 작사 목록을 불러오면 최근 작사를 선택할 수 있어요.")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
    }

    private var search: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchMatches: [MavelyClient.Member] {
        (members ?? []).filter { matchesQuery($0.name) }
    }

    private var latestLookupNames: [String] {
        guard !search.isEmpty, let recentNames else { return [] }
        let matches = searchMatches
        guard (2...3).contains(matches.count) else { return [] }

        let missing = Set(matches.map(\.name)).subtracting(recentNames)
        return missing.count >= 2 ? missing.sorted() : []
    }

    private var matchingMembers: [MavelyClient.Member] {
        let matches = searchMatches
        guard !search.isEmpty, let recentNames else { return matches }

        let recentOrder = Dictionary(uniqueKeysWithValues: recentNames.enumerated().map {
            ($0.element, $0.offset)
        })
        return matches.sorted { left, right in
            let leftRank = recentOrder[left.name]
            let rightRank = recentOrder[right.name]
            if (leftRank != nil) != (rightRank != nil) { return leftRank != nil }
            guard (2...3).contains(matches.count) else { return false }
            if let leftRank, let rightRank { return leftRank < rightRank }

            // Mavely returns consistently formatted, sortable local date strings.
            let leftDate = latestGameDates[left.name] ?? ""
            let rightDate = latestGameDates[right.name] ?? ""
            return leftDate > rightDate
        }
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
        PlayerNameSearch.matches(candidate, query: search)
    }

    private func loadRecentNames() async {
        guard let client else {
            recentNames = ["김두리", "김두리z"]
            return
        }
        recentFailed = false
        do {
            let games = try await client.fetchRecentGames()
            try Task.checkCancellation()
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
            members = [.init(id: 1, name: "김두리"), .init(id: 2, name: "김두리z")]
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
        player: GameDraft.Player(name: "김두리", score: 25_800),
        client: nil,
        onSave: { _ in }
    )
}
