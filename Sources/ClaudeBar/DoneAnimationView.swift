import AppKit
import Lottie

/// Plays the "Clawd-Laptop" Lottie animation on the LEFT of the Touch Bar with
/// a celebratory message on the RIGHT when a session finishes a turn.
final class DoneAnimationView: NSView {
    var folder = "" {
        didSet { label.stringValue = Self.message(for: folder) }
    }
    let duration: TimeInterval
    private let lottie: LottieAnimationView
    private let label = NSTextField(labelWithString: "")

    /// A small rotating set of celebratory lines.
    private static let messages = [
        "Your amazing app is done 🎉",
        "Your bug is resolved ✨",
        "All wrapped up — nice work! 🚀",
        "Task complete 🎊",
        "Done and dusted ✅",
    ]

    private static func message(for folder: String) -> String {
        let base = messages.randomElement() ?? "All done!"
        let name = folder.split(separator: "/").last.map(String.init) ?? folder
        return name.isEmpty ? base : "\(base)   ·   \(name)"
    }

    override init(frame frameRect: NSRect) {
        let animation = Bundle.main.url(forResource: "done", withExtension: "json")
            .flatMap { LottieAnimation.filepath($0.path) }
        lottie = LottieAnimationView(animation: animation)
        duration = animation?.duration ?? 3.5
        super.init(frame: frameRect)

        lottie.contentMode = .scaleAspectFit
        lottie.loopMode = .playOnce
        lottie.backgroundBehavior = .pauseAndRestore
        lottie.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lottie)

        label.font = .systemFont(ofSize: 16, weight: .semibold)
        label.textColor = .white
        label.alignment = .left
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            // Animation pinned to the left, full height, fixed prominent width.
            lottie.topAnchor.constraint(equalTo: topAnchor),
            lottie.bottomAnchor.constraint(equalTo: bottomAnchor),
            lottie.leadingAnchor.constraint(equalTo: leadingAnchor),
            lottie.widthAnchor.constraint(equalToConstant: 56),

            // Text to the right of the animation, vertically centered.
            label.leadingAnchor.constraint(equalTo: lottie.trailingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func begin() {
        lottie.currentProgress = 0
        lottie.play()
    }
}
