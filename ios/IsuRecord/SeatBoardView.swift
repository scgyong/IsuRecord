import SwiftUI

struct SeatBoardView: View {
    @Binding var draft: GameDraft
    let availableHeight: CGFloat
    var compact = false
    var adjustedSeat: Int? = nil
    var adjustmentFlash: UUID? = nil
    var registrationControls: RegistrationControls?
    var onCamera: (() -> Void)? = nil
    var onNewGame: (() -> Void)? = nil
    var onReload: (() -> Void)? = nil
    var isReloading = false
    var reloadTimestamp: ReloadTimestamp? = nil
    var reloadTimestampOpacity = 1.0
    var onName: (Int, PlayerPickerMode) -> Void = { _, _ in }
    var onExtras: (Int) -> Void = { _ in }
    let onScore: (Int) -> Void

    struct ReloadTimestamp: Identifiable {
        let id = UUID()
        let time: String
    }

    struct RegistrationControls {
        let openMavely: () -> Void
        let openRecentEdits: () -> Void
        let settingsEnabled: Bool
        let openSettings: () -> Void

        var mavelyButton: some View {
            Button(action: openMavely) {
                Image(systemName: "house")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.black)
                    .frame(width: 44, height: 44)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mavely 열기")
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

    private let cornerButtonHeight: CGFloat = 40
    private let rowGap: CGFloat = 8
    private let columnGap: CGFloat = 12

    private var movement: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.83)
    }

    var body: some View {
        let stackGap = compact ? 4.0 : rowGap
        let rowCount = compact ? 2.0 : 3.0
        let rowHeight = max(SeatCardView.minimumHeight, (availableHeight - (rowCount - 1) * stackGap) / rowCount)
        let boardHeight = rowCount * rowHeight + (rowCount - 1) * stackGap
        let compactControlsBottom = 1.5 * rowHeight + stackGap / 2 + 46

        GeometryReader { geometry in
            let frames = seatFrames(width: geometry.size.width, rowHeight: rowHeight, gap: stackGap)
            let leftX = compact ? frames[3].midX : frames[2].minX / 2
            let rightX = compact ? frames[1].midX : (frames[2].maxX + geometry.size.width) / 2
            let upperY = compact ? frames[1].minY / 2 : frames[2].midY
            let lowerY = compact
                ? (frames[1].maxY + max(boardHeight, compactControlsBottom)) / 2
                : frames[0].midY

            if let registrationControls {
                let layout = compact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
                layout {
                    registrationControls.mavelyButton
                    cornerButton("pencil", label: "최근 대국 수정", height: 44, action: registrationControls.openRecentEdits)
                }
                    .frame(maxWidth: compact ? frames[3].width : frames[2].minX)
                    .position(x: leftX, y: upperY)
                registrationControls.settingsButton
                    .position(x: rightX, y: upperY)
            }
            if let onCamera {
                cornerButton("camera", label: "점수 스캔", action: onCamera)
                    .position(x: leftX, y: lowerY)
            }
            if onReload != nil || onNewGame != nil {
                let buttonLayout = compact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
                buttonLayout {
                    if let onReload {
                        cornerButton("arrow.clockwise", label: "최근 대국 작사 불러오기", action: onReload)
                            .disabled(isReloading)
                            .overlay(alignment: .bottom) {
                                if let reloadTimestamp {
                                    ReloadTimestampBubble(time: reloadTimestamp.time)
                                        .offset(y: -cornerButtonHeight - 6)
                                        .opacity(reloadTimestampOpacity)
                                }
                            }
                    }
                    if let onNewGame {
                        cornerButton("plus", label: "새 대국", action: onNewGame)
                    }
                }
                .position(x: rightX, y: lowerY)
                .zIndex(reloadTimestamp == nil ? 0 : 2)
            }

            let duplicateNames = draft.duplicateNames
            ForEach(frames.indices, id: \.self) { seat in
                let lifted = drag?.source == seat
                let destination = drag?.target == seat ? drag?.source ?? seat : seat
                let frame = frames[lifted ? seat : destination]
                let offset = lifted ? drag?.translation ?? .zero : .zero

                let player = draft.players[seat]
                SeatCardView(
                    player: GameDraft.Player(name: player.name, score: draft.players[destination].score, gifts: player.gifts, yakumans: player.yakumans, stars: player.stars),
                    wind: draft.wind(at: destination),
                    onSetEast: { if drag == nil { draft.setEast(at: seat) } },
                    onScore: { if drag == nil { onScore(seat) } },
                    onExtras: { if drag == nil { onExtras(seat) } },
                    onTouch: touchGesture(for: seat, frames: frames) { openPicker(.recent, for: seat) },
                    onNameTouch: touchGesture(for: seat, frames: frames) { openPicker(.recent, for: seat) },
                    onName: { openPicker($0, for: seat) },
                    isLifted: lifted,
                    isSwapCandidate: !lifted && drag?.target == seat,
                    adjustmentFlash: adjustedSeat == seat ? adjustmentFlash : nil,
                    hasDuplicateName: duplicateNames.contains(player.name.trimmingCharacters(in: .whitespacesAndNewlines))
                )
                .frame(width: frame.width, height: frame.height)
                .anchorPreference(key: SeatCardBoundsKey.self, value: .bounds) { [seat: $0] }
                .position(x: frame.midX + offset.width, y: frame.midY + offset.height)
                .zIndex(lifted ? 1 : 0)
            }
        }
        .frame(height: compact && onNewGame != nil ? max(boardHeight, compactControlsBottom) : boardHeight)
        .coordinateSpace(name: "seatBoard")
        .onChange(of: touching) { _, active in
            if !active, drag?.settling != true { cancelTouch() }
        }
        .onDisappear { cancelTouch() }
    }

    private func cornerButton(_ icon: String, label: String, height: CGFloat? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.black)
                .frame(width: 44, height: height ?? cornerButtonHeight)
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func seatFrames(width: CGFloat, rowHeight: CGFloat, gap: CGFloat) -> [CGRect] {
        let columns = compact ? 3.0 : 2.0
        let cardWidth = min(224, max(0, (width - (columns - 1) * columnGap) / columns))
        let centerX = (width - cardWidth) / 2
        let secondRow = rowHeight + gap
        // Physical seats are bottom, right, top, left.
        if compact {
            return [
                CGRect(x: centerX, y: secondRow, width: cardWidth, height: rowHeight),
                CGRect(x: centerX + cardWidth + columnGap, y: secondRow / 2, width: cardWidth, height: rowHeight),
                CGRect(x: centerX, y: 0, width: cardWidth, height: rowHeight),
                CGRect(x: centerX - cardWidth - columnGap, y: secondRow / 2, width: cardWidth, height: rowHeight)
            ]
        }
        return [
            CGRect(x: centerX, y: 2 * secondRow, width: cardWidth, height: rowHeight),
            CGRect(x: (width + columnGap) / 2, y: secondRow, width: cardWidth, height: rowHeight),
            CGRect(x: centerX, y: 0, width: cardWidth, height: rowHeight),
            CGRect(x: centerX - (cardWidth + columnGap) / 2, y: secondRow, width: cardWidth, height: rowHeight)
        ]
    }

    private func openPicker(_ mode: PlayerPickerMode, for seat: Int) {
        guard drag == nil else { return }
        onName(seat, mode)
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

private struct ReloadTimestampBubble: View {
    let time: String

    var body: some View {
        Text(time)
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)

    }
}
