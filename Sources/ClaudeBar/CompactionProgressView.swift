import AppKit

/// Shows a "Compacting conversation…" progress bar across the Touch Bar while
/// Claude Code compacts the session. Compaction emits no progress events, so
/// the fill eases toward 100% over the expected window (and the app snaps it
/// shut when compaction is done or on a timeout).
final class CompactionProgressView: NSView {
    private let label = NSTextField(labelWithString: "Compacting conversation…")
    private let bar = FillBar()
    private let percent = NSTextField(labelWithString: "0%")
    private var timer: Timer?
    private var elapsed: TimeInterval = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = NSColor(calibratedRed: 0.55, green: 0.6, blue: 1.0, alpha: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        percent.textColor = .secondaryLabelColor
        percent.alignment = .right
        percent.translatesAutoresizingMaskIntoConstraints = false
        addSubview(percent)

        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),

            percent.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            percent.centerYAnchor.constraint(equalTo: centerYAnchor),
            percent.widthAnchor.constraint(equalToConstant: 40),

            bar.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: percent.leadingAnchor, constant: -10),
            bar.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 9),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func begin() {
        timer?.invalidate()
        elapsed = 0
        update(progress: 0)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.elapsed += 1.0 / 30.0
            // Ease-out toward 100%: ~76% by 20s, ~94% by 40s. Caps at 99%
            // until the app confirms completion (then it snaps to 100%).
            let p = min(0.99, 1 - exp(-self.elapsed / 14.0))
            self.update(progress: p)
        }
    }

    /// Snap to 100% and stop animating (compaction finished / dismissed).
    func finish() {
        timer?.invalidate()
        timer = nil
        update(progress: 1)
    }

    func end() {
        timer?.invalidate()
        timer = nil
    }

    private func update(progress: CGFloat) {
        bar.progress = progress
        bar.needsDisplay = true
        percent.stringValue = "\(Int((progress * 100).rounded()))%"
    }
}

/// A rounded track with a gradient fill from the left up to `progress` (0…1).
private final class FillBar: NSView {
    var progress: CGFloat = 0

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.white.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let w = max(bounds.height, bounds.width * max(0, min(1, progress)))
        let fill = NSRect(x: 0, y: 0, width: w, height: bounds.height)
        let clip = NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius)
        clip.addClip()

        let gradient = NSGradient(colors: [
            NSColor(calibratedRed: 0.40, green: 0.47, blue: 1.0, alpha: 1),
            NSColor(calibratedRed: 0.58, green: 0.40, blue: 1.0, alpha: 1),
        ])
        gradient?.draw(in: fill, angle: 0)
    }
}
