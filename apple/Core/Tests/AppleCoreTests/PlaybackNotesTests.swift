import Foundation
import Testing
@testable import AppleCore

@MainActor @Suite struct PlaybackNotesTests {
    private final class Player { var values: [String: String] = [:]; var lines: [(String, String)] = [] }
    private func make(_ player: Player) -> PlaybackNotes { PlaybackNotes(read: { player.values[$0] }, write: { player.lines.append(($0, $1)) }) }

    @Test func aFilmTellsItsFileItsPictureAndHowItRan() {
        let player = Player(), notes = make(player)
        notes.file(.object(["Container": .string("mkv"), "Bitrate": .number(12_340_000), "Name": .string("Secret title"), "MediaStreams": .array([
            .object(["Type": .string("Video"), "Codec": .string("hevc"), "Width": .number(3840), "Height": .number(2160)]), .object(["Type": .string("Subtitle"), "IsExternal": .bool(true)]),
        ])]), subtitle: "off", screen: "3840x2160")
        #expect(player.lines[0].1 == "File: mkv, 12.3 Mbps, screen 3840x2160" && player.lines[1].1 == "File video: hevc, 3840x2160")
        #expect(player.lines[2].1 == "File sound: none. Subtitles: 0 in the file, 1 beside it, begins with off")
        #expect(!player.lines.contains { $0.1.contains("Secret") })
        player.values = ["hwdec-current": "videotoolbox", "frame-drop-count": "0", "avsync": "0.001"]
        notes.picture(now: 10, steps: [.init(step: .server, milliseconds: 200), .init(step: .file, milliseconds: 800)], screen: nil)
        #expect(player.lines[3].1 == "First picture after 1000 ms (server 200, file 800)")
        let before = player.lines.count
        notes.tick(now: 12, paused: false); notes.tick(now: 15, paused: false)
        #expect(player.lines.count == before, "Nothing is worth a line yet")
        notes.tick(now: 20, paused: false)
        #expect(player.lines.last?.0 == "info" && player.lines.last?.1.hasPrefix("Running: lost 0") == true)
        // The device decodes by itself from here on, and pictures are lost.
        player.values["hwdec-current"] = "no"; player.values["frame-drop-count"] = "40"
        notes.tick(now: 81, paused: false)
        #expect(player.lines.suffix(2).map(\.0) == ["warning", "warning"] && player.lines.last?.1.contains("40 pictures lost") == true)
        notes.waiting(now: 90, true, place: 80); notes.waiting(now: 92, false, place: 80)
        #expect(player.lines.last?.1 == "Buffering ended after 2000 ms")
        notes.end()
        #expect(player.lines.last?.1.hasPrefix("At the end: decoder software, lost 40") == true && player.lines.last?.1.contains("stood still 1 times, 2 s") == true)
        let count = player.lines.count; notes.end(); #expect(player.lines.count == count)
    }

    @Test func aFilmWithoutAPictureTellsWhatItWaitedFor() {
        let player = Player(), notes = make(player)
        notes.file(.null, subtitle: "off", screen: "")
        player.values = ["cache-speed": "204800"]
        notes.end(steps: [.init(step: .server, milliseconds: 100), .init(step: .file, milliseconds: 60_000)])
        #expect(player.lines.last?.0 == "warning" && player.lines.last?.1 == "No picture after 60100 ms (server 100, file 60000): nothing decoded, 0 s in memory, 200 KB/s")
    }

    @Test func theLogKeepsNothingForNobodyAndNothingPrivate() {
        let log = DiagnosticsLog(client: "Apple TV")
        log.record("info", "before anybody signed in")
        #expect(log.collect()["logText"] == .null)
        log.setScope("one"); log.record("info", "Loaded https://media.invalid/film.mkv?api_key=1"); log.record("odd", "fine")
        let text = log.collect()["logText"].string ?? ""
        #expect(!text.contains("media.invalid") && text.contains("[info] Apple TV - fine"))
        log.setScope("two")
        #expect(log.collect()["logText"] == .null)
    }
}
