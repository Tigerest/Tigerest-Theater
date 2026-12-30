import SwiftUI
@main struct TigerestApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView(model: model).preferredColorScheme(.dark)
        }
    }
}
struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var playbackActive = false
    @Environment(\.scenePhase) private var scenePhase
    /// Nothing lies over the page of the failure, and the app is to be seen.
    private var failureSeen: Bool { scenePhase != .background && !playbackActive && !model.showConnection && !model.showOffline && !model.showProfiles }
    var body: some View {
        ZStack(alignment: .top) {
            #if NATIVE_PIP
            // Behind everything: the floating window needs its layer in the app's window, also between two episodes.
            PictureInPictureSurface(view: model.player.pictureInPicture.view).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            #endif
            // The ground of the client's own pages: seen beside them, under the clock and the home indicator.
            Color(.sRGB, red: 16 / 255, green: 19 / 255, blue: 26 / 255).ignoresSafeArea()
            if model.server != nil { LibraryPresentation(host: model.web, player: model.player).id(model.profiles.currentID).ignoresSafeArea() }
            if model.server == nil { OnboardingView(model: model) }
            if model.loading && model.connectionFailure == nil { ConnectingOverlay(model: model) }
            if let failure = model.connectionFailure {
                ContentUnavailableView {
                    Label("暂时无法打开媒体库", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(failure).lineLimit((model.rounds.active ? 2 : 1)...8).accessibilityIdentifier("connection.failure")
                    if model.rounds.active, let server = model.awaited { Text(server).lineLimit(1).truncationMode(.middle) }
                } actions: {
                    Button("重试") { model.start() }.buttonStyle(.borderedProminent)
                    OtherServerButtons(model: model)
                    Button("选择服务器") { model.openServerSettings() }
                    Button("离线媒体") { model.showOffline = true }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
            }
        }
        .sheet(isPresented: $model.showQuality) { QualitySettings(player: model.player) }
        .sheet(isPresented: Binding(get: { model.showConnection && model.server != nil }, set: { model.showConnection = $0 })) { OnboardingView(model: model) }
        .sheet(isPresented: Binding(get: { model.showOffline && model.server != nil && !model.showConnection }, set: { model.showOffline = $0 }), onDismiss: { model.player.turnBack() }) { OfflineLibraryView(coordinator:model.downloads,model:model) }
        .sheet(isPresented: Binding(get: { model.showProfiles && model.server != nil && !model.showConnection }, set: { model.showProfiles = $0 }), onDismiss: { model.player.turnBack() }) { ProfileManagerView(model:model) }
        .alert("操作未完成", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("好") { model.error = nil } } message: { Text(model.error ?? "") }
        .overlay(alignment: .bottom) {
            if let text = model.passing {
                Text(text).font(.callout).multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12).background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 24).padding(.bottom, 76).allowsHitTesting(false).transition(.opacity)
                    .accessibilityIdentifier("library.message")
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.passing)
        .onChange(of: failureSeen, initial: true) { _, seen in model.rounds.watched = seen }
        .overlay { PlayerPresentation(player: model.player) }
        .statusBarHidden(playbackActive)
        .onReceive(model.player.$presented.combineLatest(model.player.$curtain).map { $0 || $1.black }.removeDuplicates()) { playbackActive = $0 }
        .onAppear {
            model.start()
            #if DEBUG
            DeviceTour.startIfRequested(model)
            #endif
        }
        #if PLAYBACK_VALIDATION
        .task { if ProcessInfo.processInfo.arguments.contains("--device-quality-probe") { await PlaybackValidation.run(model) } }
        #endif
    }
}

/// While the library connects (issue #42): a short load keeps the small
/// spinner; one that takes longer shows what is being reached and the ways out,
/// another remembered server in one tap or the server list, instead of waiting
/// for the attempt to time out.
struct ConnectingOverlay: View {
    @ObservedObject var model: AppModel
    @State private var expanded = false
    var body: some View {
        Group {
            if expanded {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    VStack(spacing: 4) {
                        Text("正在连接").font(.headline)
                        if let target = model.connectingTo {
                            Text(target).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    OtherServerButtons(model: model)
                    Button { model.openServerSettings() } label: { Text("切换服务器").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("connecting-switch-server")
                    Button("离线媒体") { model.showOffline = true }
                }
                .padding(24).frame(maxWidth: 340)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            } else {
                ProgressView().padding(12).background(.regularMaterial, in: Capsule())
            }
        }
        .task {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            withAnimation(.easeOut(duration: 0.2)) { expanded = true }
        }
    }
}

/// One button per other remembered server, e.g. the address used away from home.
struct OtherServerButtons: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ForEach(model.otherServers) { record in
            Button { model.switchServer(to: record) } label: {
                Label("改用 " + record.title, systemImage: "arrow.left.arrow.right").lineLimit(1).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered)
        }
    }
}

struct LibraryPresentation: View {
    let host: WebHost
    @ObservedObject var player: PlaybackController
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        WebView(host: host).id(ObjectIdentifier(host)).allowsHitTesting(!player.presented || player.settingsShown).accessibilityHidden(player.presented && !player.settingsShown)
            .onChange(of: player.presented, initial: true) { _, presented in host.playbackChanged(presented) }
            .onChange(of: scenePhase, initial: true) { _, phase in host.backgroundChanged(phase == .background) }
    }
}

struct PlayerPresentation: View {
    @ObservedObject var player: PlaybackController
    var body: some View {
        // Behind the settings window the player stays mounted: its surface and its place are kept.
        // Until the first picture the page lies under the black, or the film before.
        let hidden = player.settingsShown || player.curtain.black && !player.curtain.film
        ZStack {
            if player.presented {
                PlayerView(player: player).opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden || player.curtain.black)
            }
            if player.curtain.shown { StartCover(player: player) }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { PlayerOrientation.allowed }
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        DownloadCoordinator.backgroundCompletions[identifier]=completionHandler
        if let id=identifier.split(separator:".").last.flatMap({UUID(uuidString:String($0))}), let model=AppModel.shared, model.profiles.profiles.contains(where:{$0.id==id}) { _ = model.coordinator(for:id) }
        else { DownloadCoordinator.backgroundCompletions.removeValue(forKey:identifier)?() }
    }
}
