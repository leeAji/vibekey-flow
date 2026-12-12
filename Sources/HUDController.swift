import AppKit

final class HUDController {
    private var panel: NSPanel?
    private var titleLabel: NSTextField?
    private var subtitleLabel: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    var enabled = true

    func show(title: String, subtitle: String = "", duration: TimeInterval = 1.05) {
        guard enabled, !title.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.presentOnMain(title: title, subtitle: subtitle, duration: duration)
        }
    }

    private func presentOnMain(title: String, subtitle: String, duration: TimeInterval) {
        hideWorkItem?.cancel()
        let p = ensurePanel()
        titleLabel?.stringValue = title
        subtitleLabel?.stringValue = subtitle
        subtitleLabel?.isHidden = subtitle.isEmpty

        let contentSize = computeContentSize(title: title, subtitle: subtitle)
        let screen = activeScreen()
        let visible = screen.visibleFrame
        let x = visible.midX - contentSize.width / 2
        let y = visible.minY + 68
        p.setFrame(NSRect(x: round(x), y: round(y), width: contentSize.width, height: contentSize.height), display: true)
        p.contentView?.frame = NSRect(origin: .zero, size: contentSize)

        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            p.animator().alphaValue = 1
        }

        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                if panel.alphaValue <= 0.02 {
                    panel.orderOut(nil)
                }
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 48),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.hidesOnDeactivate = false

        let effect = NSVisualEffectView(frame: p.contentView!.bounds)
        effect.autoresizingMask = [.width, .height]
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        let t = NSTextField(labelWithString: "")
        t.font = .systemFont(ofSize: 13.5, weight: .semibold)
        t.textColor = .white
        t.alignment = .center

        let s = NSTextField(labelWithString: "")
        s.font = .systemFont(ofSize: 11, weight: .regular)
        s.textColor = NSColor.white.withAlphaComponent(0.72)
        s.alignment = .center

        stack.addArrangedSubview(t)
        stack.addArrangedSubview(s)
        effect.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: effect.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: effect.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: effect.trailingAnchor, constant: -18)
        ])

        p.contentView = effect
        self.panel = p
        self.titleLabel = t
        self.subtitleLabel = s
        return p
    }

    private func computeContentSize(title: String, subtitle: String) -> NSSize {
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13.5, weight: .semibold)]
        let subAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .regular)]
        let tw = (title as NSString).size(withAttributes: titleAttrs).width
        let sw = subtitle.isEmpty ? 0 : (subtitle as NSString).size(withAttributes: subAttrs).width
        let width = min(max(max(tw, sw) + 40, 150), 380)
        let height: CGFloat = subtitle.isEmpty ? 40 : 54
        return NSSize(width: ceil(width), height: height)
    }

    private func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}
