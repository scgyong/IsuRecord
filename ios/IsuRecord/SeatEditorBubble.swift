import SwiftUI

struct SeatEditorBubble<Content: View>: View {
    let seat: Int
    let availableSize: CGSize
    let boardCenter: CGPoint
    var bottomExtension: CGFloat = 0
    var allowsOutsideDismiss = true
    let onDismiss: () -> Void
    @ViewBuilder var content: () -> Content
    @State private var cancelFlash = 0

    var body: some View {
        let marginX: CGFloat = 22
        let marginY: CGFloat = 18
        let width = min(360, max(0, availableSize.width - 2 * marginX))
        let maximumHeight: CGFloat = availableSize.height > availableSize.width ? 474 : 450
        let height = min(maximumHeight, max(0, availableSize.height + bottomExtension - 2 * marginY))
        let insetX = width / 2 + marginX
        let insetY = height / 2 + marginY
        ZStack {
            Color.black.opacity(allowsOutsideDismiss ? 0.22 : 0.60)
                .ignoresSafeArea(.container, edges: .all)
                .contentShape(Rectangle())
                .onTapGesture {
                    if allowsOutsideDismiss { onDismiss() }
                    else { cancelFlash += 1 }
                }
                .animation(.easeInOut(duration: 0.18), value: allowsOutsideDismiss)
                .accessibilityHidden(true)

            content()
                .environment(\.colorScheme, .light)
                .environment(\.seatEditorCancelFlash, cancelFlash)
                // Only the bubble background and its tail may extend below the safe area.
                .padding(.bottom, max(0, bottomExtension - marginY))
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .background {
                    let shape = SeatBubbleShape(edge: [.bottom, .trailing, .top, .leading][seat])
                    shape
                        .fill(Color.white.opacity(0.9))
                        .overlay { shape.stroke(.black, lineWidth: 1) }
                        .frame(width: width + 28, height: height + 28)
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                }
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, onDismiss)
                .position(
                    x: min(max(boardCenter.x, insetX), availableSize.width - insetX),
                    y: min(max(boardCenter.y, insetY), availableSize.height + bottomExtension - insetY)
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SeatWindBadge: View {
    let wind: GameDraft.Wind

    var body: some View {
        let ink = Color(red: 0.04, green: 0.32, blue: 0.27)
        Text(wind.rawValue)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
            .frame(width: 25, height: 25)
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(ink, lineWidth: 1.2) }
            .accessibilityLabel(wind.seatName)
    }
}

private struct SeatBubbleShape: Shape {
    let edge: Edge

    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: 14, dy: 14)
        let midX = body.midX
        let midY = body.midY
        let outline = Path(roundedRect: body, cornerRadius: 12)
        let points: [CGPoint] = switch edge {
        case .top: [.init(x: midX - 12, y: body.minY), .init(x: midX, y: rect.minY), .init(x: midX + 12, y: body.minY)]
        case .bottom: [.init(x: midX - 12, y: body.maxY), .init(x: midX + 12, y: body.maxY), .init(x: midX, y: rect.maxY)]
        case .leading: [.init(x: body.minX, y: midY - 12), .init(x: body.minX, y: midY + 12), .init(x: rect.minX, y: midY)]
        case .trailing: [.init(x: body.maxX, y: midY - 12), .init(x: rect.maxX, y: midY), .init(x: body.maxX, y: midY + 12)]
        }
        var tail = Path()
        tail.addLines(points)
        tail.closeSubpath()
        return outline.union(tail)
    }
}

#Preview {
    SeatEditorBubble(seat: 1, availableSize: CGSize(width: 390, height: 700),
                     boardCenter: CGPoint(x: 195, y: 260), onDismiss: {}) {
        Text("오른쪽 자리 편집")
    }
    .frame(width: 390, height: 700)
}


private struct SeatEditorCancelFlashKey: EnvironmentKey {
    static let defaultValue = 0
}

private extension EnvironmentValues {
    var seatEditorCancelFlash: Int {
        get { self[SeatEditorCancelFlashKey.self] }
        set { self[SeatEditorCancelFlashKey.self] = newValue }
    }
}

struct SeatEditorCancelButton: View {
    let action: () -> Void
    @Environment(\.seatEditorCancelFlash) private var flash
    @State private var flashing = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .frame(width: 44, height: 44)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.red, lineWidth: 3)
                        .opacity(flashing ? 1 : 0)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("취소")
        .task(id: flash) {
            guard flash > 0 else { return }
            flashing = true
            do { try await Task.sleep(for: .milliseconds(160)) }
            catch { return }
            withAnimation(.easeOut(duration: 0.35)) { flashing = false }
        }
    }
}

struct SeatEditorMicrophoneButton: View {
    let listening: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: listening ? "stop.fill" : "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color(red: 0.04, green: 0.43, blue: 0.23),
                            in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(listening ? "음성 인식 종료" : label)
    }
}
