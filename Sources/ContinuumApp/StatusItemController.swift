import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var statusUpdates: AnyCancellable?
    private var wakeEvents: AnyCancellable?
    private var detailsWindow: NSWindow?
    private let selection = DetailSelection()
    private static let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private var clickMonitors: [Any] = []
    private var isOpeningPopover = false
    private var settingsVisible = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if LoginItemManager.isLoginLaunch,
           let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
               $0.processIdentifier != getpid() && $0.bundleURL == Bundle.main.bundleURL && !$0.isTerminated
           }) {
            NSApp.terminate(nil)
            return
        }
        configureStatusItem()
        wakeEvents = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { _ in AppModel.shared.refreshAfterWake() }
        if LoginItemManager.isLoginLaunch {
            NSApp.setActivationPolicy(.accessory)
        } else {
            showDetails()
        }
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            do {
                try AppModel.shared.updates.start()
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !isOpeningPopover, !popover.isShown else { return false }
        showDetails()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === detailsWindow else { return }
        AppModel.shared.setVisible(.details, false)
        if !settingsVisible { NSApp.setActivationPolicy(.accessory) }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        AppModel.shared.setVisible(.details, false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        AppModel.shared.setVisible(.details, true)
    }

    func popoverWillShow(_ notification: Notification) {
        AppModel.shared.setVisible(.popover, true)
        guard clickMonitors.isEmpty else { return }
        // A status item can open while a different app still owns activation.
        // A local monitor sees only Continuum clicks, a global one only other apps.
        monitorLocalClicks(for: popover, anchor: statusItem?.button?.window)
        let global = NSEvent.addGlobalMonitorForEvents(matching: Self.mouseDown) { [weak popover] _ in
            popover?.performClose(nil)
        }
        if let global { clickMonitors.append(global) }
    }

    func monitorLocalClicks(for popover: NSPopover, anchor: NSWindow?) {
        let local = NSEvent.addLocalMonitorForEvents(matching: Self.mouseDown) { [weak popover, weak anchor] event in
            if let panel = popover?.contentViewController?.view.window,
               Self.isOutside(event, panel: panel, anchor: anchor) {
                popover?.performClose(nil)
            }
            return event
        }
        if let local { clickMonitors.append(local) }
    }

    static func isOutside(_ event: NSEvent, panel: NSWindow, anchor: NSWindow?) -> Bool {
        guard let target = event.window else {
            let point = event.locationInWindow
            return !panel.frame.contains(point) && anchor?.frame.contains(point) != true
        }
        // Let the status button handle its own mouse-up. Closing it on mouse-down
        // would toggle it open again. Keep pickers and confirmation sheets usable.
        if target === anchor || target.level == .popUpMenu { return false }
        var window: NSWindow? = target
        while let current = window {
            if current === panel { return false }
            window = current.sheetParent ?? current.parent
        }
        return true
    }

    func applicationDidResignActive(_ notification: Notification) {
        if popover.isShown { popover.performClose(nil) }
    }

    func popoverWillClose(_ notification: Notification) {
        for monitor in clickMonitors { NSEvent.removeMonitor(monitor) }
        clickMonitors.removeAll()
    }

    func popoverDidClose(_ notification: Notification) {
        AppModel.shared.setVisible(.popover, false)
    }

    func setSettingsVisible(_ visible: Bool) {
        settingsVisible = visible
        AppModel.shared.setVisible(.settings, visible)
        if visible {
            NSApp.setActivationPolicy(.regular)
        } else if detailsWindow?.isVisible != true && detailsWindow?.isMiniaturized != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Continuum"
        item.isVisible = true
        guard let button = item.button else { return }
        statusItem = item
        statusUpdates = AppModel.shared.$snapshot.combineLatest(AppModel.shared.$menuDisplay)
            .map { MenuBarStatus(snapshot: $0, display: $1) }
            .removeDuplicates()
            .sink { [weak self] status in self?.updateStatus(status) }
        button.target = self
        button.action = #selector(togglePopover)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let content = MenuPopover(model: .shared) { [weak self] metric in self?.showDetails(trend: metric) }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                guard size.height > 0, self?.popover.contentSize != size else { return }
                self?.popover.contentSize = size
            }
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = false
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
    }

    private func updateStatus(_ status: MenuBarStatus) {
        guard let item = statusItem, let button = item.button else { return }
        let image = NSImage(systemSymbolName: status.symbol, accessibilityDescription: "Continuum")
        button.image = image?.withSymbolConfiguration(.init(pointSize: 19, weight: .semibold))
        button.image?.isTemplate = true
        button.imageScaling = .scaleProportionallyDown
        button.imagePosition = status.title.isEmpty ? .imageOnly : .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.title = status.title
        button.toolTip = status.toolTip
        button.setAccessibilityLabel(status.toolTip)
        item.length = status.title.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            popover.performClose(nil)
            AppModel.shared.setVisible(.quickMenu, true)
            defer { AppModel.shared.setVisible(.quickMenu, false) }
            let menu = quickSessionMenu(model: .shared) { [weak self] in self?.showDetails() }
            let anchor = NSPoint(x: button.bounds.minX, y: button.isFlipped ? button.bounds.maxY : button.bounds.minY)
            menu.popUp(positioning: nil, at: anchor, in: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            isOpeningPopover = true
            let appearance = NSApplication.shared.effectiveAppearance
            popover.appearance = appearance
            popover.contentViewController?.view.appearance = appearance
            NSApplication.shared.activate(ignoringOtherApps: true)
            if let view = popover.contentViewController?.view {
                popover.contentSize = view.fittingSize
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            isOpeningPopover = false
        }
    }

    func openPage(_ page: DetailPage) {
        if detailsWindow?.attachedSheet == nil { selection.page = page }
        showDetails()
    }

    func openDiagnostics() {
        showDetails()
        if detailsWindow?.attachedSheet == nil { selection.showDiagnostics = true }
    }

    static func makeWindow(model: AppModel, selection: DetailSelection) -> NSWindow {
        let controller = NSHostingController(rootView: DetailWindow(model: model, selection: selection))
        controller.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: DetailWindow.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = localized(selection.page.rawValue)
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.contentViewController = controller
        window.contentMinSize = DetailWindow.minimumSize
        // Installing a hosting controller can replace the content rect with its initial fitting size.
        window.setContentSize(DetailWindow.initialSize)
        window.isReleasedWhenClosed = false
        return window
    }

    private func showDetails(trend: HardwareMetric? = nil) {
        AppModel.shared.setVisible(.details, true)
        popover.performClose(nil)
        if let trend, detailsWindow?.attachedSheet == nil { selection.showTrend(trend) }
        if detailsWindow == nil {
            let window = Self.makeWindow(model: .shared, selection: selection)
            window.delegate = self
            window.center()
            detailsWindow = window
        }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if detailsWindow?.isMiniaturized == true { detailsWindow?.deminiaturize(nil) }
        detailsWindow?.makeKeyAndOrderFront(nil)
    }
}
