import CoreGraphics
import Foundation

enum ScoreTable: String, CaseIterable, Identifiable, Sendable {
    case rex = "REX-III"
    case jpColor = "JP-COLOR"
    case chinese = "중국탁"

    var id: Self { self }

    // Internal search zones in the corrected strip allow some drift from the live guide.
    var guides: [CGRect] {
        guard self != .jpColor else { return [] }
        return (0..<4).map { scorePanelGuide(self == .rex ? 1 : 0, Int32($0)).cgRect }
    }

    func score(from text: String) -> Int? {
        let normalized = text.replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: "")
            .filter { !$0.isWhitespace }
        let negative = normalized.hasPrefix("-")
        let digits = negative ? normalized.dropFirst() : normalized[...]
        // REX may use one display position for the sign instead of a leading zero.
        let minimumLength = self == .jpColor ? 3 : self == .rex ? (negative ? 3 : 4) : 1
        let maximumLength = self == .jpColor ? 6 : 4
        guard (minimumLength...maximumLength).contains(digits.count),
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(normalized) else { return nil }
        let score = self == .jpColor ? value : value * 100
        return abs(score) <= ScoreEntry.maximum && score.isMultiple(of: 100) ? score : nil
    }
}

private extension ScorePanelRect {
    var cgRect: CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }
}

struct OCRScore: Equatable, Sendable {
    let value: Int
    let rect: CGRect
}

struct ScoreDetections: Sendable {
    // Boxes can be shown before we know which player a number belongs to.
    var numberRects: [CGRect] = []
    var scores: [OCRScore?] = Array(repeating: nil, count: 4)
}

struct ScoreOCR {
    func read(_ image: CGImage, table: ScoreTable, fillAspect: CGFloat? = nil) throws -> ScoreDetections {
        if table == .jpColor {
            return try JPColorOCR().read(image, fillAspect: fillAspect)
        }

        // Only PanelCorrection's upright RGBA image reaches this branch.
        var readings = [ScorePanelReading](repeating: ScorePanelReading(), count: 4)
        if let pixels = image.dataProvider?.data, image.bitsPerPixel == 32 {
            scorePanelRead(CFDataGetBytePtr(pixels), Int32(image.width), Int32(image.height),
                           Int32(image.bytesPerRow), table == .rex ? 1 : 0, &readings)
        }
        let scores: [OCRScore?] = readings.map { reading in
            guard reading.rect.width > 0 else { return nil }
            return OCRScore(value: Int(reading.units) * 100, rect: reading.rect.cgRect)
        }
        return ScoreDetections(numberRects: scores.compactMap { $0?.rect }, scores: scores)
    }
}

// Use repeated evidence in a short window; a dark frame does not count as a different value.
struct ScoreObservations {
    private var samples: [[OCRScore?]] = []
    private var confirmed = [OCRScore?](repeating: nil, count: 4)

    mutating func update(_ frame: [OCRScore?], table: ScoreTable) -> [OCRScore?] {
        samples.append(frame)
        let history = table == .jpColor ? 4 : (table == .rex ? 6 : 9)
        if samples.count > history { samples.removeFirst() }
        if table == .jpColor {
            // Count complete layouts as a unit. Never mix seats from conflicting panels.
            let layouts = samples.filter { !$0.contains(nil) }
            let values = frame.compactMap { $0?.value }
            guard values.count == 4, layouts.count >= 2,
                  layouts.allSatisfy({ sample in sample.compactMap { $0?.value } == values }) else {
                return Array(repeating: nil, count: frame.count)
            }
            return frame
        }
        // A shorter vote lets REX follow a changing score. On the Chinese
        // panel a missing leading or trailing digit can still form a valid score.
        let required = table == .rex ? 4 : 6
        var partial = [OCRScore?](repeating: nil, count: frame.count)
        for seat in frame.indices {
            let previous = samples.compactMap { $0[seat] }
            guard let candidate = previous.last else {
                confirmed[seat] = nil
                continue
            }
            if confirmed[seat]?.value != candidate.value { confirmed[seat] = nil }
            let matches = previous.filter { $0.value == candidate.value }.count
            if matches >= required {
                confirmed[seat] = candidate
                // A partial result can be applied manually without a total check.
                if matches == samples.count { partial[seat] = candidate }
            }
        }
        return confirmed.contains(nil) ? partial : confirmed
    }
}
