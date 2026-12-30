import SwiftUI

/// 更多: the picture's shape for this film, what plays, and 上报问题.
struct TVMorePanel: View {
    @ObservedObject var player: TVPlaybackController
    let report: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("更多").font(.largeTitle.bold())
                    Spacer()
                    Button("完成") { dismiss() }.accessibilityIdentifier("tv.more.done")
                }.focusSection()
                if let error = player.mediaError { Text(error).foregroundStyle(.yellow) }
                HStack {
                    Button { report() } label: { Label("上报问题", systemImage: "exclamationmark.bubble") }
                        .focused($focused, equals: "report").accessibilityIdentifier("tv.more.report")
                    Spacer()
                }
                // Over the whole width: up from any of the shapes leads here.
                .focusSection()
                Text("画面、声音、字幕或弹幕不对时，在这里告诉服务器的管理员。影片会先停住。").font(.callout).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    Text("画面比例").font(.title2.bold())
                    Text(TVPlaybackPanel.holds).foregroundStyle(.secondary)
                }.padding(.top, 20)
                let shapes = TVPlaybackSettings.all.first { $0.key == "video.aspect" }?.choices ?? []
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: 3), alignment: .leading, spacing: 20) {
                    ForEach(shapes) { shape in
                        Button { player.selectAspect(shape.value) } label: {
                            Label(shape.title, systemImage: player.aspect == shape.value ? "checkmark.circle.fill" : "circle").font(.callout).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityIdentifier("tv.more.aspect." + shape.value).accessibilityValue(player.aspect == shape.value ? "已选择" : "未选择")
                    }
                }.focusSection()
                Text("播放信息").font(.title2.bold()).padding(.top, 20)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(player.facts, id: \.title) { fact in
                            HStack(alignment: .firstTextBaseline, spacing: 24) {
                                Text(fact.title).foregroundStyle(.secondary).frame(width: 160, alignment: .leading)
                                Text(fact.text).monospacedDigit()
                            }.font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("tv.more.facts")
                }
                // The remote has to stand below the facts to bring them all into view.
                .focusable()
            }
            .padding(60)
        }
        .background(Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea())
        .onAppear { focused = "report" }
        .onExitCommand { dismiss() }
    }
}

/// Choices hold while the episodes of a series follow each other. A film chosen
/// anew starts with the playback settings and its own track list.
struct TVPlaybackPanel: View {
    @ObservedObject var player: TVPlaybackController
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedRate: Double?
    static let holds = "连着看下一集时沿用，退出播放后恢复"

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.043, blue: 0.055).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("音轨与倍速").font(.largeTitle.bold())
                    Text(TVPlaybackPanel.holds).foregroundStyle(.secondary)
                    Spacer()
                    Button("完成") { dismiss() }.accessibilityIdentifier("tv.options.done")
                }
                if let error = player.mediaError {
                    Text(error).foregroundStyle(.yellow).accessibilityIdentifier("tv.options.error")
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        rates.focusSection()
                        delay.focusSection()
                        audio
                        chapters
                    }.padding(16)
                }
            }.padding(60)
        }
        .onAppear { focusedRate = player.rate }
        .onExitCommand { dismiss() }
    }

    private var rates: some View {
        HStack(spacing: 20) {
            ForEach(TVPlaybackSettings.rates, id: \.self) { rate in
                Button {
                    player.selectRate(rate)
                } label: {
                    HStack(spacing: 6) {
                        if player.rate == rate { Image(systemName: "checkmark") }
                        Text("\(rate, specifier: "%.3g")×").monospacedDigit()
                    }.font(.callout).frame(minWidth: 85)
                }
                .focused($focusedRate, equals: rate)
                .accessibilityIdentifier("tv.options.rate.\(Int(rate * 100))")
                .accessibilityValue(player.rate == rate ? "已选择" : "未选择")
            }
        }.padding(.vertical, 10)
    }

    private var delay: some View {
        HStack(spacing: 24) {
            Text("声音偏移 \(player.audioDelayMS) 毫秒").monospacedDigit()
                .accessibilityIdentifier("tv.options.delay")
            Spacer()
            Button("提前 50 毫秒") { player.setAudioDelay(milliseconds: player.audioDelayMS - 50) }
                .disabled(player.audioDelayMS <= -5000)
                .accessibilityIdentifier("tv.options.earlier")
            Button("延后 50 毫秒") { player.setAudioDelay(milliseconds: player.audioDelayMS + 50) }
                .disabled(player.audioDelayMS >= 5000)
                .accessibilityIdentifier("tv.options.later")
            Button("归零") { player.setAudioDelay(milliseconds: 0) }
                .disabled(player.audioDelayMS == 0)
                .accessibilityIdentifier("tv.options.resetDelay")
        }.padding(.vertical, 8)
    }

    @ViewBuilder private var audio: some View {
        Text("音轨").font(.title2.bold())
        if player.audioTracks.isEmpty { Text("暂未发现音轨").foregroundStyle(.secondary) }
        // One lazy list holds tracks and chapters: a number both use would be drawn once only.
        ForEach(player.audioTracks, id: \.row) { track in
            Button { player.selectAudio(track) } label: {
                HStack(spacing: 20) {
                    Image(systemName: track.selected ? "checkmark.circle.fill" : "circle")
                    Text(track.title).lineLimit(1)
                    Spacer()
                    if player.pendingAudioID == track.id { ProgressView() }
                    Text(track.detail).lineLimit(1).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("tv.options.audio.\(track.id)")
            .accessibilityValue(track.selected ? "已选择" : "未选择")
        }
    }

    @ViewBuilder private var chapters: some View {
        let items = player.chapters.filter { player.duration <= 0 || $0.start < player.duration }
        if !items.isEmpty {
            let current = items.last { $0.start <= player.position }?.id
            Text("章节").font(.title2.bold())
            ForEach(items, id: \.row) { chapter in
                Button {
                    player.jump(to: chapter)
                    dismiss()
                } label: {
                    HStack(spacing: 20) {
                        Image(systemName: chapter.id == current ? "play.circle.fill" : "play.circle")
                        Text(chapter.title).lineLimit(1)
                        Spacer()
                        Text(Duration.seconds(chapter.start).formatted(.time(pattern: .hourMinuteSecond))).monospacedDigit()
                    }
                }
                .accessibilityIdentifier("tv.options.chapter.\(chapter.id)")
            }
        }
    }
}
