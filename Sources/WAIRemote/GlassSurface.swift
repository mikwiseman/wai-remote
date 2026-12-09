import SwiftUI
#if os(macOS)
import AppKit
import CoreText
#else
import UIKit
#endif

// MARK: - Bauspiel Design System (shared across macOS and iOS)

/// Bauhaus blocks on a warm page paired with native Apple Liquid Glass for floating chrome.
/// Every number matches OpenRamble's Bauspiel specification (design/tokens.json).
enum Bauspiel {
    /// Every edge sits on a 4 pt grid.
    static let grid: CGFloat = 4

    /// One colour, one meaning: green is connected/open/done, blue is working,
    /// yellow needs you, red is live/pause; they only ever fill a sign. Everything else is ink.
    enum Palette {
        #if os(macOS)
        static let page = Color(nsColor: NativePalette.page)
        static let ink = Color(nsColor: NativePalette.ink)
        static let ink2 = Color(nsColor: NativePalette.ink2)
        static let ink3 = Color(nsColor: NativePalette.ink3)
        static let grey = Color(nsColor: NativePalette.grey)
        static let soft = Color(nsColor: NativePalette.soft)
        static let soft2 = Color(nsColor: NativePalette.soft2)
        static let soft3 = Color(nsColor: NativePalette.soft3)
        static let edge = Color(nsColor: NativePalette.edge)
        static let onInk = Color(nsColor: NativePalette.onInk)
        static let red = Color(nsColor: NativePalette.red)
        static let redRim = Color(nsColor: NativePalette.redRim)
        static let blue = Color(nsColor: NativePalette.blue)
        static let green = Color(nsColor: NativePalette.green)
        static let yellow = Color(nsColor: NativePalette.yellow)
        static let yellowRim = Color(nsColor: NativePalette.yellowRim)
        static let yellowEdge = Color(nsColor: NativePalette.yellowEdge)
        static let onYellow = Color(nsColor: NativePalette.onYellow)
        static let keyFace = Color(nsColor: NativePalette.keyFace)
        static let keyEdge = Color(nsColor: NativePalette.keyEdge)
        static let onKeyEdge = Color(nsColor: NativePalette.onKeyEdge)
        #else
        static let page = Color(uiColor: NativePalette.page)
        static let ink = Color(uiColor: NativePalette.ink)
        static let ink2 = Color(uiColor: NativePalette.ink2)
        static let ink3 = Color(uiColor: NativePalette.ink3)
        static let grey = Color(uiColor: NativePalette.grey)
        static let soft = Color(uiColor: NativePalette.soft)
        static let soft2 = Color(uiColor: NativePalette.soft2)
        static let soft3 = Color(uiColor: NativePalette.soft3)
        static let edge = Color(uiColor: NativePalette.edge)
        static let onInk = Color(uiColor: NativePalette.onInk)
        static let red = Color(uiColor: NativePalette.red)
        static let redRim = Color(uiColor: NativePalette.redRim)
        static let blue = Color(uiColor: NativePalette.blue)
        static let green = Color(uiColor: NativePalette.green)
        static let yellow = Color(uiColor: NativePalette.yellow)
        static let yellowRim = Color(uiColor: NativePalette.yellowRim)
        static let yellowEdge = Color(uiColor: NativePalette.yellowEdge)
        static let onYellow = Color(uiColor: NativePalette.onYellow)
        static let keyFace = Color(uiColor: NativePalette.keyFace)
        static let keyEdge = Color(uiColor: NativePalette.keyEdge)
        static let onKeyEdge = Color(uiColor: NativePalette.onKeyEdge)
        #endif

        static func color(hex: String) -> Color {
            let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
            let value = UInt32(cleaned, radix: 16) ?? 0xE03A26
            return Color(
                red: Double((value >> 16) & 255) / 255,
                green: Double((value >> 8) & 255) / 255,
                blue: Double(value & 255) / 255
            )
        }
    }

    #if os(macOS)
    enum NativePalette {
        static var page: NSColor { swatch(0xFBFAF6, dark: 0x161616) }
        static var ink: NSColor { swatch(0x161616, dark: 0xFBFAF6) }
        static var ink2: NSColor { swatch(0x33322F, dark: 0xEDEAE2) }
        static var ink3: NSColor { swatch(0x45433E, dark: 0xD9D5CB) }
        static var grey: NSColor { swatch(0x615F59, dark: 0xA5A29A, lightContrast: 0x45433E, darkContrast: 0xC9C6BE) }
        static var soft: NSColor { swatch(0xE9E5DA, dark: 0x302F2B) }
        static var soft2: NSColor { swatch(0xDDD8CB, dark: 0x3B3A36) }
        static var soft3: NSColor { swatch(0xD0CABC, dark: 0x474641) }
        static var edge: NSColor { swatch(0x85817A, dark: 0x7F7C75, lightContrast: 0x6B6962, darkContrast: 0xA5A29A) }
        static var onInk: NSColor { swatch(0xFBFAF6, dark: 0x161616) }
        static var red: NSColor { swatch(0xE03A26, dark: 0xF0503A, lightContrast: 0xB82A19, darkContrast: 0xFF6B57) }
        static var redRim: NSColor { swatch(0xA82616, dark: 0xB5382A, lightContrast: 0x7A1A0E, darkContrast: 0xC0402D) }
        static var blue: NSColor { swatch(0x2456C8, dark: 0x4C7BEA, lightContrast: 0x1B46A8, darkContrast: 0x7FA2F2) }
        static var green: NSColor { swatch(0x2F8F5B, dark: 0x45AE74, lightContrast: 0x1F6B41, darkContrast: 0x5FC78D) }
        static var yellow: NSColor { swatch(0xF4C21C, dark: 0xF7CD3A) }
        static var yellowRim: NSColor { swatch(0xC99A0A, dark: 0xC9A21F) }
        static var yellowEdge: NSColor { swatch(0x161616, dark: 0xF7CD3A) }
        static var onYellow: NSColor { swatch(0x161616, dark: 0x161616) }
        static var keyFace: NSColor { swatch(0xFBFAF6, dark: 0x474641) }
        static var keyEdge: NSColor { swatch(0x161616, dark: 0x000000) }
        static var onKeyEdge: NSColor { swatch(0xFBFAF6, dark: 0xFBFAF6) }

        private static func swatch(
            _ light: UInt32, dark: UInt32, lightContrast: UInt32? = nil, darkContrast: UInt32? = nil
        ) -> NSColor {
            NSColor(name: nil) { appearance in
                let names: [NSAppearance.Name] = [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ]
                switch appearance.bestMatch(from: names) {
                case .darkAqua?: return rgb(dark)
                case .accessibilityHighContrastAqua?: return rgb(lightContrast ?? light)
                case .accessibilityHighContrastDarkAqua?: return rgb(darkContrast ?? dark)
                default: return rgb(light)
                }
            }
        }

        private static func rgb(_ hex: UInt32) -> NSColor {
            NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }
    #else
    enum NativePalette {
        static var page: UIColor { swatch(0xFBFAF6, dark: 0x161616) }
        static var ink: UIColor { swatch(0x161616, dark: 0xFBFAF6) }
        static var ink2: UIColor { swatch(0x33322F, dark: 0xEDEAE2) }
        static var ink3: UIColor { swatch(0x45433E, dark: 0xD9D5CB) }
        static var grey: UIColor { swatch(0x615F59, dark: 0xA5A29A, lightContrast: 0x45433E, darkContrast: 0xC9C6BE) }
        static var soft: UIColor { swatch(0xE9E5DA, dark: 0x302F2B) }
        static var soft2: UIColor { swatch(0xDDD8CB, dark: 0x3B3A36) }
        static var soft3: UIColor { swatch(0xD0CABC, dark: 0x474641) }
        static var edge: UIColor { swatch(0x85817A, dark: 0x7F7C75, lightContrast: 0x6B6962, darkContrast: 0xA5A29A) }
        static var onInk: UIColor { swatch(0xFBFAF6, dark: 0x161616) }
        static var red: UIColor { swatch(0xE03A26, dark: 0xF0503A, lightContrast: 0xB82A19, darkContrast: 0xFF6B57) }
        static var redRim: UIColor { swatch(0xA82616, dark: 0xB5382A, lightContrast: 0x7A1A0E, darkContrast: 0xC0402D) }
        static var blue: UIColor { swatch(0x2456C8, dark: 0x4C7BEA, lightContrast: 0x1B46A8, darkContrast: 0x7FA2F2) }
        static var green: UIColor { swatch(0x2F8F5B, dark: 0x45AE74, lightContrast: 0x1F6B41, darkContrast: 0x5FC78D) }
        static var yellow: UIColor { swatch(0xF4C21C, dark: 0xF7CD3A) }
        static var yellowRim: UIColor { swatch(0xC99A0A, dark: 0xC9A21F) }
        static var yellowEdge: UIColor { swatch(0x161616, dark: 0xF7CD3A) }
        static var onYellow: UIColor { swatch(0x161616, dark: 0x161616) }
        static var keyFace: UIColor { swatch(0xFBFAF6, dark: 0x474641) }
        static var keyEdge: UIColor { swatch(0x161616, dark: 0x000000) }
        static var onKeyEdge: UIColor { swatch(0xFBFAF6, dark: 0xFBFAF6) }

        private static func swatch(
            _ light: UInt32, dark: UInt32, lightContrast: UInt32? = nil, darkContrast: UInt32? = nil
        ) -> UIColor {
            UIColor { traits in
                let contrast = traits.accessibilityContrast == .high
                if traits.userInterfaceStyle == .dark {
                    return rgb(contrast ? (darkContrast ?? dark) : dark)
                }
                return rgb(contrast ? (lightContrast ?? light) : light)
            }
        }

        private static func rgb(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
    }
    #endif

    enum Radius {
        static let small: CGFloat = 1.5
        static let block: CGFloat = 3
        static let large: CGFloat = 6
        static let pane: CGFloat = 12
    }

    enum Line {
        static let focusRing: CGFloat = 2
        static let focusGap: CGFloat = 2
        static let field: CGFloat = 1.5
        static let fieldFocus: CGFloat = 3
        static let selectionBar: CGFloat = 3
        static let contrastEdge: CGFloat = 1
        static let segmentEdge: CGFloat = 1
        static let quietUnderline: CGFloat = 2
        static let capsuleEdge: CGFloat = 1.5
    }

    enum Size {
        #if os(macOS)
        static let control: CGFloat = 28
        static let controlWide: CGFloat = 32
        static let target: CGFloat = 28
        static let buttonMinWidth: CGFloat = 56
        static let buttonPadding: CGFloat = 12
        static let buttonGap: CGFloat = 8
        static let quietPadding: CGFloat = 6
        static let iconBlock: CGFloat = 28
        static let icon: CGFloat = 15
        static let keyCap: CGFloat = 24
        static let keyCapRim: CGFloat = 2
        static let keyCapPadding: CGFloat = 7
        static let switchWidth: CGFloat = 40
        static let switchHeight: CGFloat = 24
        static let switchInset: CGFloat = 3
        static let segment: CGFloat = 24
        static let segmentPadding: CGFloat = 12
        static let trayInset: CGFloat = 2
        static let fieldPadding: CGFloat = 8
        static let capsuleHeight: CGFloat = 44
        #else
        static let control: CGFloat = 44
        static let controlWide: CGFloat = 52
        static let target: CGFloat = 44
        static let buttonMinWidth: CGFloat = 72
        static let buttonPadding: CGFloat = 16
        static let buttonGap: CGFloat = 8
        static let quietPadding: CGFloat = 8
        static let iconBlock: CGFloat = 36
        static let icon: CGFloat = 18
        static let keyCap: CGFloat = 28
        static let keyCapRim: CGFloat = 2
        static let keyCapPadding: CGFloat = 8
        static let switchWidth: CGFloat = 52
        static let switchHeight: CGFloat = 32
        static let switchInset: CGFloat = 3
        static let segment: CGFloat = 40
        static let segmentPadding: CGFloat = 16
        static let trayInset: CGFloat = 2
        static let fieldPadding: CGFloat = 12
        static let capsuleHeight: CGFloat = 44
        #endif
    }

    enum Typography {
        static let labelFace = "GeologicaBauspiel-Bold"
        static let labelFaceBoldText = "GeologicaBauspiel-ExtraBold"
        #if os(iOS)
        static let textFace = "GeologicaBauspiel-Light"
        static let textFaceBoldText = "GeologicaBauspiel-Medium"
        #endif

        struct Role: Sendable {
            enum Face: Sendable { case label, text }
            let face: Face
            let size: CGFloat
            let lineHeight: CGFloat
            let tracking: CGFloat
            let tabular: Bool
            #if os(iOS)
            let textStyle: Font.TextStyle
            #endif

            func font(boldText: Bool = false) -> Font {
                #if os(macOS)
                let font: Font
                switch face {
                case .label:
                    let name = boldText ? Typography.labelFaceBoldText : Typography.labelFace
                    if NSFont(name: name, size: size) != nil {
                        font = .custom(name, size: size)
                    } else {
                        font = .system(size: size, weight: boldText ? .heavy : .bold)
                    }
                case .text:
                    font = .system(size: size)
                }
                #else
                let font: Font
                switch face {
                case .label:
                    let name = boldText ? Typography.labelFaceBoldText : Typography.labelFace
                    font = UIFont(name: name, size: size) != nil
                        ? .custom(name, size: size, relativeTo: textStyle)
                        : .system(size: size, weight: boldText ? .heavy : .bold)
                case .text:
                    let name = boldText ? Typography.textFaceBoldText : Typography.textFace
                    font = UIFont(name: name, size: size) != nil
                        ? .custom(name, size: size, relativeTo: textStyle)
                        : .system(size: size)
                }
                #endif
                return tabular ? font.monospacedDigit() : font
            }
        }

        #if os(macOS)
        static let display = Role(face: .label, size: 28, lineHeight: 32, tracking: -0.02, tabular: false)
        static let title = Role(face: .label, size: 22, lineHeight: 26, tracking: 0, tabular: false)
        static let heading = Role(face: .label, size: 15, lineHeight: 20, tracking: 0, tabular: false)
        static let label = Role(face: .label, size: 13, lineHeight: 16, tracking: 0.02, tabular: false)
        static let labelCompact = Role(face: .label, size: 13, lineHeight: 16, tracking: 0.02, tabular: false)
        static let smallLabel = Role(face: .label, size: 11, lineHeight: 14, tracking: 0.02, tabular: false)
        static let words = Role(face: .text, size: 16, lineHeight: 22, tracking: 0, tabular: false)
        static let body = Role(face: .text, size: 13, lineHeight: 17, tracking: 0, tabular: false)
        static let note = Role(face: .text, size: 12, lineHeight: 16, tracking: 0, tabular: false)
        static let meta = Role(face: .text, size: 11, lineHeight: 14, tracking: 0, tabular: true)
        #else
        static let display = Role(face: .label, size: 40, lineHeight: 42, tracking: -0.02, tabular: false, textStyle: .largeTitle)
        static let title = Role(face: .label, size: 28, lineHeight: 32, tracking: -0.02, tabular: false, textStyle: .title)
        static let heading = Role(face: .label, size: 20, lineHeight: 24, tracking: 0, tabular: false, textStyle: .title3)
        static let label = Role(face: .label, size: 17, lineHeight: 22, tracking: 0, tabular: false, textStyle: .headline)
        static let labelCompact = Role(face: .label, size: 15, lineHeight: 20, tracking: 0, tabular: false, textStyle: .subheadline)
        static let smallLabel = Role(face: .label, size: 13, lineHeight: 18, tracking: 0.02, tabular: false, textStyle: .footnote)
        static let words = Role(face: .text, size: 20, lineHeight: 28, tracking: 0, tabular: false, textStyle: .title3)
        static let body = Role(face: .text, size: 17, lineHeight: 22, tracking: 0, tabular: false, textStyle: .body)
        static let note = Role(face: .text, size: 15, lineHeight: 20, tracking: 0, tabular: false, textStyle: .subheadline)
        static let meta = Role(face: .text, size: 13, lineHeight: 18, tracking: 0, tabular: true, textStyle: .footnote)
        #endif
    }

    enum Motion {
        static let press = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.09)
        static let release = Animation.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.15)
        static let quick = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.14)
        static let slide = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.15)
        static let move = Animation.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.22)
        static let doneIn = Animation.timingCurve(0.34, 1.4, 0.64, 1, duration: 0.15)
        static let flatTravel: CGFloat = 1
    }

    #if os(macOS)
    private static var fontsRegistered = false
    /// Registers bundled Geologica Bauspiel fonts even when running outside a packaged .app (e.g. swift test).
    static func registerFonts() {
        guard !fontsRegistered else { return }
        fontsRegistered = true
        let files = ["GeologicaBauspiel-Bold", "GeologicaBauspiel-ExtraBold"]
        for name in files {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                continue
            }
            let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("mac/Resources/Fonts/\(name).ttf")
            if FileManager.default.fileExists(atPath: devURL.path) {
                CTFontManagerRegisterFontsForURL(devURL as CFURL, .process, nil)
            }
        }
    }
    #endif
}

// MARK: - Label Casing (Bauspiel lowercase labels keeping proper names)

enum LabelCase {
    static let names: Set<String> = [
        "Mac", "WAI", "iPhone", "iPad", "QR", "Dock", "Spotlight", "Spaces",
        "P2P", "WebRTC", "Sparkle", "Apple", "Esc", "OK",
    ]
    static let phrases = ["WAI Remote", "Mission Control", "H.264"]
    private static let chordSymbols: Set<Character> = ["⌘", "⌥", "⌃", "⇧"]

    static func text(_ label: String) -> String {
        var trimmed = Substring(label)
        while true {
            if trimmed.hasSuffix("…") { trimmed = trimmed.dropLast() }
            else if trimmed.hasSuffix("...") { trimmed = trimmed.dropLast(3) }
            else { break }
        }
        trimmed = trimmed.drop(while: { $0 == " " })
        while trimmed.last == " " { trimmed = trimmed.dropLast() }

        var marked = String(trimmed)
        var kept: [String] = []
        for phrase in phrases where marked.contains(phrase) {
            marked = marked.replacingOccurrences(of: phrase, with: "\u{E000}\(kept.count)\u{E001}")
            kept.append(phrase)
        }

        var result = ""
        var word = ""
        var previous: Character?
        var beforeWord: Character?
        func flush() {
            guard !word.isEmpty else { return }
            result += keepsCapitals(word, after: beforeWord) ? word : word.lowercased()
            word = ""
        }
        for character in marked {
            if character.isLetter || character.isNumber {
                if word.isEmpty { beforeWord = previous }
                word.append(character)
            } else {
                flush()
                result.append(character)
            }
            previous = character
        }
        flush()
        for (index, phrase) in kept.enumerated() {
            result = result.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: phrase)
        }
        return result
    }

    private static func keepsCapitals(_ word: String, after previous: Character?) -> Bool {
        if names.contains(word) { return true }
        if word.dropFirst().contains(where: \.isUppercase) { return true }
        if word.count == 1, let previous, chordSymbols.contains(previous) { return true }
        return false
    }
}

// MARK: - Typography Helpers

private struct RoleType: ViewModifier {
    let role: Bauspiel.Typography.Role
    @Environment(\.legibilityWeight) private var weight

    func body(content: Content) -> some View {
        content
            .font(role.font(boldText: weight == .bold))
            .tracking(role.size * role.tracking)
            .lineSpacing(max(0, role.lineHeight - role.size * 1.2))
    }
}

struct LabelText: View {
    let text: String
    var role: Bauspiel.Typography.Role

    init(_ text: String, role: Bauspiel.Typography.Role = Bauspiel.Typography.label) {
        self.text = text
        self.role = role
    }

    var body: some View {
        Text(LabelCase.text(text))
            .textCase(nil)
            .bauspiel(role)
    }
}

// MARK: - Environment for nested soft blocks

private struct IsOnSoftBlockKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isOnSoftBlock: Bool {
        get { self[IsOnSoftBlockKey.self] }
        set { self[IsOnSoftBlockKey.self] = newValue }
    }
}

// MARK: - WAI Remote Bauhaus Brand Mark & Reach Arrow

/// Geometric reach arrow (diagonal first so `.trim` animates reaching into another Mac).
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

/// WAI Remote's Bauhaus geometric mark: a crisp ink block with a live green signal disc and diagonal reach arrow.
struct RemoteBrandMark: View {
    var size: CGFloat = 40
    var progress: CGFloat = 1
    var inverted = false

    var body: some View {
        let radius = size >= 48 ? Bauspiel.Radius.large : Bauspiel.Radius.block
        let bg = inverted ? Bauspiel.Palette.onInk : Bauspiel.Palette.ink
        let fg = inverted ? Bauspiel.Palette.ink : Bauspiel.Palette.onInk
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(bg)
            BrandArrow()
                .trim(from: 0, to: progress)
                .stroke(fg, style: StrokeStyle(lineWidth: max(2.2, size * 0.115), lineCap: .square, lineJoin: .miter))
                .frame(width: size * 0.42, height: size * 0.42)
                .offset(x: -size * 0.04, y: size * 0.04)
            Circle()
                .fill(Bauspiel.Palette.green)
                .frame(width: max(5, size * 0.18), height: max(5, size * 0.18))
                .offset(x: size * 0.28, y: -size * 0.28)
                .opacity(progress > 0.7 ? 1 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Bauhaus Signal Signs (shape first, colour second)

/// Green disc with a crisp tick: connected, open, copied, ready.
struct DoneSign: View {
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().fill(Bauspiel.Palette.green)
            TickShape()
                .stroke(Color.white, style: StrokeStyle(lineWidth: max(1.6, size * 0.14), lineCap: .square, lineJoin: .miter))
                .frame(width: size * 0.44, height: size * 0.34)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct TickShape: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.52))
            p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            return p
        }
    }
}

/// Three blue dots: connecting, syncing, working. Hop one-by-one (or pulse under Reduce Motion).
struct WorkingDots: View {
    var dotSize: CGFloat = 6
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                dots(phase: t)
            }
        } else {
            dots(phase: 0)
        }
    }

    private func dots(phase t: TimeInterval) -> some View {
        HStack(spacing: dotSize * 0.65) {
            ForEach(0..<3, id: \.self) { index in
                if !animated {
                    Circle().fill(Bauspiel.Palette.blue).frame(width: dotSize, height: dotSize)
                } else if reduceMotion {
                    let cycle = (t + Double(index) * 0.33).truncatingRemainder(dividingBy: 1.0)
                    let alpha = 0.4 + 0.6 * (0.5 + 0.5 * cos(cycle * .pi * 2))
                    Circle().fill(Bauspiel.Palette.blue).opacity(alpha).frame(width: dotSize, height: dotSize)
                } else {
                    let loop = t.truncatingRemainder(dividingBy: 0.9)
                    let slot = loop - Double(index) * 0.3
                    let lift: CGFloat = (slot >= 0 && slot < 0.3) ? -CGFloat(sin((slot / 0.3) * .pi)) * max(2.5, dotSize * 0.5) : 0
                    Circle()
                        .fill(Bauspiel.Palette.blue)
                        .frame(width: dotSize, height: dotSize)
                        .offset(y: lift)
                }
            }
        }
        .frame(height: dotSize + max(4, dotSize * 0.7))
        .accessibilityHidden(true)
    }
}

/// Yellow triangle with an ink edge and `!`: needs your approval, permission, or attention.
struct NeedsSign: View {
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            TriangleShape()
                .fill(Bauspiel.Palette.yellow)
            TriangleShape()
                .stroke(Bauspiel.Palette.yellowEdge, style: StrokeStyle(lineWidth: max(1.2, size * 0.08), lineJoin: .round))
            VStack(spacing: max(1.2, size * 0.09)) {
                Rectangle()
                    .fill(Bauspiel.Palette.onYellow)
                    .frame(width: max(1.8, size * 0.11), height: size * 0.28)
                Rectangle()
                    .fill(Bauspiel.Palette.onYellow)
                    .frame(width: max(1.8, size * 0.11), height: max(1.8, size * 0.11))
            }
            .offset(y: size * 0.10)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct TriangleShape: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY + 1))
            p.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY - 1))
            p.addLine(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 1))
            p.closeSubpath()
            return p
        }
    }
}

/// Solid geometric signal disc (green for live/open, red for pause/local draw, grey for idle).
struct LiveSign: View {
    var color: Color = Bauspiel.Palette.green
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Bauhaus Buttons (Ink, Soft, Quiet, IconBlock)

/// The screen's one main action: a filled ink block with a 1 pt tactile press.
struct InkButtonStyle: ButtonStyle {
    var wide = false

    func makeBody(configuration: Configuration) -> some View {
        BlockButtonBody(configuration: configuration, kind: .ink, wide: wide)
    }
}

/// Any secondary push: a soft stone block (or page block when inside a soft block).
struct SoftButtonStyle: ButtonStyle {
    var wide = false

    func makeBody(configuration: Configuration) -> some View {
        BlockButtonBody(configuration: configuration, kind: .soft, wide: wide)
    }
}

/// A quiet action (cancel, close, reject, revoke, forget): bold ink word standing on a 2 pt ink slab.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BlockButtonBody(configuration: configuration, kind: .quiet, wide: false)
    }
}

private struct BlockButtonBody: View {
    enum Kind { case ink, soft, quiet }
    let configuration: ButtonStyleConfiguration
    let kind: Kind
    let wide: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.legibilityWeight) private var weight
    @Environment(\.isOnSoftBlock) private var isOnSoftBlock
    @State private var isHovered = false

    var body: some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
        let role = Bauspiel.Typography.label

        configuration.label
            .font(role.font(boldText: weight == .bold))
            .tracking(role.size * role.tracking)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .overlay(alignment: .bottom) {
                if kind == .quiet, isEnabled {
                    Rectangle()
                        .fill(Bauspiel.Palette.ink)
                        .frame(height: Bauspiel.Line.quietUnderline)
                        .offset(y: 3)
                }
            }
            .padding(.horizontal, kind == .quiet ? Bauspiel.Size.quietPadding : (wide ? 20 : Bauspiel.Size.buttonPadding))
            .padding(.bottom, 1)
            .frame(
                minWidth: kind == .quiet ? nil : Bauspiel.Size.buttonMinWidth,
                maxWidth: wide ? .infinity : nil,
                minHeight: wide ? Bauspiel.Size.controlWide : Bauspiel.Size.control
            )
            .background(fill(pressed: pressed), in: shape)
            .overlay {
                if contrast == .increased, kind == .soft, isEnabled {
                    shape.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
                }
            }
            .offset(y: pressed && !reduceMotion ? Bauspiel.Motion.flatTravel : 0)
            .animation(pressed ? Bauspiel.Motion.press : Bauspiel.Motion.release, value: pressed)
            .animation(Bauspiel.Motion.quick, value: isHovered)
            .contentShape(shape)
            #if os(macOS)
            .onHover { isHovered = $0 }
            #endif
    }

    private var foreground: Color {
        guard isEnabled else { return Bauspiel.Palette.grey }
        return kind == .ink ? Bauspiel.Palette.onInk : Bauspiel.Palette.ink
    }

    private var rest: Color { isOnSoftBlock ? Bauspiel.Palette.page : Bauspiel.Palette.soft }

    private func fill(pressed: Bool) -> Color {
        guard isEnabled else { return .clear }
        switch kind {
        case .ink:
            return pressed ? Bauspiel.Palette.ink3 : (isHovered ? Bauspiel.Palette.ink2 : Bauspiel.Palette.ink)
        case .soft:
            return pressed ? Bauspiel.Palette.soft3 : (isHovered ? Bauspiel.Palette.soft2 : rest)
        case .quiet:
            return pressed ? Bauspiel.Palette.soft2 : (isHovered ? Bauspiel.Palette.soft : .clear)
        }
    }
}

/// One symbol in a crisp soft square block (`28 pt` Mac, `36 pt` inside `44 pt` target iPhone).
struct IconBlockButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconBlockBody(configuration: configuration)
    }
}

private struct IconBlockBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isOnSoftBlock) private var isOnSoftBlock
    @State private var isHovered = false

    var body: some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
        configuration.label
            .foregroundStyle(isEnabled ? Bauspiel.Palette.ink : Bauspiel.Palette.grey)
            .frame(width: Bauspiel.Size.iconBlock, height: Bauspiel.Size.iconBlock)
            .background(fill(pressed: pressed), in: shape)
            .overlay {
                if contrast == .increased, isEnabled {
                    shape.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
                }
            }
            .frame(width: Bauspiel.Size.target, height: Bauspiel.Size.target)
            .offset(y: pressed && !reduceMotion ? Bauspiel.Motion.flatTravel : 0)
            .animation(pressed ? Bauspiel.Motion.press : Bauspiel.Motion.release, value: pressed)
            .animation(Bauspiel.Motion.quick, value: isHovered)
            .contentShape(Rectangle())
            #if os(macOS)
            .onHover { isHovered = $0 }
            #endif
    }

    private func fill(pressed: Bool) -> Color {
        guard isEnabled else { return .clear }
        let rest = isOnSoftBlock ? Bauspiel.Palette.page : Bauspiel.Palette.soft
        return pressed ? Bauspiel.Palette.soft3 : (isHovered ? Bauspiel.Palette.soft2 : rest)
    }
}

// MARK: - Bauhaus Switch, Field, KeyCap, Soft Blocks & Divider

/// Rectangular Bauhaus switch: off = soft slot + grey block; on = ink slot + page block.
struct BlockSwitchStyle: ToggleStyle {
    var showsLabel = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if showsLabel {
                configuration.label
                    .bauspiel(Bauspiel.Typography.body)
                    .foregroundStyle(Bauspiel.Palette.ink)
                Spacer(minLength: 12)
            }
            Button {
                configuration.isOn.toggle()
            } label: {
                EmptyView()
            }
            .buttonStyle(BlockSwitchSlot(isOn: configuration.isOn))
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

private struct BlockSwitchSlot: ButtonStyle {
    let isOn: Bool
    func makeBody(configuration: Configuration) -> some View {
        BlockSwitchThumb(isOn: isOn, isPressed: configuration.isPressed)
    }
}

private struct BlockSwitchThumb: View {
    let isOn: Bool
    let isPressed: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isOnSoftBlock) private var isOnSoftBlock
    @State private var isHovered = false

    var body: some View {
        let width = Bauspiel.Size.switchWidth
        let height = Bauspiel.Size.switchHeight
        let inset = Bauspiel.Size.switchInset
        let side = height - 2 * inset
        let held = isPressed && isEnabled
        let blockWidth = side + (held ? height / 4 : 0)
        let slot = RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
        ZStack(alignment: .leading) {
            slot.fill(slotFill)
            RoundedRectangle(cornerRadius: Bauspiel.Radius.small, style: .continuous)
                .fill(isOn ? Bauspiel.Palette.onInk : Bauspiel.Palette.grey)
                .frame(width: blockWidth, height: side)
                .offset(x: isOn ? width - inset - blockWidth : inset)
        }
        .frame(width: width, height: height)
        .overlay {
            if contrast == .increased, !isOn {
                slot.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
            }
        }
        .opacity(isEnabled ? 1 : 0.35)
        .animation(reduceMotion ? nil : Bauspiel.Motion.slide, value: isOn)
        .animation(reduceMotion ? nil : Bauspiel.Motion.press, value: held)
        .animation(Bauspiel.Motion.quick, value: isHovered)
        .contentShape(slot)
        #if os(macOS)
        .onHover { isHovered = $0 }
        #endif
    }

    private var slotFill: Color {
        let hovered = isHovered && isEnabled
        if isOn { return hovered ? Bauspiel.Palette.ink2 : Bauspiel.Palette.ink }
        if hovered { return Bauspiel.Palette.soft2 }
        return isOnSoftBlock ? Bauspiel.Palette.page : Bauspiel.Palette.soft
    }
}

/// Soft text field with a crisp bottom writing line (1.5 pt grey -> 3 pt ink on focus).
struct FieldBlock<Content: View>: View {
    let focused: Bool
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isOnSoftBlock) private var isOnSoftBlock

    var body: some View {
        let top = UnevenRoundedRectangle(
            topLeadingRadius: Bauspiel.Radius.block, bottomLeadingRadius: 0,
            bottomTrailingRadius: 0, topTrailingRadius: Bauspiel.Radius.block, style: .continuous
        )
        HStack(spacing: 8) { content }
            .bauspiel(Bauspiel.Typography.body)
            .foregroundStyle(Bauspiel.Palette.ink)
            .padding(.horizontal, Bauspiel.Size.fieldPadding)
            .frame(minHeight: Bauspiel.Size.control)
            .background(isOnSoftBlock ? Bauspiel.Palette.page : Bauspiel.Palette.soft, in: top)
            .overlay {
                if contrast == .increased {
                    top.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(focused ? Bauspiel.Palette.ink : Bauspiel.Palette.grey)
                    .frame(height: focused ? Bauspiel.Line.fieldFocus : Bauspiel.Line.field)
            }
            .animation(Bauspiel.Motion.quick, value: focused)
    }
}

/// Physical Bauhaus key cap for displaying shortcuts (e.g. Esc, ⌃⌥Space).
struct KeyCap: View {
    let title: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
        let rim = Bauspiel.Size.keyCapRim
        LabelText(title, role: Bauspiel.Typography.smallLabel)
            .foregroundStyle(Bauspiel.Palette.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Bauspiel.Size.keyCapPadding)
            .padding(.bottom, 1)
            .frame(minWidth: Bauspiel.Size.keyCap, minHeight: Bauspiel.Size.keyCap, maxHeight: Bauspiel.Size.keyCap)
            .background(Bauspiel.Palette.keyFace, in: shape)
            .overlay { shape.strokeBorder(Bauspiel.Palette.keyEdge, lineWidth: 1) }
            .background { shape.fill(Bauspiel.Palette.keyEdge).offset(y: rim) }
            .padding(.bottom, rim)
    }
}

/// Hairline rule between rows inside a soft block: drawn in page colour (or edge under Increase Contrast).
struct BlockDivider: View {
    var inset: CGFloat = 16
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Rectangle()
            .fill(contrast == .increased ? Bauspiel.Palette.edge : Bauspiel.Palette.page)
            .frame(height: contrast == .increased ? 1 : Bauspiel.Line.field)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

/// Icon in a small soft (or page-on-soft) square block.
struct BlockIconBadge: View {
    let symbol: String
    var size: CGFloat = Bauspiel.Size.iconBlock
    var inverted = false
    @Environment(\.isOnSoftBlock) private var isOnSoftBlock
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
        let bg = inverted ? Bauspiel.Palette.ink : (isOnSoftBlock ? Bauspiel.Palette.page : Bauspiel.Palette.soft)
        let fg = inverted ? Bauspiel.Palette.onInk : Bauspiel.Palette.ink
        Image(systemName: symbol)
            .font(.system(size: max(13, size * 0.48), weight: .semibold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(bg, in: shape)
            .overlay {
                if contrast == .increased, !inverted {
                    shape.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Native Liquid Glass + Bauspiel Glass Chrome

/// Groups sibling Liquid Glass controls on macOS/iOS 26+ so their refractions blend cleanly.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

enum GlassShape {
    case capsule
    case panel
    case circle

    var shape: AnyShape {
        switch self {
        case .capsule: return AnyShape(Capsule(style: .continuous))
        case .panel: return AnyShape(RoundedRectangle(cornerRadius: Bauspiel.Radius.pane, style: .continuous))
        case .circle: return AnyShape(Circle())
        }
    }
}

/// Warm Bauhaus paper ground (`#FBFAF6` light, `#161616` dark).
struct RemoteBackdrop: View {
    var forceDark = false

    var body: some View {
        (forceDark ? Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0) : Bauspiel.Palette.page)
            .ignoresSafeArea()
    }
}

// MARK: - View Extensions

extension View {
    func bauspiel(_ role: Bauspiel.Typography.Role) -> some View {
        modifier(RoleType(role: role))
    }

    /// A Bauhaus soft block inside a window (radius 6, warm stone surface, no drop shadow).
    func contentBlock(padding: CGFloat = 16) -> some View {
        modifier(SoftBlockModifier(radius: Bauspiel.Radius.large, padding: padding))
    }

    /// A grouped container of rows inside a single soft block.
    func groupedBlock() -> some View {
        modifier(SoftBlockModifier(radius: Bauspiel.Radius.large, padding: 0))
    }

    /// Native Liquid Glass surface for floating toolbars, capsules, nav pills, and over-video chrome.
    func glassBlock(_ shape: GlassShape = .capsule, interactive: Bool = true, darkOverVideo: Bool = false) -> some View {
        modifier(BauspielGlassModifier(shape: shape, interactive: interactive, darkOverVideo: darkOverVideo))
    }

    func remoteGlass<S: InsettableShape>(in shape: S, interactive: Bool = false, darkTint: Bool = false) -> some View {
        modifier(ShapeGlassModifier(shape: shape, interactive: interactive, darkTint: darkTint))
    }

    @ViewBuilder func remoteGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26, iOS 26, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    func remotePrimaryButton(wide: Bool = false) -> some View {
        buttonStyle(InkButtonStyle(wide: wide))
    }

    func remoteSoftButton(wide: Bool = false) -> some View {
        buttonStyle(SoftButtonStyle(wide: wide))
    }

    func remoteQuietButton() -> some View {
        buttonStyle(QuietButtonStyle())
    }

    func remoteIconBlock() -> some View {
        buttonStyle(IconBlockButtonStyle())
    }
}

private struct SoftBlockModifier: ViewModifier {
    let radius: CGFloat
    let padding: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .environment(\.isOnSoftBlock, true)
            .padding(padding)
            .background(Bauspiel.Palette.soft, in: shape)
            .clipShape(shape)
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.contrastEdge)
                }
            }
    }
}

private struct BauspielGlassModifier: ViewModifier {
    let shape: GlassShape
    let interactive: Bool
    let darkOverVideo: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        let outline = shape.shape
        if reduceTransparency || contrast == .increased {
            content
                .background(darkOverVideo ? Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0) : Bauspiel.Palette.page, in: outline)
                .overlay {
                    outline.stroke(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.capsuleEdge * 2).clipShape(outline)
                }
        } else if #available(macOS 26, iOS 26, *) {
            let base: Glass = darkOverVideo
                ? .regular.tint(Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0).opacity(0.62))
                : .regular
            content.glassEffect(interactive ? base.interactive() : base, in: outline)
        } else {
            content
                .background {
                    ZStack {
                        outline.fill(darkOverVideo ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial))
                        outline.fill((darkOverVideo ? Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0) : Bauspiel.Palette.page).opacity(0.84))
                    }
                }
                .overlay {
                    outline.stroke(Bauspiel.Palette.ink.opacity(0.14), lineWidth: 1.5).clipShape(outline)
                }
        }
    }
}

private struct ShapeGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let darkTint: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(darkTint ? Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0) : Bauspiel.Palette.page, in: shape)
                .overlay { shape.strokeBorder(Bauspiel.Palette.edge, lineWidth: Bauspiel.Line.capsuleEdge) }
        } else if #available(macOS 26, iOS 26, *) {
            let base: Glass = darkTint
                ? .regular.tint(Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0).opacity(0.62))
                : .regular
            content.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            content
                .background(darkTint ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.regularMaterial), in: shape)
                .overlay { shape.strokeBorder(Bauspiel.Palette.ink.opacity(0.14), lineWidth: 1) }
        }
    }
}
