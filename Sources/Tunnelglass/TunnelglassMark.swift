import AppKit
import SwiftUI

/// The Tunnelglass mark: a cloud whose tall puff, right of centre, is a tunnel.
///
/// The cloud and the tunnel are one ink, kept apart by a gap. The dot in the tunnel is a hole,
/// so whatever is behind the mark shows through. Geometry is on a 1024 box with y pointing down,
/// and matches `design/icon/tunnelglass-menubar.svg`.
enum TunnelglassMark {
    enum State: Sendable {
        /// Every tunnel is connected: the dot is a hole.
        case connected
        /// A tunnel is not connected: the hole is filled red.
        case broken
        /// No tunnels: the tunnel is solid, with no dot.
        case empty
        /// A quick tunnel is starting: the hole is a ring.
        case starting
    }

    /// The part of the 1024 box the shapes cover.
    static let bounds = CGRect(x: 64, y: 256, width: 896, height: 544)

    private static let base: CGFloat = 800
    private static let dotCenter = CGPoint(x: 584, y: 540)
    private static let dotRadius: CGFloat = 100
    private static let ringCoreRadius: CGFloat = 48

    /// The cloud and the tunnel as one path. Fill it with the even-odd rule so the dot is a hole.
    static func path(_ state: State) -> CGPath {
        let path = CGMutablePath()

        // The cloud left of the tunnel: a rounded end, one bump, and the edge of the gap.
        path.move(to: CGPoint(x: 314, y: base))
        path.addLine(to: CGPoint(x: 214, y: base))
        arc(path, center: CGPoint(x: 214, y: 650), radius: 150, to: CGPoint(x: 164, y: 509), increasing: true)
        arc(path, center: CGPoint(x: 334, y: 500), radius: 170, to: CGPoint(x: 353, y: 331), increasing: true)
        arc(path, center: CGPoint(x: 584, y: 470), radius: 270, to: CGPoint(x: 314, y: 470), increasing: false)
        path.closeSubpath()

        // The sliver of cloud right of the tunnel.
        let sliver = (150.0 * 150.0 - 44.0 * 44.0).squareRoot()
        path.move(to: CGPoint(x: 854, y: 650 + sliver))
        arc(path, center: CGPoint(x: 810, y: 650), radius: 150, to: CGPoint(x: 854, y: 650 - sliver), increasing: false)
        path.closeSubpath()

        // The tunnel: an arch 428 wide, standing on the same base.
        path.move(to: CGPoint(x: 370, y: base))
        path.addLine(to: CGPoint(x: 370, y: 470))
        path.addRelativeArc(center: CGPoint(x: 584, y: 470), radius: 214, startAngle: .pi, delta: .pi)
        path.addLine(to: CGPoint(x: 798, y: base))
        path.closeSubpath()

        // The dot, cut out of the tunnel.
        if state != .empty {
            path.addEllipse(in: circle(dotRadius))
        }
        if state == .starting {
            path.addEllipse(in: circle(ringCoreRadius))
        }
        return path
    }

    /// The image for the menu bar item.
    ///
    /// Connected, empty and starting are one ink with a cut-out, so they are template images that
    /// macOS tints. Broken adds a red dot, so it draws its own ink, which follows the menu bar.
    static func menuBarImage(_ state: State) -> NSImage {
        let size = CGSize(width: 22, height: 14)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let box = rect.insetBy(dx: 0.5, dy: 0.5)
            let scale = min(box.width / bounds.width, box.height / bounds.height)
            context.translateBy(x: box.midX - bounds.midX * scale, y: box.midY - bounds.midY * scale)
            context.scaleBy(x: scale, y: scale)

            context.addPath(path(state))
            context.setFillColor(NSColor.labelColor.cgColor)
            context.fillPath(using: .evenOdd)

            if state == .broken {
                context.setFillColor(NSColor.systemRed.cgColor)
                context.fillEllipse(in: circle(dotRadius))
            }
            return true
        }
        image.isTemplate = state != .broken
        return image
    }

    private static func circle(_ radius: CGFloat) -> CGRect {
        CGRect(x: dotCenter.x - radius, y: dotCenter.y - radius, width: radius * 2, height: radius * 2)
    }

    /// Continues the path along a circle from the current point to `end`.
    /// `increasing` follows growing angles, which is clockwise on screen because y points down.
    private static func arc(_ path: CGMutablePath, center: CGPoint, radius: CGFloat, to end: CGPoint, increasing: Bool) {
        let start = path.currentPoint
        let from = atan2(start.y - center.y, start.x - center.x)
        var delta = atan2(end.y - center.y, end.x - center.x) - from
        if increasing, delta < 0 { delta += 2 * .pi }
        if !increasing, delta > 0 { delta -= 2 * .pi }
        path.addRelativeArc(center: center, radius: radius, startAngle: from, delta: delta)
    }
}

/// The mark as a SwiftUI shape, scaled to fit. Fill it with `FillStyle(eoFill: true)`.
struct TunnelglassShape: Shape {
    var state: TunnelglassMark.State = .connected

    func path(in rect: CGRect) -> Path {
        let bounds = TunnelglassMark.bounds
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        var transform = CGAffineTransform(translationX: rect.midX - bounds.midX * scale, y: rect.midY - bounds.midY * scale)
            .scaledBy(x: scale, y: scale)
        guard let scaled = TunnelglassMark.path(state).copy(using: &transform) else { return Path() }
        return Path(scaled)
    }
}
