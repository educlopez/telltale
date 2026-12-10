import AppKit
import CoreImage
import SwiftUI

/// The one colour the app wears: the second tone of every icon, the "now" line, selections and controls.
/// Orange by default, like the icon's dawn; the person picks another in Settings > Interface.
enum AppAccent {
    static let key = "accentColor"
    /// sRGB hex, the format the setting is stored in.
    static let defaultHex = "FF8A3D"

    static let presets: [(name: LocalizedStringKey, hex: String)] = [
        ("Orange", "FF8A3D"),
        ("Red", "F2554B"),
        ("Pink", "EC5B9A"),
        ("Purple", "9F6BE8"),
        ("Blue", "3D8BF2"),
        ("Teal", "2FB7B0"),
        ("Green", "4CB860"),
        ("Graphite", "8E8E93"),
    ]

    static func color(hex: String) -> Color {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return color(hex: defaultHex) }
        return Color(hex: value)
    }

    /// The accent as it is drawn: darkened in the light, lightened in the dark, only as far as needed to
    /// reach `minimum` contrast with the icon box (WCAG 1.4.11 asks 3:1 for graphics).
    static func ink(hex: String, scheme: ColorScheme, minimum: Double = 3) -> Color {
        let raw = rgb(hex: hex)
        // The box behind the glyphs: white-ish in the light, graphite in the dark.
        let box = scheme == .dark ? luminance((0.22, 0.22, 0.22)) : luminance((0.96, 0.96, 0.96))
        let target: (Double, Double, Double) = scheme == .dark ? (1, 1, 1) : (0, 0, 0)
        var mixed = raw
        for step in 0...20 {
            let t = Double(step) / 20
            mixed = (raw.0 + (target.0 - raw.0) * t, raw.1 + (target.1 - raw.1) * t, raw.2 + (target.2 - raw.2) * t)
            if contrast(luminance(mixed), box) >= minimum { break }
        }
        return Color(.sRGB, red: mixed.0, green: mixed.1, blue: mixed.2)
    }

    static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    static func luminance(_ c: (Double, Double, Double)) -> Double {
        func channel(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.0) + 0.7152 * channel(c.1) + 0.0722 * channel(c.2)
    }

    static func rgb(hex: String) -> (Double, Double, Double) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = digits.count == 6 ? UInt32(digits, radix: 16) ?? 0xFF8A3D : 0xFF8A3D
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    static func hex(of color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int((rgb.redComponent * 255).rounded()), g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }
}

extension EnvironmentValues {
    @Entry var appAccent: Color = AppAccent.color(hex: AppAccent.defaultHex)
}

/// Puts the chosen accent on a scene: as the tint of controls and as the environment value icons read.
struct AppAccentRoot: ViewModifier {
    @AppStorage(AppAccent.key) private var hex = AppAccent.defaultHex
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let accent = AppAccent.ink(hex: hex, scheme: scheme)
        content
            .tint(accent)
            .environment(\.appAccent, accent)
            .onChange(of: hex, initial: true) { _, value in AppIconTint.shared.apply(hex: value) }
    }
}

extension View {
    func appAccent() -> some View { modifier(AppAccentRoot()) }
}

/// The accent picker in Settings > Interface: the presets as swatches and a well for any other colour.
struct AccentPicker: View {
    @AppStorage(AppAccent.key) private var hex = AppAccent.defaultHex

    var body: some View {
        LabeledContent("Accent color") {
            HStack(spacing: 8) {
                ForEach(AppAccent.presets, id: \.hex) { preset in
                    Button {
                        withAnimation(.smooth) { hex = preset.hex }
                    } label: {
                        Circle()
                            .fill(AppAccent.color(hex: preset.hex).gradient)
                            .frame(width: 18, height: 18)
                            .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5) }
                            .padding(3)
                            .overlay {
                                if hex == preset.hex {
                                    Circle().strokeBorder(.primary.opacity(0.55), lineWidth: 1.5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(Text(preset.name))
                    .accessibilityLabel(Text(preset.name))
                    .accessibilityAddTraits(hex == preset.hex ? .isSelected : [])
                }
                ColorPicker("Custom", selection: Binding(
                    get: { AppAccent.color(hex: hex) },
                    set: { if let value = AppAccent.hex(of: $0) { hex = value } }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Custom")
            }
        }
    }
}

/// The app icon in the accent: the bundled icon with its hue turned from the default orange to the
/// chosen colour, shown in the Dock while Telltale runs and wherever the app draws its own icon.
/// The icon in Finder and on a closed Dock stays the bundled one; macOS does not let an app change that.
@Observable
final class AppIconTint {
    static let shared = AppIconTint()

    private(set) var image: NSImage = NSApp.applicationIconImage
    private let original: NSImage = NSImage(named: NSImage.applicationIconName) ?? NSApp.applicationIconImage
    private var appliedHex: String?

    func apply(hex: String) {
        guard hex != appliedHex else { return }
        appliedHex = hex
        if hex == AppAccent.defaultHex {
            NSApp.applicationIconImage = nil
            image = original
            return
        }
        let tinted = Self.tinted(original, from: AppAccent.defaultHex, to: hex) ?? original
        NSApp.applicationIconImage = tinted
        image = tinted
    }

    /// Turns the hue by the difference between the two colours and scales the saturation to match,
    /// so a grey accent gives a grey icon.
    static func tinted(_ icon: NSImage, from: String, to: String) -> NSImage? {
        let source = NSColor(AppAccent.color(hex: from)).usingColorSpace(.sRGB)
        let target = NSColor(AppAccent.color(hex: to)).usingColorSpace(.sRGB)
        guard let source, let target,
              let tiff = icon.tiffRepresentation, let input = CIImage(data: tiff) else { return nil }
        let angle = (target.hueComponent - source.hueComponent) * 2 * .pi
        let saturation = source.saturationComponent > 0 ? target.saturationComponent / source.saturationComponent : 1

        let hue = CIFilter(name: "CIHueAdjust")!
        hue.setValue(input, forKey: kCIInputImageKey)
        hue.setValue(angle, forKey: kCIInputAngleKey)
        let controls = CIFilter(name: "CIColorControls")!
        controls.setValue(hue.outputImage, forKey: kCIInputImageKey)
        controls.setValue(min(1.2, saturation), forKey: kCIInputSaturationKey)
        guard let output = controls.outputImage,
              let cg = CIContext().createCGImage(output, from: input.extent) else { return nil }
        return NSImage(cgImage: cg, size: icon.size)
    }
}

/// The app's icon as the app draws it, in the current accent.
struct AppIconImage: View {
    var body: some View {
        Image(nsImage: AppIconTint.shared.image).resizable().interpolation(.high)
    }
}
