import AppKit

private final class ClickWindow: NSWindow {
    var lastEvent: NSEvent?
    override func sendEvent(_ event: NSEvent) { lastEvent = event }
}

private final class ClickPopover: NSPopover {
    var closeRequests = 0
    override func performClose(_ sender: Any?) { closeRequests += 1 }
}

extension IntegrationChecks {
    // Use real but unordered AppKit windows. No clicks are sent to the desktop.
    @MainActor static func checkPopoverDismissal() {
        func window(_ frame: NSRect) -> ClickWindow {
            let result = ClickWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            result.isReleasedWhenClosed = false
            return result
        }
        let anchor = window(NSRect(x: 260, y: 512, width: 32, height: 24))
        let panel = window(NSRect(x: 80, y: 152, width: 400, height: 360))
        let other = window(panel.frame)
        let child = window(NSRect(x: 500, y: 200, width: 160, height: 140))
        let picker = window(child.frame)
        picker.level = .popUpMenu
        child.parent = panel
        let owner = AppDelegate()
        let popover = ClickPopover()
        let content = NSViewController()
        content.view = panel.contentView!
        popover.contentViewController = content
        precondition(content.view.window === panel)
        defer {
            child.parent = nil
            for item in [picker, child, other, panel, anchor] { item.close() }
        }
        for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            func outside(_ target: ClickWindow?, _ point: NSPoint = .zero) -> Bool {
                let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                              windowNumber: target?.windowNumber ?? 0, context: nil,
                                              eventNumber: 1, clickCount: 1, pressure: 1)!
                precondition(event.window === target)
                guard let target else { return AppDelegate.isOutside(event, panel: panel, anchor: anchor) }
                let previous = popover.closeRequests
                NSApp.sendEvent(event)
                precondition(target.lastEvent === event, "An outside click must reach the target window")
                precondition(popover.closeRequests <= previous + 1, "Duplicate click monitor")
                return popover.closeRequests > previous
            }
            owner.monitorLocalClicks(for: popover, anchor: anchor)
            precondition(outside(other), "Clicking a different window should dismiss the popover")
            precondition(!outside(panel) && !outside(child) && !outside(picker))
            precondition(!outside(anchor), "The status button toggles on mouse-up")
            precondition(outside(nil, NSPoint(x: -100, y: 250)))
            precondition(!outside(nil, NSPoint(x: 200, y: 250)))
            precondition(!outside(nil, NSPoint(x: 268, y: 520)))
            owner.popoverWillClose(Notification(name: NSPopover.willCloseNotification, object: popover))
            precondition(!outside(other), "Closing the popover must remove its monitor")
        }
        print("Popover outside clicks, status item, child windows and picker checks passed")
    }
}
