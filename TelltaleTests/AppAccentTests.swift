import SwiftUI
import Testing
@testable import Telltale

struct AppAccentTests {
    /// Every preset, drawn as ink, reaches 3:1 against the icon box in both modes.
    @Test func everyPresetMeetsContrastInBothModes() {
        for preset in AppAccent.presets {
            for scheme in [ColorScheme.light, .dark] {
                let ink = AppAccent.ink(hex: preset.hex, scheme: scheme)
                let rgb = NSColor(ink).usingColorSpace(.sRGB)!
                let lum = AppAccent.luminance((Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent)))
                let box = AppAccent.luminance(scheme == .dark ? (0.22, 0.22, 0.22) : (0.96, 0.96, 0.96))
                #expect(AppAccent.contrast(lum, box) >= 3, "\(preset.hex) in \(scheme)")
            }
        }
    }

    @Test func aColourThatAlreadyContrastsIsLeftAlone() {
        let ink = NSColor(AppAccent.ink(hex: "3D8BF2", scheme: .dark)).usingColorSpace(.sRGB)!
        #expect(abs(ink.blueComponent - 0xF2 / 255.0) < 0.01)
    }
}
