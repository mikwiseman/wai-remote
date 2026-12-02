import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)
/// Shared brand palette matching the app icon and iOS companion: deep forest and soft mint.
enum Brand {
    static let forest = Color(red: 0.133, green: 0.208, blue: 0.180)
    static let forestDeep = Color(red: 0.082, green: 0.141, blue: 0.122)
    static let mint = Color(red: 0.875, green: 0.949, blue: 0.784)
    static let emerald = Color(red: 0.118, green: 0.396, blue: 0.294)

    /// Mint reads effortlessly on dark surfaces; on light ones the same hue deepens for crisp contrast.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.875, green: 0.949, blue: 0.784, alpha: 1)
            : NSColor(red: 0.118, green: 0.396, blue: 0.294, alpha: 1)
    })

    /// High-contrast foreground on top of `Brand.accent` fills.
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.082, green: 0.141, blue: 0.122, alpha: 1)
            : .white
    })

    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.055, green: 0.075, blue: 0.067, alpha: 1)
            : NSColor(red: 0.965, green: 0.974, blue: 0.957, alpha: 1)
    })

    static let cardFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.105, green: 0.145, blue: 0.129, alpha: 0.80)
            : NSColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.86)
    })

    static let cardBorder = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.875, green: 0.949, blue: 0.784, alpha: 0.13)
            : NSColor(red: 0.133, green: 0.208, blue: 0.180, alpha: 0.09)
    })

    static func color(hex: String) -> Color {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(cleaned, radix: 16) ?? 0xE05A47
        return Color(
            red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255
        )
    }
}

/// The app icon's signature reach-arrow, drawn diagonal-first so `.trim` reads as reaching into another Mac.
struct BrandArrow: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: p(0, 1))
        path.addLine(to: p(1, 0))
        path.move(to: p(0.08, 0))
        path.addLine(to: p(1, 0))
        path.addLine(to: p(1, 0.92))
        return path
    }
}

/// Groups sibling Liquid Glass controls on macOS 26 so their refractions blend cleanly.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Crisp primary brand button for content cards and forms — guaranteed contrast in both Light and Dark mode.
struct BrandPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let fill = scheme == .dark ? Brand.mint : Brand.emerald
        let fg = scheme == .dark ? Brand.forestDeep : Color.white
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(fg.opacity(isEnabled ? 1 : 0.72))
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(
                fill.opacity(isEnabled ? (configuration.isPressed ? 0.84 : (hovering ? 0.92 : 1)) : 0.34),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .shadow(color: fill.opacity(isEnabled ? (scheme == .dark ? 0.16 : 0.22) : 0), radius: 8, y: 3)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? .none : .spring(duration: 0.2, bounce: 0.25), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

/// Restrained secondary/destructive button for content cards — crisp hairline and tactile press feedback.
struct BrandSecondaryButtonStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color = destructive
            ? (scheme == .dark ? Color(red: 1.0, green: 0.48, blue: 0.44) : Color(red: 0.78, green: 0.18, blue: 0.16))
            : .primary
        let bg: Color = destructive
            ? Color.red.opacity(hovering ? 0.16 : 0.10)
            : (scheme == .dark ? Color.white.opacity(hovering ? 0.13 : 0.08) : Color.black.opacity(hovering ? 0.09 : 0.05))
        let border: Color = destructive
            ? Color.red.opacity(scheme == .dark ? 0.30 : 0.22)
            : Brand.cardBorder
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(fg.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .background(bg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(border, lineWidth: 0.75)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? .none : .spring(duration: 0.2, bounce: 0.25), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}
#endif

extension View {
    func remoteGlass(cornerRadius: CGFloat = 24) -> some View {
        modifier(RemoteGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), interactive: false, darkTint: false))
    }

    func remoteGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, darkTint: Bool = false) -> some View {
        modifier(RemoteGlass(shape: shape, interactive: interactive, darkTint: darkTint))
    }

    @ViewBuilder func remotePrimaryButton() -> some View {
        if #available(macOS 26, iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    #if os(macOS)
    func remoteAccentButton() -> some View {
        buttonStyle(BrandPrimaryButtonStyle())
    }

    func remoteSecondaryButton(destructive: Bool = false) -> some View {
        buttonStyle(BrandSecondaryButtonStyle(destructive: destructive))
    }

    func remoteCard(cornerRadius: CGFloat = 20, highlighted: Bool = false) -> some View {
        modifier(RemoteCard(cornerRadius: cornerRadius, highlighted: highlighted))
    }
    #endif
}

private struct RemoteGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let darkTint: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if os(macOS)
        let baseFill: Color = darkTint
            ? Brand.forestDeep.opacity(reduceTransparency ? 0.96 : 0.82)
            : (scheme == .dark
                ? Color(red: 0.115, green: 0.155, blue: 0.138).opacity(reduceTransparency ? 0.96 : 0.78)
                : Color.white.opacity(reduceTransparency ? 0.96 : 0.78))
        let rim: Color = darkTint
            ? Brand.mint.opacity(0.18)
            : Brand.cardBorder
        let plated = content
            .background(baseFill, in: shape)
            .overlay { shape.strokeBorder(rim, lineWidth: 0.75) }
        if reduceTransparency {
            plated.shadow(color: Color.black.opacity(darkTint ? 0.38 : (scheme == .dark ? 0.28 : 0.07)), radius: darkTint ? 18 : 12, y: 5)
        } else if #available(macOS 26, *) {
            plated.glassEffect(interactive ? Glass.regular.interactive() : .regular, in: shape)
        } else {
            plated
                .background(darkTint ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial), in: shape)
                .shadow(color: Color.black.opacity(darkTint ? 0.38 : (scheme == .dark ? 0.28 : 0.07)), radius: darkTint ? 18 : 12, y: 5)
        }
        #else
        if reduceTransparency {
            content.background(.background, in: shape)
        } else if #available(iOS 26, *) {
            let base = darkTint ? Glass.regular.tint(.black.opacity(0.45)) : Glass.regular
            content.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            content.background(darkTint ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial), in: shape)
        }
        #endif
    }
}

#if os(macOS)
private struct RemoteCard: ViewModifier {
    let cornerRadius: CGFloat
    let highlighted: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let border = highlighted
            ? (scheme == .dark ? Brand.mint.opacity(0.45) : Brand.emerald.opacity(0.45))
            : Brand.cardBorder
        content
            .background(Brand.cardFill, in: shape)
            .overlay {
                shape.strokeBorder(border, lineWidth: highlighted ? 1.2 : 0.75)
            }
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.28 : 0.05), radius: scheme == .dark ? 14 : 10, y: 4)
    }
}

/// Quiet ambient backdrop: warm alabaster with mint glow in light mode, obsidian forest in dark mode.
struct RemoteBackdrop: View {
    var forceDark = false
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { forceDark || scheme == .dark }

    var body: some View {
        ZStack {
            if forceDark {
                Color(red: 0.045, green: 0.065, blue: 0.058)
            } else {
                Brand.canvas
            }
            RadialGradient(
                colors: [Brand.mint.opacity(dark ? 0.14 : 0.42), .clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 520
            )
            if dark {
                LinearGradient(
                    colors: [Brand.forest.opacity(0.50), .clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
        }
        .ignoresSafeArea()
    }
}
#else
struct RemoteBackdrop: View {
    var body: some View {
        Rectangle().fill(.background)
            .overlay(alignment: .topTrailing) {
                LinearGradient(colors: [.accentColor.opacity(0.09), .clear], startPoint: .topTrailing, endPoint: .bottomLeading)
            }.ignoresSafeArea()
    }
}
#endif
