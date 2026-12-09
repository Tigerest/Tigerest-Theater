import Foundation
import Testing
@testable import AppleCore

private struct Sample: Codable, Equatable { var titles: [String]; var count: Int }

private func session(_ server: String = "https://emby.test/emby/", user: String = "user1") -> EmbySession {
    EmbySession(serverURL: server, userID: user, accessToken: "private-token", deviceID: "tv-device", serverKind: .emby)
}
private func temporaryRoot() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "anime-index-" + UUID().uuidString)
}
private func names(_ directory: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
}

@Suite struct AnimeIndexStoreTests {
    @Test func eachUserOfEachServerHasAFolderNamedByAHash() throws {
        let root = temporaryRoot()
        let store = AnimeIndexStore(root: root, session: session())
        let name = store.directory.lastPathComponent
        #expect(store.directory.deletingLastPathComponent().path == root.path)
        #expect(name.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil)
        // The folder names neither the server nor the user.
        #expect(!name.contains("emby") && !name.contains("user1"))
        // The same naming as the list of titles, and the same folder for one address written two ways.
        #expect(LibraryTitles.file(root: root, session: session()).deletingLastPathComponent().lastPathComponent == name)
        #expect(AnimeIndexStore(root: root, session: session("HTTPS://EMBY.test:443/emby")).directory == store.directory)
        #expect(AnimeIndexStore(root: root, session: session(user: "user2")).directory != store.directory)
        #expect(AnimeIndexStore(root: root, session: session("https://other.test/emby/")).directory != store.directory)
    }

    @Test func aRecordIsReadBackWithTheTimeItWasWritten() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = AnimeIndexStore(root: root, session: session())
        #expect(store.isEmpty)
        #expect(store.read(Sample.self, .library("lib1")) == nil)
        let written = Date(timeIntervalSince1970: 1_796_810_400)
        try store.write(Sample(titles: ["进击的巨人"], count: 1), .library("lib1"), now: written)
        try store.write(Sample(titles: [], count: 7), .userState("lib1"))
        let read = try #require(store.read(Sample.self, .library("lib1")))
        #expect(read.record == Sample(titles: ["进击的巨人"], count: 1))
        #expect(read.saved == written)
        #expect(store.read(Sample.self, .userState("lib1"))?.record.count == 7)
        #expect(store.read(Sample.self, .library("lib2")) == nil)
        #expect(!store.isEmpty)
        #expect(names(store.directory) == ["library-lib1.json", "state-lib1.json"])
    }

    @Test func aFileThatCannotBeUsedReadsAsNothing() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = AnimeIndexStore(root: root, session: session())
        try store.write(Sample(titles: ["a"], count: 1), .metadata)
        let file = store.directory.appending(path: "metadata.json")
        // Another layout: the record is read from the server again.
        var envelope = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        envelope["format"] = AnimeIndexStore.format + 1
        try JSONSerialization.data(withJSONObject: envelope).write(to: file)
        #expect(store.read(Sample.self, .metadata) == nil)
        try Data("not json".utf8).write(to: file)
        #expect(store.read(Sample.self, .metadata) == nil)
        // A record of another shape under the same name.
        try store.write(["plain": "text"], .metadata)
        #expect(store.read(Sample.self, .metadata) == nil)
    }

    @Test func aPartThatCannotNameAFileIsRefused() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = AnimeIndexStore(root: root, session: session())
        for part in [AnimeIndexStore.Part.library("../outside"), .userState("a/b"), .library(""), .schedule("2026-11"), .schedule("../2026-10")] {
            #expect(throws: CoreError.invalidRequest) { try store.write(Sample(titles: [], count: 0), part) }
            #expect(store.read(Sample.self, part) == nil)
        }
        #expect(names(root).isEmpty)
        try store.write(Sample(titles: [], count: 0), .schedule("2026-10"))
        #expect(names(store.directory) == ["schedule-2026-10.json"])
    }

    @Test func turningAnimeDetailsOffRemovesWhatTheBackendSentAndKeepsEmbys() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let store = AnimeIndexStore(root: root, session: session())
        let sample = Sample(titles: [], count: 0)
        for part in [AnimeIndexStore.Part.library("lib1"), .userState("lib1"), .library("lib2"), .metadata, .schedule("2026-10"), .schedule("2026-07")] {
            try store.write(sample, part)
        }
        store.removeMetadata()
        #expect(names(store.directory) == ["library-lib1.json", "library-lib2.json", "state-lib1.json"])
        store.remove(.userState("lib1"))
        #expect(names(store.directory) == ["library-lib1.json", "library-lib2.json"])
        // Nothing stored is not an error.
        store.removeMetadata()
        AnimeIndexStore(root: root, session: session(user: "nobody")).removeMetadata()
    }

    @Test func signingOutRemovesOnlyThatUsersIndex() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let mine = AnimeIndexStore(root: root, session: session()), theirs = AnimeIndexStore(root: root, session: session(user: "user2"))
        try mine.write(Sample(titles: [], count: 1), .library("lib1"))
        try mine.write(Sample(titles: [], count: 1), .metadata)
        try theirs.write(Sample(titles: [], count: 2), .library("lib1"))
        AnimeIndexStore.remove(root: root, session: session())
        #expect(!FileManager.default.fileExists(atPath: mine.directory.path))
        #expect(mine.isEmpty)
        #expect(theirs.read(Sample.self, .library("lib1"))?.record.count == 2)
        // Removing what is not there, twice, is harmless.
        AnimeIndexStore.remove(root: root, session: session())
        mine.removeAll()
    }

    @Test func theTwoSettingsRemoveFromEveryUsersIndex() throws {
        let root = temporaryRoot(); defer { try? FileManager.default.removeItem(at: root) }
        let stores = [AnimeIndexStore(root: root, session: session()), AnimeIndexStore(root: root, session: session(user: "user2"))]
        for store in stores {
            try store.write(Sample(titles: [], count: 1), .library("lib1"))
            try store.write(Sample(titles: [], count: 1), .userState("lib1"))
            try store.write(Sample(titles: [], count: 1), .metadata)
            try store.write(Sample(titles: [], count: 1), .schedule("2026-10"))
        }
        // 获取番剧资料 off: what the backend sent goes, what Emby sent stays.
        AnimeIndexStore.removeMetadata(root: root)
        for store in stores { #expect(names(store.directory) == ["library-lib1.json", "state-lib1.json"]) }
        // 新海报墙 off: nothing is kept.
        AnimeIndexStore.removeAll(root: root)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        // With nothing stored, neither is an error.
        AnimeIndexStore.removeMetadata(root: root)
        AnimeIndexStore.removeAll(root: root)
    }
}
