import SwiftUI

struct ScoreSummaryView: View {
    let total: Int?
    @Binding var deposit: Int

    var body: some View {
        VStack(spacing: 12) {
            Divider().padding(.top, 8)
            HStack {
                Text("공탁금").foregroundStyle(Color.black)
                Spacer()
                Button { deposit -= 1_000 } label: {
                    Image(systemName: "minus")
                }
                .accessibilityLabel("공탁금 1,000점 빼기")
                .disabled(deposit == 0)
                Text(deposit.formatted())
                    .monospacedDigit()
                    .foregroundStyle(Color.black)
                Button { deposit += 1_000 } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("공탁금 1,000점 더하기")
            }
            .buttonStyle(.bordered)
            LabeledContent("점수 합계") {
                Text(total.map { $0.formatted() } ?? "—")
            }
            .foregroundStyle(Color.black)
        }
    }
}

#Preview("점수 합계와 공탁금") {
    ScoreSummaryPreview()
}

private struct ScoreSummaryPreview: View {
    @State private var deposit = 2_000

    var body: some View {
        ScoreSummaryView(total: 98_000, deposit: $deposit)
            .padding()
    }
}
