package top.tigerest.tv.core.anime

// What is kept on the device, and how it is laid out in its files. A change here needs a new AnimeIndexStore.FORMAT.

/** A library's record: its rows, and how the last reads went. Times are milliseconds since 1970, as in the other clients' records. */
internal class AnimeShelfRecord(
    val type: String, val name: String, /** When all of it was last read. */ val full: Double, /** The server's time of the last check. */ val synced: Double,
    /** Whether the server answers a request for what changed since a time, and for what this user watched since a time. */ val delta: Boolean, val userDelta: Boolean,
    /** How far the server's own counts were from what its lists gave, by type. */ val skew: List<Int>, val lists: AnimeLists,
) {
    companion object : RecordForm<AnimeShelfRecord> {
        override val kind = 1
        override fun write(out: RecordWriter, record: AnimeShelfRecord) = with(out) {
            text(record.type); text(record.name); number(record.full); number(record.synced); flag(record.delta); flag(record.userDelta); all(record.skew) { whole(it) }
            fun work(row: AnimeWorkRow) {
                text(row.id); text(row.name); text(row.original); text(row.sortName); number(row.year); shared(row.premiere); number(row.rating); text(row.tmdb); shared(row.created); text(row.poster); text(row.backdrop)
                maybe(row.user) { flag(it.played); maybe(it.unplayed) { count -> whole(count) }; flag(it.favorite); shared(it.last) }
                maybe(row.end) { shared(it) }; maybe(row.minutes) { whole(it) }
                for (names in listOf(row.genres, row.studios, row.directors)) maybe(names) { all(it) { name -> shared(name) } }
            }
            all(record.lists.series, ::work); all(record.lists.movies, ::work)
            all(record.lists.seasons) { text(it.id); shared(it.series); shared(it.seriesName); whole(it.number); shared(it.premiere); text(it.poster) }
            all(record.lists.episodes) { row ->
                text(row.id); shared(row.series); shared(row.seriesName); shared(row.season); whole(row.seasonNumber)
                row.episode.let { whole(it.number); shared(it.aired); shared(it.created); flag(it.played); shared(it.lastPlayed); whole(it.end) }
            }
            all(record.lists.strayTmdb.entries) { shared(it.key); text(it.value) }
        }
        override fun read(from: RecordReader) = with(from) {
            fun work() = AnimeWorkRow(text(), text(), text(), text(), number(), shared(), number(), text(), shared(), text(), text(),
                maybe { AnimeUserRow(flag(), maybe { whole() }, flag(), shared()) }, maybe { shared() }, maybe { whole() }, maybe { all { shared() } }, maybe { all { shared() } }, maybe { all { shared() } })
            AnimeShelfRecord(text(), text(), number(), number(), flag(), flag(), all { whole() }, run {
                val series = all { work() }; val movies = all { work() }
                val seasons = all { AnimeSeasonRow(text(), shared(), shared(), whole(), shared(), text()) }
                val episodes = all { AnimeEpisodeRow(text(), shared(), shared(), shared(), whole(), AnimeEpisode(whole(), shared(), shared(), flag(), shared(), whole())) }
                AnimeLists(series, seasons, episodes, movies, all { shared() to text() }.toMap())
            })
        }
    }
}

/** What the backend has answered, by TMDB id, with when it was asked. */
internal data class AnimeWorksRecord(val tv: Map<String, Series> = emptyMap(), val movie: Map<String, Movie> = emptyMap(), val subjects: Map<String, AnimeSubject> = emptyMap()) {
    data class Series(
        val at: Double, /** The seasons that were asked about. */ val asked: List<Int>, val matches: List<AnimeSeasonMatch>, /** The show's entries the backend put at no season. */ val others: List<AnimeSeasonMatch> = emptyList(),
        /** The backend was still finding out and said when to ask again; how often that has been tried. */ val retry: Double? = null, val tries: Int = 0,
    )
    data class Movie(val at: Double, val match: AnimeMovieMatch?, val retry: Double? = null, val tries: Int = 0)

    /** The answers as the index reads them. An id the backend had nothing for is absent. */
    val works: AnimeWorks get() {
        val matched = HashMap<String, List<AnimeSeasonMatch>>(); val others = HashMap<String, List<AnimeSeasonMatch>>(); val films = HashMap<String, AnimeMovieMatch>()
        for ((id, one) in tv) { if (one.matches.isNotEmpty()) matched[id] = one.matches; if (one.others.isNotEmpty()) others[id] = one.others }
        for ((id, one) in movie) one.match?.let { films[id] = it }
        return AnimeWorks(matched, others, films, subjects)
    }

    companion object : RecordForm<AnimeWorksRecord> {
        override val kind = 2
        override fun write(out: RecordWriter, record: AnimeWorksRecord) = with(out) {
            fun match(one: AnimeSeasonMatch) { whole(one.season); text(one.subject); maybe(one.firstEpisode) { whole(it) }; maybe(one.lastEpisode) { whole(it) }; for (word in listOf(one.firstAired, one.lastAired, one.confidence)) maybe(word) { shared(it) } }
            all(record.tv.entries) { (id, one) -> text(id); number(one.at); all(one.asked) { whole(it) }; all(one.matches, ::match); all(one.others, ::match); maybe(one.retry) { number(it) }; whole(one.tries) }
            all(record.movie.entries) { (id, one) -> text(id); number(one.at); maybe(one.match) { text(it.subject); maybe(it.confidence) { word -> shared(word) } }; maybe(one.retry) { number(it) }; whole(one.tries) }
            all(record.subjects.entries) { (id, one) -> text(id); subject(one) }
        }
        override fun read(from: RecordReader) = with(from) {
            fun match() = AnimeSeasonMatch(whole(), text(), maybe { whole() }, maybe { whole() }, maybe { shared() }, maybe { shared() }, maybe { shared() })
            AnimeWorksRecord(all { text() to Series(number(), all { whole() }, all { match() }, all { match() }, maybe { number() }, whole()) }.toMap(),
                all { text() to Movie(number(), maybe { AnimeMovieMatch(text(), maybe { shared() }) }, maybe { number() }, whole()) }.toMap(), all { text() to subject() }.toMap())
        }
        fun RecordWriter.subject(one: AnimeSubject) {
            fun words(value: String?) = maybe(value) { text(it) }
            fun count(value: Int?) = maybe(value) { whole(it) }
            words(one.name); words(one.nameCn); all(one.aliases) { text(it) }; words(one.date); count(one.episodes); maybe(one.score) { number(it) }; count(one.votes); count(one.rank); count(one.collects)
            all(one.tags) { shared(it) }; maybe(one.source) { shared(it) }; all(one.studios) { shared(it) }; all(one.directors) { shared(it) }; words(one.broadcastStart); words(one.end); words(one.summary)
        }
        fun RecordReader.subject() = AnimeSubject(maybe { text() }, maybe { text() }, all { text() }, maybe { text() }, maybe { whole() }, maybe { number() }, maybe { whole() }, maybe { whole() }, maybe { whole() },
            all { shared() }, maybe { shared() }, all { shared() }, all { shared() }, maybe { text() }, maybe { text() }, maybe { text() })
    }
}

internal class AnimeScheduleRecord(val at: Double, val schedule: AnimeSchedule) {
    companion object : RecordForm<AnimeScheduleRecord> {
        override val kind = 3
        override fun write(out: RecordWriter, record: AnimeScheduleRecord) = with(out) {
            number(record.at); text(record.schedule.quarter)
            all(record.schedule.items) { one -> text(one.subject); with(AnimeWorksRecord) { subject(one.details) }; all(one.episodes) { number(it.sort); shared(it.aired) }; maybe(one.image) { text(it) }; flag(one.carried) }
        }
        override fun read(from: RecordReader) = with(from) {
            AnimeScheduleRecord(number(), AnimeSchedule(text(), all { AnimeScheduleItem(text(), with(AnimeWorksRecord) { subject() }, all { AnimeScheduleItem.Episode(number(), shared()) }, maybe { text() }, flag()) }))
        }
    }
}
