import SwiftUI

struct PlayerExtrasView: View {
    let name: String
    @State var gifts: [GameDraft.Extra]
    @State var yakumans: [GameDraft.Extra]
    let client: MavelyClient?
    let onClose: ([GameDraft.Extra], [GameDraft.Extra]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var speech = PlayerSpeechInput()
    @State private var voiceAttempt: UUID?
    @FocusState private var searching: Bool
    @State private var giftOptions: [GameDraft.Extra] = []
    @State private var yakumanOptions: [GameDraft.Extra] = []
    @State private var selectedGift: GameDraft.Extra?
    @State private var selectedYakuman: GameDraft.Extra?
    @State private var loadingGifts = false
    @State private var loadingYakumans = false
    @State private var giftError = false
    @State private var yakumanError = false

    private var filteredGifts: [GameDraft.Extra] {
        if voiceAttempt != nil {
            return giftOptions.compactMap { option -> (GameDraft.Extra, Int)? in
                let score = speech.alternatives.enumerated().map { index, transcript in
                    PlayerNameSearch.speechScore(for: option.name, transcript: transcript) - index * 6
                }.max() ?? 0
                return score >= 45 ? (option, score) : nil
            }.sorted { first, second in
                if first.1 != second.1 { return first.1 > second.1 }
                return first.0.name.localizedStandardCompare(second.0.name) == .orderedAscending
            }.map(\.0)
        }
        return giftOptions.filter { PlayerNameSearch.matches($0.name, query: query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("역만/후원").font(.headline)
                Spacer()
                Text(name).lineLimit(1)
                Button("닫기") {
                    onClose(gifts, yakumans)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            List {
                if !gifts.isEmpty { addedSection("추가한 후원", items: $gifts) }
                if !yakumans.isEmpty { addedSection("추가한 역만", items: $yakumans) }

                Section("후원") {
                    HStack {
                        Button {
                            if speech.listening {
                                speech.finishSpeaking()
                            } else {
                                searching = false
                                selectedGift = nil
                                voiceAttempt = UUID()
                            }
                        } label: {
                            Image(systemName: speech.listening ? "stop.circle" : "mic")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(speech.listening ? "후원 음성 인식 종료" : "음성으로 후원 검색")
                        TextField("후원 이름 또는 초성 검색", text: $query)
                            .focused($searching)
                        Button {
                            Task { await loadGifts(reload: true) }
                        } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .disabled(loadingGifts || client == nil)
                        .accessibilityLabel("후원 목록 새로고침")
                    }
                    if voiceAttempt != nil && selectedGift == nil {
                        if speech.listening { Text("듣는 중…").foregroundStyle(.secondary) }
                        if !speech.transcript.isEmpty { Text(speech.transcript).foregroundStyle(.teal) }
                        if let message = speech.message { Text(message).foregroundStyle(.secondary) }
                    }
                    if loadingGifts { ProgressView() }
                    if giftError { Text("후원 목록을 불러오지 못했어요.").foregroundStyle(.secondary) }
                    if let selectedGift {
                        Text(selectedGift.name)
                    } else if voiceAttempt != nil ? !speech.transcript.isEmpty
                                : !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if !loadingGifts && !giftError && filteredGifts.isEmpty {
                            Text("검색 결과가 없어요.").foregroundStyle(.secondary)
                        }
                        ForEach(filteredGifts) { option in
                            Button {
                                speech.stop()
                                selectedGift = option
                            } label: {
                                Text(option.name)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("후원 추가") {
                        guard let selectedGift else { return }
                        gifts.append(selectedGift)
                        self.selectedGift = nil
                        query = ""
                        voiceAttempt = nil
                    }
                    .disabled(selectedGift == nil || loadingGifts)
                }

                Section("역만") {
                    if loadingYakumans { ProgressView() }
                    if yakumanError {
                        Button("역만 목록 다시 불러오기") { Task { await loadYakumans() } }
                    }
                    Menu {
                        ForEach(yakumanOptions) { option in
                            Button(option.name) { selectedYakuman = option }
                        }
                    } label: {
                        HStack {
                            Text(selectedYakuman?.name ?? "역만 선택")
                            Spacer()
                            Image(systemName: "chevron.down")
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(yakumanOptions.isEmpty)
                    Button("역만 추가") {
                        guard let selectedYakuman else { return }
                        yakumans.append(selectedYakuman)
                        self.selectedYakuman = nil
                    }
                    .disabled(selectedYakuman == nil)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: query) { _, _ in
            selectedGift = nil
            voiceAttempt = nil
            speech.stop()
        }
        .onChange(of: searching) { _, active in
            if active {
                voiceAttempt = nil
                speech.stop()
                selectedGift = nil
            }
        }
        .task(id: voiceAttempt) {
            guard voiceAttempt != nil else { return }
            await speech.start(hints: giftOptions.map(\.name))
        }
        .onDisappear { speech.stop() }
        .interactiveDismissDisabled()
        .task {
            async let gifts: Void = loadGifts()
            async let yakumans: Void = loadYakumans()
            _ = await (gifts, yakumans)
        }
    }

    private func addedSection(_ title: String, items: Binding<[GameDraft.Extra]>) -> some View {
        Section(title) {
            ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { index, item in
                HStack {
                    Text(item.name)
                    Spacer()
                    Button("삭제", role: .destructive) { items.wrappedValue.remove(at: index) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(item.name) 삭제")
                }
            }
        }
    }

    private func loadGifts(reload: Bool = false) async {
        guard let client, !loadingGifts else { return }
        loadingGifts = true
        giftError = false
        defer { loadingGifts = false }
        do {
            giftOptions = try await client.fetchExtras(.gifts, reload: reload)
            if let selectedGift { self.selectedGift = filteredGifts.first { $0.id == selectedGift.id } }
        } catch {
            giftError = true
        }
    }

    private func loadYakumans() async {
        guard let client else { return }
        loadingYakumans = true
        yakumanError = false
        defer { loadingYakumans = false }
        do {
            yakumanOptions = try await client.fetchExtras(.awards)
        } catch {
            yakumanError = true
        }
    }
}

#Preview {
    PlayerExtrasView(name: "김기용", gifts: [.init(id: 1, name: "후원 예시")],
                     yakumans: [.init(id: 2, name: "국사무쌍")], client: nil) { _, _ in }
}
