import AppleCore
import Foundation
import XCTest
@testable import TVHomeModel

/// What the anime wall keeps of the viewer's choices, on the invented library
/// of the preview. The library's own rules (who is following what, which
/// quarter a season is of) are the index's and are not judged here.
@MainActor final class TVAnimeWallModelTests: XCTestCase {
    private func wall(_ kind: AnimeLibraryKind = .series, backend: Bool = true, pick: @escaping (Int) -> Int = { _ in 0 }) -> TVAnimeWallModel {
        TVAnimeWallModel(source: TVAnimeWallFixture(name: kind == .series ? "剧集" : "电影", kind: kind, backend: backend, item: .null), pick: pick)
    }

    func testTheCountNamesTheShownCardsOnceSomethingIsChosen() {
        let wall = wall()
        XCTAssertEqual(wall.countText, "24 部")
        XCTAssertEqual(wall.selectedID, wall.cards.first?.id)
        wall.toggle(filter: "state.following")
        XCTAssertEqual(wall.countText, "6 / 24 部")
        XCTAssertEqual(wall.arrangement.chosen.map(\.id), ["state.following"])
        wall.remove(condition: "state.following")
        XCTAssertEqual(wall.countText, "24 部")
        XCTAssertTrue(wall.arrangement.chosen.isEmpty)
    }

    func testAPresetIsDroppedByTheNextPressAndClearedWithTheFilters() {
        let wall = wall()
        wall.choose(preset: "updates")
        XCTAssertEqual(wall.query.preset, "updates")
        XCTAssertEqual(wall.cards.count, 3)
        wall.choose(preset: "updates")
        XCTAssertNil(wall.query.preset)
        XCTAssertEqual(wall.cards.count, 24)
        wall.choose(preset: "following"); wall.toggle(filter: "state.new"); wall.search("  星海  ")
        XCTAssertEqual(wall.query.search, "星海")
        wall.clearFilters()
        XCTAssertEqual(wall.query, TVAnimeQuery(sort: wall.query.sort))
        XCTAssertEqual(wall.cards.count, 24)
    }

    func testTheInfoBarStaysOnItsCardWhileTheCardIsShown() throws {
        let wall = wall()
        let second = try XCTUnwrap(wall.cards.dropFirst().first?.id)
        wall.select(second)
        wall.setSort("name")
        XCTAssertEqual(wall.selectedID, second)
        XCTAssertEqual(wall.sortTitle, wall.arrangement.sorts.first { $0.id == "name" }?.title)
        // A card that is not shown cannot be chosen, and a card filtered away gives the bar to the first one left.
        wall.select("fixture.anime.nowhere")
        XCTAssertEqual(wall.selectedID, second)
        wall.search("没有这样的片名")
        XCTAssertTrue(wall.cards.isEmpty)
        XCTAssertNil(wall.selectedID)
        wall.search("")
        XCTAssertEqual(wall.selectedID, wall.cards.first?.id)
    }

    func testARandomCardIsPickedAmongThoseShownAndAskedForEachTime() throws {
        var asked: [Int] = []
        let wall = wall(pick: { asked.append($0); return $0 - 1 })
        wall.toggle(filter: "state.following")
        let last = try XCTUnwrap(wall.cards.last?.id)
        wall.choose(preset: TVAnimeWallModel.random)
        XCTAssertEqual(asked, [6])
        XCTAssertEqual(wall.selectedID, last)
        XCTAssertNil(wall.query.preset)
        let first = try XCTUnwrap(wall.focusRequest)
        XCTAssertEqual(first.id, last)
        wall.choose(preset: TVAnimeWallModel.random)
        XCTAssertNotEqual(wall.focusRequest, first)
        XCTAssertEqual(wall.focusRequest?.id, last)
    }

    func testTheQuartersOfThePremiereSortAreSections() {
        let wall = wall()
        XCTAssertEqual(wall.arrangement.sections.count, 1)
        wall.setSort("premiere")
        XCTAssertGreaterThan(wall.arrangement.sections.count, 1)
        XCTAssertEqual(wall.arrangement.sections.reduce(0) { $0 + $1.cards.count }, 24)
        for section in wall.arrangement.sections {
            let title = section.title ?? ""
            XCTAssertTrue(title.hasSuffix("\(section.cards.count) 部"), title)
        }
    }

    func testTheScheduleOpensOnTodayAndKeepsItsChoices() throws {
        let wall = wall()
        XCTAssertEqual(wall.source.scheduleTitle, "新番时间表")
        wall.openSchedule()
        XCTAssertEqual(wall.screen, .schedule)
        XCTAssertEqual(wall.schedulePage.days.map(\.id), Array(1...7))
        let today = try XCTUnwrap(wall.schedulePage.days.first(where: \.today))
        XCTAssertEqual(wall.scheduleSelectedID, today.entries.first?.id)
        let all = wall.scheduleEntries.count
        wall.setScheduleFollowing(true)
        XCTAssertLessThan(wall.scheduleEntries.count, all)
        XCTAssertTrue(wall.scheduleEntries.allSatisfy(\.following))
        wall.setScheduleFollowing(false); wall.setScheduleEverything(true)
        XCTAssertGreaterThan(wall.scheduleEntries.count, all)
        XCTAssertTrue(wall.scheduleEntries.contains { $0.state == .absent })
        wall.closeSchedule()
        XCTAssertEqual(wall.screen, .wall)
        wall.openSchedule()
        XCTAssertTrue(wall.scheduleQuery.everything)
    }

    /// What has finished or not begun is folded away at first, one of the two is open at a time, and the page is left and come back to as it was.
    func testTheButtonsUnderTheScheduleOpenOneAtATime() throws {
        let wall = wall()
        wall.openSchedule()
        XCTAssertEqual(wall.schedulePage.folds, [.ended, .upcoming])
        XCTAssertNil(wall.scheduleFold)
        let week = wall.schedulePage.week, ended = wall.schedulePage.ended, today = wall.scheduleSelectedID, friday = try XCTUnwrap(wall.schedulePage.days[4].entries.last)
        XCTAssertEqual(wall.scheduleEntries, week)
        wall.toggleSchedule(.ended)
        XCTAssertEqual(wall.scheduleEntries, week + ended)
        XCTAssertEqual(wall.scheduleSelectedID, today, "opening moves nothing")
        // Behind the button and back: the week is come back to where it was left.
        wall.selectSchedule(friday.id); wall.selectSchedule(ended[8].id)
        XCTAssertEqual(wall.scheduleSelectedID, ended[8].id)
        XCTAssertEqual(wall.scheduleWeekEntry, friday)
        wall.closeSchedule(); wall.openSchedule()
        XCTAssertEqual(wall.scheduleFold, .ended)
        XCTAssertEqual(wall.scheduleSelectedID, ended[8].id)
        wall.toggleSchedule(.upcoming)
        XCTAssertEqual(wall.scheduleFold, .upcoming)
        XCTAssertEqual(wall.scheduleSelectedID, friday.id)
        wall.toggleSchedule(.upcoming)
        XCTAssertNil(wall.scheduleFold)
        XCTAssertEqual(wall.scheduleEntries, week)
        // Nothing to begin among the followed: the button is gone, and open again when it is back.
        wall.toggleSchedule(.upcoming); wall.setScheduleFollowing(true)
        XCTAssertEqual(wall.schedulePage.folds, [.ended])
        XCTAssertEqual(wall.scheduleEntries, wall.schedulePage.week)
        wall.setScheduleFollowing(false)
        XCTAssertEqual(wall.scheduleEntries, week + wall.schedulePage.upcoming)
        // A week without anything has nothing to look at until a work behind the button is.
        wall.toggleSchedule(.upcoming); wall.setScheduleQuarter("2026 夏")
        XCTAssertNil(wall.scheduleSelectedID)
        XCTAssertEqual(wall.schedulePage.folds, [.ended])
        wall.toggleSchedule(.ended)
        XCTAssertNil(wall.scheduleSelectedID)
        // Emby alone knows neither.
        let plain = self.wall(backend: false)
        plain.openSchedule()
        XCTAssertTrue(plain.schedulePage.folds.isEmpty)
    }

    func testAFilmLibraryHasNoScheduleAndEmbyAloneNoBackendGroups() {
        let films = wall(.movies)
        XCTAssertNil(films.source.scheduleTitle)
        films.openSchedule()
        XCTAssertEqual(films.screen, .wall)
        XCTAssertEqual(films.arrangement.presets.map(\.id), ["unseenTop", "recent", "random"])
        let full = Set(wall().arrangement.groups.map(\.title)), plain = wall(backend: false)
        XCTAssertEqual(plain.source.scheduleTitle, "更新时间表")
        XCTAssertEqual(full.subtracting(plain.arrangement.groups.map(\.title)), ["标签", "原作", "动画制作", "监督", "片库"])
    }

    /// The wall is drawn only in the preview: a signed-in library keeps the plain poster wall until the index is wired in.
    func testTheWallIsAttachedOnlyInThePreview() async throws {
        let name = "tv-anime-wall-tests-" + UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tv-anime-wall-" + UUID().uuidString)
        let preview = TVAppModel(fixtureMode: true, animeRoot: root, defaults: defaults, animeWallPreview: true)
        await preview.start()
        let library = try XCTUnwrap(preview.libraries.first { $0["CollectionType"].string == "tvshows" })
        await preview.open(library)
        XCTAssertEqual(preview.currentAnimeWall?.source.kind, .series)
        preview.setAnimeMetadata(false)
        XCTAssertEqual(preview.currentAnimeWall?.source.scheduleTitle, "更新时间表")
        preview.setAnimeWall(false)
        XCTAssertNil(preview.currentAnimeWall)
        preview.setAnimeWall(true)
        XCTAssertNotNil(preview.currentAnimeWall)
        preview.goBack()
        XCTAssertNil(preview.currentAnimeWall)
        XCTAssertTrue(preview.animeWalls.isEmpty)

        let plain = TVAppModel(fixtureMode: true, animeRoot: root, defaults: defaults, animeWallPreview: false)
        await plain.start()
        await plain.open(try XCTUnwrap(plain.libraries.first { $0["CollectionType"].string == "tvshows" }))
        XCTAssertNil(plain.currentAnimeWall)
    }
}
