package top.tigerest.tv.core.anime

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import top.tigerest.tv.core.child
import top.tigerest.tv.core.fixture
import top.tigerest.tv.core.flag
import top.tigerest.tv.core.list
import top.tigerest.tv.core.number
import top.tigerest.tv.core.objects
import top.tigerest.tv.core.text
import top.tigerest.tv.core.texts
import top.tigerest.tv.core.whole
import java.time.ZoneId

// What native/animeIndex.js makes of an invented library, written by apple/tools/anime_index_cases.cjs. This port has to
// give the same answers case by case, as the Swift one does: a rule that is wrong is fixed in the script, the file is
// written again, and the ports follow.

/** Where two values first differ; null when they are the same. A key one side lacks is null on the other: JSON drops what the script left undefined. */
private fun difference(expected: Any?, actual: Any?, path: String): String? {
    fun plain(value: Any?) = when (value) { null, JSONObject.NULL -> null; is Collection<*> -> JSONArray(value); is Map<*, *> -> JSONObject(value); is Number -> value.toDouble(); else -> value }
    val a = plain(expected); val b = plain(actual)
    if (a is JSONObject && b is JSONObject) return (a.fields() + b.fields()).sorted().firstNotNullOfOrNull { difference(a.opt(it), b.opt(it), "$path.$it") }
    if (a is JSONArray && b is JSONArray) {
        if (a.length() != b.length()) return "$path: ${a.length()} expected, ${b.length()} found: ${"$a".take(240)} / ${"$b".take(240)}"
        return (0 until a.length()).firstNotNullOfOrNull { difference(a.opt(it), b.opt(it), "$path[$it]") }
    }
    return if (a == b) null else "$path: expected ${"$a".take(240)}, found ${"$b".take(240)}"
}
private fun check(problems: List<String>, total: Int) = assertTrue("${problems.size} of $total differ:\n" + problems.take(8).joinToString("\n"), problems.isEmpty() && total > 0)
private fun obj(vararg fields: Pair<String, Any?>) = JSONObject().apply { fields.forEach { (name, value) -> put(name, value ?: JSONObject.NULL) } }
private fun JSONArray.at(place: Int): Any? = opt(place).takeIf { it != JSONObject.NULL }
private fun JSONArray.all(): List<Any?> = (0 until length()).map(::at)
private fun JSONObject.fields(): Set<String> = keys().asSequence().toSet()
private fun int(value: Boolean) = if (value) 1 else 0

private fun json(row: AnimeWorkRow) = obj("id" to row.id, "n" to row.name, "o" to row.original, "s" to row.sortName, "y" to row.year, "p" to row.premiere, "r" to row.rating, "tmdb" to row.tmdb, "dc" to row.created,
    "img" to row.poster, "bd" to row.backdrop, "ud" to row.user?.let { obj("played" to int(it.played), "unplayed" to it.unplayed, "fav" to int(it.favorite), "last" to it.last) }, "e" to row.end,
    "min" to row.minutes, "g" to row.genres, "studios" to row.studios, "directors" to row.directors)
private fun json(one: AnimeEpisode) = listOf(one.number, one.aired, one.created, int(one.played), one.lastPlayed, one.end)
private fun work(row: JSONObject) = AnimeWorkRow(row.text("id")!!, row.text("n")!!, row.text("o")!!, row.text("s")!!, row.number("y")!!, row.text("p")!!, row.number("r")!!, row.text("tmdb")!!, row.text("dc")!!, row.text("img")!!, row.text("bd")!!,
    row.child("ud")?.let { AnimeUserRow(it.whole("played") == 1, it.whole("unplayed"), it.whole("fav") == 1, it.text("last")!!) }, row.text("e"), row.whole("min"), row.list("g")?.texts(), row.list("studios")?.texts(), row.list("directors")?.texts())
private fun episode(row: JSONArray) = AnimeEpisode((row.at(0) as Number).toInt(), row.at(1) as String, row.at(2) as String, (row.at(3) as Number).toInt() == 1, row.at(4) as String, (row.at(5) as Number).toInt())
internal fun lists(from: JSONObject) = AnimeLists(
    from.objects("series").map(::work), from.objects("seasons").map { AnimeSeasonRow(it.text("id")!!, it.text("sid")!!, it.text("sn")!!, it.whole("i")!!, it.text("p")!!, it.text("img")!!) },
    from.objects("episodes").map { AnimeEpisodeRow(it.text("id")!!, it.text("sid")!!, it.text("sn")!!, it.text("season")!!, it.whole("si")!!, episode(it.list("v")!!)) }, from.objects("movies").map(::work),
    from.child("strayTmdb")?.let { ids -> ids.fields().associateWith { ids.getString(it) } }.orEmpty(), from.flag("complete") ?: true)

private fun json(library: AnimeLibrary): JSONObject {
    val out = obj("id" to library.id, "name" to library.name, "type" to library.type, "complete" to library.complete)
    if (!library.isSeries) return out.put("movies", library.movies.map(::json))
    return out.put("hidden", library.hidden).put("unfiled", library.unfiled).put("series", library.series.map { series ->
        json(series.row).put("seasons", series.seasons.map { obj("i" to it.number, "id" to it.id, "p" to it.premiere, "img" to it.poster, "eps" to it.episodes.map(::json)) })
    })
}
private fun json(one: AnimeSeasonCard) = obj("i" to one.number, "id" to one.id, "img" to one.poster, "first" to one.first, "count" to one.count, "files" to one.files, "maxIndex" to one.maxIndex,
    "lastAired" to one.lastAired, "lastCreated" to one.lastCreated, "lastPlayed" to one.lastPlayed, "watched" to one.watched, "unwatched" to one.unwatched, "expected" to one.expected, "lastNumber" to one.lastNumber,
    "missing" to one.missing, "airing" to one.airing, "upcoming" to one.upcoming, "weekday" to one.weekday, "time" to one.slot?.label.orEmpty(), "clock" to one.slot?.time.orEmpty(), "late" to (one.slot?.late == true), "minutes" to one.slot?.minutes,
    "subjectId" to one.subjectId, "score" to one.score, "rank" to one.rank, "votes" to one.votes, "parts" to one.parts.map { listOf(it.first, it.subject) }, "quarters" to one.quarters.map { it.key }, "matches" to one.matches.map { it.id })
private fun json(card: AnimeCard, library: String) = obj("kind" to if (card.movie) "movie" else "series", "id" to card.id, "library" to library, "name" to card.name, "original" to card.row.original, "sortName" to card.sortName,
    "year" to card.row.year, "img" to card.row.poster, "backdrop" to card.row.backdrop, "tmdb" to card.row.tmdb, "tmdbRating" to card.row.rating, "created" to card.row.created, "fav" to card.favorite, "genres" to card.row.genres.orEmpty(),
    "minutes" to (card.row.minutes ?: 0), "premiere" to card.row.premiere, "specials" to card.specials, "count" to card.count, "files" to card.files, "watched" to card.watched, "unwatched" to card.unwatched,
    "lastPlayed" to card.lastPlayed, "lastAdded" to card.lastAdded, "lastAired" to card.lastAired, "airing" to card.airing, "my" to card.my, "score" to card.score, "rank" to card.rank, "votes" to card.votes, "collects" to card.collects,
    "tags" to card.tags, "studios" to card.studios, "directors" to card.directors, "source" to card.source, "nameCn" to card.nameCn, "aliases" to card.aliases, "summary" to card.summary,
    "next" to card.next?.let { obj("s" to it.season, "e" to it.episode, "started" to it.started) }, "matched" to card.matched, "latest" to card.latest?.number, "seasons" to card.seasons.map(::json))
private fun json(facet: AnimeFacet) = obj("key" to facet.key, "label" to facet.label, "level" to if (facet.season) "season" else "card", "open" to facet.open, "all" to facet.all, "single" to facet.single, "shown" to facet.shown,
    "columns" to facet.columns, "note" to facet.note, "options" to facet.options.map { listOf(it.value, it.label, it.hint) })
private fun json(preset: AnimePreset) = obj("key" to preset.key, "label" to preset.label, "selection" to preset.selection?.let { all -> JSONObject().apply { all.forEach { (key, values) -> put(key, JSONArray(values)) } } }, "sort" to preset.sort, "count" to preset.count,
    "random" to if (preset.random) true else null)
private fun json(poster: AnimePoster?) = poster?.takeIf { it.cover == null }?.let { obj("id" to it.itemId, "tag" to it.tag) }
private fun json(view: AnimeCardView) = obj("title" to view.title, "score" to view.score?.let { obj("text" to it, "tmdb" to view.tmdb, "top" to view.top) }, "ribbon" to view.ribbon, "kind" to view.kind, "unwatched" to view.unwatched, "fresh" to view.fresh,
    "progress" to view.progress, "meta" to view.meta, "tags" to view.tags.joinToString(" · "), "done" to view.done, "poster" to json(view.poster))

class AnimeIndexCasesTest {
    private companion object {
        val root = JSONObject(fixture("anime-index-cases.json")); val now = root.number("now")!!
        fun clock(zone: String) = AnimeClock(now, ZoneId.of(zone))
        val libraries = root.objects("libraries").map { one -> one.child("view")!!.let { AnimeLibrary.of(it.text("id")!!, it.text("name")!!, it.text("type")!!, lists(one.child("lists")!!)) } }
        // The backend's answers pass through the client's own reading of them, as they do in the app.
        val works = AnimeMetadataClient.works(root.child("works")!!); val schedule = AnimeMetadataClient.schedule(root.child("schedule")!!)
        val indexes = root.objects("indexes").map { AnimeIndex(libraries[it.whole("library")!!], if (it.flag("works") == true) works else null, clock(it.text("zone")!!)) }
        fun selection(from: JSONObject): Map<String, List<String>> = from.child("selection")!!.let { all -> all.fields().associateWith { all.texts(it) } }
        fun allowed(from: JSONObject) = from.list("allowed")?.texts()?.toSet()
    }

    @Test fun `the file is the one this port was written for`() {
        assertEquals(1, root.whole("version")); assertEquals(5, libraries.size); assertEquals(8, indexes.size)
        assertEquals(398, root.objects("queries").size); assertEquals(20, root.objects("schedules").size)
    }

    @Test fun `days, minutes and quarters`() {
        val problems = ArrayList<String>(); var total = 0
        fun each(name: String, found: (JSONArray) -> List<Any?>) { for (one in root.list(name)!!.all()) { total++; one as JSONArray; val expected = JSONArray(one.all().takeLast(found(one).size)); difference(expected, found(one), "$name $one")?.let { problems += it } } }
        each("days") { listOf(AnimeDays.day(it.at(0) as? String)) }; each("minutes") { listOf(AnimeDays.minute(it.at(0) as? String)) }
        each("quarters") { one -> AnimeQuarter.of(one.getString(0)).let { listOf(it.key, it.label) } }; each("daysBetween") { listOf(AnimeDays.between(it.getString(0), it.getString(1))) }
        check(problems, total); assertEquals(33, total); assertEquals(root.text("today"), clock(root.text("zone")!!).today)
    }

    @Test fun `broadcast slots`() {
        val problems = ArrayList<String>(); val all = root.list("slots")!!
        for (one in all.all()) {
            one as JSONArray
            val slot = AnimeSlot.of(one.at(1) as? String, clock(one.getString(0)), (one.at(2) as? Number)?.toDouble())
            difference(one.at(3), slot?.let { obj("weekday" to it.weekday, "minutes" to it.minutes, "time" to it.time, "label" to it.label, "late" to it.late) }, "slot ${one.at(0)} ${one.at(1)} ${one.at(2)}")?.let { problems += it }
        }
        check(problems, all.length()); assertEquals(80, all.length())
    }

    @Test fun `rows kept of Emby items`() {
        val problems = ArrayList<String>(); val all = root.objects("rows"); val rows = AnimeRows()
        all.forEachIndexed { at, one ->
            val item = one.child("item")!!
            val found = when (one.text("kind")) {
                "series" -> json(rows.series(item)); "movie" -> json(rows.movie(item))
                "season" -> rows.season(item).let { obj("id" to it.id, "sid" to it.series, "sn" to it.seriesName, "i" to it.number, "p" to it.premiere, "img" to it.poster) }
                else -> rows.episode(item).let { obj("id" to it.id, "sid" to it.series, "sn" to it.seriesName, "season" to it.season, "si" to it.seasonNumber, "v" to json(it.episode)) }
            }
            difference(one.child("row"), found, "rows[$at] ${one.text("kind")}")?.let { problems += it }
        }
        check(problems, all.size); assertEquals(35, all.size)
    }

    @Test fun `libraries assembled`() {
        val problems = root.objects("libraries").flatMapIndexed { at, one -> listOfNotNull(
            difference(one.list("strays"), AnimeLibrary.strays(lists(one.child("lists")!!)), "libraries[$at].strays"), difference(one.child("assembled"), json(libraries[at]), "libraries[$at].assembled")) }
        check(problems, libraries.size)
    }

    @Test fun `cards, facets and presets`() {
        val problems = ArrayList<String>()
        root.objects("indexes").forEachIndexed { at, plan ->
            val index = indexes[at]; val library = libraries[plan.whole("library")!!].id
            val found = obj("today" to index.clock.today, "enriched" to index.enriched, "complete" to index.complete, "facets" to index.facets.map(::json), "presets" to index.presets.map(::json), "cards" to index.cards.map { json(it, library) })
            for (name in found.fields()) difference(plan.opt(name), found.opt(name), "indexes[$at].$name")?.let { problems += it }
        }
        check(problems, indexes.size)
    }

    /** The library's own air dates decide which Bangumi entries a season is (the script's partsOfShow). */
    @Test fun `which entries a season is`() {
        val problems = ArrayList<String>(); val all = root.objects("parts")
        all.forEachIndexed { at, one ->
            // The case gives the library as it is assembled: one show with its seasons.
            val from = one.child("library")!!
            val library = AnimeLibrary(from.text("id")!!, "", from.text("type")!!, from.flag("complete") ?: true, from.objects("series").map { series ->
                AnimeLibrary.Series(work(series), series.objects("seasons").map { season -> AnimeLibrary.Season(season.whole("i")!!, season.text("id")!!, season.text("p")!!, season.text("img")!!, season.list("eps")!!.all().map { episode(it as JSONArray) }) })
            })
            val seasons = AnimeIndex(library, AnimeMetadataClient.works(one.child("works")!!), clock(root.text("zone")!!)).cards.first().seasons; val name = "parts[$at] ${one.text("name")}"
            difference(one.list("seasons"), seasons.map { season -> listOf(season.number, season.parts.map { listOf(it.first, it.subject) }) }, name)?.let { problems += it }
            // And what the case states in so many words: the entries each season ends up with.
            difference(one.list("expect"), seasons.map { season -> listOf(season.number, season.matches.map { it.id }) }, "$name (stated)")?.let { problems += it }
        }
        check(problems, all.size); assertEquals(18, all.size)
    }

    @Test fun `filters and counts`() {
        val problems = ArrayList<String>(); val all = root.objects("queries"); var moded = 0
        all.forEachIndexed { at, one ->
            val index = indexes[one.whole("index")!!]
            // The tags' switch: "all" or "any" in place of the group's own rule.
            val modes = one.child("modes")?.let { from -> from.fields().associateWith { from.getString(it) } }.orEmpty(); if (modes.isNotEmpty()) moded++
            val result = index.query(selection(one), allowed(one), modes); val name = "queries[$at] index ${one.whole("index")} ${one.child("selection")} $modes"
            difference(one.list("list"), result.list.map { listOf(index.card(it).id, index.season(it)?.number) }, "$name.list")?.let { problems += it }
            difference(one.child("counts"), JSONObject(result.counts.mapValues { it.value.toList() }), "$name.counts")?.let { problems += it }
        }
        check(problems, all.size); assertEquals(55, moded)
    }

    @Test fun orders() {
        val problems = ArrayList<String>(); var checked = 0
        root.objects("queries").forEachIndexed { at, one ->
            val sorts = one.child("sorts") ?: return@forEachIndexed; val index = indexes[one.whole("index")!!]; val chosen = selection(one); val list = index.query(chosen, allowed(one)).list
            for (rule in sorts.fields()) {
                checked++
                val sorted = index.sorted(list, rule, chosen)
                difference(sorts.opt(rule), sorted.map { if (rule == "premiere") listOf(index.card(it).id, it.premiere, AnimeIndex.group(it.premiere)) else index.card(it).id }, "queries[$at] ${one.child("selection")} by $rule")?.let { problems += it }
            }
        }
        check(problems, checked); assertEquals(748, checked)
    }

    /**
     * The rule every client keeps: works without the value last both ways, before them scores with too few votes, equal ones by
     * sort name and id, both ways alike.
     */
    @Test fun `both ways of an order`() {
        // [id, sort name, TMDB's score, added, last watched, score, votes, rank]; no score at all where the backend does not know the film.
        val films = listOf(listOf("1", "Alpha", 7.0, "2026-03-01", "2026-05-01", 8.4, 900, 40), listOf("2", "Bravo", 9.1, "2026-01-01", null, 6.1, 80, 900), listOf("3", "Charlie", null, "2026-02-01", "2026-01-02", 9.9, 3, 0),
            listOf("4", "Delta", 5.0, null, null, null, 0, 0), listOf("50", "Same", 7.0, "2026-03-01", "2026-05-01", 8.4, 900, 40), listOf("6", "Same", 7.0, "2026-03-01", "2026-05-01", 8.4, 900, 40), listOf("7", "Echo", null, "2026-02-01", null, 0.0, 0, 0), listOf("8", "Foxtrot", 1.0, "2025-02-01", null, 2.0, 49, 0))
        fun day(value: Any?) = value?.let { "${it}T10:00:00.0000000Z" }
        val rows = films.map { AnimeRows().movie(obj("Id" to it[0], "Name" to it[1], "SortName" to it[1], "CommunityRating" to it[2], "DateCreated" to day(it[3]), "ProviderIds" to obj("Tmdb" to "t${it[0]}"), "UserData" to obj("Played" to (it[4] != null), "LastPlayedDate" to day(it[4])))) }
        val known = films.filter { it[5] != null }; val works = AnimeWorks(movie = known.associate { "t${it[0]}" to AnimeMovieMatch("s${it[0]}", "manual") }, subjects = known.associate { "s${it[0]}" to AnimeSubject(score = it[5] as Double, votes = it[6] as Int, rank = it[7] as Int) })
        val library = AnimeLibrary.of("m", "电影", "movies", AnimeLists(movies = rows)); val index = AnimeIndex(library, works, clock("Asia/Shanghai")); val alone = AnimeIndex(library, null, clock("Asia/Shanghai"))
        fun ids(of: AnimeIndex, by: String, way: String) = of.sorted(of.query().list, by, direction = way).map { of.card(it).id }
        fun both(of: AnimeIndex, by: String, up: String, down: String, own: String) { assertEquals("$by up", up.split(' '), ids(of, by, "asc")); assertEquals("$by down", down.split(' '), ids(of, by, "desc")); assertEquals("$by by itself", (if (own == "asc") up else down).split(' '), ids(of, by, "")) }
        both(index, "rank", "1 50 6 2 3 4 7 8", "2 1 50 6 3 4 7 8", "asc")
        both(index, "score", "2 1 50 6 3 8 4 7", "1 50 6 2 3 8 4 7", "desc")
        both(alone, "score", "8 4 1 50 6 2 3 7", "2 1 50 6 4 8 3 7", "desc")
        both(index, "played", "3 1 50 6 2 4 7 8", "1 50 6 3 2 4 7 8", "desc")
        both(index, "added", "8 2 3 7 1 50 6 4", "1 50 6 3 7 2 8 4", "desc")
        both(index, "name", "1 2 3 4 7 8 50 6", "50 6 8 7 4 3 2 1", "asc")
    }

    /** The table all clients share (tests/fixtures/anime-index); it is written by the scripts' own tests and may not be there yet. */
    @Test fun `both ways of every order as the scripts give them`() {
        val file = java.io.File("../../tests/fixtures/anime-index/sort-directions.json"); org.junit.Assume.assumeTrue("no table of directions here", file.exists())
        // The table may call its works m310 and t410. TMDB's own ids are digits, and the client's reading of the backend takes no others.
        val root = JSONObject(file.readText().replace(Regex("\"[mt](\\d+)\""), "\"$1\"")); val problems = ArrayList<String>(); var checked = 0
        val libraries = root.objects("libraries").map { one -> one.child("view")!!.let { AnimeLibrary.of(it.text("id")!!, it.text("name")!!, it.text("type")!!, lists(one.child("lists")!!)) } }; val works = AnimeMetadataClient.works(root.child("works")!!)
        val indexes = root.objects("indexes").map { AnimeIndex(libraries[it.whole("library")!!], if (it.flag("works") == true) works else null, AnimeClock(root.number("now")!!, ZoneId.of(it.text("zone")!!))) }
        root.objects("queries").forEachIndexed { at, one ->
            val index = indexes[one.whole("index")!!]; val chosen = selection(one); val list = index.query(chosen).list; val sorts = one.child("sorts")!!
            for (rule in sorts.fields()) for (way in listOf("asc", "desc", "")) {
                checked++; val expected = sorts.child(rule)!!.let { it.opt(way.ifEmpty { it.text("own")!! }) }
                difference(expected, index.sorted(list, rule, chosen, way).map { if (rule == "premiere") listOf(index.card(it).id, it.premiere, AnimeIndex.group(it.premiere)) else index.card(it).id }, "queries[$at] ${one.child("selection")} by $rule '$way'")?.let { problems += it }
            }
        }
        check(problems, checked)
    }

    @Test fun `what a card shows`() {
        val problems = ArrayList<String>(); var checked = 0
        root.objects("queries").forEachIndexed { at, one ->
            val views = one.list("views") ?: return@forEachIndexed; val index = indexes[one.whole("index")!!]; val chosen = selection(one); val list = index.query(chosen, allowed(one)).list
            checked += list.size
            difference(views, list.map { json(index.view(it, chosen)) }, "queries[$at] ${one.child("selection")} views")?.let { problems += it }
        }
        check(problems, checked); assertEquals(416, checked)
    }

    @Test fun `the weekly schedule`() {
        val problems = ArrayList<String>(); val all = root.objects("schedules")
        all.forEachIndexed { at, one ->
            val index = indexes[one.whole("index")!!]; val week = AnimeWeek.of(index, if (index.enriched) schedule else null, one.flag("mine") == true, one.flag("all") == true)
            fun told(item: AnimeWeek.Entry) = obj("at" to item.at, "title" to item.title, "minutes" to item.minutes, "time" to item.time, "timeTitle" to item.timeTitle, "number" to item.number, "state" to listOf(item.kind, item.state), "card" to item.entry?.let { index.card(it).id },
                "season" to item.entry?.let { index.season(it)?.number }, "mine" to item.mine, "carried" to item.carried, "poster" to json(item.poster), "image" to item.poster?.cover.orEmpty(), "subjectId" to item.subject)
            val found = obj("index" to one.whole("index"), "mine" to one.flag("mine"), "all" to one.flag("all"), "enriched" to week.enriched, "quarter" to week.quarter, "totals" to obj("all" to week.all, "library" to week.library, "mine" to week.mine),
                "finished" to week.finished, "later" to week.later, "beside" to obj("finished" to week.finishedBeside.map(::told), "later" to week.laterBeside.map(::told)), "week" to week.days.map { day -> obj("weekday" to day.weekday, "day" to day.day, "today" to day.today, "past" to day.past, "items" to day.items.map(::told)) })
            difference(one, found, "schedules[$at] index ${one.whole("index")} mine ${one.flag("mine")} all ${one.flag("all")}")?.let { problems += it }
        }
        check(problems, all.size); assertEquals(20, all.size)
    }
}
