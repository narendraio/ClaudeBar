import AppKit

/// A pill-shaped progress bar showing how full a context window is.
/// Green < 50%, yellow < 80%, red ≥ 80%.
final class ContextBarView: NSView {
    var fraction: CGFloat = 0 { didSet { needsDisplay = true } }

    override var allowsVibrancy: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor(white: 1, alpha: 0.18).setFill()
        track.fill()

        let f = max(0, min(1, fraction))
        guard f > 0 else { return }
        let w = max(bounds.height, bounds.width * f)
        let fillRect = NSRect(x: 0, y: 0, width: w, height: bounds.height)
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius)
        color(for: f).setFill()
        fill.fill()
    }

    private func color(for f: CGFloat) -> NSColor {
        if f >= 0.8 { return .systemRed }
        if f >= 0.5 { return .systemYellow }
        return .systemGreen
    }
}
