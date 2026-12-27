import UIKit
import WebKit
#if NATIVE_PAGES
import TigerestPages
#endif

/// One Qt scene per process. During a server switch the candidate WKWebView
/// loads in isolation. Its apiPromise waits for native settings queued until
/// activation. It cannot use the previous user's page or image store.
@MainActor final class QuickPageHost {
    private(set) var enabled = false
    private weak var web: WebHost?
    private var documentID: String?
    private var retiredDocumentID: String?
    #if NATIVE_PAGES
    private static let scene: TGNativePages? = TGNativePages()
    private static weak var owner: QuickPageHost?
    #if DEBUG
    private static var documents = 0
    #endif
    private var keyboardLimit: NSLayoutConstraint?
    private let shade = PageShade()
    private var stage: TGNativePages? { Self.owner === self ? Self.scene : nil }
    #endif

    func configure(requested: Bool) {
        close()
        #if NATIVE_PAGES
        enabled = requested && Self.scene != nil
        #endif
    }

    func activate(_ host: WebHost) {
        #if NATIVE_PAGES
        guard enabled, Self.owner !== self, let scene = Self.scene else { return }
        Self.owner?.close()
        Self.owner = self
        web = host
        let canvas = scene.canvas
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.accessibilityIdentifier = "library.quick"
        canvas.accessibilityContainerType = .semanticGroup
        // nativePages.js makes the document transparent over a Quick page.
        // Its independent banners, coach marks and notices still draw above it.
        host.container.insertSubview(canvas, belowSubview: host.view)
        // The web page has nothing outside the safe area. While one of its windows is open, the page behind
        // it must not go on beside the clock as if there were no window.
        shade.backgroundColor = host.container.backgroundColor; shade.isUserInteractionEnabled = false; shade.alpha = 0
        shade.translatesAutoresizingMaskIntoConstraints = false
        host.container.insertSubview(shade, aboveSubview: canvas)
        let edges = host.container.keyboardLayoutGuide
        // Without a keyboard this guide ends at the edge of the screen, not above the home indicator.
        edges.usesBottomSafeArea = false
        // A UIKit-embedded Qt view does not scroll the hosting window for
        // text input. Resize only for its own docked keyboard. Web sheets
        // and a floating iPad keyboard must leave the underlying page alone.
        keyboardLimit = canvas.bottomAnchor.constraint(lessThanOrEqualTo: edges.topAnchor)
        let bottom = canvas.bottomAnchor.constraint(equalTo: host.container.bottomAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: host.container.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: host.container.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: host.container.topAnchor),
            bottom,
            shade.leadingAnchor.constraint(equalTo: host.container.leadingAnchor),
            shade.trailingAnchor.constraint(equalTo: host.container.trailingAnchor),
            shade.topAnchor.constraint(equalTo: host.container.topAnchor),
            shade.bottomAnchor.constraint(equalTo: host.container.bottomAnchor)
        ])
        scene.outbound = { [weak self] json in self?.send(json) }
        scene.shown = { [weak self] visible in self?.show(visible) }
        scene.unhandledBack = { [weak self] in self?.web?.webBack() }
        scene.rendererFailed = { [weak self] in self?.web?.pageTransportFailed() }
        show(false)
        setPaused(host.libraryPaused)
        #endif
    }

    func receive(_ json: String, document: String, address: String) {
        #if NATIVE_PAGES
        guard enabled, let stage, let web, document != retiredDocumentID,
              documentID == nil || documentID == document else { return }
        #if DEBUG
        if documentID == nil { Self.documents += 1 }
        #endif
        documentID = document
        if !stage.receive(json, address: address) { web.pageTransportFailed() }
        #if DEBUG
        // What the stage holds, for the UI test of reloads: a page that has gone must leave nothing.
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") { stage.canvas.accessibilityValue = "页 \(Self.documents) · 元素 \(stage.itemCount)" }
        #endif
        #endif
    }

    private func send(_ json: String) {
        guard let documentID, let web else { return }
        web.view.callAsyncJavaScript("window.__tigerestPagesReceive?.(documentID, json)",
            arguments: ["documentID": documentID, "json": json],
            in: nil, in: .page, completionHandler: nil)
    }

    private func show(_ visible: Bool) {
        #if NATIVE_PAGES
        guard let stage, let web else { return }
        let presented = visible && documentID != nil
        // Keep the Qt surface behind translucent sheets. The shared stage
        // pauses its own animation while the player covers the library.
        if presented { web.view.endEditing(true) }
        else { stage.canvas.endEditing(true) }
        keyboardLimit?.isActive = presented
        shadeEdges(!presented && !stage.canvas.isHidden)
        web.view.isUserInteractionEnabled = !presented
        web.view.accessibilityElementsHidden = presented
        stage.canvas.isUserInteractionEnabled = presented
        stage.canvas.accessibilityElementsHidden = !presented
        #endif
    }

    #if NATIVE_PAGES
    private func shadeEdges(_ on: Bool) {
        guard (shade.alpha > 0) != on else { return }
        UIView.animate(withDuration: 0.2) { self.shade.alpha = on ? 1 : 0 }
    }
    #endif

    func back() -> Bool {
        #if NATIVE_PAGES
        if let stage, stage.canvas.isUserInteractionEnabled && !stage.canvas.isHidden { return stage.control("back") }
        #endif
        return false
    }

    func setPaused(_ value: Bool) {
        #if NATIVE_PAGES
        guard let stage else { return }
        _ = stage.control(value ? "pause" : "resume")
        #endif
    }

    func reset() {
        // A reload can reset twice (open and provisional navigation). A late
        // message from its old document must not claim the next handshake.
        if let documentID { retiredDocumentID = documentID }
        documentID = nil
        #if NATIVE_PAGES
        if let stage {
            _ = stage.control("reset")
            stage.canvas.isHidden = true
            show(false)
        }
        #endif
    }

    func close() {
        reset()
        #if NATIVE_PAGES
        if let stage {
            stage.outbound = nil
            stage.shown = nil
            stage.unhandledBack = nil
            stage.rendererFailed = nil
            keyboardLimit = nil
            stage.canvas.removeFromSuperview(); shade.removeFromSuperview()
            Self.owner = nil
        }
        #endif
        web = nil
        enabled = false
    }
}

#if NATIVE_PAGES
/// Covers what lies outside the web page: beside the clock and, on a phone lying down, beside the camera.
private final class PageShade: UIView {
    private let hole = CAShapeLayer()
    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(rect: bounds)
        let page = CGRect(x: safeAreaInsets.left, y: safeAreaInsets.top, width: bounds.width - safeAreaInsets.left - safeAreaInsets.right, height: bounds.height - safeAreaInsets.top)
        path.append(UIBezierPath(rect: page))
        hole.fillRule = .evenOdd; hole.path = path.cgPath; layer.mask = hole
    }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
}
#endif
