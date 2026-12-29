import SwiftUI

struct RecordView: View {
    var client: MavelyClient? = .shared
    @State private var draft = GameDraft()
    @State private var editing: SeatSelection?

    private struct SeatSelection: Identifiable {
        let id: Int
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if geometry.size.width > geometry.size.height && geometry.size.width >= 600 {
                    landscapeLayout(size: geometry.size)
                } else {
                    portraitLayout
                }
            }
            .navigationTitle("새 대국")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { selection in
                PlayerEditorView(player: draft.players[selection.id], client: client) { player in
                    draft.players[selection.id] = player
                    editing = nil
                }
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
                .background(.background)
        }
    }

    private func landscapeLayout(size: CGSize) -> some View {
        let summaryWidth = (size.width - 56) * 0.34

        return ScrollView {
            HStack(spacing: 24) {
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
        let spacing: CGFloat = 8
        let rowHeight = max(72, (availableHeight - 2 * spacing) / 3)

        let columnSpacing: CGFloat = 12

        return GeometryReader { geometry in
            let cardWidth = min(224, max(0, (geometry.size.width - columnSpacing) / 2))

            VStack(spacing: spacing) {
                card(2)
                    .frame(width: cardWidth, height: rowHeight)
                HStack(spacing: columnSpacing) {
                    card(3)
                        .frame(width: cardWidth, height: rowHeight)
                    card(1)
                        .frame(width: cardWidth, height: rowHeight)
                }
                card(0)
                    .frame(width: cardWidth, height: rowHeight)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 3 * rowHeight + 2 * spacing)
    }

    private var scoreSummary: some View {
        ScoreSummaryView(total: draft.total, deposit: $draft.deposit)
    }

    private func card(_ position: Int) -> some View {
        SeatCardView(
            player: draft.players[position],
            wind: draft.wind(at: position),
            onSetEast: { draft.setEast(at: position) },
            onEdit: { editing = SeatSelection(id: position) }
        )
    }
}

#Preview("새 대국") {
    RecordView(client: nil)
}
