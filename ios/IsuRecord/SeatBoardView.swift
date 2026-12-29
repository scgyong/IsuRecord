import SwiftUI

struct SeatBoardView: View {
    @Binding var draft: GameDraft
    let availableHeight: CGFloat
    var client: MavelyClient? = nil
    var scorePreview: (seat: Int, score: Int)? = nil
    var registrationControls: RegistrationControls?
    var onCamera: (() -> Void)? = nil
    let onScore: (Int) -> Void

    struct RegistrationControls {
        let live: Bool
        let settingsEnabled: Bool
        let openSettings: () -> Void

        var modeLabel: some View {
            Text(live ? "실제\n등록" : "가상\n등록")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(live ? Color(red: 0.68, green: 0.20, blue: 0.10)
                            : Color(red: 0.04, green: 0.32, blue: 0.27),
                            in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(live ? "실제등록" : "가상등록")
        }

        var settingsButton: some View {
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.black)
                    .frame(width: 44, height: 44)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("설정")
            .disabled(!settingsEnabled)
        }
    }
    @State private var popupSeat: Int?
    @State private var extrasSeat: ExtraSeat?
    @State private var nameChange: NameChange?

    private struct ExtraSeat: Identifiable { let id: Int }

    private struct NameChange {
        let seat: Int
        let name: String
    }
    @State private var popupMode: PlayerPickerMode?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var touching = false
    @State private var pressedSeat: Int?
    @State private var holdTask: Task<Void, Never>?
    @State private var drag: CardDrag?

    private struct CardDrag {
        let id = UUID()
        let source: Int
        var target: Int
        var translation: CGSize = .zero
        var settling = false
    }

    // Arrow edges face the physical cards: bottom, right, top, left.
    private let popupArrowEdges: [Edge] = [.bottom, .trailing, .top, .leading]
    private let rowGap: CGFloat = 8
    private let columnGap: CGFloat = 12

    private var movement: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.83)
    }

    var body: some View {
        let rowHeight = max(100, (availableHeight - 2 * rowGap) / 3)

        GeometryReader { geometry in
            let frames = seatFrames(width: geometry.size.width, rowHeight: rowHeight)
            if let registrationControls {
                let upperCard = frames[2]
                registrationControls.modeLabel
                    .frame(maxWidth: upperCard.minX)
                    .position(x: upperCard.minX / 2, y: upperCard.midY)
                registrationControls.settingsButton
                    .position(x: (upperCard.maxX + geometry.size.width) / 2, y: upperCard.midY)
            }
            if let onCamera {
                let lowerCard = frames[0]
                Button(action: onCamera) {
                    Image(systemName: "camera")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.black)
                        .frame(width: 44, height: 44)
                        .background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("점수 스캔")
                .position(x: (lowerCard.maxX + geometry.size.width) / 2, y: lowerCard.midY)
            }
            ForEach(frames.indices, id: \.self) { seat in
                let lifted = drag?.source == seat
                let destination = drag?.target == seat ? drag?.source ?? seat : seat
                let frame = frames[lifted ? seat : destination]
                let offset = lifted ? drag?.translation ?? .zero : .zero

                let player = draft.players[seat]
                SeatCardView(
                    player: GameDraft.Player(name: player.name, score: scorePreview?.seat == destination ? scorePreview?.score : draft.players[destination].score, gifts: player.gifts, yakumans: player.yakumans),
                    wind: draft.wind(at: destination),
                    onSetEast: { if drag == nil { draft.setEast(at: seat) } },
                    onScore: { if drag == nil { onScore(seat) } },
                    onExtras: { if drag == nil { extrasSeat = ExtraSeat(id: seat) } },
                    popupArrowEdge: popupArrowEdges[destination],
                    onTouch: touchGesture(for: seat, frames: frames) { openPicker(.recent, for: seat) },
                    onNameTouch: touchGesture(for: seat, frames: frames) { openPicker(.recent, for: seat) },
                    onName: { openPicker($0, for: seat) },
                    popup: pickerBinding(for: seat),
                    client: client,
                    onChooseName: { name in
                        if !player.name.isEmpty && name != player.name && (!player.gifts.isEmpty || !player.yakumans.isEmpty) {
                            nameChange = NameChange(seat: seat, name: name)
                        } else {
                            draft.players[seat].name = name
                        }
                        popupMode = nil
                        popupSeat = nil
                    },
                    isLifted: lifted,
                    isSwapCandidate: !lifted && drag?.target == seat
                )
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX + offset.width, y: frame.midY + offset.height)
                .zIndex(lifted ? 1 : 0)
            }
        }
        .frame(height: 3 * rowHeight + 2 * rowGap)
        .coordinateSpace(name: "seatBoard")
        .onChange(of: touching) { _, active in
            if !active, drag?.settling != true { cancelTouch() }
        }
        .onDisappear { cancelTouch() }
        .sheet(item: $extrasSeat) { selection in
            let seat = selection.id
            let player = draft.players[seat]
            PlayerExtrasView(
                name: player.name.isEmpty ? draft.wind(at: seat).seatName : player.name,
                gifts: player.gifts,
                yakumans: player.yakumans,
                client: client
            ) { gifts, yakumans in
                draft.players[seat].gifts = gifts
                draft.players[seat].yakumans = yakumans
            }
        }
        .alert("작사를 바꿀까요?", isPresented: Binding(
            get: { nameChange != nil },
            set: { if !$0 { nameChange = nil } }
        ), presenting: nameChange) { change in
            Button("취소", role: .cancel) {}
            Button("변경", role: .destructive) {
                draft.players[change.seat].name = change.name
                draft.players[change.seat].gifts = []
                draft.players[change.seat].yakumans = []
            }
        } message: { _ in
            Text("이 작사에게 추가한 후원·역만을 현재 초안에서 지웁니다.")
        }
    }

    private func seatFrames(width: CGFloat, rowHeight: CGFloat) -> [CGRect] {
        let cardWidth = min(224, max(0, (width - columnGap) / 2))
        let centerX = (width - cardWidth) / 2
        let secondRow = rowHeight + rowGap
        // Physical seats are bottom, right, top, left.
        return [
            CGRect(x: centerX, y: 2 * secondRow, width: cardWidth, height: rowHeight),
            CGRect(x: (width + columnGap) / 2, y: secondRow, width: cardWidth, height: rowHeight),
            CGRect(x: centerX, y: 0, width: cardWidth, height: rowHeight),
            CGRect(x: centerX - (cardWidth + columnGap) / 2, y: secondRow, width: cardWidth, height: rowHeight)
        ]
    }

    private func openPicker(_ mode: PlayerPickerMode, for seat: Int) {
        guard drag == nil else { return }
        popupSeat = seat
        popupMode = mode
    }

    private func pickerBinding(for seat: Int) -> Binding<PlayerPickerMode?> {
        Binding(
            get: { popupSeat == seat ? popupMode : nil },
            set: { value in
                guard popupSeat == seat else { return }
                popupMode = value
                if value == nil { popupSeat = nil }
            }
        )
    }

    private func touchGesture(for seat: Int, frames: [CGRect], onTap: @escaping () -> Void) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("seatBoard"))
                .updating($touching) { _, state, _ in state = true }
                .onChanged { value in updateTouch(seat, translation: value.translation, frames: frames) }
                .onEnded { value in finishTouch(seat, translation: value.translation, frames: frames, onTap: onTap) }
        )
    }

    private func updateTouch(_ seat: Int, translation: CGSize, frames: [CGRect]) {
        guard drag?.settling != true, pressedSeat == nil || pressedSeat == seat else { return }
        if pressedSeat == nil {
            pressedSeat = seat
            holdTask = Task { @MainActor in
                do {
                    try await Task.sleep(for: .milliseconds(350))
                } catch {
                    return
                }
                if pressedSeat == seat && drag == nil { lift(seat) }
            }
        }
        if drag == nil, hypot(translation.width, translation.height) >= 8 {
            lift(seat)
        }
        guard drag != nil else { return }

        drag?.translation = translation
        let target = overlapTarget(source: seat, translation: translation, frames: frames)
        if drag?.target != target {
            withAnimation(movement) { drag?.target = target }
        }
    }

    private func lift(_ seat: Int) {
        holdTask?.cancel()
        holdTask = nil
        withAnimation(movement) { drag = CardDrag(source: seat, target: seat) }
    }

    private func overlapTarget(source: Int, translation: CGSize, frames: [CGRect]) -> Int {
        let moving = frames[source].offsetBy(dx: translation.width, dy: translation.height)
        var target = source
        var greatestOverlap: CGFloat = 0
        for seat in frames.indices {
            let overlap = moving.intersection(frames[seat])
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > greatestOverlap {
                greatestOverlap = area
                target = seat
            }
        }
        return target
    }

    private func finishTouch(_ seat: Int, translation: CGSize, frames: [CGRect], onTap: () -> Void) {
        guard pressedSeat == seat, drag?.settling != true else { return }
        updateTouch(seat, translation: translation, frames: frames)
        holdTask?.cancel()
        holdTask = nil
        pressedSeat = nil

        guard let active = drag else {
            onTap()
            return
        }

        let origin = frames[active.source]
        let destination = frames[active.target]
        withAnimation(movement, completionCriteria: .logicallyComplete) {
            drag?.settling = true
            drag?.translation = CGSize(width: destination.midX - origin.midX, height: destination.midY - origin.midY)
        } completion: {
            guard drag?.id == active.id else { return }
            if active.source != active.target {
                draft.swapPlayerNames(at: active.source, and: active.target)
            }
            drag = nil
        }
    }

    private func cancelTouch() {
        holdTask?.cancel()
        holdTask = nil
        pressedSeat = nil
        withAnimation(movement) { drag = nil }
    }
}

#Preview("자리 교환") {
    SeatBoardPreview()
}

private struct SeatBoardPreview: View {
    @State private var draft: GameDraft = {
        var draft = GameDraft()
        draft.players = [
            .init(name: "작사 A", score: 20_800),
            .init(name: "작사 B", score: 21_200),
            .init(name: "작사 C", score: 17_400),
            .init(name: "작사 D", score: 38_600)
        ]
        return draft
    }()

    var body: some View {
        SeatBoardView(draft: $draft, availableHeight: 380, onScore: { _ in })
            .padding()
    }
}
