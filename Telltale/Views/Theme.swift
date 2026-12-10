import SwiftUI

/// Shared surfaces: one quiet, monochrome look in which colour only ever means state.
enum Theme {
    /// Corner radius of the content pane and of cards inside it.
    static let paneRadius: CGFloat = 14
    static let cardRadius: CGFloat = 12
    /// A hairline that separates a surface from what is behind it without drawing a frame.
    static let hairline: CGFloat = 0.5
    /// The single accent: the dawn orange of the icon, used for "now" and for the brand mark only.
    static let accent = Color.orange
    /// The one colour routines wear: the coral of the icon's dawn. What a routine does shows in its glyph.
    static let brand = Color(.displayP3, red: 0.97, green: 0.42, blue: 0.3)
}

extension View {
    /// A card inside the content pane: a faint fill and a hairline ring, no shadow.
    func card(padding: CGFloat = 18) -> some View {
        modifier(CardSurface(padding: padding))
    }

    /// The content pane: an opaque rounded surface that floats on the translucent window.
    func pane() -> some View {
        modifier(PaneSurface())
    }
}

private struct CardSurface: ViewModifier {
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.fill.quinary, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(.primary.opacity(0.07), lineWidth: Theme.hairline)
            }
    }
}

private struct PaneSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Environment(\.colorScheme) private var scheme

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous) }

    func body(content: Content) -> some View {
        content
            .background(scheme == .dark ? AnyShapeStyle(Color(white: 0.115)) : AnyShapeStyle(.background), in: shape)
            .clipShape(shape)
            // Light catching the top edge, fading down the sides.
            .overlay {
                shape.strokeBorder(LinearGradient(colors: scheme == .dark
                                                  ? [.white.opacity(0.16), .white.opacity(0.05)]
                                                  : [.white.opacity(0.9), .white.opacity(0.2)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            // A hairline just outside, so the pane has a crisp edge on the backdrop.
            .overlay {
                shape.strokeBorder(.black.opacity(reduceTransparency ? 0.3 : (scheme == .dark ? 0.5 : 0.09)), lineWidth: 0.5)
                    .padding(-0.5)
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.06), radius: 1.5, y: 1)
            .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.09), radius: 18, y: 8)
    }
}

/// A section title above a card, quiet like a sidebar header.
struct SectionTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.primary)
    }
}

/// The part of the day, for the sun on the timeline, the Today icon and the wash behind Today.
enum DayPhase {
    case dawn, day, dusk, night

    init(_ date: Date = .now) {
        #if DEBUG
        // Screenshots of each part of the day: `--demo --phase dusk`.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--phase"), index + 1 < arguments.count {
            switch arguments[index + 1] {
            case "dawn": self = .dawn; return
            case "day": self = .day; return
            case "dusk": self = .dusk; return
            case "night": self = .night; return
            default: break
            }
        }
        #endif
        switch Calendar.current.component(.hour, from: date) {
        case 6..<9: self = .dawn
        case 9..<18: self = .day
        case 18..<21: self = .dusk
        default: self = .night
        }
    }

    var symbol: String {
        switch self {
        case .dawn: "sunrise.fill"
        case .day: "sun.max.fill"
        case .dusk: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    /// The colour of the sun or moon and of the "now" line.
    var color: Color {
        switch self {
        case .dawn: Color(.displayP3, red: 1.0, green: 0.55, blue: 0.3)
        case .day: Color(.displayP3, red: 1.0, green: 0.66, blue: 0.1)
        case .dusk: Color(.displayP3, red: 0.95, green: 0.36, blue: 0.45)
        case .night: Color(.displayP3, red: 0.52, green: 0.56, blue: 1.0)
        }
    }

    /// The sky, top to bottom.
    var sky: [Color] {
        switch self {
        case .dawn: [Color(.displayP3, red: 1.0, green: 0.7, blue: 0.42), Color(.displayP3, red: 0.95, green: 0.38, blue: 0.52)]
        case .day: [Color(.displayP3, red: 0.42, green: 0.74, blue: 1.0), Color(.displayP3, red: 0.2, green: 0.5, blue: 0.95)]
        case .dusk: [Color(.displayP3, red: 0.98, green: 0.5, blue: 0.4), Color(.displayP3, red: 0.5, green: 0.26, blue: 0.62)]
        case .night: [Color(.displayP3, red: 0.2, green: 0.22, blue: 0.48), Color(.displayP3, red: 0.06, green: 0.07, blue: 0.2)]
        }
    }

    var title: String {
        switch self {
        case .dawn: "Sunrise"
        case .day: "Daytime"
        case .dusk: "Sunset"
        case .night: "Night"
        }
    }
}
