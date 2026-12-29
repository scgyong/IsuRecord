import SwiftUI

struct ScoreSummaryView: View {
    let total: Int?
    @Binding var deposit: Int
    var stacked = false

    private let controlInk = Color(red: 0.04, green: 0.32, blue: 0.27)

    var body: some View {
        VStack(spacing: 12) {
            Divider().padding(.top, 8)
            if stacked {
                VStack(alignment: .leading, spacing: 4) {
                    Text("공탁금")
                    depositControls.frame(maxWidth: .infinity, alignment: .trailing)
                    Text("점수 합계")
                    totalValue.frame(maxWidth: .infinity, alignment: .trailing)
                }
                .foregroundStyle(Color.black)
            } else {
                HStack {
                    Text("공탁금").foregroundStyle(Color.black)
                    Spacer()
                    depositControls
                }
                LabeledContent("점수 합계") { totalValue }
                    .foregroundStyle(Color.black)
            }
        }
    }

    private var depositControls: some View {
        HStack {
            depositButton("minus", label: "공탁금 1,000점 빼기", enabled: deposit > 0) {
                deposit -= 1_000
            }
            Text(deposit.formatted())
                .monospacedDigit()
                .foregroundStyle(Color.black)
            depositButton("plus", label: "공탁금 1,000점 더하기") {
                deposit += 1_000
            }
        }
    }

    private var totalValue: some View {
        Text(total.map { $0.formatted() } ?? "—").monospacedDigit()
    }

    private func depositButton(
        _ symbol: String,
        label: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(controlInk.opacity(enabled ? 1 : 0.38))
                .frame(width: 44, height: 44)
                .background(controlInk.opacity(enabled ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!enabled)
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
