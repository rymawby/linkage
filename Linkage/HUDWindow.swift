import AppKit

final class HUDWindow: NSPanel {
    private static var current: HUDWindow?

    private let label = NSTextField(labelWithString: "")

    static func show(message: String) {
        DispatchQueue.main.async {
            current?.dismissImmediately()
            let panel = HUDWindow(message: message)
            current = panel
            panel.present()
        }
    }

    private init(message: String) {
        let size = HUDWindow.preferredSize(for: message)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 12
        container.layer?.masksToBounds = true
        container.autoresizingMask = [.width, .height]

        label.stringValue = message
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -18),
        ])

        contentView = container
    }

    private func present() {
        guard let screen = NSScreen.main else { return }
        let visibleFrame = screen.visibleFrame
        let windowSize = frame.size
        let originX = visibleFrame.midX - windowSize.width / 2
        let originY = visibleFrame.maxY - windowSize.height - 80
        setFrameOrigin(NSPoint(x: originX, y: originY))

        alphaValue = 0
        orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            self.animator().alphaValue = 1
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.dismiss()
        }
    }

    private func dismiss() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.35
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.dismissImmediately()
        })
    }

    private func dismissImmediately() {
        orderOut(nil)
        if HUDWindow.current === self {
            HUDWindow.current = nil
        }
    }

    private static func preferredSize(for message: String) -> NSSize {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium)
        ]
        let textWidth = (message as NSString).size(withAttributes: attributes).width
        let width = min(max(textWidth + 48, 240), 520)
        return NSSize(width: width, height: 56)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
