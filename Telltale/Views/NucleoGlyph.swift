import AppKit
import SwiftUI

/// Duotone icons from Nucleo (https://nucleoapp.com), drawn as two template layers: the main shape
/// in the text colour and the `color-2` layer in the accent.
///
/// The icons are not in this repository. `scripts/nucleo-icons.py` installs them with a Nucleo licence
/// (`NUCLEO_LICENSE_KEY`) into `Telltale/Resources/Nucleo.xcassets`, which git ignores. Without them the
/// app falls back to SF Symbols, so anyone can build it.
enum NucleoGlyph {
    /// SF Symbol name → Nucleo UI icon name (`nucleo-ui-fill-duo-18`). The generator reads this table.
    /// Keep it under 100 entries, the limit the Nucleo licence sets for public projects.
    static let names: [String: String] = [
        // Sections and settings
        "sunrise.fill": "Sunrise",
        "sun.max.fill": "Sun",
        "sunset.fill": "Sunset",
        "moon.stars.fill": "Moon",
        "moon.fill": "Moon",
        "waveform.path.ecg": "ChartActivity",
        "clock.arrow.trianglehead.counterclockwise.rotate.90": "ClockRotateAnticlockwise",
        "arrow.triangle.branch": "CodeBranch",
        "arrow.trianglehead.branch": "CodeBranch",
        "apple.terminal.fill": "Terminal",
        "terminal.fill": "Terminal",
        "person.badge.clock.fill": "UserClock",
        "gearshape.fill": "Gear",
        "gearshape.2.fill": "Gear2",
        "clock.fill": "Clock",
        "bell.badge.fill": "Bell",
        "cpu.fill": "Robot",
        "sparkles": "Sparkle",
        // What routines do
        "text.bubble.fill": "ChatBubbleContent",
        "doc.text.fill": "Receipt",
        "externaldrive.fill": "HardDrive",
        "calendar": "Calendar",
        "tray.full.fill": "Inbox",
        "arrow.down.circle.fill": "CircleArrowDown",
        "arrow.triangle.2.circlepath": "RefreshClockwise",
        "arrow.trianglehead.2.clockwise": "RefreshClockwise",
        "envelope.fill": "Envelope",
        "photo.fill": "Image",
        "chart.bar.fill": "Chart2",
        "note.text": "Note",
        "paperplane.fill": "PaperPlane2",
        "checklist": "ListCheckbox",
        "hammer.fill": "Hammer",
        "server.rack": "Server",
        "music.note": "MusicNote",
        "video.fill": "Video",
        "arrow.up.circle.fill": "CircleArrowUp",
        "lock.fill": "Lock",
        "trash.fill": "Trash",
        "mug.fill": "Mug",
        "infinity": "Infinity",
        "repeat": "Repeat",
        "eye.fill": "Eye",
        "power": "PowerOff",
        // What agents set up, and Running Now
        "puzzlepiece.extension.fill": "PuzzlePiece",
        "book.closed.fill": "Book",
        "person.2.fill": "People",
        "slash.circle.fill": "SlashCircle",
        "list.bullet.rectangle.fill": "ListCheckbox2",
        "globe": "Globe",
        "network": "Globe2",
        "folder.fill": "Folder",
        "chevron.left.forwardslash.chevron.right": "Code",
        "exclamationmark.triangle.fill": "TriangleWarning",
    ]

    static func assetName(for symbol: String, layer: Int) -> String? {
        guard let name = names[symbol] else { return nil }
        let asset = "nucleo-\(name)-\(layer)"
        return NSImage(named: asset) == nil ? nil : asset
    }
}

/// A Nucleo duotone icon when it is installed, otherwise the SF Symbol in two tones. The second tone is
/// always the app's accent, so every icon wears the same colour; `hint` is kept for the other styles.
struct DuotoneGlyph: View {
    let symbol: String
    let accent: Color
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        // Both tones come from the accent: the main shape in full, the second layer lighter.
        let base = appAccent
        let accent = appAccent.opacity(0.5)
        if let main = NucleoGlyph.assetName(for: symbol, layer: 1) {
            ZStack {
                if let second = NucleoGlyph.assetName(for: symbol, layer: 2) {
                    layer(second).foregroundStyle(accent)
                }
                layer(main).foregroundStyle(base)
            }
            .frame(width: size * 0.58, height: size * 0.58)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(base, accent)
        }
    }

    private func layer(_ name: String) -> some View {
        Image(name).resizable().renderingMode(.template).aspectRatio(contentMode: .fit)
    }
}
