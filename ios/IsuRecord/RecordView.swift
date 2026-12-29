import SwiftUI

struct RecordView: View {
    var client: MavelyClient? = .shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = GameDraft()
    @State private var wheelSeat: Int?
    @State private var wheelScore = 25_000
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mavely.liveRegistration") private var liveRegistration = false
    @State private var settingsOpen = false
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
                .overlay { scoreWheel(trailingInset: geometry.safeAreaInsets.trailing) }
                .allowsHitTesting(!isRegistering)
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
            .toolbar(.hidden, for: .navigationBar)
            .task(id: scenePhase) {
                guard scenePhase == .active, let client else { return }
                await client.reconcileRecentRegistrations()
                guard MavelyClient.networkEnabled, let games = try? await client.fetchRecentGames() else { return }
                await client.reconcileRecentRegistrations(with: games)
                guard let game = games.first,
                      !Task.isCancelled, !isRegistering else { return }
                var namesByWind: [GameDraft.Wind: String] = [:]
                for seat in game.seats {
                    guard let value = seat.wind, let wind = GameDraft.Wind(rawValue: value),
                          let name = seat.name, namesByWind[wind] == nil else { return }
                    namesByWind[wind] = name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                draft.fillEmptyNames(from: namesByWind)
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
            scoreSummary
                .frame(maxWidth: 460)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
        }
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let summaryWidth = (size.width - 56) * 0.34

        return ScrollView {
            HStack(alignment: .top, spacing: 24) {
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
        SeatBoardView(
            draft: $draft,
            availableHeight: availableHeight,
            client: client,
            scorePreview: wheelSeat.map { (seat: $0, score: wheelScore) },
            registrationControls: .init(live: liveRegistration, settingsEnabled: wheelSeat == nil && !isRegistering) {
                pendingLiveRegistration = liveRegistration
                settingsOpen = true
            },
            onCamera: {
                guard wheelSeat == nil, !isRegistering else { return }
                scoreScanOpen = true
            }
        ) { position in
            wheelScore = draft.players[position].score ?? 25_000
            withAnimation(wheelAnimation) { wheelSeat = position }
        }
    }

    private var wheelAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.22)
    }

    @ViewBuilder
    private func scoreWheel(trailingInset: CGFloat) -> some View {
        if let wheelSeat {
            GeometryReader { geometry in
                let landscape = geometry.size.width > geometry.size.height && geometry.size.width >= 600
                let panelWidth = geometry.size.width * (landscape ? 0.5 : 0.94)
                ZStack(alignment: .trailing) {
                    Button {
                        withAnimation(wheelAnimation) { self.wheelSeat = nil }
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("점수 휠 닫기")

                    ScoreWheelPanel(
                        player: draft.players[wheelSeat],
                        wind: draft.wind(at: wheelSeat),
                        score: $wheelScore,
                        remainingScore: draft.remainingScore(for: wheelSeat),
                        trailingInset: trailingInset,
                        onCancel: { withAnimation(wheelAnimation) { self.wheelSeat = nil } },
                        onApply: { score in
                            draft.players[wheelSeat].score = score
                            withAnimation(wheelAnimation) { self.wheelSeat = nil }
                        }
                    )
                    .id(wheelSeat)
                    .frame(width: panelWidth)
                    .frame(height: geometry.size.height)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea()
            .transition(.move(edge: .trailing))
        }
    }

    private var scoreSummary: some View {
        VStack(spacing: 12) {
            Text("기록 입력")
                .font(.title2.bold())
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ScoreSummaryView(total: displayedTotal, deposit: $draft.deposit)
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
    }

    private var canRegister: Bool {
        client != nil && !isRegistering && wheelSeat == nil
            && (!liveRegistration || MavelyClient.networkEnabled)
            && !draft.hasOnlyStartingScores && draft.total == GameDraft.requiredTotal
    }

    private var displayedTotal: Int? {
        guard let wheelSeat else { return draft.total }
        var preview = draft
        preview.players[wheelSeat].score = wheelScore
        return preview.total
    }

    @MainActor
    private func registerGame() async {
        guard let client, canRegister else { return }
        isRegistering = true
        defer { isRegistering = false }

        do {
            let registration = try MavelyGameRegistration(draft: draft, playedAt: .now)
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
            draft.resetAfterRegistration()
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

#Preview("기록 입력") {
    RecordView(client: nil)
}
