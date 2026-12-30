import AppleCore
import SwiftUI
@main struct TigerestTVApp: App {
    @StateObject private var model = TVAppModel()
    var body: some Scene { WindowGroup { TVRootContainer(model: model, player: model.player) } }
}
private struct TVRootContainer: View {
    @ObservedObject var model: TVAppModel
    @ObservedObject var player: TVPlaybackController
    @Environment(\.scenePhase) private var scenePhase
    /// The app is to be seen, and nothing lies over its pages.
    private var failureSeen: Bool { scenePhase != .background && !player.curtain.shown && model.report == nil }
    var body: some View {
        TVRootView(model: model, playing: player.curtain.shown || player.error != nil || model.report != nil)
            .preferredColorScheme(.dark)
            .task {
                model.deviceFacts = { TVDeviceFacts.lines(version: AppVersion.current) }
                player.screen = { TVDeviceFacts.screen }
                await model.start()
            }
            // Clear: a film fades to black over the page it was started from, and the page comes back out of it.
            .fullScreenCover(isPresented: Binding(get: { player.curtain.shown }, set: { if !$0 { player.stop() } })) {
                TVPlayerView(player: player, model: model).presentationBackground(.clear)
            }
            .alert(player.failed == nil ? "播放提示" : "无法继续播放", isPresented: Binding(get: { !player.curtain.shown && player.error != nil && model.report == nil }, set: { if !$0 { player.dismissError() } })) {
                if let what = player.failed {
                    Button("重试") { player.dismissError(); Task { await model.playAgain(what) } }
                    Button("上报问题") { player.dismissError(); model.openReport(what) }
                    Button("退出", role: .cancel) { player.dismissError() }
                } else { Button("明白") { player.dismissError() } }
            } message: { Text(player.error ?? "") }
            // A report whose film has ended, or that begins after it: never over a player that is gone.
            .fullScreenCover(isPresented: Binding(get: { model.report != nil && !player.curtain.shown }, set: { if !$0, !player.curtain.shown { model.closeReport() } })) {
                if let report = model.report { TVReportView(flow: report) { model.closeReport() }.environment(\.tvAccent, TVAccent(model.accent)) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { model.suspend(); player.stop() } else if phase == .active { model.cameBack() }
            }
            .onChange(of: failureSeen, initial: true) { _, seen in model.rounds.watched = seen }
            .onChange(of: failureSeen && !model.canGoBack && !model.showServerPicker, initial: true) { _, seen in model.homeRounds.watched = seen }
            // Outside the covers, so the settings and the player paint the same accent.
            .environment(\.tvAccent, TVAccent(model.accent))
    }
}
