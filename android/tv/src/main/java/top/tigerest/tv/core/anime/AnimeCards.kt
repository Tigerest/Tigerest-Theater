package top.tigerest.tv.core.anime

import kotlin.math.abs

// The cards of the wall: a series with its seasons, or a film, with what the backend knows of it. A port of the second part
// of native/animeIndex.js.

/** One season of a series, with what the backend knows of it. */
internal class AnimeSeasonCard(season: AnimeLibrary.Season, works: AnimeWorks?, clock: AnimeClock, whole: Boolean, placed: List<AnimeSeasonMatch>) {
    /** A season in two cours is two Bangumi subjects, each with its own start. */
    class Part(val first: String, /** Empty without one. */ val subject: String)
    class Match(val id: String, /** The season's episode number the subject's first episode is. */ val first: Int, val data: AnimeSubject)

    val number = season.number; val id = season.id; val poster = season.poster; val episodes = season.episodes
    val matches: List<Match> = placed.mapNotNull { match -> works?.subjects?.get(match.subject)?.let { Match(match.subject, match.firstEpisode ?: 1, it) } }
    val parts: List<Part>
    /** The day it started airing. */
    val first: String get() = parts[0].first
    val quarters: List<AnimeQuarter>
    /** Episodes in the library, and the files they are in. */
    val count: Int; val files: Int
    val maxIndex: Int
    val lastAired: String; val lastCreated: String; val lastPlayed: String
    val watched: Int; val unwatched: Int get() = files - watched
    /** Episodes the season has by Bangumi's count, and the number of its last one. */
    val expected: Int; val lastNumber: Int
    /** Episodes a finished season lacks. */
    val missing: Int
    val airing: Boolean; val upcoming: Boolean
    val slot: AnimeSlot?; val weekday: Int?
    val subject: AnimeSubject?; val subjectId: String
    val score: Double; val rank: Int; val votes: Int
    /** For each group of filters (by its place), the options the season has; and of the years and the quarters those of each cour. */
    var bits = NONE; var years = NONE; var months = NONE

    init {
        val latest = matches.lastOrNull(); val own = episodes.indexOfFirst { it.number > 0 }.let { if (it < 0) emptyList() else episodes.subList(it, episodes.size) }
        val firstOwn = own.firstOrNull { it.aired.isNotEmpty() }?.aired ?: season.premiere
        parts = if (matches.size > 1) matches.map { match ->
            Part(own.firstOrNull { it.number >= match.first && it.aired.isNotEmpty() }?.aired ?: match.data.date?.ifEmpty { null } ?: firstOwn, match.id)
        } else listOf(Part(firstOwn.ifEmpty { latest?.data?.date.orEmpty() }, latest?.id.orEmpty()))
        quarters = parts.filter { it.first.isNotEmpty() }.map { AnimeQuarter.of(it.first) }
        var count = 0; var watched = 0; var maxIndex = 0; var lastAired = ""; var ahead = false
        for (one in own) {
            count += one.span; if (one.played) watched++; maxIndex = maxOf(maxIndex, one.last)
            if (one.aired > clock.today) ahead = true else lastAired = AnimeText.later(lastAired, one.aired)
        }
        this.count = count; files = own.size; this.watched = watched; this.maxIndex = maxIndex; this.lastAired = lastAired
        lastCreated = episodes.fold("") { last, one -> AnimeText.later(last, one.created) }; lastPlayed = episodes.fold("") { last, one -> AnimeText.later(last, one.lastPlayed) }
        expected = if (matches.isNotEmpty() && matches.all { (it.data.episodes ?: 0) != 0 }) matches.sumOf { it.data.episodes ?: 0 } else 0
        lastNumber = latest?.takeIf { (it.data.episodes ?: 0) != 0 }?.let { it.first - 1 + it.data.episodes!! } ?: 0
        val recently = lastAired.isNotEmpty() && AnimeDays.between(clock.today, lastAired) <= AIRING_WINDOW
        upcoming = firstOwn.isNotEmpty() && clock.today < firstOwn && lastAired.isEmpty()
        airing = if (latest != null && !upcoming) {
            val began = AnimeDays.parse(latest.data.broadcastStart); val end = latest.data.end.orEmpty()
            val ended = end.isNotEmpty() && AnimeDays.parse(end) < clock.now - 2 * AnimeDays.DAY
            val complete = lastNumber > 0 && maxIndex >= lastNumber && !ahead
            val running = began <= clock.now && end.isEmpty() && began >= clock.now - RUNNING_WINDOW * AnimeDays.DAY
            !ended && !complete && (recently || running)
        } else recently
        slot = AnimeSlot.of(latest?.data?.broadcastStart, clock)
        // Without a broadcast time: the weekday the last three episodes share.
        weekday = slot?.weekday ?: own.filter { it.aired.isNotEmpty() && it.aired <= clock.today }.takeLast(3).takeIf { it.size == 3 }?.map { AnimeDays.weekday(it.aired) }?.let { days -> days[0].takeIf { days[1] == it && days[2] == it } }
        missing = if (whole && !airing && !upcoming && expected > count) expected - count else 0
        val scored = matches.lastOrNull { (it.data.score ?: 0.0) != 0.0 }?.data
        subject = latest?.data; subjectId = latest?.id.orEmpty()
        score = scored?.score ?: 0.0; rank = scored?.rank ?: 0; votes = scored?.votes ?: 0
    }

    companion object {
        val NONE = IntArray(0)
        const val AIRING_WINDOW = 21.0              // days since the newest episode aired
        const val RUNNING_WINDOW = 200.0            // days a broadcast without an end date is taken to run
        private const val PART_FITS = 21.0; private const val OTHER_FITS = 21.0; private const val MOVED_FITS = 10.0      // days

        /**
         * Which Bangumi subjects each season of a show is (the script's partsOfShow). The backend lays a show's subjects out by
         * TMDB's seasons and says the day each began and ended; it cannot see the library, so the library's own air dates have
         * the last word:
         *  - a part stands when its first episode in the library aired within three weeks of the day the part began (or, where the
         *    library lacks the part's first episodes, no later than a weekly run would put it). An episode shown ahead of the
         *    run, or one dated wrongly, does not unseat it: the part also stands when most of its episodes in the library aired
         *    where the run puts them, or the last of them within three weeks of the day the part ended;
         *  - a later part the library has no episode of does not;
         *  - a season left with none takes whichever of the show's subjects began when it did, from those the backend put at no
         *    season ([others]) or at a season where they did not stand.
         * An administrator's match is not questioned, and neither is one there is no date to hold against. While the episodes are
         * still being read ([whole] is false) the backend's layout is taken as it is.
         */
        fun placed(matches: List<AnimeSeasonMatch>, others: List<AnimeSeasonMatch>, seasons: List<AnimeLibrary.Season>, subjects: Map<String, AnimeSubject>, whole: Boolean): Map<Int, List<AnimeSeasonMatch>> {
            if (matches.isEmpty() && others.isEmpty()) return emptyMap()
            fun known(match: AnimeSeasonMatch) = match.subject in subjects && match.confidence != "low"
            fun apart(match: AnimeSeasonMatch, day: String): Double? = if (match.firstAired.isNullOrEmpty() || day.isEmpty()) null else abs(AnimeDays.between(match.firstAired, day))
            val placed = HashMap<Int, List<AnimeSeasonMatch>>()
            // Parts that did not stand at the season the backend put them at.
            val free = ArrayList<Pair<Int, AnimeSeasonMatch>>()
            for (season in seasons) {
                val own = season.episodes.filter { it.number > 0 }; val kept = ArrayList<AnimeSeasonMatch>(1)
                matches.filter { it.season == season.number && known(it) }.forEachIndexed { at, match ->
                    if (match.confidence == "manual" || !whole) { kept += match; return@forEachIndexed }
                    val from = match.firstEpisode?.takeIf { it != 0 } ?: 1; val to = match.lastEpisode ?: 0
                    val held = own.filter { it.last >= from }; val dated = held.firstOrNull { it.aired.isNotEmpty() }; val began = match.firstAired
                    var fits = true
                    if (at != 0 && held.isEmpty()) fits = false
                    else if (!began.isNullOrEmpty() && dated != null) {
                        // Days from the part's start to an episode: a weekly run puts episode n at (n - first) weeks, a release in one go at none.
                        fun begins(one: AnimeEpisode) = AnimeDays.between(one.aired, began).let { it >= -PART_FITS && it <= PART_FITS + 7 * maxOf(0, one.number - from) }
                        fits = begins(dated)
                        if (!fits) {
                            // Days from the last episode here to the part's end: none, or a week for each episode the library lacks after it.
                            val run = held.filter { it.aired.isNotEmpty() && (to == 0 || it.number <= to) }; val last = run.lastOrNull()
                            val ends = last != null && !match.lastAired.isNullOrEmpty() && AnimeDays.between(match.lastAired, last.aired).let { it >= -PART_FITS && it <= PART_FITS + 7 * maxOf(0, to - last.last) }
                            fits = ends || run.count(::begins) * 2 > run.size
                        }
                    } else if (at == 0 && dated == null) fits = apart(match, season.premiere)?.let { it <= PART_FITS } ?: true
                    if (fits) kept += match else free += season.number to match
                }
                placed[season.number] = kept
            }
            if (!whole) return placed
            val taken = HashSet<String>()
            for (season in seasons) {
                if (season.number < 1 || placed[season.number].orEmpty().isNotEmpty()) continue
                val own = season.episodes.filter { it.number > 0 }; val day = own.firstOrNull { it.aired.isNotEmpty() }?.aired ?: season.premiere
                if (day.isEmpty()) continue
                var best: AnimeSeasonMatch? = null; var nearest = Double.MAX_VALUE
                fun offer(match: AnimeSeasonMatch, within: Double) {
                    if (!known(match) || match.confidence == "manual" || match.subject in taken) return
                    val off = apart(match, day) ?: return
                    if (off <= within && off < nearest) { best = match; nearest = off }
                }
                for (match in others) offer(match, OTHER_FITS)
                for ((from, match) in free) if (from != season.number) offer(match, MOVED_FITS)
                val found = best ?: continue
                taken += found.subject
                placed[season.number] = listOf(AnimeSeasonMatch(season.number, found.subject, 1, maxOf(own.maxOfOrNull { it.last } ?: 0, 1), found.firstAired, found.lastAired, "medium"))
            }
            return placed
        }
    }
}

/** A series or a film on the wall. */
internal class AnimeCard private constructor(val row: AnimeWorkRow, val movie: Boolean, /** The numbered seasons. */ val seasons: List<AnimeSeasonCard>, subjects: List<AnimeSubject>) {
    val id get() = row.id; val name get() = row.name
    val sortName get() = row.sortName.ifEmpty { row.name }
    val favorite get() = row.user?.favorite == true
    /** How many files the specials are. */
    var specials = 0; private set
    var count = 1; private set; var files = 1; private set; var watched = 0; private set
    val unwatched get() = files - watched
    var lastPlayed = ""; private set; var lastAdded = ""; private set; var lastAired = ""; private set
    var airing = false; private set
    /** following, new, shelved, unseen, done, fav */
    var my: List<String> = emptyList(); private set
    var score = 0.0; private set; var rank = 0; private set; var votes = 0; private set
    val collects = subjects.maxOfOrNull { it.collects ?: 0 } ?: 0
    var tags: List<String> = emptyList(); private set; var studios: List<String> = emptyList(); private set; var directors: List<String> = emptyList(); private set
    val source = subjects.firstOrNull { !it.source.isNullOrEmpty() }?.source.orEmpty(); val nameCn = subjects.firstOrNull()?.nameCn.orEmpty(); val summary = subjects.lastOrNull()?.summary.orEmpty()
    /** Its other names, to search by. */
    val aliases: List<String> = if (subjects.isEmpty()) emptyList() else if (movie) names(subjects[0]) else gather(subjects, 16, ::names)
    /** The first episode not watched after the last one that was. */
    class Next(val season: Int, val episode: Int, val started: Boolean)
    var next: Next? = null; private set
    /** The backend knows it. */
    val matched = subjects.isNotEmpty()
    /** For each group of filters (by its place), the options the card has: as bits for the small groups, as option numbers for the open-ended ones. */
    var bits = AnimeSeasonCard.NONE; var lists: Array<IntArray?> = EMPTY

    val latest get() = seasons.lastOrNull()

    companion object {
        private val EMPTY = arrayOfNulls<IntArray>(0)
        const val FOLLOWING_WINDOW = 90.0           // days since the user last watched it
        const val NEW_WINDOW = 14.0                 // days an unwatched episode counts as new

        /** The values the subjects of a show share most: the commonest first, then the one that stands earlier in its subject's list, then the one met first. */
        private fun gather(subjects: List<AnimeSubject>, limit: Int, pick: (AnimeSubject) -> List<String>): List<String> {
            class Seen(val value: String, val at: Int) { var count = 0 }
            val seen = LinkedHashMap<String, Seen>()
            for (subject in subjects) pick(subject).forEachIndexed { at, value -> seen.getOrPut(value) { Seen(value, at) }.count++ }
            return seen.values.sortedWith(compareBy({ -it.count }, { it.at })).take(limit).map { it.value }
        }
        private fun names(subject: AnimeSubject) = (listOf(subject.name.orEmpty(), subject.nameCn.orEmpty()) + subject.aliases).filter { it.isNotEmpty() }
        private fun next(seasons: List<AnimeSeasonCard>): Next? {
            var next: Next? = null; var started = false
            for (season in seasons) for (one in season.episodes) if (one.number > 0) { if (one.played) { next = null; started = true } else if (next == null) next = Next(season.number, one.number, started) }
            return next
        }

        /** [whole]: the library's episodes are all read. Until then a card knows its seasons and what aired lately, but not what the user has watched. */
        fun of(series: AnimeLibrary.Series, works: AnimeWorks?, clock: AnimeClock, whole: Boolean): AnimeCard {
            val row = series.row
            val placed = AnimeSeasonCard.placed(works?.tv?.get(row.tmdb).orEmpty(), works?.others?.get(row.tmdb).orEmpty(), series.seasons, works?.subjects.orEmpty(), whole)
            val all = series.seasons.map { AnimeSeasonCard(it, works, clock, whole, placed[it.number].orEmpty()) }
            val seasons = all.filter { it.number > 0 && (it.files != 0 || !whole) }; val subjects = seasons.flatMap { one -> one.matches.map { it.data } }
            return AnimeCard(row, false, seasons, subjects).apply {
                watched = seasons.sumOf { it.watched }; files = seasons.sumOf { it.files }; count = seasons.sumOf { it.count }
                specials = all.sumOf { if (it.number <= 0) it.episodes.size else 0 }
                lastPlayed = all.fold("") { last, one -> AnimeText.later(last, one.lastPlayed) }; lastAdded = all.fold("") { last, one -> AnimeText.later(last, one.lastCreated) }.ifEmpty { row.created }
                lastAired = seasons.fold("") { last, one -> AnimeText.later(last, one.lastAired) }; airing = seasons.any { it.airing }
                // Watched in part comes in three kinds; "new" can hold together with "following".
                val partly = watched > 0 && unwatched > 0; val following = partly && (airing || lastPlayed.isNotEmpty() && AnimeDays.between(clock.today, lastPlayed) <= FOLLOWING_WINDOW)
                my = ArrayList<String>(2).apply {
                    if (whole) {
                        if (following) add("following")
                        if (partly && seasons.any { season -> season.episodes.any { it.number > 0 && !it.played && it.created.isNotEmpty() && AnimeDays.between(clock.today, it.created) <= NEW_WINDOW } }) add("new")
                        if (partly && !following) add("shelved")
                        if (watched == 0) add("unseen") else if (unwatched == 0) add("done")
                    } else if (row.user?.played == true) add("done")
                    if (favorite) add("fav")
                }
                seasons.lastOrNull { it.score != 0.0 }?.let { score = it.score; rank = it.rank; votes = it.votes }
                if (matched) { tags = gather(subjects, 8) { it.tags }; studios = gather(subjects, 3) { it.studios }; directors = gather(subjects, 3) { it.directors } }
                if (whole && unwatched != 0) next = next(seasons)
            }
        }
        fun of(movie: AnimeWorkRow, works: AnimeWorks?): AnimeCard {
            val subject = works?.movie?.get(movie.tmdb)?.takeIf { it.confidence != "low" }?.let { works.subjects[it.subject] }
            return AnimeCard(movie, true, emptyList(), listOfNotNull(subject)).apply {
                val played = movie.user?.played == true; watched = if (played) 1 else 0
                lastPlayed = movie.user?.last.orEmpty(); lastAdded = movie.created; lastAired = movie.premiere
                my = listOfNotNull(if (played) "done" else "unseen", if (favorite) "fav" else null)
                score = subject?.score ?: 0.0; rank = subject?.rank ?: 0; votes = subject?.votes ?: 0
                tags = subject?.tags.orEmpty().take(8); studios = (subject?.studios.orEmpty().ifEmpty { movie.studios.orEmpty() }).take(3); directors = (subject?.directors.orEmpty().ifEmpty { movie.directors.orEmpty() }).take(3)
            }
        }
    }
}
