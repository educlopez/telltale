import SwiftUI

/// How tiles are drawn, chosen in Settings > Interface.
enum IconStyle: String, CaseIterable, Identifiable {
    /// Lit colour tiles, like app icons.
    case colour
    /// Dark graphite tiles with a glowing coloured glyph.
    case graphite
    /// Neutral tiles; colour only for state.
    case mono
    /// A quiet tile, the same for every icon, and a two-tone glyph: the text colour and one accent.
    case duotone

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .colour: "Colour"
        case .graphite: "Graphite"
        case .mono: "Mono"
        case .duotone: "Duotone"
        }
    }

    static let key = "iconStyle"
}

/// Hand-picked gradients: each moves a little in hue from top to bottom, the way light shifts on
/// a curved surface, instead of only getting darker.
enum TilePalette {
    static func gradient(for tint: Color) -> [Color] {
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(.displayP3, red: r, green: g, blue: b) }
        switch tint {
        case Theme.brand: return [rgb(1.00, 0.66, 0.44), rgb(0.97, 0.42, 0.30), rgb(0.84, 0.26, 0.26)]
        case .blue: return [rgb(0.40, 0.72, 1.00), rgb(0.16, 0.42, 0.96), rgb(0.12, 0.30, 0.84)]
        case .cyan: return [rgb(0.45, 0.90, 1.00), rgb(0.12, 0.62, 0.95), rgb(0.08, 0.45, 0.85)]
        case .teal: return [rgb(0.42, 0.92, 0.84), rgb(0.10, 0.70, 0.70), rgb(0.04, 0.50, 0.56)]
        case .mint: return [rgb(0.55, 0.96, 0.82), rgb(0.18, 0.80, 0.64), rgb(0.06, 0.58, 0.50)]
        case .green: return [rgb(0.56, 0.92, 0.48), rgb(0.20, 0.72, 0.36), rgb(0.08, 0.52, 0.30)]
        case .yellow: return [rgb(1.00, 0.90, 0.45), rgb(1.00, 0.72, 0.16), rgb(0.94, 0.52, 0.08)]
        case .orange: return [rgb(1.00, 0.76, 0.40), rgb(1.00, 0.50, 0.18), rgb(0.90, 0.32, 0.12)]
        case .red: return [rgb(1.00, 0.56, 0.48), rgb(0.96, 0.26, 0.28), rgb(0.78, 0.12, 0.24)]
        case .pink: return [rgb(1.00, 0.62, 0.80), rgb(0.96, 0.30, 0.58), rgb(0.80, 0.16, 0.50)]
        case .purple: return [rgb(0.84, 0.60, 1.00), rgb(0.62, 0.32, 0.96), rgb(0.44, 0.20, 0.86)]
        case .indigo: return [rgb(0.58, 0.62, 1.00), rgb(0.36, 0.34, 0.94), rgb(0.26, 0.20, 0.80)]
        case .brown: return [rgb(0.86, 0.70, 0.52), rgb(0.66, 0.48, 0.32), rgb(0.48, 0.32, 0.22)]
        case .gray: return [rgb(0.78, 0.80, 0.84), rgb(0.55, 0.57, 0.62), rgb(0.40, 0.42, 0.47)]
        default: return [tint.mix(with: .white, by: 0.25), tint, tint.mix(with: .black, by: 0.2)]
        }
    }
}

/// The tile behind every icon: a squircle in one of the three styles, with whatever art is drawn on it.
struct TileArt<Art: View>: View {
    let tint: Color
    let size: CGFloat
    let style: IconStyle
    /// Graphite even in the Colour style, for icons that read as a screen (terminal, monitor).
    var prefersDark = false
    @ViewBuilder let art: (_ ink: AnyShapeStyle) -> Art
    @Environment(\.tileIsFlat) private var isFlat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appAccent) private var appAccent

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.26, style: .continuous) }
    private var isDark: Bool { style == .graphite || (style == .colour && prefersDark) }

    var body: some View {
        ZStack {
            base
            art(ink)
        }
        .frame(width: size, height: size)
        .shadow(color: isFlat ? .clear : shadowColor, radius: size / 14, y: size / 24)
    }

    @ViewBuilder
    private var base: some View {
        switch style {
        case .mono:
            shape.fill(.fill.tertiary)
                .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
        case .duotone:
            // The same quiet box for every icon: graphite in the dark, white with a hairline in the light.
            if scheme == .dark {
                shape
                    .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.15)], startPoint: .top, endPoint: .bottom))
                    .overlay { rim(top: 0.16, bottom: 0.25) }
                    .overlay { shape.strokeBorder(.black.opacity(0.4), lineWidth: 0.5).padding(-0.5) }
            } else {
                shape
                    .fill(LinearGradient(colors: [.white, Color(white: 0.96)], startPoint: .top, endPoint: .bottom))
                    .overlay { shape.strokeBorder(.black.opacity(0.1), lineWidth: 0.5) }
            }
        case .colour where !isDark:
            shape
                .fill(LinearGradient(colors: TilePalette.gradient(for: tint), startPoint: .top, endPoint: .bottom))
                .overlay {
                    // A soft gloss over the upper half, like light on a rounded surface.
                    shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.26), location: 0),
                                                      .init(color: .white.opacity(0.06), location: 0.5),
                                                      .init(color: .clear, location: 0.52)],
                                              startPoint: .top, endPoint: .bottom))
                        .opacity(isFlat ? 0.35 : 1)
                }
                .overlay { rim(top: 0.6, bottom: 0.22) }
                // A dark outer edge so the tile holds its shape on any background.
                .overlay { shape.strokeBorder(.black.opacity(0.12), lineWidth: 0.5).padding(-0.5) }
        default:
            shape
                .fill(LinearGradient(colors: [Color(white: 0.27).mix(with: tint, by: 0.08), Color(white: 0.09).mix(with: tint, by: 0.1)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    shape.fill(RadialGradient(colors: [tint.opacity(0.26), .clear], center: .center,
                                              startRadius: 0, endRadius: size * 0.7))
                }
                .overlay { rim(top: 0.28, bottom: 0.35) }
                .overlay { shape.strokeBorder(.black.opacity(0.35), lineWidth: 0.5).padding(-0.5) }
        }
    }

    /// A hairline edge, bright on top where light catches it and dark at the bottom.
    private func rim(top: Double, bottom: Double) -> some View {
        shape.strokeBorder(LinearGradient(colors: [.white.opacity(top), .white.opacity(0.04), .black.opacity(bottom)],
                                          startPoint: .top, endPoint: .bottom),
                           lineWidth: max(0.5, size / 48))
    }

    private var ink: AnyShapeStyle {
        switch style {
        case .mono: AnyShapeStyle(.secondary)
        case .duotone: AnyShapeStyle(appAccent)
        case .colour where !isDark:
            // The glyph is lit too: pure white at the top, a touch of the tile's colour at the bottom.
            AnyShapeStyle(LinearGradient(colors: [.white, .white.mix(with: tint, by: 0.12)], startPoint: .top, endPoint: .bottom))
        default:
            AnyShapeStyle(LinearGradient(colors: [tint.mix(with: .white, by: 0.45), tint.mix(with: .white, by: 0.05)],
                                         startPoint: .top, endPoint: .bottom))
        }
    }

    private var shadowColor: Color {
        switch style {
        case .mono: .clear
        case .duotone: .black.opacity(scheme == .dark ? 0.3 : 0.08)
        case .colour where !isDark: (TilePalette.gradient(for: tint).last ?? tint).opacity(0.35)
        default: .black.opacity(0.35)
        }
    }
}

/// An SF Symbol on a tile.
struct GlyphTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    /// A state colour that takes over the tile in the Mono style, where the tile is otherwise neutral.
    var emphasis: Color? = nil
    var prefersDark = false
    @AppStorage(IconStyle.key) private var style: IconStyle = .duotone

    var body: some View {
        TileArt(tint: style == .mono ? (emphasis ?? tint) : tint, size: size, style: style, prefersDark: prefersDark) { ink in
            if style == .duotone {
                DuotoneGlyph(symbol: symbol, accent: tint, size: size)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .bold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(style == .mono && emphasis != nil ? AnyShapeStyle(emphasis!) : ink)
                    .shadow(color: style == .colour ? .black.opacity(0.22) : (style == .graphite ? tint.opacity(0.7) : .clear),
                            radius: style == .graphite ? size / 10 : size / 70, y: style == .colour ? size / 70 : 0)
            }
        }
    }
}

/// The app's own sections, each with art drawn for it rather than a stock symbol.
enum SectionArt {
    case today, runningNow, activity, worktrees, shell, loginItems, system, cron
    // Settings
    case general, interface, notifications, agents, ai, about
}

struct SectionIcon: View {
    let art: SectionArt
    var size: CGFloat = 22
    @Environment(\.colorScheme) private var scheme
    @AppStorage(IconStyle.key) private var style: IconStyle = .duotone

    var body: some View {
        if style == .duotone, let symbol = duotoneSymbol {
            TimelineView(.everyMinute) { context in
                let phase = DayPhase(context.date)
                TileArt(tint: .gray, size: size, style: style) { _ in
                    DuotoneGlyph(symbol: art == .today ? phase.symbol : symbol.name,
                                 accent: art == .today ? phase.color : symbol.accent, size: size)
                }
            }
        } else {
            drawn
        }
    }

    /// Duotone draws every section as a glyph on the same quiet box, with one accent each.
    private var duotoneSymbol: (name: String, accent: Color)? {
        switch art {
        case .today: ("sun.max.fill", .orange)
        case .runningNow: ("waveform.path.ecg", .green)
        case .activity: ("clock.arrow.trianglehead.counterclockwise.rotate.90", .indigo)
        case .worktrees: ("arrow.triangle.branch", .purple)
        case .shell: ("apple.terminal.fill", .green)
        case .loginItems: ("person.badge.clock.fill", .gray)
        case .system: ("gearshape.2.fill", .gray)
        case .cron: ("clock.fill", .gray)
        case .general: ("gearshape.fill", .gray)
        case .notifications: ("bell.badge.fill", .red)
        case .agents: ("cpu.fill", .teal)
        case .ai: ("sparkles", .purple)
        case .interface, .about: nil
        }
    }

    @ViewBuilder
    private var drawn: some View {
        switch art {
        case .today: sunrise
        case .runningNow: pulse
        case .shell: prompt
        case .interface: window
        case .activity: GlyphTile(symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90", tint: .indigo, size: size)
        case .worktrees: GlyphTile(symbol: "arrow.triangle.branch", tint: .purple, size: size)
        case .loginItems: GlyphTile(symbol: "person.badge.clock.fill", tint: .gray, size: size)
        case .system: GlyphTile(symbol: "gearshape.2.fill", tint: Color(white: 0.55), size: size)
        case .cron: GlyphTile(symbol: "clock.fill", tint: .brown, size: size)
        case .general: GlyphTile(symbol: "gearshape.fill", tint: Color(white: 0.55), size: size)
        case .notifications: GlyphTile(symbol: "bell.badge.fill", tint: .red, size: size)
        case .agents: GlyphTile(symbol: "cpu.fill", tint: .teal, size: size)
        case .ai: aiSpark
        case .about:
            AppIconImage().frame(width: size * 1.18, height: size * 1.18)
        }
    }

    /// The sky at this hour: a sun rising or setting on the horizon, high at midday, a moon at night.
    private var sunrise: some View {
        TimelineView(.everyMinute) { context in
            let phase = DayPhase(context.date)
            ZStack {
                if style == .colour {
                    let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    shape
                        .fill(LinearGradient(colors: phase.sky, startPoint: .top, endPoint: .bottom))
                        .overlay {
                            shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.24), location: 0),
                                                              .init(color: .clear, location: 0.52)],
                                                      startPoint: .top, endPoint: .bottom))
                        }
                        .overlay {
                            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom),
                                               lineWidth: max(0.5, size / 48))
                        }
                        .shadow(color: (phase.sky.last ?? .orange).opacity(0.35), radius: size / 14, y: size / 24)
                } else {
                    TileArt(tint: phase.color, size: size, style: style) { _ in EmptyView() }
                }
                Image(systemName: phase.symbol)
                    .font(.system(size: size * 0.5, weight: .bold))
                    .symbolRenderingMode(.monochrome)
                    .symbolRenderingMode(style == .duotone ? .palette : .monochrome)
                    .foregroundStyle(style == .mono ? AnyShapeStyle(.secondary)
                                     : (style == .colour ? AnyShapeStyle(.white) : AnyShapeStyle(phase.color)),
                                     style == .duotone ? AnyShapeStyle(DuotoneInk.base(scheme)) : AnyShapeStyle(phase.color))
                    .shadow(color: style == .colour ? .black.opacity(0.2) : .clear, radius: size / 60, y: size / 60)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: size, height: size)
        }
    }

    /// A heartbeat trace on a dark screen.
    private var pulse: some View {
        TileArt(tint: .green, size: size, style: style, prefersDark: true) { _ in
            Canvas { context, canvas in
                let w = canvas.width, h = canvas.height
                var trace = Path()
                let points: [(CGFloat, CGFloat)] = [(0.16, 0.55), (0.36, 0.55), (0.44, 0.3), (0.53, 0.75), (0.61, 0.45), (0.66, 0.55), (0.84, 0.55)]
                trace.move(to: CGPoint(x: w * points[0].0, y: h * points[0].1))
                for point in points.dropFirst() { trace.addLine(to: CGPoint(x: w * point.0, y: h * point.1)) }
                let ink: Color = style == .mono ? .secondary : Color(red: 0.35, green: 0.95, blue: 0.5)
                context.addFilter(.shadow(color: style == .mono ? .clear : ink.opacity(0.8), radius: w / 12))
                context.stroke(trace, with: .color(ink), style: StrokeStyle(lineWidth: max(1.2, w / 13), lineCap: .round, lineJoin: .round))
            }
        }
    }

    /// A shell prompt on a dark screen.
    private var prompt: some View {
        TileArt(tint: .green, size: size, style: style, prefersDark: true) { _ in
            HStack(alignment: .bottom, spacing: size * 0.04) {
                Image(systemName: "chevron.right")
                    .font(.system(size: size * 0.34, weight: .heavy))
                Capsule().frame(width: size * 0.26, height: max(1.5, size / 11))
                    .padding(.bottom, size * 0.04)
            }
            .foregroundStyle(style == .mono ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(red: 0.4, green: 0.95, blue: 0.55)))
            .shadow(color: style == .mono ? .clear : .green.opacity(0.7), radius: size / 12)
        }
    }

    /// A tiny window: traffic lights and two panes.
    private var window: some View {
        TileArt(tint: .gray, size: size, style: style, prefersDark: true) { _ in
            VStack(alignment: .leading, spacing: size * 0.07) {
                HStack(spacing: size * 0.05) {
                    Circle().fill(style == .mono ? Color.secondary : .red)
                    Circle().fill(style == .mono ? Color.secondary : .yellow)
                    Circle().fill(style == .mono ? Color.secondary : .green)
                }
                .frame(width: size * 0.36, height: size * 0.1)
                HStack(spacing: size * 0.06) {
                    RoundedRectangle(cornerRadius: size * 0.05).fill(paneInk.opacity(0.32)).frame(width: size * 0.2)
                    RoundedRectangle(cornerRadius: size * 0.05).fill(paneInk.opacity(0.18))
                }
                .frame(width: size * 0.56, height: size * 0.36)
            }
        }
    }

    /// Panes of the tiny window: white on a dark tile, dark on Duotone's white one.
    private var paneInk: Color { style == .duotone && scheme == .light ? .black : .white }

    /// The AI tile: a spark on a violet-to-pink gradient.
    private var aiSpark: some View {
        GlyphTile(symbol: "sparkles", tint: Color(red: 0.62, green: 0.36, blue: 0.95), size: size)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// A tool's logo on a tile in its brand colour: the colour says which tool, never how it is doing.
struct BrandTile: View {
    let brand: ToolBrand
    var size: CGFloat = 28
    @AppStorage(IconStyle.key) private var style: IconStyle = .duotone

    var body: some View {
        let colour = Color(hex: brand.hex)
        TileArt(tint: colour, size: size, style: style) { ink in
            Image(brand.assetName)
                .resizable()
                .renderingMode(.template)
                .aspectRatio(contentMode: .fit)
                .frame(width: size * 0.56, height: size * 0.56)
                .foregroundStyle(glyph(ink: ink, colour: colour))
        }
        .accessibilityLabel(brand.name)
    }

    private func glyph(ink: AnyShapeStyle, colour: Color) -> AnyShapeStyle {
        switch style {
        case .mono: return AnyShapeStyle(.secondary)
        case .duotone:
            // A logo has one ink: the accent, like every other icon.
            return ink
        case .graphite:
            // Very dark brands (Codex, Cursor, Vercel) glow white on graphite instead of disappearing.
            return brand.luminance < 0.2 ? AnyShapeStyle(.white) : AnyShapeStyle(colour.mix(with: .white, by: 0.15))
        case .colour:
            return brand.luminance > 0.72 ? AnyShapeStyle(Color.black.opacity(0.78)) : ink
        }
    }
}

/// A neutral tile for things no tool claims: a plain script, a folder, a worktree.
struct NeutralTile: View {
    let symbol: String
    var size: CGFloat = 28

    var body: some View { GlyphTile(symbol: symbol, tint: .gray, size: size) }
}

/// The two inks of the Duotone style.
enum DuotoneInk {
    /// The main stroke: the text colour, a touch softer than text.
    static func base(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(white: 0.94) : Color(white: 0.22) }
}

