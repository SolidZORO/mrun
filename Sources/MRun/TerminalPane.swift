import AppKit
import MRunCore
import SwiftUI

struct TerminalPane: NSViewRepresentable {
    let session: TerminalSession?
    var autoFocus: Bool = true
    var onActivate: (() -> Void)? = nil

    func makeNSView(context: Context) -> TerminalContainerView {
        let container = TerminalContainerView()
        container.show(session: session, autoFocus: autoFocus, onActivate: onActivate)
        return container
    }

    func updateNSView(_ container: TerminalContainerView, context: Context) {
        container.show(session: session, autoFocus: autoFocus, onActivate: onActivate)
    }
}

@MainActor
final class TerminalContainerView: NSView {
    private weak var shownSession: TerminalSession?
    private var autoFocus = true
    private var onActivate: (() -> Void)?
    private var clickMonitor: Any?

    override var isFlipped: Bool { true }

    func show(
        session: TerminalSession?,
        autoFocus: Bool = true,
        onActivate: (() -> Void)? = nil
    ) {
        self.onActivate = onActivate
        let sessionChanged = shownSession !== session
            || session?.terminalView.superview !== self
        let focusBecameActive = autoFocus && !self.autoFocus
        self.autoFocus = autoFocus

        if !sessionChanged {
            if focusBecameActive, let terminalView = session?.terminalView {
                focus(terminalView)
            }
            return
        }

        subviews.forEach { $0.removeFromSuperview() }
        shownSession = session

        guard let terminalView = session?.terminalView else { return }
        terminalView.frame = bounds
        terminalView.autoresizingMask = [.width, .height]
        addSubview(terminalView)

        if autoFocus {
            focus(terminalView)
        }
    }

    private func focus(_ terminalView: NSView) {
        DispatchQueue.main.async { [weak self, weak terminalView] in
            guard let self,
                  let terminalView,
                  terminalView.superview === self,
                  let window = self.window else { return }
            window.makeFirstResponder(terminalView)
        }
    }

    override func layout() {
        super.layout()
        subviews.forEach { $0.frame = bounds }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            removeClickMonitor()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeClickMonitor()
        } else {
            installClickMonitor()
        }
    }

    private func installClickMonitor() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self,
                      let window = self.window,
                      event.window === window else {
                    return
                }
                let location = self.convert(event.locationInWindow, from: nil)
                if self.bounds.contains(location) {
                    self.onActivate?()
                }
            }
            return event
        }
    }

    private func removeClickMonitor() {
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
    }
}
