import Foundation
import Testing
@testable import AppleCore

@Suite struct PlaybackWaitTests {
    private func note(_ step: PlaybackWait.Step, after seconds: Double, place: String? = nil, dry: Bool = false) -> String? {
        var wait = PlaybackWait()
        _ = wait.look(now: 100, at: step, place: place, dry: dry)
        return wait.look(now: 100 + seconds, at: step, place: place, dry: dry)?.note
    }

    @Test func openingShowsAtOnceAndSaysLaterWhatItWaitsFor() {
        var wait = PlaybackWait()
        #expect(wait.look(now: 10, at: .server) == .init(text: "妹抖酱正在全力烧烤~", label: "正在加载", turn: 0))
        #expect(wait.look(now: 13.9, at: .server) == .init(text: "妹抖酱正在全力烧烤~", label: "正在加载", turn: 0))
        #expect(wait.look(now: 14, at: .server)?.note == "服务器还没有回应，妹抖酱再去敲敲门~")
        #expect(wait.look(now: 14, at: .server)?.spoken == "正在加载，服务器还没有回应，妹抖酱再去敲敲门~")
        // One wait: the next step says at once what it is about, but its own long time begins now.
        #expect(wait.look(now: 20, at: .file)?.note == "妹抖酱正在哄服务器交出影片~")
        #expect(wait.look(now: 34.9, at: .file)?.note == "妹抖酱正在哄服务器交出影片~")
        #expect(wait.look(now: 35, at: .file)?.note == "影片送得很慢，请检查一下网络和服务器。可以再等等，或者按返回键退出")
        #expect(wait.look(now: 36, at: .place, place: "12:34")?.note == "正在翻回 12:34，妹抖酱偷偷夹了书签~")
        #expect(wait.look(now: 37, at: .picture)?.note == "影片打开了，妹抖酱先偷看第一眼~")
        #expect(wait.look(now: 38, at: nil) == nil)
        #expect(wait.steps.map(\.step) == [.server, .file, .place, .picture])
        #expect(wait.steps.map(\.milliseconds) == [10_000, 16_000, 1000, 1000])
    }

    @Test func theLineStaysFromThePressToThePictureAndTheNextStartHasTheNext() {
        var wait = PlaybackWait(), lines: [String] = [], now = 0.0
        for _ in 0...PlaybackWait.opening.count {
            var said: Set<String> = []
            for step in [PlaybackWait.Step.server, .file, .place, .picture] {
                now += 5; if let text = wait.look(now: now, at: step, speed: step == .file ? "5.3 MB/s" : nil)?.text { said.insert(text) }
            }
            #expect(said.count == 1); lines += said
            _ = wait.look(now: now + 1, at: nil)
        }
        #expect(Array(lines.dropLast()) == PlaybackWait.opening && lines.last == PlaybackWait.opening.first)
        // The speed has a line of its own, and with it the file is there: the player reads it.
        let told = wait.look(now: now + 10, at: .file, speed: "5.3 MB/s"), later = wait.look(now: now + 15, at: .file, speed: "5.3 MB/s")
        #expect(told?.speed == "5.3 MB/s" && told?.label == "正在加载" && later?.note == "影片来啦，让妹抖酱先帮你瞅一眼~")
        // The next episode says so all the way to its picture, and takes no line of the others.
        _ = wait.look(now: now + 20, at: nil); let before = told?.text
        #expect(wait.look(now: now + 30, at: .next) == nil && wait.look(now: now + 31, at: .next)?.text == "下一集马上端来，妹抖酱早有准备~")
        #expect(wait.look(now: now + 32, at: .server) == .init(text: "下一集马上端来，妹抖酱早有准备~", label: "正在加载"))
        #expect(wait.look(now: now + 33, at: .picture)?.text == "下一集马上端来，妹抖酱早有准备~")
        _ = wait.look(now: now + 34, at: nil)
        let after = wait.look(now: now + 40, at: .server)?.text
        #expect(after != before && after == PlaybackWait.opening[2])
    }

    /// The words are the same on every client: each of them is held to this file.
    @Test func theWordsAreThoseOfEveryClient() throws {
        let file = URL(fileURLWithPath: #filePath).appending(path: "../../../../../tests/fixtures/wait-words.json").standardizedFileURL
        let words = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
        func at(_ group: String, _ key: String) -> String? { words[group][key].string }
        func soon(_ step: PlaybackWait.Step, place: String? = nil, dry: Bool = false, speed: String? = nil) -> String? { waited(step, 5, place: place, dry: dry, speed: speed) }
        #expect(PlaybackWait.opening == words["opening"].array?.compactMap(\.string) && PlaybackWait.openingLabel == words["openingLabel"].string)
        #expect(soon(.server) == at("soon", "asked") && soon(.file) == at("soon", "server") && soon(.file, speed: "1 MB/s") == at("soon", "reading"))
        #expect(soon(.place, place: "12:34") == at("soon", "place")?.replacingOccurrences(of: "{place}", with: "12:34") && soon(.place) == at("soon", "placeUnknown"))
        #expect(soon(.picture) == at("soon", "picture") && soon(.picture, dry: true) == at("soon", "pictureDry"))
        #expect(soon(.jump) == at("soon", "jump") && soon(.data) == at("soon", "data"))
        var wait = PlaybackWait()
        for (step, key) in [(PlaybackWait.Step.jump, "jump"), (.data, "data"), (.next, "next")] {
            _ = wait.look(now: 0, at: nil); _ = wait.look(now: 1, at: step)
            #expect(wait.look(now: 2, at: step)?.text == at("moving", key))
        }
        _ = wait.look(now: 3, at: nil); _ = wait.look(now: 4, at: .data)
        #expect(wait.look(now: 5, at: .data, percent: 40)?.text == at("moving", "dataPercent")?.replacingOccurrences(of: "{percent}", with: "40"))
        #expect(PlaybackWait.subtitleLoading == at("moving", "subtitleLoading"))
        for (leave, way) in [(PlaybackWait.Leave.television, "television"), (.phone, "phone")] {
            for (step, dry, key) in [(PlaybackWait.Step.server, false, "server"), (.file, false, "file"), (.place, false, "place"), (.jump, false, "place"),
                                     (.picture, false, "picture"), (.picture, true, "pictureDry"), (.data, false, "data")] {
                #expect(waited(step, 16, dry: dry, leave: leave) == at("long", key)?.replacingOccurrences(of: "{leave}", with: at("longLeaveWays", way) ?? ""))
            }
        }
    }
    private func waited(_ step: PlaybackWait.Step, _ seconds: Double, place: String? = nil, dry: Bool = false, speed: String? = nil, leave: PlaybackWait.Leave = .television) -> String? {
        var wait = PlaybackWait(leave: leave)
        _ = wait.look(now: 100, at: step, place: place, dry: dry, speed: speed)
        return wait.look(now: 100 + seconds, at: step, place: place, dry: dry, speed: speed)?.note
    }

    @Test func aShortWaitForDataOrAJumpShowsNothing() {
        var wait = PlaybackWait()
        #expect(wait.look(now: 0, at: .data) == nil && wait.look(now: 0.3, at: .data) == nil)
        #expect(wait.look(now: 0.4, at: .data, percent: 40) == .init(text: "正在缓冲 40%，妹抖酱在想办法~"))
        #expect(wait.look(now: 0.5, at: .data, percent: 100) == .init(text: "正在缓冲，妹抖酱在想办法~"))
        #expect(wait.look(now: 1, at: nil) == nil)
        #expect(wait.look(now: 2, at: .jump) == nil, "A new wait begins anew")
        #expect(wait.look(now: 2.5, at: .jump) == .init(text: "正在跳过去，抓稳啦~"))
        // Nor is a wait right after the first picture part of the opening.
        _ = wait.look(now: 10, at: .picture)
        #expect(wait.look(now: 20, at: .data) == nil && wait.look(now: 20.5, at: .data) == .init(text: "正在缓冲，妹抖酱在想办法~"))
    }

    @Test func missingDataIsNeverCalledASlowDecoder() {
        #expect(note(.picture, after: 5, dry: true) == "影片打开了，画面还在路上，妹抖酱去接~")
        #expect(note(.picture, after: 20, dry: true) == "画面的数据来得很慢，请检查一下网络和服务器")
        #expect(note(.picture, after: 20) == "第一个画面还没有出来，这台设备解码这部影片可能很吃力")
    }

    @Test func everyWaitButTheNextEpisodeIsExplained() {
        for step in PlaybackWait.Step.allCases {
            #expect((note(step, after: 5) == nil) == (step == .next))
            #expect((note(step, after: 16) == nil) == (step == .next))
        }
        #expect(note(.place, after: 5) == "正在翻回上次的地方，妹抖酱偷偷夹了书签~")
        #expect(note(.jump, after: 5) == "妹抖酱正在翻这一段，保证不剧透~" && note(.data, after: 5) == "影片送得有点慢，妹抖酱在后面悄悄推~")
    }

    @Test func theStepsOfANewOpeningReplaceTheOldOnes() {
        var wait = PlaybackWait()
        _ = wait.look(now: 0, at: .server); _ = wait.look(now: 1, at: .file)
        #expect(wait.steps(now: 3).map(\.milliseconds) == [1000, 2000])
        _ = wait.look(now: 4, at: nil); _ = wait.look(now: 9, at: .file)
        #expect(wait.steps.isEmpty && wait.steps(now: 9.5).map(\.milliseconds) == [500])
    }
}
