import CoreGraphics
import Foundation

/// Owned by the camera's capture queue. The C++ tracker sees only the middle
/// strip, at most 800 × 320 pixels, and never retains camera buffers.
final class PanelCorrection {
    static let window = Int(scorePanelWindow)
    private let handle: OpaquePointer
    private let input: CGContext
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private static let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    let width: Int
    private let height: Int

    init?(width: Int, table: ScoreTable) {
        self.width = width
        height = width * 2 / 5
        guard let input = CGContext(data: nil, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: colorSpace, bitmapInfo: Self.format),
              let handle = scorePanelCreate(Int32(width), Int32(height), table == .rex ? 1 : 0)
        else { return nil }
        self.input = input
        self.handle = handle
    }

    deinit { scorePanelDestroy(handle) }

    func process(_ frame: CGImage) -> (CGImage?, Int) {
        let imageHeight = CGFloat(frame.height) * CGFloat(width) / CGFloat(frame.width)
        input.draw(frame, in: CGRect(x: 0, y: (CGFloat(height) - imageHeight) / 2,
                                     width: CGFloat(width), height: imageHeight))
        guard let source = input.data,
              let output = CGContext(data: nil, width: width, height: height,
                                     bitsPerComponent: 8, bytesPerRow: width * 4,
                                     space: colorSpace, bitmapInfo: Self.format),
              let target = output.data else { return (nil, 0) }
        let count = scorePanelPush(handle, source.assumingMemoryBound(to: UInt8.self),
                                   Int32(input.bytesPerRow), nil, target.assumingMemoryBound(to: UInt8.self))
        return (count > 0 ? output.makeImage() : nil, Int(count))
    }
}
