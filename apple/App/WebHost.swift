import WebKit
import SwiftUI
import AppleCore
@MainActor final class WebHost: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
    unowned let model: AppModel
    let view: WKWebView
    let container = UIView()
    private let pages = QuickPageHost()
    private var pagesRequested = false
    private var pagesFailed = false
    private var committed = false
    private let version = AppVersion.current
    private var policy: BridgePolicy?
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var active: Bool
    private var backgrounded = false
    /// The library, or the page's settings window over a video.
    private var pageTakesBack: Bool { !libraryPaused || model.player.settingsShown && !backgrounded }
    /// The page has begun to show: a server that sends only its interface elsewhere must not lose one that works.
    var shown: Bool { committed }
    var libraryPaused: Bool { backgrounded || model.player.presented }
    private var queuedRequests: [BridgeRequest] = []
    private var selectionCompletion: CheckedContinuation<Void, Error>?
    private var selectionTimeout: Task<Void, Never>?
    private var keyboardObserver: NSObjectProtocol?
    init(model: AppModel, active: Bool = true) {
        self.active = active
        self.model = model
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: model.profiles.currentID)
        config.setURLSchemeHandler(AssetSchemeHandler(), forURLScheme: "tigerest")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        Self.allowFullRateRendering(config.preferences)
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(self, name: "tigerestNative")
        config.userContentController.add(self, name: "tigerestPages")
        view.navigationDelegate = self; view.uiDelegate = self
        view.isOpaque = false; view.backgroundColor = .clear
        // WebKit stays above Quick for notices. Its scroll and overscroll
        // backgrounds must also let the native page through during resize.
        view.scrollView.backgroundColor = .clear
        view.underPageBackgroundColor = .clear
        view.translatesAutoresizingMaskIntoConstraints = false
        // The container fills the window: native pages reach its edges. The web page keeps to the safe area.
        container.backgroundColor = UIColor(red: 16 / 255, green: 19 / 255, blue: 26 / 255, alpha: 1)
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor)
        ])
        // WebKit's own swipe rewound the page's history underneath Emby's router;
        // recognize the left edge of this scene (also in iPad Split View).
        // Delay only those touches until we know if this is a back gesture,
        // so edge taps and vertical scrolling still reach Quick and WebKit.
        view.allowsBackForwardNavigationGestures = false
        let edge = UIPanGestureRecognizer(target: self, action: #selector(swipeBack(_:)))
        edge.maximumNumberOfTouches = 1
        edge.delaysTouchesBegan = true
        edge.delegate = self
        container.addGestureRecognizer(edge)
        view.scrollView.panGestureRecognizer.require(toFail: edge)
        // iOS zooms into a focused field whose text is under 16 px and leaves the
        // page zoomed after the keyboard closes; return to the page's own scale.
        keyboardObserver = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let scroll = self?.view.scrollView, scroll.zoomScale > scroll.minimumZoomScale + 0.001 else { return }
                scroll.setZoomScale(scroll.minimumZoomScale, animated: true)
            }
        }
        view.customUserAgent = "Mozilla/5.0 (iPad; CPU OS 26_0 like Mac OS X) AppleWebKit/605.1.15 Version/26.0 Mobile/15E148 Safari/604.1 TigerestTheater/\(version)"
        #if DEBUG
        view.isInspectable = true
        #endif
        if active { activate() }
    }
    /// WebKit keeps page rendering updates near 60 fps by default, so script-driven
    /// motion ran at 57 fps on a 120 Hz iPad. Its feature switch lifts that to the
    /// display rate (113 fps measured). Not public API; without it the page stays at 60.
    private static func allowFullRateRendering(_ preferences: WKPreferences) {
        let featuresSelector = NSSelectorFromString("_features"), setSelector = NSSelectorFromString("_setEnabled:forFeature:")
        guard let features = (WKPreferences.self as AnyObject).perform(featuresSelector)?.takeUnretainedValue() as? [NSObject],
              preferences.responds(to: setSelector) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool, AnyObject) -> Void
        let setter = unsafeBitCast(preferences.method(for: setSelector), to: Setter.self)
        for feature in features where feature.value(forKey: "key") as? String == "PreferPageRenderingUpdatesNear60FPSEnabled" {
            setter(preferences, setSelector, false, feature)
        }
    }
    /// Page-owned back first (server choice, client menu, the poster flight back),
    /// then an open dialog, then Emby's router, which stops at the home page;
    /// the page's raw history was the app's own start page behind home.
    /// Signed out, the router's Back opens the server list once nothing is left
    /// behind the sign-in page (sessionNavigationPlugin.js), so it is asked then too.
    private static let backScript = """
    (() => {
        if (window.tigerestServerSelectionBack?.() || window.tigerestClientMenuBack?.() || window.TigerestHomeMotion?.handleNativeBack()) return true;
        if (document.querySelector('.dialogContainer .dialog')) { history.back(); return true; }
        const router = window.Emby?.Page;
        if (typeof router?.canGoBack !== 'function') return false;
        const manager = window.TigerestLibrarySearch?.instance?.connectionManager;
        if (router.canGoBack() || (manager && !manager.currentApiClient?.()?.isLoggedIn?.())) router.back();
        return true;
    })()
    """
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let x = touch.location(in: container).x
        return active && pageTakesBack && x >= 0 && x < container.safeAreaInsets.left + 16
    }
    /// Also a list of the page that scrolls sideways (the schedule) waits until the edge gesture has
    /// failed: WebKit gives each its own scroll view inside the page's.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer && other.view is UIScrollView && other.view?.isDescendant(of: view) == true
    }
    /// A page that handles touches itself (the tour, a dialog) must not take the way back: WebKit's
    /// recogniser for the page's touches would otherwise end this one. Its lists are told to wait above.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(other is UIPanGestureRecognizer)
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
        let velocity = pan.velocity(in: container)
        return velocity.x > abs(velocity.y)
    }
    @objc private func swipeBack(_ gesture: UIPanGestureRecognizer) {
        guard active, pageTakesBack, gesture.state == .ended, let host = gesture.view else { return }
        let moved = gesture.translation(in: host), speed = gesture.velocity(in: host)
        guard moved.x > abs(moved.y), moved.x > 60 || speed.x > 500 else { return }
        if pages.back() { return }
        webBack()
    }
    func webBack() {
        // A page of the server's own that a native page opened was reached without a touch in the web view, and
        // WebKit's way back may pass over such steps: the page's own router is asked first.
        view.evaluateJavaScript("(" + Self.backScript + ") || window.TigerestNativePages?.stepBack?.() === true") { [weak self] handled, _ in
            guard (handled as? Bool) != true, let view = self?.view, view.canGoBack else { return }
            view.goBack()
        }
    }
    func activate() {
        active = true
        model.bridge.output = { [weak self] in self?.emit($0) }
        model.settings.changed = { [weak self] section, value in
            guard let self else { return }
            self.model.bridge.emit("settings", "sectionValueUpdate", [.string(section), value])
            if section == "main", value["nativePages"].bool != self.pagesRequested {
                // Let the settings call return before replacing the document.
                Task { @MainActor [weak self] in self?.refreshPageMode() }
            }
        }
        if pages.enabled { pages.activate(self) }
        let pending = queuedRequests; queuedRequests.removeAll()
        for request in pending { dispatch(request) }
    }
    func playbackChanged(_ presented: Bool) {
        // A video ends typing; leaving the app for a password or a code does not.
        if presented { view.endEditing(true) }
        pages.setPaused(presented || backgrounded)
        if !presented, !openLostPage() { refreshPageMode() }
    }
    func backgroundChanged(_ value: Bool) {
        guard value != backgrounded else { return }
        backgrounded = value
        pages.setPaused(libraryPaused)
        if !value { _ = openLostPage() }
    }
    private func refreshPageMode() {
        guard active, model.web === self, !model.player.presented, let address = model.server,
              let url = view.url, Self.origin(url) == address.origin,
              pagesRequested != (model.settings.get("main", "nativePages").bool == true) else { return }
        open(address, target: url)
    }
    func pageTransportFailed() {
        guard !pagesFailed else { return }
        pagesFailed = true
        pagesRequested = false
        model.diagnostics.record("warning", "Qt Quick page transport unavailable; using web pages")
        view.evaluateJavaScript("window.TigerestMobilePages?.fail()")
        pages.close()
        if active { Task { @MainActor [weak self] in self?.refreshPageMode() } }
    }
    func loadForSelection(_ address: ServerAddress, mode: String, target: URL?) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                selectionCompletion = continuation
                selectionTimeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                    self?.completeSelection(.failure(URLError(.timedOut)))
                }
                open(address, mode: mode, target: target)
            }
            try Task.checkCancellation()
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelSelection() }
        }
    }
    func cancelSelection() {
        guard !active else { return }
        completeSelection(.failure(CancellationError()))
        close()
    }
    private func completeSelection(_ result: Result<Void, Error>) {
        selectionTimeout?.cancel(); selectionTimeout = nil
        let completion = selectionCompletion; selectionCompletion = nil
        completion?.resume(with: result)
    }
    private func resource(_ file: String) throws -> String {
        try String(contentsOf: Bundle.main.resourceURL!.appending(path: "Web/" + file), encoding: .utf8)
    }
    /// The app has ended this load itself. WebKit reports that a moment later, and it is not about the attempt that follows.
    private var stopped = false
    func stopLoading() { stopped = true; view.stopLoading() }
    func open(_ address: ServerAddress, mode: String? = nil, target: URL? = nil) {
        stopped = false
        resetPage()
        policy = BridgePolicy(origin: address.origin)
        do {
            var settings = model.settings.values
            pagesRequested = settings["main"]?["nativePages"]?.bool == true
            pages.configure(requested: pagesRequested && !pagesFailed)
            #if NATIVE_PAGES
            if pagesRequested && !pages.enabled {
                model.diagnostics.record("warning", "Qt Quick unavailable; using web pages")
            }
            #endif
            if active, pages.enabled { pages.activate(self) }
            if let mode {
                settings["main", default: [:]]["userWebClient"] = .string(address.baseURL.absoluteString)
                settings["main", default: [:]]["serverConnectionMode"] = .string(mode)
            }
            let manifest = try JSONDecoder().decode(JSONValue.self, from: Data(resource("manifest.json").utf8))
            // platform stays "ipad" for the shared scripts; devicePlatform names iOS on iPhone.
            let bootstrap: JSONValue = .object([
                "version": .string(version), "deviceName": .string(UIDevice.current.model), "platform": .string("ipad"), "mode": .string("desktop"),
                "devicePlatform": .string(UIDevice.current.userInterfaceIdiom == .phone ? "iOS" : "iPadOS"),
                "buildNumber": .string(AppVersion.buildNumber(Bundle.main.infoDictionary, revision: manifest["revision"].string)),
                "userAgent": .string(view.customUserAgent!), "scriptPath": .string("tigerest://bundle"), "mpvConfigMode": .string("embedded"), "mpvConfigDir": .string(UIDevice.current.model + " 应用内配置"),
                "settings": .object(settings.mapValues(JSONValue.object)), "sections": .array(model.settings.sections), "settingsDescriptions": .object(model.settings.descriptions),
                "capabilities": .object(["downloads": .bool(true), "nativePlayback": .bool(true), "nativePages": .bool(pages.enabled), "desktopWindowControls": .bool(false), "selfUpdate": .bool(false), "updateCheck": .bool(true), "rife": .bool(SettingsStore.nativeRifeAvailable), "nativeInterpolation": .bool(SettingsStore.nativeInterpolationAvailable)])
            ])
            let json = String(decoding: try JSONEncoder().encode(bootstrap), as: UTF8.self)
            var script = "(()=>{if(window!==window.top || location.origin!==\(String(decoding: try JSONEncoder().encode(address.origin), as: UTF8.self)))return;window.__tigerestBootstrap=\(json);\n"
            if pages.enabled { script += try resource("mobilePages.js") + "\n;" }
            script += try resource("ipadBridge.js")
            for file in manifest["scripts"].array ?? [] {
                guard let name = file.string else { continue }
                // The web wall also needs wallModel. All other native-only
                // scripts stay out when the setting or the Qt build is off.
                if !pages.enabled && ["nativePages.js", "homeModel.js", "workModel.js", "jellyfinPages.js"].contains(name) { continue }
                script += "\n;(function(){\n" + (try resource(name)) + "\n}).call(window);"
            }
            let css = String(decoding: try JSONEncoder().encode(resource("ipadResponsive.css")), as: UTF8.self)
            script += "\ndocument.addEventListener('DOMContentLoaded',()=>{const style=document.createElement('style');style.textContent=\(css);document.head.appendChild(style);});"
            script += try resource("ipadResponsive.js")
            if UIDevice.current.userInterfaceIdiom == .phone {
                // Phone widths: the Android layer condenses the header into a 更多 menu,
                // keeps the measured header height for page offsets and enlarges touch targets.
                let phoneCSS = String(decoding: try JSONEncoder().encode(resource("androidResponsive.css") + "\n" + resource("iphoneResponsive.css")), as: UTF8.self)
                script += "\ndocument.addEventListener('DOMContentLoaded',()=>{const style=document.createElement('style');style.textContent=\(phoneCSS);document.head.appendChild(style);document.documentElement.dataset.tigerestDevice='phone';});"
                script += "\n;(function(){\n" + (try resource("androidResponsive.js")) + "\n}).call(window);"
            }
            script += "\n})();"
            view.configuration.userContentController.removeAllUserScripts()
            view.configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            view.load(URLRequest(url: target ?? address.endpoint("web/index.html")))
        } catch {
            if active { model.error = "无法载入客户端界面资源" }
            else { completeSelection(.failure(error)) }
        }
    }
    private func resetPage() {
        committed = false
        pages.reset()
        if active { model.community.clear(); model.diagnostics.setScope("") }
        policy?.advancePage(); queuedRequests.removeAll()
        tasks.values.forEach { $0.cancel() }; tasks.removeAll()
    }
    func close() {
        completeSelection(.failure(CancellationError()))
        resetPage(); pages.close(); active = false; view.stopLoading()
        for name in ["tigerestNative", "tigerestPages"] {
            view.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
        view.navigationDelegate = nil
        keyboardObserver.map(NotificationCenter.default.removeObserver); keyboardObserver = nil
    }
    func emit(_ value: JSONValue) {
        guard let policy, let url = view.url, Self.origin(url) == policy.origin else { return }
        view.callAsyncJavaScript("window.__tigerestReceive?.(message)", arguments: ["message": value.foundation], in: nil, in: .page, completionHandler: nil)
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let origin = message.frameInfo.securityOrigin
        let port = origin.port == 0 ? "" : ":\(origin.port)"
        guard let policy, policy.allows(origin: "\(origin.protocol)://\(origin.host)\(port)", isMainFrame: message.frameInfo.isMainFrame) else { return }
        if message.name == "tigerestPages" {
            guard active, committed, pages.enabled, let url = view.url, Self.origin(url) == policy.origin,
                  let packet = message.body as? [String: String],
                  let document = packet["documentID"], !document.isEmpty, document.utf8.count <= 64,
                  let json = packet["json"], !json.isEmpty, json.utf16.count <= 60 * 1024 else { return }
            pages.receive(json, document: document, address: url.absoluteString)
            return
        }
        guard let text = message.body as? String, let request = try? BridgeRequest.decode(Data(text.utf8)) else { return }
        guard active else {
            guard queuedRequests.count < 256 else { cancelSelection(); return }
            queuedRequests.append(request); return
        }
        dispatch(request)
    }
    private func dispatch(_ request: BridgeRequest) {
        guard let policy else { return }
        let epoch = policy.epoch
        tasks[request.id]?.cancel()
        tasks[request.id] = Task { [weak self] in
            guard let self else { return }
            let response: JSONValue
            do { response = .object(["id": .number(Double(request.id)), "result": try await model.bridge.handle(request)]) }
            catch { response = .object(["id": .number(Double(request.id)), "error": .string((error as? CoreError)?.localizedDescription ?? (error as? MPVFailure)?.message ?? "客户端操作失败，请重试")]) }
            guard !Task.isCancelled, self.policy?.isCurrent(epoch) == true else { return }
            tasks[request.id] = nil; emit(response)
        }
    }
    static func origin(_ url: URL) -> String? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = ""; parts.query = nil; parts.fragment = nil
        return parts.string.flatMap { try? ServerAddress($0).origin }
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false else { decisionHandler(.allow); return }
        guard let url = action.request.url, Self.origin(url) == policy?.origin else {
            if !active { completeSelection(.failure(CoreError.invalidAddress)) }
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
            failed(!active && ServerPage.isShut(status: http.statusCode) ? ServerPage.shut : URLError(.badServerResponse)); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        resetPage()
        if active, !stopped { model.loading = true; model.connectionFailure = nil }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { committed = true; stopped = false }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let place = webView.url
        if active {
            model.pageOpened()
            // Asked of the page the web client starts with only: a picture or a file of the server's has no scripts either.
            guard let place, let server = model.server?.baseURL.absoluteString,
                  ServerHistory.canonicalAddress(place.absoluteString) == ServerHistory.canonicalAddress(server) else { return }
        }
        webView.evaluateJavaScript(ServerPage.ask) { [weak self] answer, _ in
            guard let self else { return }
            let empty = ServerPage.isEmpty(answer)
            if empty { model.diagnostics.record("error", "The server has no web page") }
            if !active { completeSelection(empty ? .failure(ServerPage.empty) : .success(())) }
            else if empty, view.url == place { model.pageFailed(ServerPage.empty, ServerPage.words) }
        }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(!active && ServerPage.isShut(error) ? ServerPage.shut : error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    private var lastTermination = -Double.infinity
    private var lostAt: URL?
    /// iOS takes the page's process when memory is short, mostly behind another app or a video. That is no
    /// fault of the network: the page the viewer was on is opened again once it is to be seen, and only a
    /// second end soon after is told.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let now = ProcessInfo.processInfo.systemUptime, before = lastTermination
        lastTermination = now
        let place = webView.url
        if active { model.player.pageGone() }
        resetPage()
        guard active, let address = model.server, let place, Self.origin(place) == address.origin else { failed(URLError(.unknown)); return }
        model.diagnostics.record("warning", "The page's process ended")
        guard !libraryPaused else { lostAt = place; return }
        // No video is on here, so this is music, which has its controls on the page: the new one would know nothing of it.
        if model.player.active { model.player.stop(notify: false) }
        guard now - before > 30 else { failed(URLError(.unknown)); return }
        open(address, target: place)
    }
    private func openLostPage() -> Bool {
        guard let place = lostAt, active, !libraryPaused, let address = model.server else { return false }
        lostAt = nil
        guard Self.origin(place) == address.origin else { return false }
        // Music has its controls on the page, and the new one would know nothing of it.
        if model.player.active { model.player.stop(notify: false) }
        open(address, target: place); return true
    }
    private func failed(_ error: Error) {
        if !active { completeSelection(.failure(error)); return }
        if stopped { return }
        model.loading = false
        if (error as NSError).code != NSURLErrorCancelled { model.pageFailed(error, "服务器页面加载失败，请检查地址和网络后重试。（\((error as NSError).code)）") }
    }
}
struct WebView: UIViewRepresentable {
    let host: WebHost
    func makeUIView(context: Context) -> UIView { host.container }
    func updateUIView(_ view: UIView, context: Context) {}
}
