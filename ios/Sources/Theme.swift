import SwiftUI
import UIKit

extension View {
    /// Liquid Glass over the live remote Mac screen: a dark carbon glass tint keeps symbols legible on any wallpaper.
    @ViewBuilder func glass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            let style = Glass.regular.tint(Color(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x16 / 255.0).opacity(0.62))
            glassEffect(interactive ? style.interactive() : style, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// Native Liquid Glass circular button over the warm Bauspiel page (matches OpenRamble's `GlassCircle`).
    @ViewBuilder func pageGlassCircle(interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? Glass.regular.interactive() : Glass.regular, in: .circle)
        } else {
            background(Bauspiel.Palette.soft, in: Circle())
        }
    }

    @ViewBuilder func glassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) { glassEffectID(id, in: namespace) } else { self }
    }
}
