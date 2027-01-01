import SwiftUI

struct ScoreSummaryView: View {
    let total: Int?
    @Binding var deposit: Int
    var stacked = false
    var isScan = false

    private let controlInk = Color(red: 0.04, green: 0.32, blue: 0.27)
    private var ink: Color { isScan ? .primary : .black }

    var body: some View {
        VStack(spacing: isScan ? 6 : 12) {
            if !isScan { Divider().padding(.top, 8) }
            if stacked {
                VStack(alignment: .leading, spacing: 4) {
                    Text("공탁금").font(.system(size: 19, weight: .medium))
                    depositControls.frame(maxWidth: .infinity, alignment: .trailing)
                    Text("점수 합계").font(.system(size: 19, weight: .medium))
                    totalValue.frame(maxWidth: .infinity, alignment: .trailing)
                }
                .foregroundStyle(ink)
            } else {
                HStack {
                    Text("공탁금").font(.system(size: 19, weight: .medium)).foregroundStyle(ink)
                    Spacer()
                    depositControls
                }
                LabeledContent { totalValue } label: {
                    Text(isScan ? "공탁 포함 합계" : "점수 합계").font(.system(size: 19, weight: .medium))
                }
                .foregroundStyle(ink)
            }
        }
    }

    private var depositControls: some View {
        HStack {
            depositButton("minus", label: "공탁금 1,000점 빼기", enabled: deposit >= 1_000) {
                deposit -= 1_000
            }
            Text(deposit.formatted())
                .monospacedDigit()
                .foregroundStyle(ink)
                .fontWeight(isScan ? .semibold : .regular)
                .frame(minWidth: isScan ? 58 : nil)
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
                .font(isScan ? .title3.bold() : .body.weight(.semibold))
                .foregroundStyle(isScan ? .white : controlInk.opacity(enabled ? 1 : 0.38))
                .frame(width: 44, height: 44)
                .background(isScan ? (enabled ? Color(red: 0.04, green: 0.42, blue: 0.34) : Color(white: 0.42))
                                  : controlInk.opacity(enabled ? 0.16 : 0.08),
                            in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!enabled)
    }
}

#Preview("점수 스캔 · 다크 모드") {
    ScoreSummaryView(total: 99_000, deposit: .constant(1_000), isScan: true)
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .padding()
        .preferredColorScheme(.dark)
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
