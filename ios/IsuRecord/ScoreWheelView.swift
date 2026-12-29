import SwiftUI
import UIKit

struct ScoreWheelPanel: View {
    let player: GameDraft.Player
    let wind: GameDraft.Wind
    @Binding var score: Int
    @State private var activeMultiplier: Int?
    @State private var wheelRevision = 0
    var remainingScore: Int?
    var trailingInset: CGFloat = 0
    let onCancel: () -> Void
    let onApply: (Int) -> Void

    var body: some View {
        ScoreWheelSurface(score: $score, activeMultiplier: $activeMultiplier, trailingInset: trailingInset)
            .id(wheelRevision)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(0.8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("점수 휠")
            .accessibilityValue("\(score.formatted())점")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: score = min(999_900, score + 100)
                case .decrement: score = max(-999_900, score - 100)
                @unknown default: break
                }
            }
            .overlay(alignment: .trailing) {
                VStack(alignment: .trailing, spacing: 6) {
                    Button(action: onCancel) {
                        Text("취소").frame(minWidth: 72, minHeight: 44)
                    }

                    Text(player.name.isEmpty ? wind.seatName : player.name)
                        .font(.headline)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.trailing)
                        .overlay(alignment: .leading) {
                            if let activeMultiplier {
                                Text("\(activeMultiplier)x")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                    .offset(x: -30)
                            }
                        }
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)

                    Button {
                        guard let remainingScore else { return }
                        score = remainingScore
                        activeMultiplier = nil
                        wheelRevision += 1
                    } label: {
                        Text("나머지").frame(minWidth: 72, minHeight: 44)
                    }
                    .disabled(remainingScore == nil)

                    Button {
                        onApply(score)
                    } label: {
                        Text("적용").frame(minWidth: 72, minHeight: 44)
                    }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.trailing, trailingInset + 16)
            }
    }
}

private struct ScoreWheelSurface: UIViewRepresentable {
    @Binding var score: Int
    @Binding var activeMultiplier: Int?
    let trailingInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> ScoreWheelControl {
        ScoreWheelControl(frame: .zero)
    }

    func updateUIView(_ view: ScoreWheelControl, context: Context) {
        view.onChange = { score = $0 }
        view.onMultiplierChange = { activeMultiplier = $0 }
        view.reduceMotion = reduceMotion
        view.trailingInset = trailingInset
        view.setScore(score)
    }

    static func dismantleUIView(_ view: ScoreWheelControl, coordinator: ()) {
        view.stopAnimation()
    }
}

private final class ScoreWheelControl: UIView {
    private let tickSpacing: CGFloat = 20
    private let labelInset: CGFloat = 44
    private let limits = -9_999.0...9_999.0
    private var position = 250.0
    private var multiplier = 1
    private var velocity = 0.0
    private var startY: CGFloat?
    private var startPosition = 250.0
    private var lastY: CGFloat = 0
    private var lastMovement: TimeInterval = 0
    private var lastFrame: CFTimeInterval?
    private var displayLink: CADisplayLink?

    var onChange: ((Int) -> Void)?
    var onMultiplierChange: ((Int?) -> Void)?
    var reduceMotion = false
    var trailingInset: CGFloat = 0 {
        didSet { if trailingInset != oldValue { setNeedsDisplay() } }
    }

    private var centerPoint: CGPoint {
        CGPoint(x: bounds.maxX - trailingInset, y: bounds.midY)
    }

    private var radius: CGFloat {
        max(1, centerPoint.x - 16)
    }

    private var selectedUnits: Int { Int(position.rounded()) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    func setScore(_ score: Int) {
        let units = min(limits.upperBound, max(limits.lowerBound, Double(score) / 100))
        guard selectedUnits != Int(units.rounded()) else { return }
        stopAnimation()
        update(units, notify: false)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), radius > 1 else { return }
        let center = centerPoint
        let radius = radius
        let spacing = tickSpacing / radius

        let wheel = CGMutablePath()
        wheel.move(to: CGPoint(x: bounds.maxX, y: center.y + radius))
        wheel.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false)
        wheel.addLine(to: CGPoint(x: bounds.maxX, y: center.y - radius))
        wheel.closeSubpath()

        context.setFillColor(UIColor.systemBackground.cgColor)
        context.addPath(wheel)
        context.fillPath()
        context.setFillColor(UIColor.systemTeal.withAlphaComponent(0.09).cgColor)
        context.setStrokeColor(UIColor.systemTeal.withAlphaComponent(0.35).cgColor)
        context.setLineWidth(1)
        context.addPath(wheel)
        context.drawPath(using: .fillStroke)

        let verticalLimit = min(1, (bounds.height / 2 + 50) / radius)
        let visibleTicks = Int(ceil(asin(verticalLimit) / spacing))
        for units in (selectedUnits - visibleTicks)...(selectedUnits + visibleTicks)
            where limits.contains(Double(units)) {
            let theta = CGFloat(Double(units) - position) * spacing
            guard abs(theta) <= .pi / 2 else { continue }

            let selected = units == selectedUnits
            let tickStart = arcPoint(theta, radius: radius - (selected || units % 5 == 0 ? 12 : 7))
            let tickEnd = arcPoint(theta, radius: radius)
            context.setStrokeColor((selected ? UIColor.systemTeal : UIColor.tertiaryLabel).cgColor)
            context.setLineWidth(selected ? 2 : 1)
            context.move(to: tickStart)
            context.addLine(to: tickEnd)
            context.strokePath()

            let label = selected ? (units * 100).formatted() : String(units)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: selected ? 15 : 11, weight: selected ? .bold : .regular),
                .foregroundColor: selected ? UIColor.label : UIColor.secondaryLabel
            ]
            let size = label.size(withAttributes: attributes)
            let labelCenter = arcPoint(theta, radius: radius - labelInset)
            context.saveGState()
            context.translateBy(x: labelCenter.x, y: labelCenter.y)
            context.rotate(by: -theta)
            label.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
            context.restoreGState()
        }

        let edgeX = center.x - radius
        context.setFillColor(UIColor.systemTeal.cgColor)
        context.move(to: CGPoint(x: edgeX - 2, y: center.y))
        context.addLine(to: CGPoint(x: edgeX - 16, y: center.y - 8))
        context.addLine(to: CGPoint(x: edgeX - 16, y: center.y + 8))
        context.closePath()
        context.fillPath()
    }

    private func arcPoint(_ angle: CGFloat, radius: CGFloat) -> CGPoint {
        CGPoint(
            x: centerPoint.x - radius * cos(angle),
            y: centerPoint.y + radius * sin(angle)
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(point) && point.x <= centerPoint.x
            && hypot(point.x - centerPoint.x, point.y - centerPoint.y) <= radius + 16
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        stopAnimation()
        let point = touch.location(in: self)
        let horizontalDistance = abs(point.x - centerPoint.x)
        let labelRadius = max(1, radius - labelInset)
        let inwardFraction = max(0, 1 - horizontalDistance / labelRadius)
        multiplier = 1 + Int((19 * inwardFraction).rounded())
        #if DEBUG
        print("[ScoreWheel] 시작 \(multiplier)x · 중심과의 가로 거리 \(debugPixels(horizontalDistance)) px · 점수 \(selectedUnits * 100)")
        #endif
        onMultiplierChange?(multiplier)
        velocity = 0
        startY = point.y
        startPosition = position
        lastY = point.y
        lastMovement = touch.timestamp
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let startY else { return }
        let y = touch.location(in: self).y
        let distance = startY - y
        let wheelDistance = distance * CGFloat(multiplier)
        let proposed = startPosition + Double(wheelDistance / tickSpacing)
        let interval = touch.timestamp - lastMovement

        #if DEBUG
        let previousScore = selectedUnits * 100
        #endif
        update(proposed)
        #if DEBUG
        print("[ScoreWheel] 드래그 \(multiplier)x · 시작점 대비 위쪽 \(debugPixels(distance)) px · 휠 이동량 \(debugPixels(wheelDistance)) px · \(previousScore) → \(selectedUnits * 100)점")
        #endif
        if interval > 0 {
            let delta = Double((lastY - y) / tickSpacing) * Double(multiplier)
            let instantaneous = max(-350, min(350, delta / interval))
            velocity = interval > 0.09 ? instantaneous : velocity * 0.35 + instantaneous * 0.65
        }
        lastY = y
        lastMovement = touch.timestamp
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        startY = nil
        guard !reduceMotion, touch.timestamp - lastMovement < 0.1, abs(velocity) >= 0.55 else {
            snap()
            return
        }

        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        startY = nil
        snap()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let interval = link.timestamp - (lastFrame ?? link.timestamp)
        lastFrame = link.timestamp
        guard interval > 0 else { return }

        let decay = exp(-5.2 * interval)
        #if DEBUG
        let previousScore = selectedUnits * 100
        #endif
        update(position + velocity * (1 - decay) / 5.2)
        #if DEBUG
        if previousScore != selectedUnits * 100 {
            print("[ScoreWheel] 관성 \(multiplier)x · \(previousScore) → \(selectedUnits * 100)점")
        }
        #endif
        velocity *= decay

        if abs(velocity) < 0.55 || position == limits.lowerBound || position == limits.upperBound {
            snap()
        }
    }

    #if DEBUG
    private func debugPixels(_ points: CGFloat) -> String {
        let scale = window?.screen.scale ?? traitCollection.displayScale
        return String(format: "%.1f", Double(points * scale))
    }
    #endif

    func stopAnimation() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrame = nil
    }

    private func snap() {
        stopAnimation()
        update(position.rounded())
        onMultiplierChange?(nil)
    }

    private func update(_ proposed: Double, notify: Bool = true) {
        let previous = selectedUnits
        position = min(limits.upperBound, max(limits.lowerBound, proposed))
        if notify, previous != selectedUnits { onChange?(selectedUnits * 100) }
        setNeedsDisplay()
    }
}

#Preview("반원 점수 휠") {
    ScoreWheelPanel(
        player: .init(name: "작사 예시", score: 25_000),
        wind: .east,
        score: .constant(25_000),
        remainingScore: 26_000,
        onCancel: {},
        onApply: { _ in }
    )
    .frame(width: 290, height: 460)
}
