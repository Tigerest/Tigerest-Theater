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
        let safe = host.container.safeAreaLayoutGuide
        // A UIKit-embedded Qt view does not scroll the hosting window for
        // text input. Resize only for its own docked keyboard. Web sheets
        // and a floating iPad keyboard must leave the underlying page alone.
        keyboardLimit = canvas.bottomAnchor.constraint(lessThanOrEqualTo: host.container.keyboardLayoutGuide.topAnchor)
        let bottom = canvas.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: safe.topAnchor),
            bottom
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
        web.view.isUserInteractionEnabled = !presented
        web.view.accessibilityElementsHidden = presented
        stage.canvas.isUserInteractionEnabled = presented
        stage.canvas.accessibilityElementsHidden = !presented
        #endif
    }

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
            stage.canvas.removeFromSuperview()
            Self.owner = nil
        }
        #endif
        web = nil
        enabled = false
    }
}
