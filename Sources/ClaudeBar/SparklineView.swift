import AppKit

/// A tiny bar chart sized to fit inside the Touch Bar (~30pt tall).
final class SparklineView: NSView {
    var values: [Int] = [] { didSet { needsDisplay = true } }

    private let barColor = NSColor(calibratedRed: 0.85, green: 0.52, blue: 0.32, alpha: 1)

    override var allowsVibrancy: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty else { return }
        let maxV = CGFloat(max(values.max() ?? 1, 1))
        let n = values.count
        let gap: CGFloat = 2
        let bw = max(2, (bounds.width - gap * CGFloat(n - 1)) / CGFloat(n))

        barColor.setFill()
        for (i, v) in values.enumerated() {
            let h = max(2, (bounds.height - 2) * CGFloat(v) / maxV)
            let x = CGFloat(i) * (bw + gap)
            let rect = NSRect(x: x, y: 0, width: bw, height: h)
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}
