import CoreImage
import Foundation
import Vision

struct JPColorOCR {
    struct NumberBox {
        let rect: CGRect
        let score: Int?

        var candidate: OCRScore? { score.map { OCRScore(value: $0, rect: rect) } }
    }

    func read(_ frame: CGImage, fillAspect: CGFloat?) throws -> ScoreDetections {
        let size = CGSize(width: frame.width, height: frame.height)
        let visible = Self.visiblePixels(in: size, fillAspect: fillAspect)
        guard let image = frame.cropping(to: visible) else { return ScoreDetections() }

        let original = try numbers(in: image, original: image, visible: visible, size: size)
        let candidates = original.compactMap(\.candidate)
        if let seats = Self.assignSeats(candidates) {
            return ScoreDetections(numberRects: original.map(\.rect), scores: seats)
        }

        // Retry incomplete readings on the same pixels. The two passes count as one observation.
        guard candidates.count < 4, let white = emphasizingWhite(image),
              let retry = try? numbers(in: white, original: image, visible: visible, size: size) else {
            return ScoreDetections(numberRects: original.map(\.rect))
        }
        return Self.combining(original, retry)
    }

    static func combining(_ original: [NumberBox], _ retry: [NumberBox]) -> ScoreDetections {
        var boxes = original
        var conflict = false
        for box in retry {
            guard let index = boxes.firstIndex(where: { other in
                let overlap = box.rect.intersection(other.rect)
                return overlap.width > min(box.rect.width, other.rect.width) * 0.5 &&
                       overlap.height > min(box.rect.height, other.rect.height) * 0.5
            }) else {
                boxes.append(box)
                continue
            }
            let first = boxes[index]
            if let a = first.score, let b = box.score, a != b {
                conflict = true
            } else if first.score == nil || (box.score != nil && box.rect.height < first.rect.height) {
                boxes[index] = box
            }
        }
        var result = ScoreDetections(numberRects: boxes.map(\.rect))
        if !conflict, let seats = assignSeats(boxes.compactMap(\.candidate)) { result.scores = seats }
        return result
    }

    // The portrait preview is a centered aspect-fill. Landscape shows the entire frame.
    static func visiblePixels(in size: CGSize, fillAspect: CGFloat?) -> CGRect {
        let bounds = CGRect(origin: .zero, size: size)
        guard let aspect = fillAspect, aspect > 0 else { return bounds }
        let width = min(size.width, size.height * aspect)
        let height = min(size.height, size.width / aspect)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                      width: width, height: height).integral.intersection(bounds)
    }

    private func numbers(in image: CGImage, original: CGImage, visible: CGRect, size: CGSize) throws -> [NumberBox] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.018
        try VNImageRequestHandler(cgImage: image).perform([request])

        var numbers: [NumberBox] = []
        for item in request.results ?? [] {
            guard let candidate = item.topCandidates(1).first, candidate.confidence >= 0.25 else { continue }
            let text = candidate.string
            guard text.contains(where: \.isNumber),
                  text.allSatisfy({ $0.isNumber || $0.isWhitespace || ",-−".contains($0) }) else { continue }

            // Vision reports bottom-left coordinates within the crop. The overlay uses
            // top-left coordinates in the full, already oriented camera frame.
            let box = item.boundingBox
            let pixels = CGRect(x: box.minX * visible.width, y: (1 - box.maxY) * visible.height,
                                width: box.width * visible.width, height: box.height * visible.height)
            let rect = CGRect(x: (visible.minX + pixels.minX) / size.width,
                              y: (visible.minY + pixels.minY) / size.height,
                              width: pixels.width / size.width, height: pixels.height / size.height)
            // Ranks and the red total can have boxes but never occupy a player slot.
            var score = ScoreTable.jpColor.score(from: text)
            if score != nil && isRed(in: original, pixels: pixels) { score = nil }
            numbers.append(NumberBox(rect: rect, score: score))
        }
        return numbers
    }

    static func assignSeats(_ candidates: [OCRScore]) -> [OCRScore?]? {
        guard candidates.count == 4 else { return nil }
        let sorted = candidates.sorted { $0.rect.midX < $1.rect.midX }
        let left = sorted[0], right = sorted[3]
        let middle = sorted[1...2].sorted { $0.rect.midY < $1.rect.midY }
        let top = middle[0], bottom = middle[1]
        // Compare positions within the panel, independent of its location or scale.
        guard left.rect.midX < top.rect.midX, top.rect.midX < right.rect.midX,
              left.rect.midX < bottom.rect.midX, bottom.rect.midX < right.rect.midX,
              top.rect.midY < min(left.rect.midY, right.rect.midY),
              bottom.rect.midY > max(left.rect.midY, right.rect.midY) else { return nil }
        return [bottom, right, top, left]
    }

    private func isRed(in image: CGImage, pixels: CGRect) -> Bool {
        guard let patch = image.cropping(to: pixels.integral),
              let context = CGContext(data: nil, width: 16, height: 8, bitsPerComponent: 8,
                                      bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        context.draw(patch, in: CGRect(x: 0, y: 0, width: 16, height: 8))
        var red = 0
        for i in stride(from: 0, to: 16 * 8 * 4, by: 4) {
            if Int(data[i]) - Int(max(data[i + 1], data[i + 2])) > 50 { red += 1 }
        }
        return red >= 12
    }

    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    private func emphasizingWhite(_ image: CGImage) -> CGImage? {
        // Keep the edges of white strokes soft while suppressing the blue background.
        let offset = (128.0 - 205.0 * 3) / 255
        let white = CIImage(cgImage: image)
            .applyingFilter("CIMinimumComponent")
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 3, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 3, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 3, w: 0),
                "inputBiasVector": CIVector(x: offset, y: offset, z: offset, w: 0)
            ])
        return Self.context.createCGImage(white, from: white.extent)
    }
}
