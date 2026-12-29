import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var detailsWindow: NSWindow?
    private var isOpeningPopover = false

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
        NSApplication.shared.setActivationPolicy(.accessory)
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
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        statusItem = item
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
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

    private func showDetails() {
        popover.performClose(nil)
        if detailsWindow == nil {
            let controller = NSHostingController(rootView: DetailWindow(model: .shared))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 790, height: 420),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Continuum"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.contentMinSize = NSSize(width: 740, height: 360)
            window.contentViewController = controller
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            detailsWindow = window
        }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        detailsWindow?.makeKeyAndOrderFront(nil)
    }
}
