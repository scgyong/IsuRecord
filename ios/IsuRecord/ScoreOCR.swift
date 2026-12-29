import CoreGraphics
import Foundation
import Vision

enum ScoreTable: String, CaseIterable, Identifiable, Sendable {
    case rex = "REX-III"
    case jpColor = "JP-COLOR"
    case chinese = "중국탁"

    var id: Self { self }

    // Top-left coordinates in the oriented image. Physical order: near, right, far, left.
    static let guides = [
        CGRect(x: 0.32, y: 0.53, width: 0.36, height: 0.25),
        CGRect(x: 0.69, y: 0.36, width: 0.29, height: 0.28),
        CGRect(x: 0.32, y: 0.20, width: 0.36, height: 0.29),
        CGRect(x: 0.02, y: 0.36, width: 0.29, height: 0.28)
    ]

    func score(from text: String) -> Int? {
        let normalized = text.replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: "")
            .filter { !$0.isWhitespace }
        let digits = normalized.hasPrefix("-") ? normalized.dropFirst() : normalized[...]
        let minimumLength = self == .jpColor ? 3 : self == .rex ? 4 : 1
        let maximumLength = self == .jpColor ? 6 : 4
        guard (minimumLength...maximumLength).contains(digits.count),
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(normalized) else { return nil }
        let score = self == .jpColor ? value : value * 100
        return score.isMultiple(of: 100) ? score : nil
    }
}

struct OCRScore: Equatable, Sendable {
    let value: Int
    let rect: CGRect
}

struct ScoreOCR {
    func read(_ image: CGImage, table: ScoreTable) throws -> [OCRScore?] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.018
        request.regionOfInterest = CGRect(x: 0.02, y: 0.22, width: 0.96, height: 0.58)
        try VNImageRequestHandler(cgImage: image).perform([request])

        var best: [(score: OCRScore, quality: CGFloat)?] = Array(repeating: nil, count: ScoreTable.guides.count)
        for item in request.results ?? [] {
            let bounds = item.boundingBox
            let rect = CGRect(x: bounds.minX, y: 1 - bounds.maxY, width: bounds.width, height: bounds.height)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            guard let seat = ScoreTable.guides.firstIndex(where: { $0.contains(center) }),
                  let candidate = item.topCandidates(1).first,
                  candidate.confidence >= 0.25,
                  let score = table.score(from: candidate.string) else { continue }
            let guide = ScoreTable.guides[seat]
            let distance = hypot((center.x - guide.midX) / guide.width, (center.y - guide.midY) / guide.height)
            let quality = CGFloat(candidate.confidence) - distance
            if best[seat].map({ $0.quality >= quality }) == true { continue }
            best[seat] = (OCRScore(value: score, rect: rect), quality)
        }
        return best.map { $0?.score }
    }
}

// Use repeated evidence in a short window; a dark frame does not count as a different value.
struct ScoreObservations {
    private var samples: [[OCRScore?]] = []

    mutating func update(_ frame: [OCRScore?]) -> [OCRScore?] {
        samples.append(frame)
        if samples.count > 4 { samples.removeFirst() }
        return frame.indices.map { seat in
            let previous = samples.compactMap { $0[seat] }
            guard previous.count >= 2, let candidate = previous.last,
                  previous.allSatisfy({ $0.value == candidate.value }) else { return nil }
            return candidate
        }
    }
}
