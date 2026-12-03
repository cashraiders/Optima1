import CoreText
import SwiftUI
import UIKit

enum LumenColor {
    static let background = Color(red: 11 / 255, green: 16 / 255, blue: 22 / 255)
    static let panel = Color(red: 17 / 255, green: 26 / 255, blue: 36 / 255)
    static let elevated = Color(red: 23 / 255, green: 35 / 255, blue: 46 / 255)
    static let line = Color(red: 35 / 255, green: 53 / 255, blue: 65 / 255)
    static let primary = Color(red: 238 / 255, green: 246 / 255, blue: 250 / 255)
    static let secondary = Color(red: 157 / 255, green: 178 / 255, blue: 193 / 255)
    static let muted = Color(red: 123 / 255, green: 148 / 255, blue: 166 / 255)
    static let cyan = Color(red: 112 / 255, green: 223 / 255, blue: 255 / 255)
    static let blue = Color(red: 118 / 255, green: 159 / 255, blue: 255 / 255)
    static let mint = Color(red: 117 / 255, green: 221 / 255, blue: 188 / 255)
    static let lavender = Color(red: 195 / 255, green: 166 / 255, blue: 248 / 255)
    static let amber = Color(red: 255 / 255, green: 193 / 255, blue: 130 / 255)
    static let rose = Color(red: 255 / 255, green: 149 / 255, blue: 156 / 255)

    static var accentWash: LinearGradient {
        LinearGradient(colors: [cyan, Color(red: 92 / 255, green: 184 / 255, blue: 237 / 255)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func wash(_ color: Color, opacity: Double = 0.11) -> Color {
        color.opacity(opacity)
    }

    static func track(_ index: Int) -> Color {
        let colors = [cyan, lavender, mint, amber, blue, rose]
        return colors[abs(index % colors.count)]
    }

    static func forCategory(_ category: ZenithCategory) -> Color {
        switch category {
        case .station: cyan
        case .satellite: blue
        case .debris: amber
        case .custom: lavender
        @unknown default: muted
        }
    }
}

enum LumenType {
    static func install() {
        for name in ["Roboto-Regular", "Roboto-Medium", "Roboto-Bold", "RobotoMono-Regular", "RobotoMono-Medium"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func registered(_ name: String, size: CGFloat, relativeTo style: Font.TextStyle, fallback: Font) -> Font {
        UIFont(name: name, size: size) == nil ? fallback : .custom(name, size: size, relativeTo: style)
    }

    static func display(_ size: CGFloat = 36) -> Font {
        registered("Roboto-Bold", size: size, relativeTo: .largeTitle, fallback: .system(size: size, weight: .bold, design: .rounded))
    }

    static func heading(_ size: CGFloat = 22) -> Font {
        registered("Roboto-Bold", size: size, relativeTo: .title2, fallback: .system(size: size, weight: .bold))
    }

    static func label(_ size: CGFloat = 15) -> Font {
        registered("Roboto-Medium", size: size, relativeTo: .subheadline, fallback: .system(size: size, weight: .semibold))
    }

    static func body(_ size: CGFloat = 15) -> Font {
        registered("Roboto-Regular", size: size, relativeTo: .body, fallback: .system(size: size))
    }

    static func mono(_ size: CGFloat = 11) -> Font {
        registered("RobotoMono-Regular", size: size, relativeTo: .caption, fallback: .system(size: size, design: .monospaced))
    }

    static func number(_ size: CGFloat = 25) -> Font {
        registered("RobotoMono-Medium", size: size, relativeTo: .title3, fallback: .system(size: size, weight: .medium, design: .monospaced))
    }
}

struct LumenPanel: ViewModifier {
    var radius: CGFloat = 20
    var fill: Color = LumenColor.panel
    var outline: Color = LumenColor.line

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(outline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func lumenPanel(radius: CGFloat = 20, fill: Color = LumenColor.panel, outline: Color = LumenColor.line) -> some View {
        modifier(LumenPanel(radius: radius, fill: fill, outline: outline))
    }

    func lumenPage() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LumenColor.background.ignoresSafeArea())
    }

    func lumenSheet() -> some View {
        presentationDragIndicator(.visible)
            .presentationBackground(LumenColor.background)
    }
}

struct LumenPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.73 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct LumenButton: View {
    let title: String
    var icon: String? = nil
    var primary = true
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(LumenType.label(16))
            }
            .foregroundStyle(primary ? LumenColor.background : LumenColor.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background {
                if primary {
                    RoundedRectangle(cornerRadius: 14).fill(LumenColor.accentWash)
                } else {
                    RoundedRectangle(cornerRadius: 14).fill(LumenColor.elevated)
                }
            }
            .opacity(enabled ? 1 : 0.44)
        }
        .buttonStyle(LumenPress())
    }
}

struct LumenIconButton: View {
    let icon: String
    let title: String
    var color: Color = LumenColor.primary
    var size: CGFloat = 42
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .lumenPanel(radius: size > 40 ? 13 : 11)
        }
        .buttonStyle(LumenPress())
        .accessibilityLabel(title)
    }
}

struct LumenPill: View {
    let title: String
    var color: Color = LumenColor.cyan
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
            }
            Text(title).font(LumenType.mono(10))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(LumenColor.wash(color), in: Capsule())
        .overlay { Capsule().strokeBorder(color.opacity(0.2)) }
    }
}

struct LumenSectionHeading: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(LumenType.heading(21))
                .foregroundStyle(LumenColor.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 5) {
                        Text(actionTitle).font(LumenType.label(13))
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(LumenColor.cyan)
                    .frame(minHeight: 34)
                }
                .buttonStyle(LumenPress())
            }
        }
    }
}

struct LumenPageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(LumenType.display())
                .tracking(-1.25)
                .foregroundStyle(LumenColor.primary)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(LumenType.body())
                .foregroundStyle(LumenColor.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LumenEmpty: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            LumenTileIcon(icon: icon, color: LumenColor.cyan)
            Text(title).font(LumenType.heading(19)).foregroundStyle(LumenColor.primary)
            Text(message)
                .font(LumenType.body(14))
                .foregroundStyle(LumenColor.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                LumenButton(title: actionTitle, primary: false, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(19)
        .lumenPanel()
    }
}

struct LumenTileIcon: View {
    let icon: String
    var color: Color = LumenColor.cyan
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.38, weight: .medium))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(LumenColor.wash(color), in: RoundedRectangle(cornerRadius: size * 0.29))
            .accessibilityHidden(true)
    }
}

struct LumenDivider: View {
    var body: some View {
        Rectangle().fill(LumenColor.line).frame(height: 1).accessibilityHidden(true)
    }
}

struct LumenSheetHeader: View {
    let title: String
    var closeTitle = "Done"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Text(title).font(LumenType.heading()).foregroundStyle(LumenColor.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(closeTitle, action: close)
                .font(LumenType.label())
                .foregroundStyle(LumenColor.cyan)
                .padding(.vertical, 10)
        }
        .padding(.horizontal, 20)
        .padding(.top, 15)
    }

    private func close() { dismiss() }
}
