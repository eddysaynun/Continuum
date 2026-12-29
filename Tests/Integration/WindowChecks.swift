import AppKit
import SwiftUI

extension IntegrationChecks {
    @MainActor static func checkReadingContrast() {
        func luminance(_ color: NSColor) -> CGFloat {
            let rgb = color.usingColorSpace(.sRGB)!
            func linear(_ value: CGFloat) -> CGFloat {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) +
                0.0722 * linear(rgb.blueComponent)
        }
        for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                     .accessibilityHighContrastDarkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let surface = luminance(.windowBackgroundColor)
                let ratios = [Ink.detail, Ink.temperature, Ink.fan, Ink.battery, Ink.caution, Ink.danger].map {
                    let ink = luminance(NSColor($0))
                    return (max(ink, surface) + 0.05) / (min(ink, surface) + 0.05)
                }
                precondition(ratios.allSatisfy { $0 >= 4.5 }, "Reading contrast in \(name.rawValue): \(ratios)")
                print("Contrast", name.rawValue, ratios.map { String(format: "%.2f", $0) })
            }
        }
    }

    /// The toolbar belongs to the actual titled AppKit window, not NSHostingView's content bitmap.
    @MainActor static func checkDetailToolbar(model: AppModel, to directory: URL, dark: Bool = false) throws {
        let selection = DetailSelection()
        let window = AppDelegate.makeWindow(model: model, selection: selection)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { window.close() }
        guard let frame = window.contentView?.superview else { preconditionFailure("Missing window frame") }
        for (suffix, page, size) in [("", DetailPage.overview, DetailWindow.initialSize),
                                     ("-small", .overview, DetailWindow.minimumSize),
                                     ("-trends", .trends, DetailWindow.minimumSize)] {
            selection.page = page
            // Validate the initial window without repairing its size in the test.
            if size != DetailWindow.initialSize { window.setContentSize(size) }
            frame.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            frame.layoutSubtreeIfNeeded()
            guard let toolbar = window.toolbar, toolbar.isVisible,
                  let picker = toolbar.items.compactMap({ $0.view }).compactMap({ firstSubview(NSSegmentedControl.self, in: $0) }).first else {
                preconditionFailure("Missing native navigation")
            }
            // WindowServer composites the selected glass segment outside the bitmap.
            // Check the control itself, including the labels and actual selection.
            precondition(picker.segmentCount == DetailPage.allCases.count)
            for (index, section) in DetailPage.allCases.enumerated() {
                precondition(picker.label(forSegment: index) == localized(section.rawValue))
            }
            precondition(picker.selectedSegment == DetailPage.allCases.firstIndex(of: page))
            precondition(picker.bounds.height >= 20 && picker.window === window)
            if size == DetailWindow.initialSize {
                precondition(window.contentView?.bounds.size == size, "Incorrect initial window size: \(window.frame)")
                precondition(window.contentLayoutRect.height >= 344)
            }
            let name = (dark ? "window-dark" : "window") + suffix
            guard let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds),
                  !window.isVisible else { preconditionFailure("Expected an off-screen window") }
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name + ".png"))
            print("Rendered \(name) with toolbar, content \(window.contentLayoutRect.size)")
            if page == .trends {
                picker.selectedSegment = 2
                precondition(picker.sendAction(picker.action, to: picker.target))
                precondition(selection.page == .events)
            }
        }
    }

    /// Exercise a real AppKit responder chain without activating the app or receiving physical clicks.
    @MainActor static func checkDetailInteractions(model: AppModel) {
        let selection = DetailSelection()
        let window = AppDelegate.makeWindow(model: model, selection: selection)
        defer { window.close() }
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.isExcludedFromWindowsMenu = true
        window.setContentSize(DetailWindow.minimumSize)
        window.orderBack(nil)
        guard let frame = window.contentView?.superview else { preconditionFailure("Missing window frame") }

        func settle() {
            frame.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        }
        func click(_ point: NSPoint) {
            precondition(window.contentLayoutRect.contains(point))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                                              clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
                precondition(event.window === window && window.alphaValue == 0 && window.ignoresMouseEvents)
                window.sendEvent(event)
            }
            settle()
        }
        settle()
        // Test the hit region below the toolbar at both scroll edges and in the middle.
        func scrollToEnd() -> NSPoint {
            guard let content = window.contentView,
                  let scroll = firstSubview(NSScrollView.self, in: content), let document = scroll.documentView else {
                preconditionFailure("Missing scroll view")
            }
            let top = scroll.documentVisibleRect.minY
            let bottom = document.bounds.maxY - scroll.documentVisibleRect.height
            precondition(top < bottom)
            var point = NSPoint.zero
            for y in [top, (top + bottom) / 2, bottom] {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                settle()
                point = document.convert(NSPoint(x: document.bounds.width * 5 / 6,
                                                 y: scroll.documentVisibleRect.maxY - 43), to: nil)
                precondition(window.contentLayoutRect.contains(point))
                precondition(frame.hitTest(point)?.isDescendant(of: scroll) == true)
            }
            precondition(abs(scroll.documentVisibleRect.maxY - document.bounds.maxY) < 1)
            return point
        }
        click(scrollToEnd())
        precondition(selection.page == .trends && selection.metric == .battery)

        // Compare only the changing readout, not the compositor's toolbar or focus effects.
        func readout() -> Data {
            let rect = NSRect(x: 16, y: window.contentLayoutRect.maxY - 108, width: 110, height: 56)
            let bitmap = frame.bitmapImageRepForCachingDisplay(in: rect)!
            frame.cacheDisplay(in: rect, to: bitmap)
            return bitmap.representation(using: .png, properties: [:])!
        }
        func press(_ code: UInt16, _ key: String) -> Data {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, characters: key,
                                             charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
                window.sendEvent(event)
            }
            settle()
            return readout()
        }
        let live = readout()
        click(NSPoint(x: window.contentLayoutRect.midX, y: window.contentLayoutRect.height / 3))
        let pinned = readout()
        precondition(pinned != live, "Chart did not pin a reading")
        precondition(press(123, "\u{F702}") != pinned, "Left arrow did not move the cursor")
        precondition(press(124, "\u{F703}") == pinned, "Right arrow did not return to the reading")
        precondition(press(53, "\u{1B}") == live, "Escape did not restore live data")
        selection.page = .events
        settle()
        _ = scrollToEnd()
        print("Checked overview and history scrolling, metric navigation, chart selection, arrow keys and Escape")
    }

    @MainActor private static func firstSubview<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let match = view as? V { return match }
        for child in view.subviews {
            if let match = firstSubview(type, in: child) { return match }
        }
        return nil
    }
}
