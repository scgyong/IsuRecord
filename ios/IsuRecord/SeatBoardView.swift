import SwiftUI

struct SeatBoardView: View {
    @Binding var draft: GameDraft
    let availableHeight: CGFloat
    let onEdit: (Int) -> Void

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

    private let rowGap: CGFloat = 8
    private let columnGap: CGFloat = 12

    private var movement: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.83)
    }

    var body: some View {
        let rowHeight = max(72, (availableHeight - 2 * rowGap) / 3)

        GeometryReader { geometry in
            let frames = seatFrames(width: geometry.size.width, rowHeight: rowHeight)
            ForEach(frames.indices, id: \.self) { seat in
                let lifted = drag?.source == seat
                let destination = drag?.target == seat ? drag?.source ?? seat : seat
                let frame = frames[lifted ? seat : destination]
                let offset = lifted ? drag?.translation ?? .zero : .zero

                SeatCardView(
                    player: GameDraft.Player(name: draft.players[seat].name, score: draft.players[destination].score),
                    wind: draft.wind(at: destination),
                    onSetEast: { if drag == nil { draft.setEast(at: seat) } },
                    onEdit: { if drag == nil { onEdit(seat) } },
                    onTouch: touchGesture(for: seat, frames: frames),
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

    private func touchGesture(for seat: Int, frames: [CGRect]) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("seatBoard"))
                .updating($touching) { _, state, _ in state = true }
                .onChanged { value in updateTouch(seat, translation: value.translation, frames: frames) }
                .onEnded { value in finishTouch(seat, translation: value.translation, frames: frames) }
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

    private func finishTouch(_ seat: Int, translation: CGSize, frames: [CGRect]) {
        guard pressedSeat == seat, drag?.settling != true else { return }
        updateTouch(seat, translation: translation, frames: frames)
        holdTask?.cancel()
        holdTask = nil
        pressedSeat = nil

        guard let active = drag else {
            onEdit(seat)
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
        SeatBoardView(draft: $draft, availableHeight: 380, onEdit: { _ in })
            .padding()
    }
}
