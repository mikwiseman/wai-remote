import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)
/// Shared brand palette matching the app icon and iOS/Web companions: deep forest and soft mint.
enum Brand {
    static let forest = Color(red: 0.133, green: 0.208, blue: 0.180)
    static let forestDeep = Color(red: 0.075, green: 0.130, blue: 0.112)
    static let mint = Color(red: 0.875, green: 0.949, blue: 0.784)
    static let emerald = Color(red: 0.118, green: 0.420, blue: 0.310)

    /// Mint reads effortlessly on dark surfaces; on light ones the same hue deepens for crisp contrast.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.875, green: 0.949, blue: 0.784, alpha: 1)
            : NSColor(red: 0.118, green: 0.420, blue: 0.310, alpha: 1)
    })

    /// High-contrast foreground on top of `Brand.accent` fills.
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.075, green: 0.130, blue: 0.112, alpha: 1)
            : .white
    })

    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.052, green: 0.074, blue: 0.066, alpha: 1)
            : NSColor(red: 0.955, green: 0.968, blue: 0.950, alpha: 1)
    })

    static let solidCard = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.115, green: 0.155, blue: 0.139, alpha: 0.96)
            : NSColor(red: 0.995, green: 0.998, blue: 0.993, alpha: 0.96)
    })

    static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.875, green: 0.949, blue: 0.784, alpha: 0.14)
            : NSColor(red: 0.133, green: 0.208, blue: 0.180, alpha: 0.10)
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

/// Groups sibling Liquid Glass controls on macOS 26+ so their refractions blend and morph cleanly.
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

/// Fallback primary button for macOS 15; macOS 26+ uses native `.glassProminent`.
struct FallbackPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let fill = scheme == .dark ? Brand.mint : Brand.emerald
        let fg = scheme == .dark ? Brand.forestDeep : Color.white
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(fg.opacity(isEnabled ? 1 : 0.65))
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .background(
                fill.opacity(isEnabled ? (configuration.isPressed ? 0.84 : (hovering ? 0.92 : 1)) : 0.34),
                in: Capsule()
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? .none : .spring(duration: 0.2, bounce: 0.25), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

/// Fallback secondary/destructive button for macOS 15; macOS 26+ uses native `.glass`.
struct FallbackSecondaryButtonStyle: ButtonStyle {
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
            : (scheme == .dark ? Color.white.opacity(hovering ? 0.14 : 0.09) : Color.black.opacity(hovering ? 0.09 : 0.05))
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(fg.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(bg, in: Capsule())
            .overlay { Capsule().strokeBorder(destructive ? Color.red.opacity(0.24) : Brand.hairline, lineWidth: 0.75) }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? .none : .spring(duration: 0.2, bounce: 0.25), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}
#endif

extension View {
    func remoteGlass(cornerRadius: CGFloat = 22) -> some View {
        modifier(RemoteGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), interactive: false, darkTint: false, accentTint: false))
    }

    func remoteGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, darkTint: Bool = false, accentTint: Bool = false) -> some View {
        modifier(RemoteGlass(shape: shape, interactive: interactive, darkTint: darkTint, accentTint: accentTint))
    }

    @ViewBuilder func remoteGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26, iOS 26, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder func remotePrimaryButton() -> some View {
        if #available(macOS 26, iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    #if os(macOS)
    @ViewBuilder func remoteAccentButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Brand.emerald)
        } else {
            buttonStyle(FallbackPrimaryButtonStyle())
        }
    }

    @ViewBuilder func remoteSecondaryButton(destructive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if destructive {
                buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .tint(.red)
            } else {
                buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        } else {
            buttonStyle(FallbackSecondaryButtonStyle(destructive: destructive))
        }
    }

    func remoteCard(cornerRadius: CGFloat = 20, highlighted: Bool = false, interactive: Bool = false) -> some View {
        remoteGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                    interactive: interactive, darkTint: false, accentTint: highlighted)
    }
    #endif
}

private struct RemoteGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let darkTint: Bool
    let accentTint: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        #if os(macOS)
        if reduceTransparency {
            content
                .background(darkTint ? Brand.forestDeep.opacity(0.96) : Brand.solidCard, in: shape)
                .overlay {
                    shape.strokeBorder(accentTint ? Brand.accent.opacity(0.45) : Brand.hairline, lineWidth: accentTint ? 1.2 : 0.75)
                }
        } else if #available(macOS 26, *) {
            let base: Glass = darkTint
                ? .regular.tint(Brand.forestDeep.opacity(0.48))
                : accentTint
                    ? .regular.tint(Brand.accent.opacity(scheme == .dark ? 0.18 : 0.10))
                    : .regular
            content.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            content
                .background(darkTint ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial), in: shape)
                .overlay {
                    shape.strokeBorder(accentTint ? Brand.accent.opacity(0.40) : Brand.hairline, lineWidth: accentTint ? 1.1 : 0.75)
                }
                .shadow(color: Color.black.opacity(scheme == .dark ? 0.24 : 0.06), radius: 12, y: 4)
        }
        #else
        if reduceTransparency {
            content.background(.background, in: shape)
        } else if #available(iOS 26, *) {
            let base = darkTint ? Glass.regular.tint(.black.opacity(0.42)) : Glass.regular
            content.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            content.background(darkTint ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial), in: shape)
        }
        #endif
    }
}

#if os(macOS)
/// Atmospheric canvas that gives Liquid Glass real color and depth to refract in Light and Dark mode.
struct RemoteBackdrop: View {
    var forceDark = false
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { forceDark || scheme == .dark }

    var body: some View {
        ZStack {
            if forceDark {
                Color(red: 0.042, green: 0.064, blue: 0.056)
            } else {
                Brand.canvas
            }
            RadialGradient(
                colors: [Brand.mint.opacity(dark ? 0.18 : 0.56), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 520
            )
            RadialGradient(
                colors: [Brand.emerald.opacity(dark ? 0.26 : 0.14), .clear],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 460
            )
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
