import AppKit

/// A small floating HUD that shows the chord-in-progress text (e.g. "⌘K …").
/// Positioned at the bottom-center of the key window.
final class ChordIndicatorPanel: NSPanel {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 36),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
        level = .floating
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true

        let visual = NSVisualEffectView(frame: .zero)
        visual.material = .hudWindow
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 8
        visual.layer?.masksToBounds = true
        visual.translatesAutoresizingMaskIntoConstraints = false

        label.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView(frame: .zero)
        content.addSubview(visual)
        content.addSubview(label)

        NSLayoutConstraint.activate([
            visual.topAnchor.constraint(equalTo: content.topAnchor),
            visual.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            visual.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            visual.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            label.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
        ])

        contentView = content
    }

    /// Show the indicator with the given chord text, centered at the bottom of the reference window.
    func show(text: String, relativeTo window: NSWindow?) {
        label.stringValue = text

        // Size to fit text.
        label.sizeToFit()
        let width = max(label.fittingSize.width + 32, 80)
        let height: CGFloat = 36
        setContentSize(NSSize(width: width, height: height))

        if let parentFrame = window?.frame {
            let x = parentFrame.midX - width / 2
            let y = parentFrame.origin.y + 60
            setFrameOrigin(NSPoint(x: x, y: y))
        }

        orderFront(nil)
    }

    func dismiss() {
        orderOut(nil)
    }
}
