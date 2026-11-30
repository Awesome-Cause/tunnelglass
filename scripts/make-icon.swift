#!/usr/bin/env swift
// Draws the app icon at every size macOS wants and packs it into Resources/AppIcon.icns.
//   swift scripts/make-icon.swift
// The drawing matches design/icon/tunnelglass-icon.svg: change both together.
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Tunnelglass-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255, CGFloat(hex & 0xff) / 255, 1])!
}
let tileGradient = CGGradient(colorsSpace: space, colors: [color(0xfa9e33), color(0xf26b21)] as CFArray, locations: [0, 1])!

/// Draws the icon into a 1024 box with y pointing down.
func draw(in context: CGContext) {
    // Paints the tile's gradient through whatever is clipped: the tile, the border, the hole.
    func paintTile(clippedTo path: CGPath) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(tileGradient, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
        context.restoreGState()
    }

    paintTile(clippedTo: CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 184, cornerHeight: 184, transform: nil))

    // The cloud's other puffs: a rounded base and one bump on the left.
    context.setFillColor(color(0xffffff))
    context.addPath(CGPath(roundedRect: CGRect(x: 198, y: 494, width: 628, height: 210), cornerWidth: 105, cornerHeight: 105, transform: nil))
    context.fillPath()
    context.fillEllipse(in: CGRect(x: 387 - 119, y: 494 - 119, width: 238, height: 238))

    // The tunnel: an arch 300 wide centred on x = 562, standing on the base at y = 704.
    let sides = CGMutablePath()
    sides.move(to: CGPoint(x: 412, y: 704))
    sides.addLine(to: CGPoint(x: 412, y: 473))
    sides.addRelativeArc(center: CGPoint(x: 562, y: 473), radius: 150, startAngle: .pi, delta: .pi)
    sides.addLine(to: CGPoint(x: 712, y: 704))

    // The border: a 24-wide gap in the tile colour around the tunnel's sides and top.
    paintTile(clippedTo: sides.copy(strokingWithWidth: 48, lineCap: .butt, lineJoin: .miter, miterLimit: 10))

    let tunnel = CGMutablePath()
    tunnel.addPath(sides)
    tunnel.closeSubpath()
    context.addPath(tunnel)
    context.fillPath()

    // The dot: a hole through the tunnel, showing the tile.
    paintTile(clippedTo: CGPath(ellipseIn: CGRect(x: 562 - 70, y: 512 - 70, width: 140, height: 140), transform: nil))
}

func png(pixels: Int) throws -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)
    draw(in: context)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try png(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let output = root.appendingPathComponent("Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", output.path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output.path)")
