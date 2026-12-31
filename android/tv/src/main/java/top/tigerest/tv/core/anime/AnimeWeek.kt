package top.tigerest.tv.core.anime

import kotlin.math.abs

/** A week of broadcasts: seven days from Monday, a day running 05:00 to 05:00 on the index's clock. A port of native/animeIndex.js. */
internal class AnimeWeek(val days: List<Day>, val enriched: Boolean, val quarter: String) {
    class Entry(
        val title: String, val minutes: Int, /** '25:30'; [timeTitle] then says '次日 01:30'. */ val time: String, val timeTitle: String, /** The episode of this week; 0 without one. */ val number: Double,
        /** in, new, wait or nothing, and the words shown. */ val kind: String, val state: String,
        /** The card and its season in the index; null for a show the library does not have. */ val entry: AnimeEntry?,
        val mine: Boolean, /** Carried over from an earlier quarter. */ val carried: Boolean, val poster: AnimePoster?, val subject: String,
    ) { /** Its place among the week's entries, in the order they were found. */ var at = 0 }
    class Day(/** 0 Sunday to 6 Saturday. */ val weekday: Int, val day: String, val today: Boolean, val past: Boolean) { var items: List<Entry> = emptyList() }

    /** Finished this quarter, and not yet started (with the day they start). */
    val finished = ArrayList<String>(); val later = ArrayList<String>()
    /** The same works as entries, a season once: what finished last and what begins first in front. One that goes on this week, or of which more is to come, has not finished. */
    var finishedBeside: List<Entry> = emptyList(); private set; var laterBeside: List<Entry> = emptyList(); private set
    var all = 0; private set; var library = 0; private set; var mine = 0; private set
    private var found = 0

    companion object {
        /** [answer]: the backend's schedule for the quarter, or null when there is only the media server to go by. [mine]: only what the user follows. [all]: also this quarter's shows the library does not have. */
        fun of(index: AnimeIndex, answer: AnimeSchedule?, mine: Boolean = false, all: Boolean = false): AnimeWeek {
            val clock = index.clock; val at = clock.local(clock.now - AnimeSlot.DAY_STARTS * AnimeDays.HOUR); val today = at.day; val monday = AnimeDays.add(today, -((at.weekday + 6) % 7))
            val week = AnimeWeek(AnimeIndex.WEEK_ORDER.mapIndexed { offset, weekday -> AnimeDays.add(monday, offset).let { Day(weekday, it, it == today, it < today) } }, answer != null, answer?.quarter.orEmpty())
            val places = week.days.associateBy { it.weekday }
            fun following(card: AnimeCard?) = card != null && ("following" in card.my || "new" in card.my)
            fun shown(held: Boolean, isMine: Boolean) = (all || held) && (!mine || isMine)
            fun put(day: Day, entry: Entry) {
                week.all++; if (entry.entry != null) week.library++; if (entry.mine) week.mine++
                if (!shown(entry.entry != null, entry.mine)) return
                entry.at = week.found++; day.items += entry
            }
            if (answer != null) week.fill(index, answer, places, ::following, ::shown, ::put)
            // The media server alone: what is airing in the library, on the weekday its last three episodes share.
            else index.cards.forEachIndexed { cardAt, card -> card.seasons.forEachIndexed eachSeason@{ seasonAt, season ->
                if (!season.airing) return@eachSeason
                val day = places[season.weekday ?: return@eachSeason]!!; val episode = season.episodes.firstOrNull { it.number > 0 && it.aired == day.day }; val due = day.past || day.today
                val state = if (episode != null) state(card, season, episode, true, day, "") else if (due) "wait" to "这周的还没入库" else "" to "更新至第 ${season.maxIndex} 集"
                put(day, Entry(card.name, 0, "", "", (episode?.number ?: 0).toDouble(), state.first, state.second, AnimeEntry(cardAt, seasonAt), following(card), false, AnimeIndex.poster(card, season), ""))
            } }
            for (day in week.days) day.items = day.items.sortedWith(compareBy({ it.minutes }, { it.title }, { it.subject }, { it.entry?.let(index::card)?.id.orEmpty() }, { it.entry?.let(index::season)?.number ?: 0 }))
            for (entry in week.finishedBeside + week.laterBeside) entry.at = week.found++
            return week
        }

        private fun state(card: AnimeCard, season: AnimeSeasonCard, episode: AnimeEpisode?, aired: Boolean, day: Day, label: String): Pair<String, String> = when {
            episode != null -> if (episode.played) "in" to "已入库 · 看过了" else if (card.watched != 0) "new" to "已入库 · 还有 ${season.unwatched} 集没看" else "in" to "已入库"
            aired -> "wait" to "已播出 · 等待入库"
            day.today && label.isNotEmpty() -> "wait" to "今天 $label 播出"
            else -> "" to "还没播出"
        }
    }

    /** How far the viewer is with a season that has finished. */
    private fun seen(season: AnimeSeasonCard) = if (season.watched == 0) "in" to "已入库" else if (season.unwatched != 0) "wait" to "还有 ${season.unwatched} 集没看" else "in" to "看完了"

    private fun fill(index: AnimeIndex, answer: AnimeSchedule, places: Map<Int, Day>, following: (AnimeCard?) -> Boolean, shown: (Boolean, Boolean) -> Boolean, put: (Day, Entry) -> Unit) {
        val clock = index.clock
        // Minutes counted from one fixed day, to tell whether this week's broadcast has gone out.
        val now = clock.local(clock.now); val nowMinutes = AnimeDays.at(now.day) / AnimeDays.MINUTE + now.hours * 60 + now.minutes
        class Owner(val entry: AnimeEntry, val first: Int)
        val owners = HashMap<String, Owner>(); val asked = answer.items.mapTo(HashSet()) { it.subject }
        index.cards.forEachIndexed { cardAt, card -> card.seasons.forEachIndexed { seasonAt, season -> for (match in season.matches) if (match.id in asked) owners.getOrPut(match.id) { Owner(AnimeEntry(cardAt, seasonAt), match.first) } } }
        val over = ArrayList<Pair<String, Entry>>(); val ahead = ArrayList<Pair<String, Entry>>()
        for (item in answer.items) {
            val slot = AnimeSlot.of(item.details.broadcastStart, clock) ?: continue; val day = places[slot.weekday] ?: continue
            val owner = owners[item.subject]; val card = owner?.let { index.card(it.entry) }; val season = owner?.let { index.season(it.entry) }
            val dated = item.episodes.filter { it.aired.isNotEmpty() }
            val title = listOf(card?.name, item.details.nameCn, item.details.name).firstOrNull { !it.isNullOrEmpty() }.orEmpty()
            // Bangumi dates a late-night episode by either of its two days.
            var place = -1; var nearest = 2.0
            dated.forEachIndexed { at, one -> val off = abs(AnimeDays.between(one.aired, day.day)); if (off <= 1 && off < nearest) { place = at; nearest = off } }
            val isMine = following(card)
            if (place < 0 && dated.isNotEmpty()) {
                val listed = shown(card != null, isMine)
                fun beside(date: String, said: String, state: Pair<String, String>?) = date to (state ?: ("" to "片库里没有")).let { (kind, words) ->
                    Entry(title, 0, date.split('-').let { "${it[1].toInt()}/${it[2].toInt()} $said" }, "", 0.0, kind, words, owner?.entry, isMine, item.carried, if (card != null) AnimeIndex.poster(card, season) else item.image?.let { AnimePoster("", "", it) }, item.subject) }
                if (dated.last().aired < days[0].day) { if (listed) { finished += title; over += beside(dated.last().aired, "播完", season?.let(::seen)) }; continue }
                if (days[6].day < dated[0].aired) { if (listed) { later += title + " " + AnimeIndex.dayTitle(dated[0].aired); ahead += beside(dated[0].aired, "开播", season?.let { "" to "还没播出" }) }; continue }
            }
            val aired = place >= 0 && AnimeDays.at(day.day) / AnimeDays.MINUTE + slot.minutes <= nowMinutes
            // Bangumi numbers on across seasons; the library's number is counted from where the match starts.
            val number = if (place < 0) 0.0 else if (owner != null) (owner.first + place).toDouble() else dated[place].sort
            val episode = if (number == 0.0) null else season?.episodes?.firstOrNull { it.number.toDouble() == number || it.end != 0 && it.number <= number && it.end >= number }
            val state = if (place < 0) "" to "这周停播" else if (card != null && season != null) state(card, season, episode, aired, day, slot.label) else "" to "片库里没有"
            put(day, Entry(title, slot.minutes, slot.label, if (slot.late) "次日 ${slot.time}" else "", number, state.first, state.second, owner?.entry, isMine, item.carried,
                if (card != null) AnimeIndex.poster(card, season) else item.image?.let { AnimePoster("", "", it) }, item.subject))
        }
        fun place(entry: Entry) = entry.entry?.let { it.card to it.season }
        val told = days.flatMap { it.items }.mapNotNullTo(HashSet(), ::place)
        fun once(list: List<Pair<String, Entry>>) = list.filter { (_, entry) -> place(entry)?.let(told::add) != false }
        val byTitle = compareBy<Pair<String, Entry>>({ it.second.title }, { it.second.subject })
        laterBeside = once(ahead).sortedWith(compareBy<Pair<String, Entry>> { it.first }.then(byTitle)).map { it.second }
        finishedBeside = once(over).sortedWith(compareByDescending<Pair<String, Entry>> { it.first }.then(byTitle)).map { it.second }
    }
}
