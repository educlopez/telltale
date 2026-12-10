import AppKit
import SwiftUI

/// The desktop, blurred, behind the whole window: one surface under the sidebar and around the pane.
struct WindowBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AppAccent.key) private var hex = AppAccent.defaultHex

    var body: some View {
        let accent = AppAccent.color(hex: hex)
        ZStack {
            BehindWindowBlur()
            // A faint wash of the accent, so the glass reads as Telltale's own and follows the setting.
            LinearGradient(colors: scheme == .dark
                           ? [Color(white: 0.12).mix(with: accent, by: 0.08).opacity(0.55), Color(white: 0.08).opacity(0.6)]
                           : [Color.white.mix(with: accent, by: 0.1).opacity(0.5), Color(white: 0.96).opacity(0.4)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Scroll bars: thin ones that appear while scrolling, or whatever the Mac is set to.
enum ScrollBarStyle: String, CaseIterable, Identifiable {
    case thin, system

    var id: String { rawValue }
    static let key = "scrollBars"

    var title: LocalizedStringKey {
        switch self {
        case .thin: "Thin"
        case .system: "Follow System"
        }
    }
}

/// Applies the scroll bar choice to every scroll view in the window it sits in,
/// again whenever SwiftUI updates the view and whenever macOS changes its preferred style.
struct ScrollerStyler: NSViewRepresentable {
    let style: ScrollBarStyle
    /// Changes when the content changes, so new scroll views get the style too.
    let revision: AnyHashable

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.observe(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.style = style
        context.coordinator.apply(in: view)
    }

    @MainActor final class Coordinator {
        var style: ScrollBarStyle = .thin
        private weak var view: NSView?
        nonisolated(unsafe) private var observer: NSObjectProtocol?

        func observe(_ view: NSView) {
            self.view = view
            observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                                              object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply(in: self?.view) }
            }
        }

        func apply(in view: NSView?) {
            // After SwiftUI has laid out the new content.
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let root = view?.window?.contentView else { return }
                let target: NSScroller.Style = self.style == .thin ? .overlay : NSScroller.preferredScrollerStyle
                Self.walk(root) { scrollView in
                    if scrollView.scrollerStyle != target { scrollView.scrollerStyle = target }
                    if self.style == .thin { scrollView.autohidesScrollers = true }
                }
            }
        }

        private static func walk(_ view: NSView, _ body: (NSScrollView) -> Void) {
            if let scrollView = view as? NSScrollView { body(scrollView) }
            for subview in view.subviews { walk(subview, body) }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
