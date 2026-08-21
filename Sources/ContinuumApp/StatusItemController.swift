import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.configureWindowCloseButton()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDetails()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Continuum"
        item.isVisible = true
        guard let button = item.button else { return }
        let symbol = NSImage(systemSymbolName: "infinity.circle.fill", accessibilityDescription: "Continuum")
        button.image = symbol?.withSymbolConfiguration(.init(pointSize: 19, weight: .semibold))
        button.image?.isTemplate = true
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = "Continuum"
        button.target = self
        button.action = #selector(togglePopover)

        let content = MenuPopover(model: .shared) { [weak self] in self?.showDetails() }
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 400, height: 540)
        popover.contentViewController = NSHostingController(rootView: content)
        statusItem = item
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            let appearance = NSApplication.shared.effectiveAppearance
            popover.appearance = appearance
            popover.contentViewController?.view.appearance = appearance
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    private func showDetails() {
        popover.performClose(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    private var mainWindow: NSWindow? {
        NSApplication.shared.windows.first {
            $0.title == "Continuum" && $0 != popover.contentViewController?.view.window
        }
    }

    private func configureWindowCloseButton() {
        guard let button = mainWindow?.standardWindowButton(.closeButton) else { return }
        button.target = self
        button.action = #selector(hideDetails)
    }

    @objc private func hideDetails() {
        mainWindow?.orderOut(nil)
    }
}
