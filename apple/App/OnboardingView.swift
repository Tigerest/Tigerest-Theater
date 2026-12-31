import SwiftUI
import AppleCore
struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @State private var address = ""
    @State private var mode = ""
    @State private var connecting = false
    @State private var failure = ""
    @State private var replacing: String?
    @State private var activeCard: String?
    @State private var removeRecord: ServerHistory.Record?
    @State private var connectionTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    private var low: Bool { heightClass == .compact }
    private typealias Look = ServerPageLook
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if let logo = Look.logo { Image(uiImage: logo).resizable().scaledToFit().frame(maxWidth: low ? 210 : 320).padding(.horizontal, 28).padding(.bottom, low ? 14 : 26).accessibilityLabel("大河影院") }
                    if mode.isEmpty { choice } else { form }
                    actions
                }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 28).frame(maxWidth: 780).frame(maxWidth: .infinity)
            }
            .background { Look.background.ignoresSafeArea() }.foregroundStyle(Look.text)
            .toolbar { if model.server != nil { Button("取消") { cancelConnection(); model.showConnection = false }.tint(Look.gold) } }
            .onAppear { address = model.server?.baseURL.absoluteString ?? "" }
            .onDisappear { cancelConnection() }
            .onChange(of: scenePhase != .background, initial: true) { _, seen in model.listRounds.watched = seen }
            .confirmationDialog("移除服务器记录？", isPresented: Binding(get: { removeRecord != nil }, set: { if !$0 { removeRecord = nil } }), titleVisibility: .visible, presenting: removeRecord) { record in
                Button("确认移除", role: .destructive) {
                    do { try model.forgetServer(record.key) } catch { model.error = error.localizedDescription }
                    removeRecord = nil
                }
                Button("取消", role: .cancel) { removeRecord = nil }
            } message: { _ in Text("只移除列表记录，不会退出服务器账号或删除媒体。") }
            .sheet(isPresented: $model.showOffline) { OfflineLibraryView(coordinator: model.downloads, model: model) }
            .sheet(isPresented: $model.showProfiles) { ProfileManagerView(model: model) }
        }.preferredColorScheme(.dark)
    }
    @ViewBuilder private var choice: some View {
        Text("欢迎来到大河影院").font(.footnote).tracking(2.6).foregroundStyle(Look.gold).padding(.bottom, 10)
        Text("你的影院，从这里开始").font(.title2.weight(.semibold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
        Text("选择要连接的媒体服务器").font(.subheadline).foregroundStyle(Look.soft).padding(.bottom, low ? 16 : 26)
        if !model.rememberedServers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("已连接的服务器").font(.subheadline.weight(.semibold)).foregroundStyle(Look.gold).accessibilityAddTraits(.isHeader)
                ForEach(model.rememberedServers) { record in serverCard(record) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 24)
        }
        // Side by side where there is room, as on the shared page.
        let options = widthClass == .regular || low ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))
        options {
            // TestFlight builds list no server of their own; a typed dedicated address is still recognised.
            if !Distribution.testFlight {
                optionCard("01", ["连接大河李斯特专属", "EMBY 服务器"], "已有大河专属服务器权限，可直接使用服务器账号登录。", name: "连接大河李斯特专属 EMBY 服务器") { choose("tigerest"); beginConnection() }
            }
            optionCard(Distribution.testFlight ? "01" : "02", ["添加或连接自建", "Emby / Jellyfin 服务器"], "连接你自己搭建或获授权使用的服务器。", name: "连接自建 Emby / Jellyfin 服务器") { choose("custom") }
        }
    }
    private func optionCard(_ number: String, _ title: [String], _ detail: String, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text(number).font(.footnote.monospacedDigit()).tracking(2); Spacer(); Image(systemName: "arrow.up.right").font(.title3) }.foregroundStyle(Look.arrow)
                Text(title.joined(separator: "\n")).font(.title3.weight(.medium)).lineSpacing(4).multilineTextAlignment(.leading)
                Text(detail).font(.footnote).foregroundStyle(Look.soft).multilineTextAlignment(.leading)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(ServerCardStyle()).accessibilityLabel(name).accessibilityHint(detail)
    }
    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { choose("") } label: { Label("返回选择服务器", systemImage: "chevron.left").font(.subheadline).frame(minHeight: 44) }
                .buttonStyle(.plain).foregroundStyle(Look.soft).accessibilityLabel("返回选择服务器")
            Text(replacing == nil ? (mode == "tigerest" ? "连接大河专属 EMBY" : "连接自建 Emby / Jellyfin 服务器") : "编辑服务器地址")
                .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if mode == "custom" {
                Text("支持 HTTP、HTTPS、端口和反向代理子路径。登录将在服务器页面中完成。").font(.subheadline).foregroundStyle(Look.soft)
                TextField("服务器地址", text: $address)
                    .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.go).onSubmit { if !address.trimmingCharacters(in: .whitespaces).isEmpty { beginConnection() } }
                    .padding(14).background(Look.field, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).stroke(Look.line) }
                    .accessibilityIdentifier("服务器地址").disabled(connecting)
            }
            if connecting { waiting }
            if !failure.isEmpty { problem }
            Button { beginConnection() } label: { Text(mode == "tigerest" ? "重新连接" : "连接服务器").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 48) }
                .buttonStyle(ServerMainButtonStyle())
                .disabled(connecting || (mode == "custom" && address.trimmingCharacters(in: .whitespaces).isEmpty))
        }.frame(maxWidth: 560).tint(Look.gold)
    }
    private var waiting: some View { HStack(spacing: 10) { ProgressView().tint(Look.gold); Text("正在连接…").font(.footnote) }.foregroundStyle(Look.soft) }
    private var problem: some View {
        Text(failure).font(.footnote).foregroundStyle(Look.wrong).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.wrongGround, in: RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("连接错误")
    }
    @ViewBuilder private var more: some View {
        Button("离线媒体", systemImage: "arrow.down.circle") { cancelConnection(); model.showOffline = true }.frame(minHeight: 44)
        Button("管理配置档", systemImage: "person.crop.rectangle") { cancelConnection(); model.showProfiles = true }.frame(minHeight: 44)
    }
    private var actions: some View {
        VStack(spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 28) { more }
                VStack(spacing: 6) { more }
            }.font(.subheadline).buttonStyle(.plain).foregroundStyle(Look.soft)
            Text("\(UIDevice.current.userInterfaceIdiom == .phone ? "iOS" : "iPadOS") 26+ · \(AppVersion.current)").font(.caption2).foregroundStyle(Look.soft.opacity(0.7))
        }.padding(.top, 26)
    }
    private func serverCard(_ record: ServerHistory.Record) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(record.title).font(.headline); Spacer()
                if record.key == model.currentServerKey { Text("当前").font(.caption).foregroundStyle(Look.gold).padding(.horizontal, 8).padding(.vertical, 2).background(Look.tag, in: Capsule()) }
            }
            Text([record.kind?.capitalized, record.address].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Look.soft).textSelection(.enabled)
            if activeCard == record.key, connecting { waiting }
            if activeCard == record.key, !failure.isEmpty { problem }
            HStack {
                Button(activeCard == record.key && !failure.isEmpty ? "重试" : "连接") { beginConnection(record: record) }
                    .accessibilityIdentifier("server.connect." + record.key).disabled(connecting && activeCard == record.key)
                if record.mode == "custom" {
                    Button("编辑地址") { choose("custom"); address = record.address; replacing = record.key }
                        .accessibilityIdentifier("server.edit." + record.key)
                }
                if record.key != model.currentServerKey {
                    Button("移除", role: .destructive) { cancelConnection(); removeRecord = record }
                        .accessibilityIdentifier("server.remove." + record.key)
                }
            }.buttonStyle(.bordered).tint(Look.gold)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Look.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(record.key == model.currentServerKey ? Look.arrow : Look.line) }
    }
    private func choose(_ next: String) { cancelConnection(); mode = next; failure = ""; activeCard = nil; replacing = nil }
    /// `again`: the server answers now, and it is no choice of the viewer's.
    private func beginConnection(record: ServerHistory.Record? = nil, again: Bool = false) {
        if again { connectionTask?.cancel() } else { cancelConnection() }
        connecting = true; failure = ""; activeCard = record?.key
        // The attempt owns these values even if the user chooses another option.
        let chosenMode = record?.mode ?? mode, submittedAddress = record?.address ?? address, submittedReplacement = replacing
        let submittedMode = Distribution.testFlight && chosenMode == "custom" && ServerPresets.bundled.contains(typed: submittedAddress) ? "tigerest" : chosenMode
        connectionTask = Task {
            do {
                if submittedMode == "tigerest" { try await model.connectDedicated(replacing: submittedReplacement) }
                else { try await model.connect(submittedAddress, mode: "custom", replacing: submittedReplacement) }
            } catch {
                guard !Task.isCancelled else { return }
                // An address typed just now may be mistyped: that one is for the viewer to look at.
                if let record, ServerCheck.unreachable(error) {
                    model.retryInList(record, error, say: { failure = $0 }) { beginConnection(record: record, again: true) }
                } else { failure = ServerCheck.words(error) }
            }
            if !Task.isCancelled { connecting = false }
        }
    }
    private func cancelConnection() {
        // Cancelling this view must not invalidate a different profile's startup.
        connectionTask?.cancel(); connectionTask = nil; connecting = false
        if model.listRounds.active { model.listRounds.stop(); failure = ""; activeCard = nil }
    }
}

/// The colours of the server page Android and the desktop show (native/find-webclient.css).
private enum ServerPageLook {
    private static func color(_ hex: UInt32) -> Color { Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let text = color(0xEEE9DF), soft = color(0xAAA59D), gold = color(0xE4B258), arrow = color(0xCBA362), onGold = color(0x20170B)
    static let line = color(0x4B4335), card = color(0x22201D).opacity(0.9), pressed = color(0x3B2E1C), field = color(0x242424), tag = color(0x4A3A1E)
    static let wrong = color(0xF0AAA0), wrongGround = color(0x402625)
    static var background: some View {
        color(0x101010).overlay {
            EllipticalGradient(stops: [.init(color: color(0x342717), location: 0), .init(color: color(0x151515), location: 0.48), .init(color: color(0x101010), location: 1)],
                               center: .top, startRadiusFraction: 0, endRadiusFraction: 1)
        }
    }
    static let logo = Bundle.main.url(forResource: "logo", withExtension: "png", subdirectory: "Web").flatMap { UIImage(contentsOfFile: $0.path) }
}
private struct ServerCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? ServerPageLook.pressed : ServerPageLook.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(configuration.isPressed ? ServerPageLook.gold : ServerPageLook.line) }
            .contentShape(RoundedRectangle(cornerRadius: 16)).hoverEffect(.lift)
    }
}
private struct ServerMainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(ServerPageLook.onGold)
            .background(ServerPageLook.gold.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? 1 : 0.45).contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
