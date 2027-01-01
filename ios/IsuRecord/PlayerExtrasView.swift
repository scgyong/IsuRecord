import SwiftUI

struct PlayerExtrasView: View {
    let name: String
    let wind: GameDraft.Wind
    @State var gifts: [GameDraft.Extra]
    @State var yakumans: [GameDraft.Extra]
    @State var stars = 0
    let client: MavelyClient?
    var onCancel: () -> Void = {}
    var onChangeEdits: (Bool) -> Void = { _ in }
    let onClose: ([GameDraft.Extra], [GameDraft.Extra], Int) -> Void

    @State private var original: GameDraft.Player?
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
                SeatEditorCancelButton(action: onCancel)
                SeatWindBadge(wind: wind)
                Text(name).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.78)
                Spacer()
                SeatEditorMicrophoneButton(listening: speech.listening, label: "음성으로 후원 검색") {
                    if speech.listening {
                        speech.finishSpeaking()
                    } else {
                        searching = false
                        finishGiftSearch()
                        query = ""
                        voiceAttempt = UUID()
                    }
                }
            }
            .padding()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    capsule {
                        Stepper("별 \(stars)", value: $stars, in: 0...Int(Int32.max))
                    }
                    giftEditor
                    yakumanEditor
                    addedRows($gifts)
                    addedRows($yakumans, prefix: "역만 - ")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .font(.title3)
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 6) {
                ForEach(0..<2) { _ in
                    Button {} label: { ScoreEditorKeyLabel(title: "적용") }
                        .hidden()
                        .accessibilityHidden(true)
                }
                Button { onClose(gifts, yakumans, stars) } label: {
                    ScoreEditorKeyLabel(title: "적용")
                }
            }
            .buttonStyle(.borderedProminent)
            .padding(12)
        }
        .onAppear {
            stars = max(0, stars)
            if original == nil { original = editedExtras }
        }
        .onChange(of: editedExtras) { _, value in onChangeEdits(value != original) }
        .onChange(of: searching) { _, active in
            if active, voiceAttempt != nil {
                query = speech.transcript
                finishGiftSearch()
            }
        }
        .task(id: voiceAttempt) {
            guard voiceAttempt != nil else { return }
            await speech.start(hints: giftOptions.map(\.name))
        }
        .onDisappear { speech.stop() }
        .task {
            async let gifts: Void = loadGifts()
            async let yakumans: Void = loadYakumans()
            _ = await (gifts, yakumans)
        }
    }

    private var editedExtras: GameDraft.Player {
        .init(gifts: gifts, yakumans: yakumans, stars: stars)
    }

    private var giftText: Binding<String> {
        Binding(
            get: { voiceAttempt == nil ? query : speech.transcript },
            set: { value in
                query = value
                finishGiftSearch()
            }
        )
    }

    private func finishGiftSearch() {
        selectedGift = nil
        voiceAttempt = nil
        speech.stop()
    }

    private var giftEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            capsule {
                HStack(spacing: 6) {
                    Text("후원").fixedSize()
                    TextField(speech.listening ? "듣는 중…" : "이름 검색", text: giftText)
                        .focused($searching)
                    Button {
                        Task { await loadGifts(reload: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.borderless)
                    .disabled(loadingGifts || client == nil)
                    .accessibilityLabel("후원 목록 새로고침")
                }
            }

            if loadingGifts { ProgressView().padding(.leading, 12) }
            if giftError { status("후원 목록을 불러오지 못했어요.") }
            if voiceAttempt != nil, selectedGift == nil, let error = speech.message { status(error) }
            if let selectedGift {
                HStack {
                    Text(selectedGift.name)
                    Spacer()
                    Button("추가") {
                        gifts.append(selectedGift)
                        finishGiftSearch()
                        query = ""
                        searching = false
                    }
                    .buttonStyle(.bordered)
                    .disabled(loadingGifts)
                    .accessibilityLabel("후원 추가")
                }
                .padding(.horizontal, 12)
            } else if !giftText.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !loadingGifts && !giftError && filteredGifts.isEmpty { status("검색 결과가 없어요.") }
                ForEach(filteredGifts) { option in
                    Button {
                        searching = false
                        speech.stop()
                        selectedGift = option
                    } label: {
                        Text(option.name)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var yakumanEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            capsule {
                HStack {
                    Menu {
                        ForEach(yakumanOptions) { option in
                            Button(option.name) { selectedYakuman = option }
                        }
                    } label: {
                        HStack {
                            Text(selectedYakuman?.name ?? "역만 추가")
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if selectedYakuman == nil { Image(systemName: "chevron.down") }
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(yakumanOptions.isEmpty)
                    if let selectedYakuman {
                        Button("추가") {
                            yakumans.append(selectedYakuman)
                            self.selectedYakuman = nil
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("역만 추가")
                    }
                }
            }
            if loadingYakumans { ProgressView().padding(.leading, 12) }
            if yakumanError {
                Button("역만 목록 다시 불러오기") { Task { await loadYakumans() } }
                    .padding(.leading, 12)
            }
        }
    }

    private func capsule<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .overlay { Capsule().strokeBorder(Color.secondary.opacity(0.55)).allowsHitTesting(false) }
    }

    private func status(_ message: String) -> some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.leading, 12)
    }

    private func addedRows(_ items: Binding<[GameDraft.Extra]>, prefix: String = "") -> some View {
        ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { index, item in
            HStack {
                Text(prefix + item.name)
                Spacer()
                Button("삭제", role: .destructive) { items.wrappedValue.remove(at: index) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(prefix)\(item.name) 삭제")
            }
            .frame(minHeight: 34)
            .padding(.horizontal, 12)
        }
    }

    private func loadGifts(reload: Bool = false) async {
        guard let client, !loadingGifts else { return }
        loadingGifts = true
        giftError = false
        defer { loadingGifts = false }
        do {
            giftOptions = try await client.fetchExtras(.gifts, reload: reload)
            if let selectedGift { self.selectedGift = giftOptions.first { $0.id == selectedGift.id } }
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
    PlayerExtrasView(name: "김기용", wind: .east, gifts: [.init(id: 1, name: "후원 예시")],
                     yakumans: [.init(id: 2, name: "국사무쌍")], client: nil) { _, _, _ in }
}
