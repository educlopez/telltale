import SwiftUI

/// Light, dark, or whatever the Mac uses.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case auto, light, dark

    var id: String { rawValue }
    static let key = "appearance"

    var title: LocalizedStringKey {
        switch self {
        case .auto: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Sets the appearance for every window, the menu bar panel included.
    func apply() {
        #if DEBUG
        // `--dark` and `--light` (screenshots) win over the saved choice.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--dark") || arguments.contains("--light") { return }
        #endif
        switch self {
        case .auto: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// How the main window is built.
enum WindowStyle: String, CaseIterable, Identifiable {
    /// A translucent window with the content floating on it as a pane.
    case glass
    /// An opaque window, edge to edge.
    case classic

    var id: String { rawValue }
    static let key = "windowStyle"

    var title: LocalizedStringKey {
        switch self {
        case .glass: "Glass"
        case .classic: "Classic"
        }
    }
}

struct InterfaceSettings: View {
    @Bindable var store: AgentStore
    @AppStorage(AppearanceChoice.key) private var appearance: AppearanceChoice = .auto
    @AppStorage(WindowStyle.key) private var windowStyle: WindowStyle = .glass
    @AppStorage(IconStyle.key) private var iconStyle: IconStyle = .duotone
    @AppStorage(ScrollBarStyle.key) private var scrollBars: ScrollBarStyle = .thin

    var body: some View {
        Form {
            Section("Appearance") {
                AccentPicker()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Color scheme").font(.callout).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(AppearanceChoice.allCases) { choice in
                            ChoiceThumb(title: choice.title, isSelected: appearance == choice) {
                                appearance = choice
                            } art: {
                                MiniWindow(scheme: choice, style: windowStyle)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Window").font(.callout).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(WindowStyle.allCases) { style in
                            ChoiceThumb(title: style.title, isSelected: windowStyle == style) {
                                windowStyle = style
                            } art: {
                                MiniWindow(scheme: appearance, style: style)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Text("Glass floats the content on a translucent window. Classic is opaque, edge to edge.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section {
                HStack(spacing: 10) {
                    ForEach(IconStyle.allCases) { style in
                        ChoiceThumb(title: style.title, isSelected: iconStyle == style) {
                            iconStyle = style
                        } art: {
                            IconSample(style: style)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            } header: {
                Text("Icons")
            } footer: {
                Text("Duotone and Mono keep the box quiet; Mono also keeps colour for state alone: a failed routine, a browser left running.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Scroll bars", selection: $scrollBars) {
                    ForEach(ScrollBarStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Thin scroll bars appear only while you scroll. Follow System uses the setting in System Settings > Appearance.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Sidebar") {
                Toggle("Show routines installed by apps", isOn: $store.showThirdParty.animation(.smooth))
                Toggle(isOn: $store.showSystem.animation(.smooth)) {
                    Text("Show system routines")
                    Text("Agents and daemons in /Library, shown read-only.")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: appearance) { _, choice in choice.apply() }
        .animation(.smooth, value: appearance)
        .animation(.smooth, value: windowStyle)
        .animation(.smooth, value: iconStyle)
    }
}

/// A picture to pick, with its name under it, outlined in the accent colour when chosen.
private struct ChoiceThumb<Art: View>: View {
    let title: LocalizedStringKey
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let art: () -> Art

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                art()
                    .frame(width: 92, height: 62)
                    .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.1)),
                                          lineWidth: isSelected ? 2.5 : 0.5)
                    }
                Text(title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The dawn wallpaper behind the thumbnails.
private struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 1, green: 0.62, blue: 0.36), Color(red: 0.9, green: 0.32, blue: 0.52), Color(red: 0.36, green: 0.26, blue: 0.62)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A tiny Telltale window in a colour scheme and window style.
private struct MiniWindow: View {
    let scheme: AppearanceChoice
    let style: WindowStyle

    var body: some View {
        ZStack {
            Wallpaper()
            switch scheme {
            case .light: window(dark: false)
            case .dark: window(dark: true)
            case .auto:
                ZStack {
                    window(dark: false)
                    window(dark: true)
                        .mask {
                            GeometryReader { proxy in
                                Path { path in
                                    path.move(to: CGPoint(x: proxy.size.width * 0.62, y: 0))
                                    path.addLine(to: CGPoint(x: proxy.size.width, y: 0))
                                    path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                                    path.addLine(to: CGPoint(x: proxy.size.width * 0.38, y: proxy.size.height))
                                }
                            }
                        }
                }
            }
        }
    }

    private func window(dark: Bool) -> some View {
        let chrome = dark ? Color(white: 0.16) : Color(white: 0.97)
        let pane = dark ? Color(white: 0.24) : .white
        let line = dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                Circle().fill(.red)
                Circle().fill(.yellow)
                Circle().fill(.green)
            }
            .frame(width: 13, height: 4)
            HStack(spacing: 3) {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(0..<4) { _ in Capsule().fill(line).frame(height: 2.5) }
                }
                .frame(width: 13)
                Group {
                    if style == .glass {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(pane)
                            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                    } else {
                        Rectangle().fill(pane)
                            .overlay(alignment: .leading) { Rectangle().fill(line).frame(width: 0.5) }
                    }
                }
            }
        }
        .padding(4)
        .frame(width: 60, height: 40, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(style == .glass ? chrome.opacity(0.72) : chrome)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}

/// Three tiles drawn in an icon style.
private struct IconSample: View {
    let style: IconStyle

    var body: some View {
        ZStack {
            Rectangle().fill(.background.secondary)
            HStack(spacing: 5) {
                tile("externaldrive.fill", .blue)
                tile("doc.text.fill", .green)
                tile("exclamationmark.triangle.fill", .red)
            }
        }
    }

    private func tile(_ symbol: String, _ tint: Color) -> some View {
        TileArt(tint: tint, size: 22, style: style) { ink in
            if style == .duotone {
                DuotoneGlyph(symbol: symbol, accent: tint, size: 22)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(style == .mono && tint == .red ? AnyShapeStyle(Color.red) : ink)
            }
        }
    }
}

/// Every notification Telltale can send, in one place.
struct NotificationSettings: View {
    @Bindable var store: AgentStore

    var body: some View {
        Form {
            Section {
                NotificationRow(title: "A routine fails", detail: "When a run exits with an error, or launchd can’t start it.",
                                symbol: "exclamationmark.triangle.fill", tint: .red, isOn: $store.notifyOnFailure)
                NotificationRow(title: "A headless browser is left running", detail: "Up for 30 minutes, or keeping the display awake.",
                                symbol: "globe", tint: .orange, isOn: $store.notifyAboutBrowsers)
            } header: {
                Text("Routines and Running Now")
            }
            Section {
                NotificationRow(title: "A new hook", detail: "An agent added a hook that runs on its events.",
                                symbol: "bolt.fill", tint: .purple, isOn: $store.notifyNewHooks)
                NotificationRow(title: "A new routine", detail: "Something added a plist to ~/Library/LaunchAgents.",
                                symbol: "calendar.badge.plus", tint: .blue, isOn: $store.notifyNewLaunchAgents)
                NotificationRow(title: "A new MCP server", detail: "An agent can now reach another tool or service.",
                                symbol: "server.rack", tint: .teal, isOn: $store.notifyNewMCPServers)
            } header: {
                Text("What Agents Set Up")
            } footer: {
                Text("Telltale tells you on its next check after an agent or an installer adds one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Menu Bar") {
                Toggle(isOn: $store.warnAboutBrowsers) {
                    Text("Warn about headless browsers")
                    Text("The menu bar icon changes while one needs a look.")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: [store.notifyOnFailure, store.notifyAboutBrowsers, store.notifyNewHooks,
                       store.notifyNewLaunchAgents, store.notifyNewMCPServers]) { old, new in
            if zip(old, new).contains(where: { !$0 && $1 }) { Task { await store.requestNotificationPermission() } }
        }
    }
}

private struct NotificationRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    let tint: Color
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(tint.gradient))
                    .overlay { Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.switch)
    }
}
