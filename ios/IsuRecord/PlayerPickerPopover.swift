import SwiftUI

enum PlayerPickerMode: String, Identifiable {
    case voice, recent, search

    var id: Self { self }
}

struct PlayerPickerPopover: View {
    let mode: PlayerPickerMode
    let client: MavelyClient?
    var wind: GameDraft.Wind? = nil
    let onChoose: (String) -> Void

    @State private var modeOverride: PlayerPickerMode?
    @State private var query = ""
    @State private var names: [String] = []
    @State private var recent: [String] = []
    @State private var dates: [String: String] = [:]
    @State private var loaded = false
    @State private var speech = PlayerSpeechInput()
    @State private var voiceAttempt: UUID? = UUID()
    @FocusState private var focused: Bool

    private var currentMode: PlayerPickerMode { modeOverride ?? mode }
    private var recentOrder: [String: Int] {
        Dictionary(uniqueKeysWithValues: recent.enumerated().map { ($0.element, $0.offset) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 176)
            } else if candidates.isEmpty {
                Text("표시할 작사가 없어요").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 176)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(candidates, id: \.self) { name in
                            Button { onChoose(name) } label: {
                                Text(name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(height: 176)
            }
            if currentMode == .search {
                TextField("이름 또는 초성 검색", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .task { await loadDirectory() }
        .task(id: voiceAttempt) {
            guard voiceAttempt != nil, currentMode == .voice, let client else { return }
            let hints = await client.cachedPlayerDirectory().recent
            guard !Task.isCancelled else { return }
            await speech.start(hints: hints)
        }
        .task(id: currentMode) {
            if currentMode == .search { focused = true }
        }
        .task(id: lookupGroups) {
            dates = [:]
            guard let client, !lookupGroups.isEmpty else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
                var found: [String: String] = [:]
                for group in lookupGroups {
                    try Task.checkCancellation()
                    found.merge(await client.latestGameDates(for: group)) { _, new in new }
                }
                try Task.checkCancellation()
                dates = found
            } catch {}
        }
        .onDisappear { speech.stop() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                if speech.listening {
                    Image(systemName: "waveform")
                        .foregroundStyle(.teal)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                } else {
                    Button {
                        focused = false
                        modeOverride = .voice
                        voiceAttempt = UUID()
                    } label: {
                        Image(systemName: "mic")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("음성 인식 시작")
                }

                HStack(spacing: 5) {
                    if let wind { SeatWindBadge(wind: wind) }
                    Text(pickerTitle)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)

                Button {
                    if speech.listening {
                        speech.finishSpeaking()
                    } else {
                        speech.stop()
                        voiceAttempt = nil
                        query = ""
                        modeOverride = .search
                        focused = true
                    }
                } label: {
                    Image(systemName: speech.listening ? "xmark" : "magnifyingglass")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(speech.listening ? "음성 인식 종료" : "이름 또는 초성으로 검색")
            }
            .buttonStyle(.plain)
            if currentMode == .voice {
                if !speech.transcript.isEmpty {
                    Text(speech.transcript)
                        .fontWeight(.semibold)
                        .foregroundStyle(.teal)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                if let message = speech.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    private var pickerTitle: String {
        switch currentMode {
        case .recent: return "최근 작사"
        case .search: return "작사 검색"
        case .voice: return speech.listening ? "듣는 중…" : "음성 검색"
        }
    }

    private var rankedSpeech: [(name: String, score: Int)] {
        guard !speech.alternatives.isEmpty else { return [] }
        return names.compactMap { name in
            let score = speech.alternatives.enumerated().map { index, transcript in
                PlayerNameSearch.speechScore(for: name, transcript: transcript) - index * 6
            }.max() ?? 0
            return score >= 45 ? (name, score) : nil
        }.sorted { $0.score > $1.score }
    }

    private var filtered: [String] {
        names.filter { PlayerNameSearch.matches($0, query: query) }
    }

    private var lookupGroups: [[String]] {
        let shortlistGroups: [[String]]
        switch currentMode {
        case .recent: return []
        case .search:
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
            shortlistGroups = [filtered]
        case .voice:
            guard !speech.listening, !speech.finishing else { return [] }
            let grouped = Dictionary(grouping: rankedSpeech, by: \.score)
            shortlistGroups = grouped.keys.sorted(by: >).compactMap { score in
                grouped[score]?.map(\.name)
            }
        }
        return shortlistGroups.compactMap { group in
            guard (2...3).contains(group.count) else { return nil }
            let missing = group.filter { recentOrder[$0] == nil }
            return missing.count >= 2 ? missing : nil
        }
    }

    private var candidates: [String] {
        switch currentMode {
        case .recent: return recent
        case .search:
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return recent
            }
            return ordered(filtered, useDates: (2...3).contains(filtered.count))
        case .voice:
            let grouped = Dictionary(grouping: rankedSpeech, by: \.score)
            return grouped.keys.sorted(by: >).flatMap { score in
                let group = grouped[score]?.map(\.name) ?? []
                return (2...3).contains(group.count) ? ordered(group, useDates: true) : group
            }
        }
    }

    private func ordered(_ group: [String], useDates: Bool) -> [String] {
        let ranks = recentOrder
        return group.sorted { left, right in
            let a = ranks[left]
            let b = ranks[right]
            if (a != nil) != (b != nil) { return a != nil }
            guard useDates else { return false }
            if let a, let b { return a < b }
            return (dates[left] ?? "") > (dates[right] ?? "")
        }
    }

    private func loadDirectory() async {
        guard let client else {
            names = ["김둘이", "김두리", "김두리z", "김기용"]
            recent = ["김두리z", "김기용"]
            loaded = true
            return
        }
        let cached = await client.cachedPlayerDirectory()
        updateDirectory(names: cached.names, recent: cached.recent)
        async let members = try? client.fetchMembers()
        async let games = try? client.fetchRecentGames()
        let (updatedMembers, updatedGames) = await (members, games)
        guard !Task.isCancelled else { return }
        updateDirectory(
            names: updatedMembers?.map(\.name) ?? cached.names,
            recent: updatedGames?.flatMap(\.seats).compactMap(\.name) ?? cached.recent
        )
    }

    private func updateDirectory(names: [String], recent: [String]) {
        let roster = Set(names.filter { !$0.isEmpty })
        self.names = roster.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var seen = Set<String>()
        self.recent = recent.filter { roster.contains($0) && seen.insert($0).inserted }
        loaded = true
    }
}

#Preview("작사 검색 팝업") {
    PlayerPickerPopover(mode: .search, client: nil, onChoose: { _ in })
}
