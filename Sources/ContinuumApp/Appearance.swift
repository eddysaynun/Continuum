import AppKit
import SwiftUI

private enum SolidSurfaceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    // A host can ask for a solid surface, but can't override an accessibility preference.
    var useSolidSurfaces: Bool {
        get { self[SolidSurfaceKey.self] || accessibilityReduceTransparency || colorSchemeContrast == .increased }
        set { self[SolidSurfaceKey.self] = newValue }
    }
}

/// App-specific data colors. Native controls, labels, focus and selection use the system appearance.
enum Ink {
    static let detail = adaptive(0x59616C, 0xB9C1CD)
    static let temperature = adaptive(0x0062BC, 0x71BBFF)
    static let fan = adaptive(0x006E79, 0x5AD4DC)
    static let battery = adaptive(0x157341, 0x68D996)
    static let caution = adaptive(0x995000, 0xFFB85E)
    static let danger = adaptive(0xB32330, 0xFF8D8D)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let darkMode = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgb = darkMode ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

struct ControlSection<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 2)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingRow<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 0)
            content
        }
        .frame(minHeight: 28)
    }
}
