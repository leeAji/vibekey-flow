import AppKit
import Foundation
import ApplicationServices

final class EventDispatcher {
    private let source = CGEventSource(stateID: .privateState)
    private var activeModifiers: Set<ModifierKey> = []

    func perform(_ output: GestureOutput) {
        switch output {
        case .holdDown(_, let action):
            if case .holdModifier(let m) = action.kind {
                if activeModifiers.insert(m).inserted {
                    postModifier(m, down: true)
                }
            }
        case .holdUp(_, let action):
            if case .holdModifier(let m) = action.kind {
                if activeModifiers.remove(m) != nil {
                    postModifier(m, down: false)
                }
            }
        case .trigger(_, let action):
            switch action.kind {
            case .none:
                break
            case .holdModifier(let m):
                postModifier(m, down: true)
                postModifier(m, down: false)
            case .shortcut(let s):
                postShortcut(s)
            case .repeatShortcut(let s, _):
                postShortcut(s)
            case .scroll(let pixels):
                postScroll(pixels: pixels)
            case .scrollToBottom:
                postScrollToBottom()
            case .toggleApps(let primary, let secondary):
                toggleApps(primary: primary, secondary: secondary)
            case .cycleApps(let apps):
                cycleApps(apps: apps)
            case .invokeMenu(let path):
                invokeFrontmostMenu(path: path)
            }
        }
    }

    private func invokeFrontmostMenu(path: [String]) {
        guard !path.isEmpty,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let appElem = AXUIElementCreateApplication(pid)
        var menuBarObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXMenuBarAttribute as CFString, &menuBarObj) == .success,
              let menuBarObj else { return }
        var container: AXUIElement = menuBarObj as! AXUIElement

        for (index, segment) in path.enumerated() {
            var childrenObj: CFTypeRef?
            guard AXUIElementCopyAttributeValue(container, kAXChildrenAttribute as CFString, &childrenObj) == .success,
                  let children = childrenObj as? [AXUIElement] else { return }
            let targetNorm = normalizeMenuTitle(segment)
            guard let matched = children.first(where: { elem in
                var titleObj: CFTypeRef?
                guard AXUIElementCopyAttributeValue(elem, kAXTitleAttribute as CFString, &titleObj) == .success,
                      let title = titleObj as? String else { return false }
                return normalizeMenuTitle(title) == targetNorm
            }) else { return }

            if index == path.count - 1 {
                AXUIElementPerformAction(matched, kAXPressAction as CFString)
                return
            }

            // Descend into submenu (AXMenu child)
            var subChildrenObj: CFTypeRef?
            guard AXUIElementCopyAttributeValue(matched, kAXChildrenAttribute as CFString, &subChildrenObj) == .success,
                  let subChildren = subChildrenObj as? [AXUIElement],
                  let submenu = subChildren.first else { return }
            container = submenu
        }
    }

    private func normalizeMenuTitle(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "...", with: "…")
    }

    private func toggleApps(primary: String, secondary: String) {
        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
        let targetID = (current == primary.lowercased()) ? secondary : primary
        activateApp(bundleIdentifier: targetID)
    }

    private func cycleApps(apps: [String]) {
        guard !apps.isEmpty else { return }
        let current = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
        let lowerList = apps.map { $0.lowercased() }
        let nextIndex: Int
        if let idx = lowerList.firstIndex(of: current) {
            nextIndex = (idx + 1) % apps.count
        } else {
            nextIndex = 0
        }
        activateApp(bundleIdentifier: apps[nextIndex])
    }

    private func activateApp(bundleIdentifier: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
            return
        }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            app.unhide()
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func releaseAllModifiers() {
        for m in activeModifiers {
            postModifier(m, down: false)
        }
        activeModifiers.removeAll()
    }

    private func postModifier(_ m: ModifierKey, down: Bool) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: m.virtualKeyCode, keyDown: down) else { return }
        event.type = .flagsChanged
        event.flags = down ? cgFlag(for: m) : []
        event.post(tap: .cghidEventTap)
    }

    private func postShortcut(_ shortcut: KeyShortcut) {
        let flags = cgFlags(for: shortcut.modifiers)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func postScroll(pixels: Int32) {
        ensureCursorInsideFrontmostWindow()
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 1,
            wheel1: pixels,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func postScrollToBottom() {
        ensureCursorInsideFrontmostWindow()
        for i in 0..<5 {
            let delay = Double(i) * 0.012
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self,
                      let event = CGEvent(
                          scrollWheelEvent2Source: self.source,
                          units: .pixel,
                          wheelCount: 1,
                          wheel1: -12000,
                          wheel2: 0,
                          wheel3: 0
                      ) else { return }
                event.post(tap: .cghidEventTap)
            }
        }
    }

    private func ensureCursorInsideFrontmostWindow() {
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let curLoc = CGEvent(source: nil)?.location else { return }
        guard let winList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return
        }
        var bestBounds: CGRect?
        var bestArea: CGFloat = 0
        for info in winList {
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid == frontPID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict),
                  rect.width >= 200, rect.height >= 160 else { continue }
            let area = rect.width * rect.height
            if area > bestArea {
                bestArea = area
                bestBounds = rect
            }
        }
        guard let bounds = bestBounds, !bounds.contains(curLoc) else { return }
        // Place cursor in the main content area (65% X, 45% Y) so chat/content views scroll reliably
        let target = CGPoint(x: bounds.minX + bounds.width * 0.65, y: bounds.minY + bounds.height * 0.45)
        CGWarpMouseCursorPosition(target)
    }

    private func cgFlag(for modifier: ModifierKey) -> CGEventFlags {
        switch modifier {
        case .fn: return .maskSecondaryFn
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .shift: return .maskShift
        case .command: return .maskCommand
        }
    }

    private func cgFlags(for mods: KeyModifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if mods.contains(.control) { flags.insert(.maskControl) }
        if mods.contains(.option)  { flags.insert(.maskAlternate) }
        if mods.contains(.shift)   { flags.insert(.maskShift) }
        if mods.contains(.command) { flags.insert(.maskCommand) }
        return flags
    }
}
