// macOS: play the two reference clips at the scales and poses in recapture.csv.
// Only transforms the displayed movie. The phone receives no test metadata.
import AppKit
import AVFoundation

let args = CommandLine.arguments
guard args.count == 3 || args.count == 5, ["rex", "china"].contains(args[2]) else {
    print("Usage: display <clips folder> rex|china [x-offset y-offset]")
    exit(2)
}
let rex = args[2] == "rex"
let filename = rex ? "IMG_8212-score-stabilized.mp4" : "IMG_8274.MOV"
let url = URL(fileURLWithPath: args[1]).appendingPathComponent(filename)
guard FileManager.default.fileExists(atPath: url.path),
      let offsetX = Double(args.count == 5 ? args[3] : "0"),
      let offsetY = Double(args.count == 5 ? args[4] : "0") else {
    print("Check input file and offsets", url.path)
    exit(2)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
guard let screen = NSScreen.main?.visibleFrame else { exit(1) }
let window = NSWindow(contentRect: screen, styleMask: [.titled, .closable, .miniaturizable],
                      backing: .buffered, defer: false)
window.setFrame(screen, display: true)
window.backgroundColor = .black
window.isReleasedWhenClosed = false
let observer = NotificationCenter.default.addObserver(
    forName: NSWindow.willCloseNotification, object: window, queue: .main
) { _ in MainActor.assumeIsolated { NSApp.terminate(nil) } }
let view = window.contentView!
view.wantsLayer = true
let clip = CALayer()
clip.masksToBounds = true
view.layer!.addSublayer(clip)
let player = AVQueuePlayer()
player.isMuted = true
let video = AVPlayerLayer(player: player)
video.videoGravity = .resize
clip.addSublayer(video)
let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
let widths = rex ? [0.59, 0.54, 0.65, 0.44] : [0.65, 0.59, 0.54, 0.44]
let poses: [(Double, Double)] = [(0, 0), (12, 0), (-12, 0), (6, 0.12), (-6, -0.12)]
var index = 0

let advance: @MainActor @Sendable () -> Void = {
    guard index < widths.count * poses.count else {
        window.close()
        return
    }
    let fraction = widths[index / poses.count]
    let (angle, depth) = poses[index % poses.count]
    let size = view.bounds.size
    let w = size.width * fraction
    let unit = w / 1000
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    clip.bounds = CGRect(x: 0, y: 0, width: w * (rex ? 1 : 1.33), height: w * (rex ? 0.2 : 0.36))
    clip.position = CGPoint(x: size.width / 2 + offsetX, y: size.height / 2 - offsetY)
    var pose = CATransform3DIdentity
    pose.m14 = depth / (w * 0.5)
    clip.transform = CATransform3DRotate(pose, -angle * .pi / 180, 0, 0, 1)
    // Center the score in the original 1920 x 1440 Chinese clip at (1117, 681).
    video.frame = rex ? clip.bounds : CGRect(x: (665 - 1117) * unit, y: (180 - (1440 - 681)) * unit,
                                             width: 1920 * unit, height: 1440 * unit)
    CATransaction.commit()
    index += 1
    window.title = "\(filename)  \(index)/20  \(Int((fraction * 100).rounded()))%   \(Int(angle))°"
    print(Date().timeIntervalSince1970, args[2], fraction, angle, depth)
    fflush(stdout)
}

MainActor.assumeIsolated { advance() }
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
player.play()
let timer = Timer.scheduledTimer(withTimeInterval: rex ? 5.6 : 5, repeats: true) { _ in
    MainActor.assumeIsolated { advance() }
}
app.run()
