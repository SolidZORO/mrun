import AppKit
import MRunCore
import SwiftUI

struct TerminalPane: NSViewRepresentable {
    let session: TerminalSession?

    func makeNSView(context: Context) -> TerminalContainerView {
        let container = TerminalContainerView()
        container.show(session: session)
        return container
    }

    func updateNSView(_ container: TerminalContainerView, context: Context) {
        container.show(session: session)
    }
}

@MainActor
final class TerminalContainerView: NSView {
    private weak var shownSession: TerminalSession?

    override var isFlipped: Bool { true }

    func show(session: TerminalSession?) {
        if shownSession === session,
           session?.terminalView.superview === self {
            return
        }

        subviews.forEach { $0.removeFromSuperview() }
        shownSession = session

        guard let terminalView = session?.terminalView else { return }
        terminalView.frame = bounds
        terminalView.autoresizingMask = [.width, .height]
        addSubview(terminalView)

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
}
