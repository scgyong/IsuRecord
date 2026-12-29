import SwiftUI

struct ScoreScanView: View {
    private let winds: [GameDraft.Wind]
    private let deposit: Int
    private let inactivityTimeoutEnabled: Bool
    @State private var scores: [Int?]
    @State private var recognizedPositions: Set<Int> = []
    @Environment(\.dismiss) private var dismiss

    init(draft: GameDraft, inactivityTimeoutEnabled: Bool = false) {
        self.inactivityTimeoutEnabled = inactivityTimeoutEnabled
        winds = draft.players.indices.map { draft.wind(at: $0) }
        deposit = draft.deposit
        _scores = State(initialValue: draft.players.map(\.score))
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            let paneWidth = geometry.size.width / (wide ? 2 : 1)
            let paneHeight = geometry.size.height / (wide ? 1 : 2)

            layout {
                preview
                    .frame(width: paneWidth, height: paneHeight)
                results
                    .frame(width: paneWidth, height: paneHeight)
            }
        }
        .task(id: recognizedPositions) {
            guard inactivityTimeoutEnabled, recognizedPositions.count < scores.count else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                dismiss()
            } catch {
                // New recognition progress or closing the scan cancels the wait.
            }
        }
    }

    func acceptRecognizedScore(_ score: Int, at position: Int) {
        guard scores.indices.contains(position) else { return }
        scores[position] = score
        recognizedPositions.insert(position)
    }

    private var preview: some View {
        ZStack {
            Color(white: 0.09)
            VStack(spacing: 8) {
                Image(systemName: "camera").font(.title)
                Text("카메라 프리뷰 준비 중").font(.callout)
            }
            .foregroundStyle(.white)
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack {
                Text("점수 스캔")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("닫기") { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            ScrollView {
                VStack(spacing: 8) {
                    score(2)
                    HStack(spacing: 12) {
                        score(3)
                        Spacer(minLength: 0)
                        score(1)
                    }
                    score(0)
                    Divider()
                    LabeledContent("공탁금", value: deposit.formatted())
                }
                .frame(maxWidth: 320)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.background)
    }

    private func score(_ position: Int) -> some View {
        HStack(spacing: 6) {
            Text(winds[position].rawValue)
                .foregroundStyle(.secondary)
            Text(scores[position].map { $0.formatted() } ?? "—")
                .fontWeight(.semibold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ScoreScanView(draft: GameDraft())
}
