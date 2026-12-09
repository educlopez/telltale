import AppKit
import SwiftUI

extension AgentHealth {
    var color: Color {
        switch self {
        case .running: .blue
        case .ok: .green
        case .failing, .broken: .red
        case .off: .secondary
        case .idle: .orange
        }
    }

    var symbol: String {
        switch self {
        case .running: "arrow.trianglehead.2.clockwise"
        case .ok: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        case .broken: "exclamationmark.triangle.fill"
        case .off: "pause.circle.fill"
        case .idle: "circle.dashed"
        }
    }
}

/// The routine's icon: the owning app's icon, or a tinted tile like the ones in System Settings.
struct AgentIcon: View {
    let definition: AgentDefinition
    var size: CGFloat = 28

    var body: some View {
        if let appPath = definition.appBundlePath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            GlyphTile(symbol: definition.symbol, tint: definition.tint, size: size)
        }
    }
}

/// An app-icon style tile: a lit gradient, a bright top edge like light catching glass,
/// and a white glyph with a hairline shadow so it reads on any colour.
struct GlyphTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.235, style: .continuous) }

    var body: some View {
        shape
            .fill(LinearGradient(colors: [tint.mix(with: .white, by: 0.28), tint, tint.mix(with: .black, by: 0.12)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                // A soft sheen on the upper half.
                shape
                    .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
            }
            .overlay {
                shape
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), .black.opacity(0.12)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: max(0.5, size / 56))
            }
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.22), radius: size / 80, y: size / 80)
            }
            .frame(width: size, height: size)
            .shadow(color: tint.opacity(0.28), radius: size / 10, y: size / 18)
    }
}

extension AgentDefinition {
    /// Outermost .app bundle the routine runs from, if any.
    var appBundlePath: String? {
        for path in [program, target] {
            guard let range = path.range(of: ".app/") else { continue }
            let bundle = String(path[..<range.lowerBound]) + ".app"
            if FileManager.default.fileExists(atPath: bundle) { return bundle }
        }
        return nil
    }

    private var glyph: RoutineGlyph? { RoutineGlyph.match(label: label, target: target) }

    /// The colour of what the routine does, or a stable colour from the system palette.
    var tint: Color {
        if let glyph { return glyph.hue.color }
        let palette: [Color] = [.blue, .indigo, .purple, .pink, .orange, .teal, .green, .mint, .cyan, .brown]
        let hash = label.unicodeScalars.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }

    /// What the routine does when its name says so; otherwise what starts it.
    var symbol: String {
        if let glyph { return glyph.symbol }
        if origin == .homebrew { return "mug.fill" }
        if triggers.keepAlive { return "infinity" }
        if !triggers.calendar.isEmpty { return "calendar" }
        if triggers.interval != nil { return "repeat" }
        if !triggers.watchPaths.isEmpty { return "eye.fill" }
        if triggers.runAtLoad { return "power" }
        return "gearshape.fill"
    }
}

/// Status as a symbol with a label, so it never relies on colour alone.
struct StatusSymbol: View {
    let health: AgentHealth

    var body: some View {
        Image(systemName: health.symbol)
            .foregroundStyle(health.color)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: health == .running)
            .accessibilityLabel(health.title)
            .help(health.title)
    }
}

/// A status capsule in Liquid Glass, tinted by health.
struct StatusBadge: View {
    let health: AgentHealth

    var body: some View {
        Label {
            Text(health.title).contentTransition(.interpolate)
        } icon: {
            StatusSymbol(health: health)
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(health.color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular.tint(health.color.opacity(0.18)), in: .capsule)
        .animation(.smooth, value: health)
    }
}

struct AgentRow: View {
    let item: AgentItem
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 10) {
            AgentIcon(definition: item.definition)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.definition.displayName)
                    .lineLimit(1)
                TimelineView(.everyMinute) { _ in
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(item.health.needsAttention ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                }
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.vertical, 3)
        .animation(.smooth, value: item.health)
        .opacity(item.health == .off ? 0.6 : 1)
    }

    @ViewBuilder
    private var trailing: some View {
        if isBusy || item.health == .running {
            ProgressView().controlSize(.small)
        } else if item.health.needsAttention {
            StatusSymbol(health: item.health)
        }
    }

    private var subtitle: String {
        switch item.health {
        case .failing, .broken: return item.health.title
        case .off: return "Off"
        case .running: return "Running"
        default:
            if let next = item.nextRun { return "Next " + next.formatted(.relative(presentation: .named)) }
            return ScheduleDescription.describe(item.definition.triggers)
        }
    }
}

extension RoutineGlyph.Hue {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .gray: .gray
        }
    }
}
