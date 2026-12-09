import SwiftUI
import AppleCore

struct TVQualityPreset: Decodable {
    let id: String
    let base: String
    let options: [String: String]
    let shaders: [String]
    static func bundled(_ selection: String) throws -> Self {
        guard let root = Bundle.main.resourceURL else { throw CoreError.invalidSetting }
        let presets = try JSONDecoder().decode([Self].self, from: Data(contentsOf: root.appending(path: "Web/quality_presets.json")))
        guard ["tigerest-default", "tv-balanced"].contains(selection),
              let value = presets.first(where: { $0.id == selection }), value.base == "high-quality",
              value.shaders.count == (selection == "tv-balanced" ? 1 : 3) else { throw CoreError.invalidSetting }
        return value
    }
    func paths() throws -> [String] {
        let root = Bundle.main.resourceURL!.appending(path: "Web").standardizedFileURL
        return try shaders.map { relative in
            let file = root.appending(path: relative).standardizedFileURL
            guard relative.hasPrefix("shaders/"), file.path.hasPrefix(root.path + "/shaders/"), !file.path.contains(":"), FileManager.default.fileExists(atPath: file.path) else { throw CoreError.invalidSetting }
            return file.path
        }
    }
}
/// 画质 and the playback settings shared with the desktop (TVPlaybackSettings),
/// then what the home and the libraries show; opened from the header outside playback.
struct TVQualitySettings: View {
    @ObservedObject var model: TVAppModel
    @ObservedObject var player: TVPlaybackController
    @ObservedObject private var settings: TVPlaybackSettings
    @State private var choosing: TVSettingDefinition?
    @Environment(\.dismiss) private var dismiss
    /// Starts the usage tour again from the home page.
    private let replayTour: () -> Void
    init(model: TVAppModel, replayTour: @escaping () -> Void) {
        self.model = model
        player = model.player
        settings = model.player.settings
        self.replayTour = replayTour
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack { Text("播放设置").font(.largeTitle.bold()); Spacer(); Button("完成") { dismiss() } }
                Text("画质").font(.title2.bold())
                Button { player.selectQuality("native") } label: {
                    Label("原生画质", systemImage: player.qualityPreset == "native" ? "checkmark.circle.fill" : "circle")
                }.accessibilityIdentifier("tv.quality.native")
                Text("保持电视输出分辨率，优先保证播放流畅。").foregroundStyle(.secondary)
                Button { player.selectQuality("tv-balanced") } label: {
                    Label("轻量增强", systemImage: player.qualityPreset == "tv-balanced" ? "checkmark.circle.fill" : "circle")
                }.accessibilityIdentifier("tv.quality.balanced")
                Text("简化画面放大处理，保留线条细节；高帧率或持续掉帧时自动降低本集滤镜负载。").foregroundStyle(.secondary)
                Button { player.selectQuality("tigerest-default") } label: {
                    Label("完整桌面滤镜", systemImage: player.qualityPreset == "tigerest-default" ? "checkmark.circle.fill" : "circle")
                }.accessibilityIdentifier("tv.quality.default")
                Text("保留桌面版的完整画质增强。Apple TV 4K（二代）在 4K 输出时负载较高，可能出现掉帧；播放不够流畅时，请切回原生画质。").foregroundStyle(.secondary)
                if !player.qualityMessage.isEmpty { Text(player.qualityMessage).foregroundStyle(.secondary) }
                ForEach(TVPlaybackSettings.sections) { section in
                    Text(section.title).font(.title2.bold()).padding(.top, 24)
                    ForEach(section.settings) { definition in
                        Button { choosing = definition } label: {
                            HStack(spacing: 24) {
                                Text(definition.title)
                                Spacer(minLength: 24)
                                Text(settings.title(definition)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .accessibilityIdentifier("tv.setting." + definition.key)
                        if let help = definition.help { Text(help).font(.callout).foregroundStyle(.secondary) }
                    }
                }
                Text("这些设置在下次打开视频时生效，只保存在这台 Apple TV 上。").foregroundStyle(.secondary).padding(.top, 24)
                Button("恢复默认播放设置") { settings.reset() }
                    .disabled(settings.isDefault).accessibilityIdentifier("tv.settings.reset")
                Text("首页").font(.title2.bold()).padding(.top, 24)
                Text("汇总栏目")
                ForEach(EmbyHomeSummary.allCases, id: \.rawValue) { summary in
                    Button { model.setHomeSummary(summary) } label: {
                        Label(summary.title, systemImage: model.homeSummary == summary ? "checkmark.circle.fill" : "circle")
                    }
                    .accessibilityIdentifier("tv.setting.home.summary." + summary.rawValue)
                    .accessibilityValue(model.homeSummary == summary ? "已选" : "")
                }
                Text("首页左侧媒体库之外的那一项。继续观看：汇总所有媒体库里看了一部分的作品；收藏：汇总你收藏的作品。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("媒体库").font(.title2.bold()).padding(.top, 24)
                switchRow("新海报墙", on: model.animeWall, id: "tv.setting.library.animeWall") { model.setAnimeWall(!model.animeWall) }
                Text("番剧媒体库按季展示，带放送状态、筛选和新番时间表。关掉后用原来的海报墙，这台 Apple TV 上存下的番剧索引一并删除。")
                    .font(.callout).foregroundStyle(.secondary)
                switchRow("获取番剧资料", on: model.animeMetadata, id: "tv.setting.library.animeMetadata") { model.setAnimeMetadata(!model.animeMetadata) }
                Text("向大河后端发送片库里作品的 TMDB 编号和季号，取回中文标签、评分、制作和播出时间；不发送账号和观看记录。关掉后只用 Emby 的数据，已经存下的番剧资料一并删除。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("首页和媒体库的这几项选了就生效，只保存在这台 Apple TV 上。").foregroundStyle(.secondary).padding(.top, 24)
                Text("使用引导").font(.title2.bold()).padding(.top, 24)
                Button("重新打开引导") { replayTour() }.accessibilityIdentifier("tv.settings.tour")
                Text("回到首页，从第一步再看一遍顶栏、媒体库和遥控器的用法。").foregroundStyle(.secondary)
            }
            .padding(70)
        }
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .tint(Color(red: 0.82, green: 0.68, blue: 0.38)).onExitCommand { dismiss() }
        .fullScreenCover(item: $choosing) { definition in TVSettingChoices(definition: definition, settings: settings) }
    }

    /// A setting that is on or off; a press changes it.
    private func switchRow(_ title: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 24) {
                Text(title)
                Spacer(minLength: 24)
                Text(on ? "开" : "关").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier(id).accessibilityValue(on ? "开" : "关")
    }
}

/// The choices of one setting, opened from its row; choosing one returns.
private struct TVSettingChoices: View {
    let definition: TVSettingDefinition
    @ObservedObject var settings: TVPlaybackSettings
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(definition.title).font(.largeTitle.bold())
                if let help = definition.help { Text(help).foregroundStyle(.secondary) }
                ForEach(Array(definition.choices.enumerated()), id: \.element.id) { index, choice in
                    Button { settings.set(definition.key, choice.value); dismiss() } label: {
                        Label(choice.title, systemImage: settings.value(definition.key) == choice.value ? "checkmark.circle.fill" : "circle")
                    }
                    .accessibilityIdentifier("tv.setting.choice.\(index)")
                }
            }
            .padding(70)
        }
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .tint(Color(red: 0.82, green: 0.68, blue: 0.38)).onExitCommand { dismiss() }
    }
}
