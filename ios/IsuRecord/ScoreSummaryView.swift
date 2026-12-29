import SwiftUI

struct ScoreSummaryView: View {
    let total: Int?
    @Binding var deposit: Int

    private let controlInk = Color(red: 0.04, green: 0.32, blue: 0.27)

    var body: some View {
        VStack(spacing: 12) {
            Divider().padding(.top, 8)
            HStack {
                Text("공탁금").foregroundStyle(Color.black)
                Spacer()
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
            LabeledContent("점수 합계") {
                Text(total.map { $0.formatted() } ?? "—")
            }
            .foregroundStyle(Color.black)
        }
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
