import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift gen_icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetPath = CommandLine.arguments[1]
try? FileManager.default.removeItem(atPath: iconsetPath)
try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int, scale: Int, filename: String) {
    let px = size * scale
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: px, height: px)
    let inset = CGFloat(px) * 0.08
    let bgRect = rect.insetBy(dx: inset, dy: inset)
    let radius = bgRect.width * 0.225
    let path = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    let grad = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.36, blue: 0.88, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.62, blue: 0.78, alpha: 1.0)
    )!
    grad.draw(in: path, angle: -45)

    if let sym = NSImage(systemSymbolName: "checklist", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: CGFloat(px) * 0.46, weight: .bold)
            .applying(.init(paletteColors: [.white]))
        let configured = sym.withSymbolConfiguration(cfg) ?? sym
        let targetSize = configured.size
        let drawRect = NSRect(
            x: (CGFloat(px) - targetSize.width) / 2,
            y: (CGFloat(px) - targetSize.height) / 2,
            width: targetSize.width,
            height: targetSize.height
        )
        configured.draw(in: drawRect)
    }

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(filename)"))
}

let specs: [(Int, Int, String)] = [
    (16, 1, "icon_16x16.png"),
    (16, 2, "icon_16x16@2x.png"),
    (32, 1, "icon_32x32.png"),
    (32, 2, "icon_32x32@2x.png"),
    (128, 1, "icon_128x128.png"),
    (128, 2, "icon_128x128@2x.png"),
    (256, 1, "icon_256x256.png"),
    (256, 2, "icon_256x256@2x.png"),
    (512, 1, "icon_512x512.png"),
    (512, 2, "icon_512x512@2x.png"),
]

for (s, sc, f) in specs {
    renderIcon(size: s, scale: sc, filename: f)
}
