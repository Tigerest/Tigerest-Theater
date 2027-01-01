import QtQuick
import Konvergo 1.0
import QtWebEngine
import QtWebChannel
import QtQuick.Window
import QtQuick.Controls
// WebEngine loads ControlsDelegates/FilePicker.qml dynamically. Keep this
// import explicit so deployment includes its QtQuick.Dialogs runtime.
import QtQuick.Dialogs
import Qt.labs.platform as Labs

Window
{
  id: mainWindow
  readonly property bool automatedTestWindow: {
    const args = Qt.application.arguments
    const profile = args.indexOf("--profile")
    return profile >= 0 && (args[profile + 1] === "Mac120HzProductionProbe" ||
                            args[profile + 1].startsWith("MessagesFixture"))
  }
  title: automatedTestWindow ? "大河影院 · 自动测试（临时窗口）" : "Tigerest Theater / 大河影院"
  objectName: "mainWindow"
  width: 1280
  height: 720
  minimumWidth: 213
  minimumHeight: 120
  visible: true
  color: "#000000"
  readonly property bool customTitleBarEnabled: components.system.isWindows
  flags: customTitleBarEnabled ? Qt.Window | Qt.FramelessWindowHint |
                                Qt.WindowSystemMenuHint | Qt.WindowMinimizeButtonHint |
                                Qt.WindowMaximizeButtonHint | Qt.WindowCloseButtonHint : Qt.Window
  readonly property int chromeHeight: windowChrome.barHeight

  WindowChrome {
    id: windowChrome
    objectName: "windowChrome"
    hostWindow: mainWindow
    videoActive: mainWindow.nativeVideoVisible
    enabled: mainWindow.customTitleBarEnabled
    anchors.fill: parent
    z: 1000
  }

  // Properties previously from KonvergoWindow
  property bool webDesktopMode: true
  property bool showDebugLayer: false
  property string debugInfo: ""
  property string videoInfo: ""
  property string webUrl: ""
  property bool startupCoverVisible: true
  // Keep WebEngine composited underneath the native GPU-Next host. Recreating
  // its scene texture after playback caused stale/duplicated library frames on
  // Windows. The libmpv Render API shares this QML scene, so its compatibility
  // path still hides WebEngine while the video item is active.
  property bool nativeVideoVisible: false
  property bool useUoscPlaybackUi: components.settings.value("mpv", "enableUosc")
  // Professional mode: the page draws tuning panels around its video area and
  // the native video shrinks into that area. Until the page has reported the
  // area the video keeps the whole window. The rectangle is in the web view's
  // own coordinates.
  property bool proModeActive: false
  property rect proVideoRect: Qt.rect(0, 0, 0, 0)
  readonly property bool proLayout: proModeActive && nativeVideoVisible && video.nativeGpuNext &&
                                    useUoscPlaybackUi && proVideoRect.width > 0 && proVideoRect.height > 0
  // The page's editing keys while it takes input; beside the video in
  // professional mode, only while the page itself has the keyboard.
  readonly property bool webShortcuts: web.enabled && (!proLayout || web.activeFocus)
  readonly property bool webInput: !nativeVideoVisible || !useUoscPlaybackUi || mainWindow.proLayout

  // The native pages lie over the web page, which goes on running and feeds them (NativePages.h).
  // Its own windows (settings, dialogs, menus) are still drawn by the page: then the view, whose
  // background is transparent, is raised above the native page. A toast is seen without taking input.
  readonly property bool nativePageShown: nativePages.covering && web.visible && !nativeVideoVisible
  // Under a native video it stays where it is, at rest and without input, as the web page does: it is there at once
  // when the video goes.
  readonly property bool nativePageUnder: nativePages.covering && nativeVideoVisible && video.nativeGpuNext
  readonly property bool webWindowOpen: nativePages.overlay.open === true
  readonly property bool nativePageActive: nativePageShown && !(webWindowOpen && nativePages.overlay.input !== false)
  readonly property bool webRaised: nativePageShown && webWindowOpen && !webStale
  // A view that was hidden (local files) shows its old picture for a frame or two when it comes back.
  property bool webStale: false
  Timer { id: webFresh; interval: 80; onTriggered: mainWindow.webStale = false }
  Connections {
    target: web
    function onVisibleChanged() {
      if (web.visible)
        return webFresh.restart()
      webFresh.stop()
      mainWindow.webStale = true
    }
  }
  readonly property bool webSpeaks: webRaised && nativePageActive
  readonly property bool loadErrorVisible: errorLabel.visible
  onNativePageShownChanged: if (nativePageShown) clearWebGround()
  onWebRaisedChanged: if (webRaised) clearWebGround()
  onWebSpeaksChanged: nativePages.letPointerThrough(web, webSpeaks)
  onNativePageActiveChanged: {
    if (nativePageActive)
      components.window.setCursorVisibility(true)
    if (!nativeVideoVisible)
      giveFocus()
  }

  property bool showSystemTrayIcon: webDesktopMode && components.system.isWindows &&
                                    components.settings.windowsTrayIcon

  signal reloadWebClient()

  Component.onCompleted: {
    if (components && components.settings) {
      webUrl = components.settings.getWebClientUrl(webDesktopMode)
    }
  }

  onClosing: function(close) {
    if (showSystemTrayIcon) {
      // Minimize to tray on close.
      close.accepted = false
      mainWindow.hide()
    } else if (components.system.isWindows) {
      // An accepted close destroys the host HWND before mpv can release its VO.
      close.accepted = false
      components.system.exit()
    }
  }

  function toggleFullscreen() {
    components.window.setFullScreen(!components.window.isFullScreen())
  }

  function toggleDebug() {
    showDebugLayer = !showDebugLayer
  }

  function setFullScreen(enable) {
    components.window.setFullScreen(enable)
  }

  function minimizeWindow() {
    components.window.minimize()
  }

  function restoreWindow() {
    components.window.raiseWindow()
  }

  function runWebAction(action)
  {
    if (mainWindow.webDesktopMode)
      web.triggerWebAction(action)
  }

  // Chromium keeps the colour the document had at its first paint as an opaque ground behind it, even
  // after the document has become transparent. Only a change of this property clears it: the first
  // colour is a transparent one too, unequal for Qt and the same for Chromium.
  function clearWebGround() {
    web.backgroundColor = Qt.rgba(0.001, 0, 0, 0)
    web.backgroundColor = "transparent"
  }

  // The ring round a work is there again if the keyboard had put it there.
  function giveFocus() {
    if (startWaits)
      return loadingSign.forceActiveFocus()
    if (!nativePageActive)
      return web.forceActiveFocus()
    nativeStage.forceActiveFocus()
    markFocus()
  }
  // Qt gives it back by itself when the stage is enabled again, which may come after the call above, and once more
  // when the window becomes the active one.
  function markFocus() {
    if (stageMarked && "focusReason" in activeFocusItem)
      activeFocusItem.focusReason = Qt.TabFocusReason
  }
  readonly property bool stageMarked: nativeStage.activeFocus && !!nativeStage.item && nativeStage.item.marked === true
  readonly property bool ringLost: stageMarked && !!activeFocusItem && activeFocusItem.focusReason === Qt.ActiveWindowFocusReason
  onRingLostChanged: if (ringLost) markFocus()

  function askStage(name, argument) {
    const stage = nativeStage.item
    return !!stage && typeof stage[name] === "function" && stage[name](argument) === true
  }

  // A film that was asked for and has no picture yet: the way back ends the wait instead of leaving the page.
  readonly property bool startWaits: loadingSign.starting && !nativeVideoVisible
  function leaveStart() {
    return startWaits && components.player.leaveStart()
  }
  // The keys and clicks of that time are not for the page, which is not seen.
  onStartWaitsChanged: {
    if (startWaits)
      loadingSign.forceActiveFocus()
    else if (!nativeVideoVisible)
      giveFocus()
  }

  // The one way back from a native page, for Esc, Backspace, Alt+Left and the Back of a mouse, keyboard
  // or remote: something open in it, then Emby's router. A web page has the view's history, as ever.
  function goBack() {
    if (leaveStart())
      return
    if (!nativePageActive)
      webBack()
    else if (!askStage("handleBack"))
      nativePages.call("back", {}, function(ok, result) {
        if (!ok && result.code === "unavailable")
          webBack()
      })
  }

  // Chromium's own Back leaves out every page that was opened without a click in the web page. Those a
  // native page opened are all like that: it would leave Emby. The page's own history has no such rule.
  function webBack() {
    if (nativePages.connected)
      web.runJavaScript("history.back()")
    else
      web.goBack()
  }
  function goForward() {
    if (nativePages.connected)
      web.runJavaScript("history.forward()")
    else
      web.goForward()
  }

  function openSearch() {
    if (!askStage("hostAction", "search"))
      nativePages.call("open", {to: "search"})
  }

  // Keys that no item of the native page took.
  function nativeKey(event) {
    const input = mainWindow.activeFocusItem
    const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
    if (event.isAutoRepeat)
      return false
    if (event.key === Qt.Key_Escape ||
        (event.key === Qt.Key_Backspace && plain && !(input && "cursorPosition" in input)))
      goBack()
    else if (event.text === "/" && plain)
      openSearch()
    else
      return false
    return true
  }

  function zoomPage(step) {
    if (components.settings.allowBrowserZoom())
      web.zoomFactor = Math.max(0.25, Math.min(5, Math.round((web.zoomFactor + step) * 100) / 100))
  }

  function updateStartupCover() {
    if (nativePageReady || (startupCoverDue && !(nativePagePending && startupCoverLimit.running)))
      startupCoverVisible = false
  }

  Action
  {
    enabled: mainWindow.webDesktopMode
    shortcut:
    {
      if (components.system.isMacos) return "Ctrl+Meta+F"
      return "F11"
    }
    onTriggered: mainWindow.toggleFullscreen()
  }

  Action
  {
    shortcut: "Alt+Return"
    enabled:
    {
      if (mainWindow.webDesktopMode && components.system.isWindows)
        return true;
      return false;
    }
    onTriggered: mainWindow.toggleFullscreen()
  }

  Action
  {
    enabled: mainWindow.webDesktopMode
    shortcut: StandardKey.Close
    onTriggered: mainWindow.close()
  }

  Action
  {
    enabled: mainWindow.webDesktopMode
    shortcut: {
      if (components.system.isMacos) return "Ctrl+M";
      return "Meta+Down";
    }
    onTriggered: mainWindow.minimizeWindow()
  }

  Action
  {
    enabled: components.system.isWindows
    shortcut: "Alt+F4"
    onTriggered: components.system.exit()
  }

  Action
  {
    enabled: mainWindow.webDesktopMode
    shortcut: components.system.isWindows ? "Ctrl+Q" : StandardKey.Quit
    onTriggered: components.system.exit()
  }

  Action
  {
    shortcut: "Ctrl+Shift+D"
    enabled: mainWindow.webDesktopMode
    onTriggered: mainWindow.toggleDebug()
  }

  // The page's editing and history keys, only while the page takes input. A
  // window shortcut takes the key press before the focused item sees it, so
  // while uosc owns playback these stayed with the disabled page: Ctrl+V never
  // reached uosc's search box and mpv saw the key release alone.
  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Copy
    onTriggered: runWebAction(WebEngineView.Copy)
    id: action_copy
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Cut
    onTriggered: runWebAction(WebEngineView.Cut)
    id: action_cut
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Paste
    onTriggered: runWebAction(WebEngineView.Paste)
    id: action_paste
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.SelectAll
    onTriggered: runWebAction(WebEngineView.SelectAll)
    id: action_selectall
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Undo
    onTriggered: runWebAction(WebEngineView.Undo)
    id: action_undo
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Redo
    onTriggered: runWebAction(WebEngineView.Redo)
    id: action_redo
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Back
    onTriggered: mainWindow.goBack()
    id: action_back
  }

  Action
  {
    enabled: mainWindow.webShortcuts
    shortcut: StandardKey.Forward
    onTriggered: mainWindow.goForward()
    id: action_forward
  }

  Action
  {
    enabled: mainWindow.webDesktopMode
    shortcut: "Ctrl+0"
    onTriggered: web.zoomFactor = 1.0
  }

  Action
  {
    enabled: mainWindow.startWaits
    shortcut: "Escape"
    onTriggered: mainWindow.leaveStart()
  }

  // What the web page does for these keys while it has the keyboard.
  // On the Mac the standard key is Cmd+Left too, which goes to the start of the line in a field.
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: Qt.platform.os === "osx" ? "Ctrl+[" : StandardKey.Back; onTriggered: mainWindow.goBack() }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: StandardKey.Forward; onTriggered: mainWindow.goForward() }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "Ctrl+,"; onTriggered: nativePages.call("ui", {open: "settings"}) }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "Ctrl+O"; onTriggered: nativePages.call("ui", {open: "localFiles"}) }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "F5"; onTriggered: mainWindow.reloadWebClient() }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "Ctrl+="; onTriggered: mainWindow.zoomPage(0.1) }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "Ctrl++"; onTriggered: mainWindow.zoomPage(0.1) }
  Action { enabled: mainWindow.nativePageActive && !mainWindow.startWaits; shortcut: "Ctrl+-"; onTriggered: mainWindow.zoomPage(-0.1) }

  WebChannel
  {
    id: webChannelObject
  }

  Binding
  {
    target: web
    property: "zoomFactor"
    value: 1.0
    when: !components.settings.allowBrowserZoom()
  }

  Timer
  {
    id: startupCoverTimer
    interval: 500
    repeat: false
    onTriggered: {
      mainWindow.startupCoverDue = true
      mainWindow.updateStartupCover()
    }
  }

  // The first page may be a native one: the cover then stays until that has something to show.
  property bool startupCoverDue: false
  readonly property bool nativePageReady: nativePageShown && (!nativeStage.item || nativeStage.item.ready !== false)
  readonly property bool nativePagePending: nativePages.expected && !nativePageReady && /^https?:/.test(web.url.toString())
  onNativePageReadyChanged: updateStartupCover()
  onNativePagePendingChanged: updateStartupCover()

  Timer
  {
    id: startupCoverLimit
    interval: 2500
    onTriggered: mainWindow.updateStartupCover()
  }

  Binding { target: nativePages; property: "active"; value: mainWindow.nativePageActive }
  Binding
  {
    target: nativePages
    property: "blocked"
    value: mainWindow.proLayout || mainWindow.loadErrorVisible ||
           (mainWindow.nativeVideoVisible && !mainWindow.useUoscPlaybackUi)
  }

  Connections
  {
    target: nativePages
    // The scripts decide once per document who draws; the setting's note is still readable meanwhile.
    function onEnabledChanged()
    {
      if (/^https?:/.test(web.url.toString()))
        nativePagesSwitched.restart()
    }
  }

  Timer
  {
    id: nativePagesSwitched
    interval: 600
    onTriggered: mainWindow.reloadWebClient()
  }

  Connections
  {
    target: components.input
    // One receiver at a time: native/inputPlugin.js leaves these actions alone while a native page is active.
    function onHostInput(actions)
    {
      if (mainWindow.startWaits) {
        if (actions.includes("back") || actions.includes("stop"))
          mainWindow.leaveStart()
        return
      }
      if (!mainWindow.nativePageActive)
        return
      for (const action of actions) {
        if (action === "back")
          mainWindow.goBack()
        else if (action === "search")
          mainWindow.openSearch()
        else if (nativePages.hostActions.includes(action) && !mainWindow.askStage("hostAction", action) && action === "home")
          nativePages.call("open", {to: "home"})
      }
    }
  }

  Connections
  {
    target: components.player
    function onStartSignChanged(said)
    {
      loadingSign.tell(said)
    }
    function onStartBlackChanged(black, ms)
    {
      loadingSign.start(black, ms)
    }
    function onWindowVisible(visible)
    {
      // It is said more than once for one playback: the focus stays where it went the first time.
      if (!visible && !mainWindow.nativeVideoVisible)
        return
      mainWindow.nativeVideoVisible = visible
      if (visible && mainWindow.useUoscPlaybackUi) {
        // libmpv and uosc own input while the continuously composited Emby page
        // remains ready underneath the native video host.
        video.forceActiveFocus()
      } else {
        mainWindow.giveFocus()
      }
    }
    function onProLayoutChanged(active, x, y, w, h)
    {
      // The page reports CSS pixels. Its zoom factor has no change signal to
      // bind to; a zoom change resizes the page's video area, which reports again.
      const zoom = web.zoomFactor
      mainWindow.proVideoRect = Qt.rect(x * zoom, y * zoom, w * zoom, h * zoom)
      mainWindow.proModeActive = active
      // Leaving the mode while the page had the keyboard: uosc owns input again.
      if (!active && mainWindow.nativeVideoVisible && mainWindow.useUoscPlaybackUi)
        video.focusNativeHost()
    }
    function onProFocusRequested(toVideo)
    {
      if (!mainWindow.proLayout)
        return
      if (toVideo) {
        video.focusNativeHost()
      } else {
        mainWindow.requestActivate()
        web.forceActiveFocus()
      }
    }
  }

  MpvVideoItem
  {
    id: video
    objectName: "video"
    visible: mainWindow.nativeVideoVisible
    enabled: mainWindow.nativeVideoVisible && mainWindow.useUoscPlaybackUi
    z: 200
    focus: mainWindow.nativeVideoVisible && mainWindow.useUoscPlaybackUi
    // The video keeps every key, Tab too. In professional mode Tab would go from the last control of the page to it, and
    // there is no way back with the keyboard.
    activeFocusOnTab: Qt.platform.os !== "osx"

    onFullscreenRequested: function(fullscreen) {
      // MPV reports its initial fullscreen=false before any video is shown.
      // Hidden playback must not override the library's startup preference.
      if (mainWindow.nativeVideoVisible)
        components.window.setFullScreen(fullscreen)
    }

    // The page's video area in scene coordinates (professional mode).
    readonly property real proLeft: web.x + mainWindow.proVideoRect.x
    readonly property real proTop: web.y + mainWindow.proVideoRect.y
    readonly property real proRight: proLeft + mainWindow.proVideoRect.width
    readonly property real proBottom: proTop + mainWindow.proVideoRect.height

    // Keep native GPU-Next's child HWND clear of the QML resize handles.
    width: mainWindow.contentItem.width - windowChrome.resizeInset * 2
    height: mainWindow.proLayout
            ? Math.max(1, Math.min(proBottom, mainWindow.contentItem.height - windowChrome.resizeInset) -
                          Math.max(proTop, mainWindow.chromeHeight))
            : mainWindow.contentItem.height - mainWindow.chromeHeight - windowChrome.resizeInset
    anchors.left: mainWindow.contentItem.left
    anchors.right: mainWindow.contentItem.right
    anchors.leftMargin: mainWindow.proLayout ? Math.max(proLeft, windowChrome.resizeInset) : windowChrome.resizeInset
    anchors.rightMargin: mainWindow.proLayout
                         ? Math.max(mainWindow.contentItem.width - proRight, windowChrome.resizeInset)
                         : windowChrome.resizeInset
    anchors.top: mainWindow.contentItem.top
    anchors.topMargin: mainWindow.proLayout ? Math.max(proTop, mainWindow.chromeHeight) : mainWindow.chromeHeight

    Component.onCompleted: {
      console.log("MpvVideoItem size:", width, "x", height, "visible:", visible)
    }
    onWidthChanged: console.log("MpvVideoItem width changed:", width)
    onHeightChanged: console.log("MpvVideoItem height changed:", height)
  }

  WebEngineView
  {
    id: web
    objectName: "web"
    width: mainWindow.width
    y: mainWindow.chromeHeight
    height: mainWindow.height - mainWindow.chromeHeight
    z: mainWindow.webRaised ? 160 : 100
    visible: video.nativeGpuNext || !mainWindow.nativeVideoVisible || !mainWindow.useUoscPlaybackUi
    enabled: mainWindow.webInput && !mainWindow.nativePageActive
    backgroundColor: "transparent"

    webChannel: webChannelObject
    settings.errorPageEnabled: false
    settings.localContentCanAccessRemoteUrls: true
    settings.localContentCanAccessFileUrls: true
    settings.allowRunningInsecureContent: true
    settings.playbackRequiresUserGesture: false
    profile.httpUserAgent: components.system.getUserAgent()
    profile.httpCacheType: WebEngineProfile.DiskHttpCache
    url: mainWindow.webUrl
    focus: true
    property string currentHoveredUrl: ""
    property var serverSelection: null
    // The former server is the one to use again, and another can be chosen.
    function endServerSelection() {
      const pending = serverSelection;
      serverSelection = null;
      hostSettings.setValue("main", "userWebClient", pending.previousAddress);
      hostSettings.setValue("main", "serverConnectionMode", pending.previousMode);
      if (pending.remembered)
        hostSettings.setValue("main", "knownServers", pending.previousServers);
    }
    // Many a shared server answers its interface only and keeps its web page shut: with one of these, or with a page that
    // has nothing in it. Its interface has just answered when this is asked.
    function keptShut(code) { return code === 403 || code === 404 || code === 410 || code === -324 /* closed without a word */; }
    // The pages of Emby and Jellyfin are made by scripts. One that only leads on to another page may still get there.
    readonly property string hasPage: "Boolean(document.scripts.length || document.querySelector('meta[http-equiv=refresh i], iframe, frame'))"
    function rollbackServerSelection(problem) {
      if (!serverSelection) return;
      // At the start it is the server in use that is opened. Its own card says it then.
      const plain = function(address) { return String(address).replace(/\/$/, ""); };
      if (problem && plain(serverSelection.server) === plain(serverSelection.previousAddress))
        problem += "-here";
      endServerSelection();
      // With error pages disabled, failures before commit leave the chooser
      // document in place. Unlock it rather than going back past it.
      components.system.markServerSelectionError(problem || true);
      web.stop();
      web.runJavaScript("Boolean(window.tigerestServerSelectionFailed?.(" + JSON.stringify(problem || "") + "))", function(handled) {
        if (handled) components.system.takeServerSelectionError();
        else web.goBack();
      });
    }
    onLinkHovered: function(hoveredUrl)
    {
      web.currentHoveredUrl = hoveredUrl;
    }
    profile.persistentCookiesPolicy: WebEngineProfile.AllowPersistentCookies
    profile.offTheRecord: false
    profile.storageName: "TigerestTheaterStorage"

    Component.onCompleted:
    {
      // The QML setting was added in Qt 6.8. Older Linux runtimes must still
      // parse this view; newer runtimes opt into animated wheel/CSS scrolling.
      if (typeof settings.scrollAnimatorEnabled !== "undefined")
        settings.scrollAnimatorEnabled = true
      console.log("WebEngineView size:", width, "x", height, "backgroundColor:", backgroundColor)
      forceActiveFocus()
      mainWindow.reloadWebClient.connect(reload)
      // Remote pages cannot navigate to bundled files. Keep this fixed native
      // destination separate from the external URL API and retain Back/Cancel.
      components.system.serverSettingsRequested.connect(function() {
        web.url = "qrc:///web-client/extension/find-webclient.html?choose=1";
      })
      components.system.serverSelectionFinished.connect(function(server, mode, target, history) {
        if (web.serverSelection) return;
        web.serverSelection = {
          server: server, target: target, started: false, history: history,
          previousAddress: components.settings.value("main", "userWebClient"),
          previousMode: components.settings.value("main", "serverConnectionMode"),
          previousServers: components.settings.value("main", "knownServers"), remembered: false
        };
        // Pages may not write these (SettingsComponent::setValue); the client does, through hostSettings.
        hostSettings.setValue("main", "userWebClient", server);
        hostSettings.setValue("main", "serverConnectionMode", mode);
        web.url = target;
      })

      // Handle CSP workaround from C++
      components.system.pageContentReady.connect(function(html, finalUrl, hadCSP) {
        if (hadCSP) {
          console.log("CSP workaround: navigating to", finalUrl);
          web.url = finalUrl;
        }
      })

      var nativeshell =
      {
        sourceCode: components.system.getNativeShellScript(),
        injectionPoint: WebEngineScript.DocumentCreation,
        worldId: WebEngineScript.MainWorld
      }

      var webAppearance =
      {
        sourceCode: components.system.getWebAppearanceScript(),
        injectionPoint: WebEngineScript.DocumentCreation,
        worldId: WebEngineScript.ApplicationWorld
      }

      web.userScripts.collection = [ webAppearance, nativeshell ];
    }

    onLoadingChanged: function(loadingInfo)
    {
      // we use a timer here to switch to the webview since
      // it take a few moments for the webview to render
      // after it has loaded.
      //
      unsureLoad.stop()
      if (loadingInfo.status == WebEngineView.LoadStartedStatus)
      {
        if (web.serverSelection && loadingInfo.url.toString() === web.serverSelection.target)
          web.serverSelection.started = true;
        // The covered document hides its content; if nothing replaces it, only the error is left to see.
        errorLabel.alone = errorLabel.alone || nativePages.covering || mainWindow.startupCoverVisible;
        web.processEnded = false;
        nativePages.pageLeaving();
        // Who asked the server for a film is gone.
        components.player.expectPlayback(false);
        // The server just chosen has been asked already, and goes back to the chooser when its page fails.
        addressPage.started(web.serverSelection ? "" : loadingInfo.url);
        console.log("WebEngineLoadRequest starting: " + loadingInfo.url);
      }
      else if (loadingInfo.status == WebEngineView.LoadSucceededStatus)
      {
        web.loaded(loadingInfo.url.toString());
      }
      else if (loadingInfo.status == WebEngineView.LoadStoppedStatus)
      {
        errorLabel.alone = false
        addressPage.left();
        nativePages.pageStayed();
      }
      else if (loadingInfo.status == WebEngineView.LoadFailedStatus)
      {
        console.log("WebEngineLoadRequest failure: " + loadingInfo.url + " error code: " + loadingInfo.errorCode);
        // With the page's process its load ends too; what is told of that says nothing new.
        if (loadingInfo.errorCode === 0) {
          if (web.processEnded)
            return;
          addressPage.left();
          unsureLoad.asked = 0
          unsureLoad.start()
        }
        else {
          if (!web.serverSelection)
            addressPage.failed(loadingInfo.url, loadingInfo.errorCode);
          web.failed(loadingInfo.errorString + " [" + loadingInfo.errorCode + "]", web.keptShut(loadingInfo.errorCode) ? "no-page" : "");
        }
      }
    }

    function loaded(address) {
      // Loaded once more while a slow server was still awaited (F5): this is the chooser again, not that server.
      if (web.serverSelection && web.serverSelection.started && !/^https?:/.test(address))
        web.endServerSelection();
      if (web.serverSelection && web.serverSelection.started && address === web.url.toString()) {
        // Only a loaded server page becomes a remembered server.
        const selection = web.serverSelection;
        if (selection.history) {
          hostSettings.setValue("main", "knownServers", selection.history);
          selection.remembered = true;
        }
        web.serverSelection = null;
        web.runJavaScript(web.hasPage, function(there) {
          if (web.serverSelection) return;
          if (there !== false) {
            web.history.clear();
            return;
          }
          console.warn("The server has no web page: what it sent is empty.");
          web.serverSelection = selection;
          web.rollbackServerSelection("no-page");
        });
      }
      addressPage.loaded();
      console.log("WebEngineLoadRequest success: " + address);
      // Let the first composed web frame replace the startup cover instead
      // of briefly exposing Emby's blue loading canvas.
      errorLabel.visible = false
      errorLabel.alone = false
      if (mainWindow.startupCoverVisible) {
        startupCoverTimer.restart()
        startupCoverLimit.restart()
      }
    }

    function failed(details, problem) {
      if (web.serverSelection && web.serverSelection.started) {
        web.rollbackServerSelection(problem);
        return;
      }
      mainWindow.startupCoverVisible = false
      errorLabel.visible = true
      errorLabel.crashed = false
      errorLabel.rest = "<br><br>错误详情：<pre>" +
                        details + "</pre><br><br>" +
                        "Provide the <a target='_blank' href='file://"+ components.system.logFilePath + "'>logfile</a> as well."
    }

    property double lastProcessEnd: 0
    property bool processEnded: false
    onRenderProcessTerminated: function(terminationStatus, exitCode)
    {
      if (terminationStatus === WebEngineView.NormalTerminationStatus)
        return;
      console.warn("The web page's process ended, status " + terminationStatus + ", exit code " + exitCode);
      nativePages.pageLeaving();
      components.player.expectPlayback(false);
      unsureLoad.stop();
      addressPage.left();
      processEnded = true;
      const again = Date.now() - lastProcessEnd < 60000;
      lastProcessEnd = Date.now();
      if (!again) {
        Qt.callLater(web.reload);
        return;
      }
      if (web.serverSelection && web.serverSelection.started) {
        web.rollbackServerSelection();
        return;
      }
      mainWindow.startupCoverVisible = false
      errorLabel.alone = true
      errorLabel.crashed = true
      errorLabel.visible = true
    }

    onNewWindowRequested:
    {
      if (request.userInitiated)
      {
        console.log("Opening external URL: " + web.currentHoveredUrl)
        components.system.openExternalUrl(web.currentHoveredUrl)
      }
    }

    onFullScreenRequested:
    {
      console.log("Request fullscreen: " + request.toggleOn)
      components.window.setFullScreen(request.toggleOn)
      request.accept()
    }

    onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID)
    {
      components.system.jsLog(level, sourceID + ":" + lineNumber + " " + message);
    }

    onCertificateError: function(error)
    {
      console.log(error.url + " :" + error.description + error.error)
      if (components.settings.ignoreSSLErrors()) {
        error.acceptCertificate()
      }
    }
  }

  Loader
  {
    id: nativeStage
    objectName: "nativePages"
    z: 150
    y: mainWindow.chromeHeight
    width: mainWindow.width
    height: mainWindow.height - mainWindow.chromeHeight
    source: nativePages.enabled ? nativePages.stage : ""
    enabled: mainWindow.nativePageActive
    onEnabledChanged: if (enabled) mainWindow.markFocus()
    opacity: 0
    visible: opacity > 0 && web.visible && (!mainWindow.nativeVideoVisible || mainWindow.nativePageUnder)
    onStatusChanged: if (status === Loader.Error) nativePages.fail("the stage did not load")
    onLoaded: {
      item.focus = true
      if ("zoom" in item)
        item.zoom = Qt.binding(function() { return web.zoomFactor })
    }
    Keys.onPressed: function(event) { if (mainWindow.nativeKey(event)) event.accepted = true }

    states: State {
      name: "shown"
      when: mainWindow.nativePageShown || mainWindow.nativePageUnder
      PropertyChanges { target: nativeStage; opacity: 1 }
    }
    // It comes at once, with an entrance of its own, and fades out over a web page.
    transitions: Transition {
      from: "shown"
      SequentialAnimation {
        // The page below is hidden until it hears that it is on show again, two or three frames later.
        PauseAnimation { duration: 50 }
        NumberAnimation { property: "opacity"; duration: nativePages.prefs.motion === "off" ? 110 : 220; easing.type: Easing.OutCubic }
      }
    }
  }

  Item
  {
    objectName: "nativePointer"
    anchors.fill: nativeStage
    z: 151
    visible: mainWindow.nativePageActive
    WheelHandler
    {
      acceptedModifiers: Qt.ControlModifier
      // On a Mac a wheel with notches comes from a "touchpad" once there was a stroke on one. The stroke itself scrolls, with
      // the key held too.
      acceptedDevices: Qt.platform.os === "osx" ? PointerDevice.Mouse | PointerDevice.TouchPad : PointerDevice.Mouse
      blocking: Qt.platform.os !== "osx"
      property real turned: 0
      onWheel: function(event) {
        if (Qt.platform.os === "osx" && (event.phase !== Qt.NoScrollPhase || event.angleDelta.y % 120))
          return
        turned += event.angleDelta.y
        const steps = Math.trunc(turned / 120)
        turned -= steps * 120
        if (steps)
          mainWindow.zoomPage(steps * 0.1)
      }
    }

    // A pinch on a touchpad or a touch screen: the web engine magnifies its own page, this one zooms.
    PinchHandler
    {
      target: null
      // `active` is no help: a wheel event in between or a turn of the fingers that ends first takes it away in the middle, and
      // a pinch that the system takes back leaves it on. So this counts for itself, from the zoom there is.
      property real wanted: 1
      property real zoom: 1
      onActiveChanged: if (active) wanted = zoom = web.zoomFactor
      onScaleChanged: function(delta) {
        // A mouse button pressed while Qt believes in the pinch makes activeScale -1.7e308. What comes until it is up again is not
        // the fingers. Qt adds it to its own count too, and then the next button would give something that looks possible: so that
        // count stays at 1.
        if (persistentScale !== 1)
          persistentScale = 1
        if (!(activeScale > 0 && delta > 0 && delta < 100))
          return
        if (zoom !== web.zoomFactor)
          wanted = web.zoomFactor
        // A little past the limits, or the last step would never be missing enough.
        wanted = Math.max(0.2, Math.min(5.05, wanted * delta))
        // Three quarters of a step, or fingers that rest between two of them would throw the page to and fro.
        const missing = wanted - web.zoomFactor
        if (Math.abs(missing) >= 0.075)
          mainWindow.zoomPage(Math.round(missing * 10) / 10)
        zoom = web.zoomFactor
      }
    }

    // Emby's TV layout hides a pointer that nobody has moved for five seconds. Covered, it no longer sees it.
    HoverHandler
    {
      id: pointer
      enabled: nativePages.prefs.layout === "tv"
      property bool rests: true
      property var last: null
      onPointChanged: {
        if (!hovered)
          return
        const at = point.scenePosition
        const moved = last && (Math.abs(at.x - last.x) >= 10 || Math.abs(at.y - last.y) >= 10)
        if (last && !moved)
          return
        last = at
        if (moved) {
          rests = false
          pointerRests.restart()
        }
      }
    }
    Timer
    {
      id: pointerRests
      interval: 5000
      running: pointer.enabled && mainWindow.nativePageActive
      onTriggered: pointer.rests = true
    }
    MouseArea
    {
      anchors.fill: parent
      acceptedButtons: Qt.NoButton
      cursorShape: pointer.enabled && pointer.rests ? Qt.BlankCursor : undefined
    }
  }

  // Over the pages and a video that is drawn among them. The window's own bar stays, as it does with a film in the window.
  LoadingSign
  {
    id: loadingSign
    objectName: "loadingSign"
    readonly property bool still: nativePages.prefs.motion === "off" || components.settings.value("appearance", "motion") === "off"
    readonly property bool calm: nativePages.prefs.motion === "calm" || components.settings.value("appearance", "motion") === "calm"
    readonly property var look: [unit * Screen.devicePixelRatio, still, calm]
    movement: still ? 0 : calm ? 0.5 : 1
    onLookChanged: components.player.setStartLook(look[0], look[1], look[2])
    Component.onCompleted: components.player.setStartLook(look[0], look[1], look[2])
    readonly property bool film: mainWindow.nativeVideoVisible && video.nativeGpuNext && mainWindow.useUoscPlaybackUi && !mainWindow.proLayout
    onFilmChanged: cover(film, mainWindow.nativeVideoVisible ? 0 : still ? 100 : 200)
    zoom: web.zoomFactor
    anchors.fill: parent
    anchors.topMargin: mainWindow.chromeHeight
    z: 250
    onLeave: mainWindow.leaveStart()
  }

  Rectangle
  {
    id: startupCover
    anchors.fill: parent
    z: 300
    color: "#111112"
    visible: opacity > 0 && !mainWindow.nativeVideoVisible
    opacity: mainWindow.startupCoverVisible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    Column
    {
      anchors.centerIn: parent
      spacing: 18

      Image
      {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 112
        height: 112
        source: "qrc:/images/icon.png"
        fillMode: Image.PreserveAspectFit
        smooth: true
      }

      Text
      {
        anchors.horizontalCenter: parent.horizontalCenter
        text: "Tigerest Theater / 大河影院"
        color: "#f4f1ea"
        font.pixelSize: 20
        font.weight: Font.Medium
      }
    }
  }

  // A load cut short by the next one (a page that loads itself again, F5 pressed twice) is told as a failure
  // without an error, and of the next one nothing more is heard. Whether there is a page is for the page to say.
  Timer
  {
    id: unsureLoad
    property int asked: 0
    // A slow server is still at it: the error comes after 8 seconds and goes when there is a page after all. The way
    // back to the former server would end that, so it comes later.
    readonly property int patience: web.serverSelection ? 75 : 20
    interval: asked > patience ? 2000 : 400
    repeat: true
    onTriggered: {
      if (++asked === patience) web.failed("服务器一直没有回应");
      // The page compares the addresses: it writes both the same way (names in other scripts, the usual port).
      web.runJavaScript("(wanted => document.readyState !== 'loading' && !!document.body?.childElementCount && wanted.protocol === location.protocol && wanted.host === location.host)" +
                        "(new URL(" + JSON.stringify(web.url.toString()) + "))", function(there) {
        if (running && there === true) {
          stop();
          web.loaded(web.url.toString());
        }
      });
    }
  }

  Binding
  {
    // While somebody has only the error to look at, the client asks for the server again by itself. A page that is
    // still there keeps what was typed into it.
    target: addressPage
    property: "watched"
    value: errorLabel.visible && errorLabel.alone && !errorLabel.crashed && !mainWindow.nativeVideoVisible &&
           mainWindow.visible && mainWindow.visibility !== Window.Minimized
  }

  Connections
  {
    target: addressPage
    function onLoadAgain(page)
    {
      // After a failure the document before it is still there, and reload() would take that one.
      if (web.url.toString().split("#")[0] === page.toString().split("#")[0])
        web.reload();
      else
        web.url = page;
    }
  }

  Text
  {
    id: errorLabel
    // Behind a page that is still there; above everything when there is none.
    property bool alone: false
    property bool crashed: false
    property string rest: ""
    z: alone ? 155 : 5
    anchors.centerIn: parent
    color: "#999999"
    linkColor: "#a85dc3"
    text: crashed ? "网页进程意外退出。<br>请<a href='reload'>重新加载</a>。"
        : (addressPage.text ? addressPage.text + "<br>也可以现在就<a href='reload'>重新加载</a>。"
                            : "无法加载 Emby 网页客户端。<br>请先尝试<a href='reload'>重新加载</a>。") + rest
    font.pixelSize: 32
    font.bold: true
    visible: false
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.StyledText
    onLinkActivated: function(link)
    {
      if (link == "reload")
      {
        errorLabel.visible = false
        web.reload()
      }
      else
      {
        Qt.openUrlExternally(link)
      }
    }
  }


  Rectangle
  {
    id: debug
    color: "black"
    z: mainWindow.nativePageShown ? 170 : 10
    anchors.centerIn: parent
    width: parent.width
    height: parent.height
    opacity: 0.7
    visible: mainWindow.showDebugLayer

    Text
    {
      id: debugLabel
      width: (parent.width - 50) / 2
      height: parent.height - 25
      anchors.left: parent.left
      anchors.leftMargin: 64
      anchors.top: parent.top
      anchors.topMargin: 54
      anchors.bottomMargin: 54
      color: "white"
      font.pixelSize: Math.round(height / 65)
      wrapMode: Text.WrapAnywhere

      function windowDebug()
      {
        var dbg = mainWindow.debugInfo + "Window and web\n";
        dbg += "  Window size: " + parent.width + "x" + parent.height + " - " + web.width + "x" + web.height + "\n";
        dbg += "  DevicePixel ratio: " + Screen.devicePixelRatio + "\n";

        return dbg;
      }

      text: windowDebug()
    }

    Text
    {
      id: videoLabel
      width: (parent.width - 50) / 2
      height: parent.height - 25
      anchors.right: parent.right
      anchors.left: debugLabel.right
      anchors.rightMargin: 64
      anchors.top: parent.top
      anchors.topMargin: 54
      anchors.bottomMargin: 54
      color: "white"
      font.pixelSize: Math.round(height / 65)
      wrapMode: Text.WrapAnywhere

      text: mainWindow.videoInfo
    }
  }

  property QtObject webChannel: web.webChannel

  Labs.SystemTrayIcon {
    visible: showSystemTrayIcon
    icon.source: "qrc:/images/icon.png"
    tooltip: "Tigerest Theater / 大河影院"

    onActivated: function(reason) {
      if (reason === Labs.SystemTrayIcon.Context) {
        // Right click: open context menu
        contextMenu.open()
        components.window.setCursorVisibility(true)
      } else {
        // All other clicks: restore window
        restoreWindow()
      }
    }

    menu: Labs.Menu {
      id: contextMenu
      Labs.MenuItem {
        text: qsTr("Restore")
        onTriggered: restoreWindow()
      }
      Labs.MenuSeparator {}
      Labs.MenuItem {
        text: qsTr("Quit")
        onTriggered: components.system.exit()
      }
    }
  }
}
