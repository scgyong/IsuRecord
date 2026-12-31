import SwiftUI
import WebKit

struct RecordView: View {
    var client: MavelyClient? = .shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = GameDraft()
    @State private var lastRegisteredDraft: GameDraft?
    @State private var reloadID: UUID?
    @State private var draftBaseline = GameDraft()
    @State private var confirmNewGame = false
    @State private var reloadAfterConfirmation = false
    @State private var reloadGames: [MavelyClient.RecentGame] = []
    @State private var reloadedGameID: Int?
    @State private var editor: SeatEditor?
    @State private var editorHasChanges = false
    @State private var nameChange: NameChange?

    private struct SeatEditor: Equatable {
        enum Kind: Equatable { case name(PlayerPickerMode), score, extras }
        let seat: Int
        let kind: Kind
    }

    private struct NameChange {
        let seat: Int
        let name: String
    }

    private struct BoardCenterKey: PreferenceKey {
        static var defaultValue: Anchor<CGPoint>? { nil }

        static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
            value = nextValue() ?? value
        }
    }

    @AppStorage("mavely.liveRegistration") private var liveRegistration = false
    @State private var settingsOpen = false
    @State private var mavelyOpen = false
    @State private var scoreScanOpen = false
    @State private var pendingLiveRegistration = false
    @State private var isRegistering = false
    @State private var registrationNotice: RegistrationNotice?

    private struct RegistrationNotice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                Group {
                    if geometry.size.width > geometry.size.height && geometry.size.width >= 600 {
                        landscapeLayout(size: geometry.size)
                    } else {
                        portraitLayout
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(editor != nil)
                .allowsHitTesting(!isRegistering && editor == nil)
                .overlayPreferenceValue(BoardCenterKey.self) { anchor in
                    if let anchor {
                        editorOverlay(in: geometry, boardCenter: geometry[anchor])
                    }
                }
            }
            .background {
                GeometryReader { geometry in
                    Image("saki_bg")
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                .ignoresSafeArea()
            }
            .onChange(of: editor) { _, _ in editorHasChanges = false }
            .onChange(of: draft) { _, current in
                if current != draftBaseline { reloadedGameID = nil }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: scenePhase) {
                guard scenePhase == .active, let client else { return }
                await client.reconcileRecentRegistrations()
            }
            .sheet(isPresented: $mavelyOpen) {
                NavigationStack {
                    MavelyWebView()
                        .navigationTitle("Mavely")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("닫기") { mavelyOpen = false }
                            }
                        }
                }
                .presentationDetents([.large])
            }
            .sheet(isPresented: $settingsOpen) {
                NavigationStack {
                    Form {
                        Picker("등록 모드", selection: $pendingLiveRegistration) {
                            Text("가상등록").tag(false)
                            Text("실제등록").tag(true)
                        }
                        .pickerStyle(.inline)
                        Text(pendingLiveRegistration
                             ? "등록 버튼을 누르면 Mavely에 대국을 업로드해요."
                             : "등록 JSON을 콘솔에 출력하고 가상으로 성공 처리해요.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .navigationTitle("설정")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("취소") { settingsOpen = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("저장") {
                                liveRegistration = pendingLiveRegistration
                                settingsOpen = false
                            }
                        }
                    }
                }
            }
            .fullScreenCover(isPresented: $scoreScanOpen) {
                ScoreScanView(draft: draft) { scores, deposit in
                    for seat in draft.players.indices {
                        if let score = scores[seat] { draft.players[seat].score = score }
                    }
                    draft.deposit = deposit
                }
            }
            .alert("새 게임을 입력하시겠습니까?", isPresented: $confirmNewGame) {
                Button("취소", role: .cancel) {}
                Button("새 게임", role: .destructive) { beginNewGame(reload: reloadAfterConfirmation) }
            }
            .alert("작사를 바꿀까요?", isPresented: Binding(
                get: { nameChange != nil },
                set: { if !$0 { nameChange = nil } }
            ), presenting: nameChange) { change in
                Button("취소", role: .cancel) {}
                Button("변경", role: .destructive) {
                    var player = draft.players[change.seat]
                    player.name = change.name
                    player.gifts = []
                    player.yakumans = []
                    player.stars = 0
                    draft.players[change.seat] = player
                }
            } message: { _ in
                Text("이 작사에게 추가한 별·후원·역만을 현재 초안에서 지웁니다.")
            }
            .alert(item: $registrationNotice) { notice in
                Alert(title: Text(notice.title), message: Text(notice.message))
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
            scoreSummary()
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
        }
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let summaryWidth = (size.width - 56) * 0.30

        return ScrollView {
            HStack(alignment: .center, spacing: 24) {
                seatRows(availableHeight: size.height - 24, compact: true)
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                scoreSummary(stacked: true)
                    .frame(width: summaryWidth)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func seatRows(availableHeight: CGFloat, compact: Bool = false) -> some View {
        SeatBoardView(
            draft: $draft,
            availableHeight: availableHeight,
            compact: compact,
            registrationControls: .init(openMavely: { mavelyOpen = true }, settingsEnabled: editor == nil && !isRegistering) {
                pendingLiveRegistration = liveRegistration
                settingsOpen = true
            },
            onCamera: {
                guard editor == nil, !isRegistering else { return }
                scoreScanOpen = true
            },
            onNewGame: { requestNewGame(reload: false) },
            onReload: client == nil || !MavelyClient.networkEnabled ? nil : {
                requestNewGame(reload: true)
            },
            isReloading: reloadID != nil,
            onName: { editor = SeatEditor(seat: $0, kind: .name($1)) },
            onExtras: { editor = SeatEditor(seat: $0, kind: .extras) },
            onScore: { editor = SeatEditor(seat: $0, kind: .score) }
        )
        .anchorPreference(key: BoardCenterKey.self, value: .center) { $0 }
    }

    private func requestNewGame(reload: Bool) {
        if draft != draftBaseline {
            reloadAfterConfirmation = reload
            confirmNewGame = true
        } else {
            beginNewGame(reload: reload)
        }
    }

    private func beginNewGame(reload: Bool) {
        if reload {
            Task { await reloadRecentPlayers() }
        } else {
            reloadID = nil
            reloadedGameID = nil
            reloadGames = []
            lastRegisteredDraft = nil
            draft.startNewGame()
            draftBaseline = draft
        }
    }

    @MainActor
    private func reloadRecentPlayers() async {
        guard let client, reloadID == nil else { return }
        let id = UUID()
        let originalDraft = draft
        reloadID = id
        defer { if reloadID == id { reloadID = nil } }

        do {
            let previousID = draft == draftBaseline ? reloadedGameID : nil
            let games: [MavelyClient.RecentGame]
            if previousID != nil {
                games = reloadGames
            } else {
                games = Array(try await client.fetchRecentGames(forceRefresh: true).prefix(5))
            }
            guard reloadID == id, draft == originalDraft, editor == nil, !scoreScanOpen else { return }
            var namesByWind: [GameDraft.Wind: String] = [:]
            let nextIndex = games.firstIndex { $0.id == previousID }.map { ($0 + 1) % games.count } ?? 0
            let game = games.isEmpty ? nil : games[nextIndex]
            for seat in game?.seats ?? [] {
                guard let value = seat.wind, let wind = GameDraft.Wind(rawValue: value),
                      let name = seat.name, namesByWind[wind] == nil else { continue }
                namesByWind[wind] = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let game, draft.startNewGame(with: namesByWind) {
                draftBaseline = draft
                reloadGames = games
                reloadedGameID = game.id
                lastRegisteredDraft = nil
            } else {
                registrationNotice = RegistrationNotice(
                    title: "최근 대국 불러오기", message: "최근 대국의 네 작사를 확인할 수 없어요."
                )
            }
        } catch {
            guard reloadID == id else { return }
            registrationNotice = RegistrationNotice(
                title: "최근 대국 불러오기 실패", message: "작성 중인 기록은 유지했어요."
            )
        }
    }

    @ViewBuilder
    private func editorOverlay(in geometry: GeometryProxy, boardCenter: CGPoint) -> some View {
        if let editor {
            let size = geometry.size
            let landscapeScore = editor.kind == .score && size.width > size.height
            let bottomInset = max(0, geometry.safeAreaInsets.bottom - geometry.safeAreaInsets.top)
            let seat = editor.seat
            let player = draft.players[seat]
            let wind = draft.wind(at: seat)
            let name = player.name.isEmpty ? "작사 미선택" : player.name
            SeatEditorBubble(
                seat: seat, availableSize: size, boardCenter: boardCenter,
                bottomExtension: landscapeScore ? bottomInset : 0,
                allowsOutsideDismiss: !editorHasChanges,
                onDismiss: { self.editor = nil }
            ) {
                switch editor.kind {
                case .name(let mode):
                    ScrollView {
                        PlayerPickerPopover(mode: mode, client: client, wind: wind, onCancel: { self.editor = nil }) { name in
                            self.editor = nil
                            if !player.name.isEmpty && name != player.name
                                && (!player.gifts.isEmpty || !player.yakumans.isEmpty || player.stars != 0) {
                                nameChange = NameChange(seat: seat, name: name)
                            } else {
                                draft.players[seat].name = name
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                case .score:
                    ScoreEntryView(name: name, wind: wind, score: player.score ?? GameDraft.startingScore,
                                   remainingScore: draft.remainingScore(for: seat),
                                   onCancel: { self.editor = nil }, onChangeEdits: { editorHasChanges = $0 }) { score in
                        draft.players[seat].score = score
                        self.editor = nil
                    }
                case .extras:
                    PlayerExtrasView(name: name, wind: wind, gifts: player.gifts, yakumans: player.yakumans,
                                     stars: player.stars, client: client, onCancel: { self.editor = nil },
                                     onChangeEdits: { editorHasChanges = $0 }) { gifts, yakumans, stars in
                        draft.players[seat].gifts = gifts
                        draft.players[seat].yakumans = yakumans
                        draft.players[seat].stars = stars
                        self.editor = nil
                    }
                }
            }
        }
    }

    private func scoreSummary(stacked: Bool = false) -> some View {
        VStack(spacing: 12) {
            Text("기록 입력")
                .font(.title2.bold())
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ScoreSummaryView(total: draft.total, deposit: $draft.deposit, stacked: stacked)
            Button {
                Task { await registerGame() }
            } label: {
                Text(isRegistering ? "등록 중…" : liveRegistration ? "Mavely에 등록" : "가상등록")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canRegister)
            if liveRegistration && !MavelyClient.networkEnabled {
                Text("카메라 테스트 중에는 실제등록이 꺼져 있어요.")
                    .font(.footnote)
                    .foregroundStyle(Color.black)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(white: 0.68)).allowsHitTesting(false) }
    }

    private var canRegister: Bool {
        client != nil && !isRegistering && editor == nil && reloadID == nil && draft != lastRegisteredDraft
            && (!liveRegistration || MavelyClient.networkEnabled)
            && draft.duplicateNames.isEmpty && !draft.hasOnlyStartingScores && draft.total == GameDraft.requiredTotal
    }

    @MainActor
    private func registerGame() async {
        guard let client, canRegister else { return }
        isRegistering = true
        defer { isRegistering = false }

        do {
            let submittedDraft = draft
            let registration = try MavelyGameRegistration(draft: submittedDraft, playedAt: .now)
            switch try await client.register(registration, live: liveRegistration) {
            case .simulated:
                registrationNotice = RegistrationNotice(
                    title: "가상등록 성공",
                    message: "서버 전송 없이 완료했어요. 등록 JSON은 Xcode 콘솔에서 확인할 수 있어요."
                )
            case .saved(let receiptStored):
                registrationNotice = RegistrationNotice(
                    title: "등록 성공",
                    message: receiptStored ? "Mavely에 대국을 등록했어요."
                        : "대국은 등록됐지만 수정에 필요한 정보는 저장하지 못했어요."
                )
            }
            lastRegisteredDraft = submittedDraft
            draftBaseline = submittedDraft
            reloadedGameID = nil
        } catch let error as MavelyGameRegistration.DraftError {
            registrationNotice = RegistrationNotice(title: "입력 확인", message: draftErrorMessage(error))
        } catch {
            registrationNotice = RegistrationNotice(
                title: "등록 실패",
                message: "등록 결과를 확인할 수 없어요. 입력한 내용은 유지했어요."
            )
        }
    }

    private func draftErrorMessage(_ error: MavelyGameRegistration.DraftError) -> String {
        switch error {
        case .invalidSeatCount:
            return "네 자리를 확인해 주세요."
        case .missingName(let wind):
            return "\(wind.rawValue) 자리의 작사를 입력해 주세요."
        case .missingScore(let wind):
            return "\(wind.rawValue) 자리의 점수를 입력해 주세요."
        case .duplicateName(let name):
            return "\(name) 작사가 두 자리 이상에 입력돼 있어요."
        case .scoreOutOfRange(let wind):
            return "\(wind.rawValue) 자리의 점수를 확인해 주세요."
        }
    }


}

private struct MavelyWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        if let tokens = try? RecentRegistrations().webWriteTokens(), !tokens.isEmpty,
           let data = try? JSONEncoder().encode(tokens) {
            let json = String(decoding: data, as: UTF8.self)
            let source = """
            (() => {
                if (location.origin !== 'https://mavely.isugame.com') return;
                try {
                    for (const [key, token] of Object.entries(\(json))) {
                        if (!localStorage.getItem(key)) localStorage.setItem(key, token);
                    }
                } catch {}
            })();
            """
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        if let url = URL(string: "https://mavely.isugame.com") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}

#Preview("기록 입력") {
    RecordView(client: nil)
}
