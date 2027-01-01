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
    @State private var reloadTimestamp: SeatBoardView.ReloadTimestamp?
    @State private var reloadTimestampOpacity = 1.0
    @State private var editor: SeatEditor?
    @State private var editorHasChanges = false
    @State private var editorClosing = false
    @State private var enteredNames: Set<Int> = []
    @State private var enteredScores: Set<Int> = []
    @State private var remainderSeat: Int?
    @State private var adjustedSeat: Int?
    @State private var adjustmentFlash: UUID?
    @State private var editorCloseAction: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var nameChange: NameChange?

    private struct SeatEditor: Equatable {
        enum Kind: Equatable { case name(PlayerPickerMode), score, extras }
        let seat: Int
        let kind: Kind
    }

    private struct NameChange {
        let seat: Int
        let name: String
        let mode: PlayerPickerMode
    }



    @AppStorage("mavely.liveRegistration") private var liveRegistration = false
    @State private var settingsOpen = false
    @State private var editingListOpen = false
    @State private var editingListNotice: String?
    @State private var startNewGameAfterEditingList = false
    @State private var editingRecord: MavelyClient.EditingRecord?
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
                .overlayPreferenceValue(SeatCardBoundsKey.self) { cards in
                    if let editor, let anchor = cards[editor.seat] {
                        let source = geometry[anchor]
                        let board = cards[-1].map { geometry[$0] } ?? source
                        editorOverlay(in: geometry, boardCenter: CGPoint(x: board.midX, y: board.midY),
                                      source: source)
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
            .task(id: reloadTimestamp?.id) {
                guard let id = reloadTimestamp?.id else { return }
                do {
                    try await Task.sleep(for: .seconds(2))
                    guard reloadTimestamp?.id == id else { return }
                    withAnimation(.linear(duration: 1)) { reloadTimestampOpacity = 0 }
                    try await Task.sleep(for: .seconds(1))
                    if reloadTimestamp?.id == id { reloadTimestamp = nil }
                } catch is CancellationError {
                    // A newer reload owns the display timer.
                } catch {}
            }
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
            .sheet(isPresented: $editingListOpen, onDismiss: {
                editingListNotice = nil
                if startNewGameAfterEditingList {
                    startNewGameAfterEditingList = false
                    beginNewGame(reload: false)
                }
            }) {
                if let client {
                    RecentEditingList(client: client, liveRegistration: liveRegistration, notice: editingListNotice) { record in
                        guard let loaded = record.game.editingDraft(from: draft) else {
                            editingListOpen = false
                            registrationNotice = RegistrationNotice(title: "기록을 열 수 없어요", message: "대국의 네 자리와 점수를 확인해 주세요.")
                            return
                        }
                        startNewGameAfterEditingList = false
                        editingListOpen = false
                        print("[Mavely] 수정 데이터 적용 ID \(record.id) · 별 \(loaded.players.map(\.stars)) · 후원 \(loaded.players.map { $0.gifts.count }) · 역만 \(loaded.players.map { $0.yakumans.count })")
                        draft = loaded
                        draftBaseline = loaded
                        lastRegisteredDraft = nil
                        reloadedGameID = nil
                        resetEntryProgress()
                        editingRecord = record
                    }
                }
            }
            .sheet(isPresented: $settingsOpen) {
                NavigationStack {
                    Form {
                        Section {
                            LabeledContent("버전", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                            LabeledContent("빌드 날짜", value: buildDate)
                        }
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
                    advanceEditor(after: change.seat, kind: .name(change.mode))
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
            adjustedSeat: adjustedSeat,
            adjustmentFlash: adjustmentFlash,
            registrationControls: .init(openMavely: { mavelyOpen = true },
                                        openRecentEdits: { if client != nil { editingListOpen = true } }, settingsEnabled: editor == nil && !isRegistering) {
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
            reloadTimestamp: reloadTimestamp,
            reloadTimestampOpacity: reloadTimestampOpacity,
            onName: { editor = SeatEditor(seat: $0, kind: .name($1)) },
            onExtras: { editor = SeatEditor(seat: $0, kind: .extras) },
            onScore: { editor = SeatEditor(seat: $0, kind: .score) }
        )
        .transformAnchorPreference(key: SeatCardBoundsKey.self, value: .bounds) { anchors, board in
            anchors[-1] = board
        }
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
            reloadTimestamp = nil
            lastRegisteredDraft = nil
            draft.startNewGame()
            editingRecord = nil
            resetEntryProgress()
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
                editingRecord = nil
                resetEntryProgress()
                draftBaseline = draft
                reloadGames = games
                reloadedGameID = game.id
                withAnimation(nil) {
                    reloadTimestampOpacity = 1
                    reloadTimestamp = game.displayTime.map { SeatBoardView.ReloadTimestamp(time: $0) }
                }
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

    private func resetEntryProgress() {
        enteredNames.removeAll()
        enteredScores.removeAll()
        remainderSeat = nil
        adjustmentFlash = nil
    }

    private func advanceEditor(after seat: Int, kind: SeatEditor.Kind) {
        guard editingRecord == nil else { return }
        let completed: Set<Int>
        switch kind {
        case .name:
            enteredNames.insert(seat)
            completed = enteredNames
        case .score:
            enteredScores.insert(seat)
            completed = enteredScores
        case .extras:
            return
        }

        let count = draft.players.count
        guard let next = (1..<count).lazy.map({ (seat + $0) % count })
            .first(where: { !completed.contains($0) }) else { return }
        editorHasChanges = false
        editor = SeatEditor(seat: next, kind: kind)
    }

    private func closeEditor(then action: @escaping () -> Void = {}) {
        guard editor != nil, !editorClosing else { return }
        if reduceMotion {
            editor = nil
            action()
            return
        }
        editorCloseAction = action
        editorClosing = true
    }

    private func finishEditorClose() {
        let action = editorCloseAction
        editor = nil
        editorClosing = false
        editorCloseAction = nil
        action?()
    }

    @ViewBuilder
    private func editorOverlay(in geometry: GeometryProxy, boardCenter: CGPoint, source: CGRect) -> some View {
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
                maximumWidth: landscapeScore ? 660 : 388,
                landscapeMaximumHeight: landscapeScore ? 310 : 478,
                allowsOutsideDismiss: !editorHasChanges,
                source: source, closing: editorClosing,
                onDismiss: { closeEditor() }, onClosed: finishEditorClose
            ) {
                switch editor.kind {
                case .name(let mode):
                    PlayerPickerPopover(mode: mode, client: client, wind: wind, onCancel: { closeEditor() }) { name in
                        closeEditor {
                            if !player.name.isEmpty && name != player.name
                                && (!player.gifts.isEmpty || !player.yakumans.isEmpty || player.stars != 0) {
                                nameChange = NameChange(seat: seat, name: name, mode: mode)
                            } else {
                                draft.players[seat].name = name
                                advanceEditor(after: seat, kind: .name(mode))
                            }
                        }
                    }
                case .score:
                    ScoreEntryView(name: name, wind: wind, score: player.score ?? GameDraft.startingScore,
                                   remainingScore: draft.remainingScore(for: seat), landscape: landscapeScore,
                                   onCancel: { closeEditor() }, onChangeEdits: { editorHasChanges = $0 }) { score, usedRemainder in
                        closeEditor {
                            draft.players[seat].score = score
                            if usedRemainder { remainderSeat = seat }
                            advanceEditor(after: seat, kind: .score)
                        }
                    }
                case .extras:
                    PlayerExtrasView(name: name, wind: wind, gifts: player.gifts, yakumans: player.yakumans,
                                     stars: player.stars, client: client, onCancel: { closeEditor() },
                                     onChangeEdits: { editorHasChanges = $0 }) { gifts, yakumans, stars in
                        closeEditor {
                            draft.players[seat].gifts = gifts
                            draft.players[seat].yakumans = yakumans
                            draft.players[seat].stars = stars
                        }
                    }
                }
            }
            .id(seat)
        }
    }

    private var buildDate: String {
        guard let url = Bundle.main.url(forResource: "BuildDate", withExtension: "txt"),
              let date = try? String(contentsOf: url, encoding: .utf8) else { return "—" }
        return date.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func adjustDeposit(_ value: Int) {
        let delta = value - draft.deposit
        guard delta != 0 else { return }
        draft.deposit = value
        guard let seat = remainderSeat, let score = draft.players[seat].score else { return }
        draft.players[seat].score = score - delta
        adjustedSeat = seat
        adjustmentFlash = UUID()
    }

    private func scoreSummary(stacked: Bool = false) -> some View {
        VStack(spacing: 12) {
            Text("기록 입력")
                .font(.title2.bold())
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ScoreSummaryView(total: draft.total, deposit: Binding(get: { draft.deposit }, set: adjustDeposit), stacked: stacked)
            Button {
                Task { await registerGame() }
            } label: {
                Text(isRegistering ? (editingRecord == nil ? "등록 중…" : "수정 중…")
                     : editingRecord != nil ? (liveRegistration ? "기록 수정" : "가상 수정 요청") : liveRegistration ? "Mavely에 등록" : "가상등록")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canRegister)
            if liveRegistration, let editingRecord, !editingRecord.canWrite {
                Text("이 기기에 유효한 작성 토큰이 있어야 변경사항을 저장할 수 있어요.")
                    .font(.footnote)
                    .foregroundStyle(Color.black)
            } else if liveRegistration && !MavelyClient.networkEnabled {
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
            && (editingRecord.map { (!liveRegistration || ($0.canWrite && MavelyClient.networkEnabled)) && draft != draftBaseline }
                ?? ((!liveRegistration || MavelyClient.networkEnabled) && !draft.hasOnlyStartingScores))
            && draft.duplicateNames.isEmpty && draft.total == GameDraft.requiredTotal
    }

    @MainActor
    private func registerGame() async {
        guard let client, canRegister else { return }
        isRegistering = true
        defer { isRegistering = false }

        do {
            let submittedDraft = draft
            let recordID = editingRecord?.id
            let registration = try MavelyGameRegistration(draft: submittedDraft, playedAt: .now, gameID: recordID)
            if let recordID {
                if liveRegistration {
                    try await client.update(registration, id: recordID)
                    editingListNotice = "Mavely 기록을 수정했어요."
                } else {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    let body = try encoder.encode(registration)
                    print("[Mavely] 가상 수정 PUT /api/history/new/ · ID \(recordID)\n\(String(decoding: body, as: UTF8.self))")
                    editingListNotice = "가상 수정 성공. 수정 JSON은 Xcode 콘솔에서 확인할 수 있어요."
                }
                editingRecord = nil
            } else {
                switch try await client.register(registration, live: liveRegistration) {
                case .simulated:
                    editingListNotice = "가상등록 성공. 등록 JSON은 Xcode 콘솔에서 확인할 수 있어요."
                case .saved(let receiptStored):
                    editingListNotice = receiptStored ? "Mavely에 대국을 등록했어요."
                        : "대국은 등록됐지만 수정에 필요한 정보는 저장하지 못했어요."
                }
            }
            lastRegisteredDraft = submittedDraft
            enteredNames.removeAll()
            enteredScores.removeAll()
            draftBaseline = submittedDraft
            reloadedGameID = nil
            startNewGameAfterEditingList = true
            editingListOpen = true
        } catch let error as MavelyGameRegistration.DraftError {
            registrationNotice = RegistrationNotice(title: "입력 확인", message: draftErrorMessage(error))
        } catch {
            registrationNotice = RegistrationNotice(
                title: editingRecord == nil ? "등록 실패" : "수정 실패",
                message: "처리 결과를 확인할 수 없어요. 입력한 내용은 유지했어요."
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

private struct RecentEditingList: View {
    let client: MavelyClient
    let liveRegistration: Bool
    let notice: String?
    let onEdit: (MavelyClient.EditingRecord) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var records: [MavelyClient.EditingRecord] = []
    @State private var pendingDelete: MavelyClient.EditingRecord?
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let notice { Text(notice).foregroundStyle(.secondary) }
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.secondary) }
                if !loading && error == nil && records.isEmpty {
                    Text("수정할 수 있는 최근 대국이 없어요.")
                }
                ForEach(records) { record in
                    Section {
                        ForEach(Array(record.game.seats.sorted { ($0.ranking ?? 5) < ($1.ranking ?? 5) }.enumerated()), id: \.offset) { _, seat in
                            HStack {
                                Text(seat.ranking.map { "\($0)위" } ?? "—")
                                Text(seat.wind ?? "—")
                                Text(seat.name ?? "—")
                                Spacer()
                                Text(seat.rate?.formatted(.number.sign(strategy: .always(includingZero: false))) ?? "—")
                                    .monospacedDigit()
                                if let uma = seat.uma {
                                    Text(uma.formatted(.number.sign(strategy: .always(includingZero: false))))
                                        .font(.caption)
                                        .foregroundStyle(uma > 0 ? Color.red : uma < 0 ? Color.blue : Color.secondary)
                                        .accessibilityLabel("우마 \(uma)")
                                }
                                if let stars = seat.stars, stars > 0 { Text("★\(stars)").font(.caption) }
                            }
                        }
                        if let deposit = record.game.deposit, deposit > 0 {
                            Text("공탁금: \(String(deposit))")
                        }
                        ForEach(Array(record.game.gifts.enumerated()), id: \.offset) { _, entry in
                            if entry.status != "cancelled", let gift = entry.gift {
                                Text("\(entry.winner.name): \(gift.name)")
                            }
                        }
                        ForEach(Array(record.game.awards.enumerated()), id: \.offset) { _, entry in
                            if let award = entry.award, award.isYakuman {
                                Text("\(entry.winner.name): \(award.name)")
                            }
                        }
                        HStack {
                            Button(liveRegistration ? "수정하기" : "가상 수정") {
                                loading = true
                                error = nil
                                Task {
                                    defer { loading = false }
                                    do { onEdit(try await client.fetchEditingDetail(for: record)) }
                                    catch { self.error = "대국 상세 내용을 불러오지 못했어요." }
                                }
                            }
                            Spacer()
                            Button(liveRegistration ? "삭제" : "가상 삭제", role: .destructive) { pendingDelete = record }
                                .disabled(liveRegistration && !record.canWrite)
                        }
                        .buttonStyle(.borderless)
                        if liveRegistration && !record.canWrite { Text("저장과 삭제에는 이 기기에 유효한 작성 토큰이 필요해요.").font(.caption).foregroundStyle(.secondary) }
                    } header: {
                        Text("\(record.game.date ?? "날짜 미확인") · #\(record.id)")
                    }
                }
            }
            .disabled(loading)
            .interactiveDismissDisabled(loading)
            .navigationTitle("최근 대국")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
            .task {
                defer { loading = false }
                do { records = try await client.fetchEditingRecords() }
                catch { self.error = "최근 대국을 불러오지 못했어요." }
            }
            .alert(liveRegistration ? "삭제하시겠습니까?" : "가상 삭제하시겠습니까?", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ), presenting: pendingDelete) { record in
                Button("아니요", role: .cancel) {}
                Button("예", role: .destructive) {
                    loading = true
                    error = nil
                    Task {
                        defer { loading = false }
                        do {
                            if liveRegistration {
                                try await client.deleteGame(id: record.id)
                            } else {
                                print("[Mavely] 가상 삭제 DELETE /api/new_games/\(record.id)/")
                            }
                            records.removeAll { $0.id == record.id }
                        } catch {
                            self.error = "삭제하지 못했어요. 기록을 유지했습니다."
                        }
                    }
                }
            }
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
