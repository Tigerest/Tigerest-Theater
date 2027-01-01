import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// The page of a work: ones like it, its versions; and the names a viewer gives to servers.
@MainActor final class TVWorkPagesTests: XCTestCase {
    private func item(_ id: String, _ type: String = "Movie") -> JSONValue { .object(["Id": .string(id), "Name": .string(id), "Type": .string(type)]) }

    func testAFilmLikeAnotherComesBackToIt() async throws {
        let model = TVAppModel(fixtureMode: true)
        await model.start()
        let library = try XCTUnwrap(model.libraries.first)
        await model.open(library)
        let film = try XCTUnwrap(model.currentPage?.items.first)
        await model.open(film)
        await model.openSimilar(item("other"))
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), "other")
        XCTAssertEqual(model.pages.last?.kind, .film); XCTAssertNil(model.currentWall)
        model.goBack()
        XCTAssertEqual(model.selectedItem.map(TVMedia.id), TVMedia.id(film))
        XCTAssertEqual(model.currentPage?.kind, .library)
        XCTAssertEqual(model.focusTarget, "tv.item.other")
        // What is marked while it lies under the other shows on it.
        await model.openSimilar(item("other"))
        await model.mark(film, favorite: true)
        model.goBack()
        XCTAssertEqual(model.selectedItem?["UserData"]["IsFavorite"].bool, true)
        model.goBack()
        XCTAssertEqual(model.currentPage?.kind, .library)
        XCTAssertEqual(model.focusTarget, "tv.item." + TVMedia.id(film))
    }

    func testAChosenVersionIsKeptByWork() {
        let model = TVAppModel(fixtureMode: true)
        model.chooseVersion("b", of: item("film"))
        XCTAssertEqual(model.versions, ["film": "b"])
    }

    func testAServerIsCalledWhatTheViewerWants() throws {
        let suite = "tv.names." + UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let record = try XCTUnwrap(ServerHistory.parse(ServerHistory.remember("", mode: "custom", address: "https://media.invalid")).first)
        let model = TVAppModel(fixtureMode: false, defaults: defaults)
        XCTAssertEqual(model.serverTitle(record), "media.invalid")
        model.renameServer(record.key, to: "  客厅  ")
        XCTAssertEqual(model.serverTitle(record), "客厅")
        XCTAssertEqual(TVAppModel(fixtureMode: false, defaults: defaults).serverTitle(record), "客厅", "It is kept")
        model.renameServer(record.key, to: " ")
        XCTAssertEqual(model.serverTitle(record), "media.invalid")
    }
}
