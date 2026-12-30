import Foundation
import Testing
@testable import AppleCore

@Suite struct MediaVersionTests {
    @Test func theFilesOfAWorkAreNamedAndDescribed() {
        func source(_ id: String?, _ name: String?, _ width: Double, _ range: String) -> JSONValue {
            .object(["Id": id.map(JSONValue.string) ?? .null, "Name": name.map(JSONValue.string) ?? .null, "Bitrate": .number(12_340_000), "Size": .number(4_200_000_000),
                     "MediaStreams": .array([.object(["Type": .string("Video"), "Codec": .string("hevc"), "Width": .number(width), "Height": .number(1080), "VideoRange": .string(range)])])])
        }
        let details = EmbyMediaDetails(item: .object(["MediaSources": .array([source("a", "导演剪辑版", 1920, "SDR"), source("b", nil, 3840, "HDR"), source(nil, "lost", 1, "SDR")])]))
        #expect(details.versions == [EmbyMediaVersion(id: "a", name: "导演剪辑版", note: "1920×1080 · HEVC · 12.3 Mbps · 4.2 GB"), EmbyMediaVersion(id: "b", name: "3840×1080", note: "3840×1080 · HDR · HEVC · 12.3 Mbps · 4.2 GB")])
        #expect(EmbyMediaDetails(item: .object([:])).versions.isEmpty)
    }
}
