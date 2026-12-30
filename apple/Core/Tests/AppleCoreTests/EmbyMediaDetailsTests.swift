import Foundation
import Testing
@testable import AppleCore

struct EmbyMediaDetailsTests {
    @Test func derivesOnlyDocumentedMetadataAndKeepsCastRoles() throws {
        let item = try JSONValue(any: ["ProductionYear": 2026, "RunTimeTicks": 2_700_000_000,
          "Genres": [" 科幻 ", "剧情", "科幻", ""],
          "People": [["Name": "演员", "Type": "Actor", "Role": "船长"], ["Name": "导演", "Type": "Director"], ["Name": ""]],
          "MediaSources": [["Container": "mkv", "Bitrate": 8_000_000, "MediaStreams": [
            ["Type": "Video", "Codec": "hevc", "Width": 3840, "Height": 2160],
            ["Type": "Audio", "Codec": "aac", "Channels": 6, "Language": "zho"]]]]])
        let details = EmbyMediaDetails(item: item)
        #expect(details.productionYear == 2026)
        #expect(details.runtimeSeconds == 270)
        #expect(details.genres == ["科幻", "剧情"])
        #expect(details.people.count == 2)
        #expect(details.people.first?.role == "船长")
        #expect(details.people.last?.type == "Director")
        #expect(details.media.contains { $0.contains("3840×2160") && $0.contains("HEVC") })
        #expect(details.media.contains { $0.contains("AAC") && $0.contains("6") })
        #expect(!details.media.joined().contains("HDR"))
    }
    @Test func saysTheRangeOfThePictureAndTheLanguagesOfTheSubtitles() throws {
        func media(_ video: [String: Any], _ subtitles: [[String: Any]] = []) throws -> [String] {
            EmbyMediaDetails(item: try JSONValue(any: ["MediaSources": [["MediaStreams": [["Type": "Video", "Codec": "hevc"].merging(video) { $1 }] + subtitles.map { $0.merging(["Type": "Subtitle"]) { $1 } }]]])).media
        }
        #expect(try media(["VideoRange": "HDR", "ExtendedVideoType": "DolbyVision"]) == ["视频 · HEVC · 杜比视界"])
        #expect(try media(["VideoRange": "HDR", "VideoRangeType": "DOVIWithHDR10"]) == ["视频 · HEVC · 杜比视界"])
        #expect(try media(["VideoRange": "HDR", "VideoRangeType": "HDR10Plus"]) == ["视频 · HEVC · HDR10+"])
        #expect(try media(["VideoRange": "HDR 10", "ExtendedVideoType": "None"]) == ["视频 · HEVC · HDR10"])
        #expect(try media(["VideoRange": "SDR", "ExtendedVideoType": "None"]) == ["视频 · HEVC"])
        #expect(try media([:], [["Language": "chi"], ["Language": "zho"], ["Language": "eng"], ["Language": "jpn"], [:]]) == ["视频 · HEVC", "字幕 · 中文、英语、日语"])
        #expect(try media([:], [[:], ["Language": "und"]]) == ["视频 · HEVC", "字幕 · 2 条"])
    }
    @Test func absentAndMalformedMetadataDoNotInventZeroYearOrQuality() throws {
        let details = EmbyMediaDetails(item: try JSONValue(any: ["ProductionYear": 0, "RunTimeTicks": -1,
          "Genres": ["", "  "], "People": [["Role": "unknown"]], "MediaStreams": [["Type": "Video", "Width": -1, "Height": 0]]]))
        #expect(details.productionYear == nil)
        #expect(details.runtimeSeconds == nil)
        #expect(details.people.isEmpty && details.genres.isEmpty && details.media.isEmpty)
        #expect(EmbyMediaDetails(item: .null).media.isEmpty)
    }
}
