package top.tigerest.tv.core.anime

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.truncate

// The anime wall's rules are those of native/animeIndex.js, by way of AppleCore/Anime, and are checked case by case
// against answers generated from that script (anime-index-cases.json). A rule is changed in the script first, the cases
// are generated again, and then it is changed here: never here alone.
//
// This file holds what the script takes from JavaScript itself: how a text is cut and read as a number, how a date is
// read, and what a moment is on a clock. Two texts are ordered by UTF-16 code units there and in Kotlin alike.

internal object AnimeText {
    /** text.slice(from, to) */
    fun slice(text: String, from: Int, to: Int = Int.MAX_VALUE): String { val start = minOf(from, text.length); return text.substring(start, to.coerceIn(start, text.length)) }
    /** String(number).padStart(2, '0') */
    fun pad(number: Int): String = if (number in 0..9) "0$number" else number.toString()
    /** Number(text) */
    fun number(text: String): Double {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return 0.0
        return if (trimmed.all { it in '0'..'9' || it in "+-.eE" }) trimmed.toDoubleOrNull() ?: Double.NaN else Double.NaN
    }
    /** String(number) */
    fun string(number: Double): String = if (number.isFinite() && number == Math.rint(number) && abs(number) < 1e15) number.toLong().toString() else number.toString()
    fun later(a: String, b: String) = if (a < b) b else a
}

/**
 * A day is the text 'YYYY-MM-DD' and days are compared as texts. Arithmetic on them goes through UTC, so no time zone
 * and no change of clocks moves one. Times are milliseconds since 1970, and what cannot be read is NaN, as in the script.
 */
internal object AnimeDays {
    const val DAY = 86_400_000.0; const val HOUR = 3_600_000.0; const val MINUTE = 60_000.0

    private fun daysFromCivil(year: Int, month: Int, date: Int): Int {
        val y = if (month <= 2) year - 1 else year; val era = Math.floorDiv(y, 400); val yoe = y - era * 400
        val doy = (153 * (month + if (month > 2) -3 else 9) + 2) / 5 + date - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    /** Math.round: a half goes up. */
    fun round(value: Double): Double = floor(value + 0.5)

    /** Date.UTC(year, month - 1, date): a month or a date out of range carries over, and a year of two digits is of the last century. */
    fun utc(year: Double, month: Double, date: Double, twoDigits: Boolean = true): Double {
        if (!year.isFinite() || !month.isFinite() || !date.isFinite() || abs(year) >= 1e6 || abs(month) >= 1e6 || abs(date) >= 1e8) return Double.NaN
        var y = year.toInt(); val m = month.toInt() - 1
        if (twoDigits && y in 0..99) y += 1900
        return (daysFromCivil(y + Math.floorDiv(m, 12), Math.floorMod(m, 12) + 1, 1) + date.toInt() - 1) * DAY
    }
    /** The number [count] digits from [from] on make, or -1. */
    private fun digits(text: String, from: Int, count: Int): Int {
        if (from + count > text.length) return -1
        var number = 0
        for (at in from until from + count) { val digit = text[at] - '0'; if (digit !in 0..9) return -1; number = number * 10 + digit }
        return number
    }
    /** The start of a day, in UTC. */
    fun at(text: String): Double {
        if (text.length >= 10) {
            val year = digits(text, 0, 4); val month = digits(text, 5, 2); val date = digits(text, 8, 2)
            if (year >= 0 && month >= 0 && date >= 0) return utc(year.toDouble(), month.toDouble(), date.toDouble())
        }
        return utc(AnimeText.number(AnimeText.slice(text, 0, 4)), AnimeText.number(AnimeText.slice(text, 5, 7)), AnimeText.number(AnimeText.slice(text, 8, 10)))
    }
    /** The day a moment falls on, in UTC. */
    fun text(ms: Double): String {
        if (!ms.isFinite() || abs(ms) >= 8.64e15) return ""
        val day = LocalDate.ofEpochDay(floor(truncate(ms) / DAY).toLong()); val year = abs(day.year)
        return StringBuilder(10).apply {
            if (day.year < 0) append('-')
            for (limit in intArrayOf(1000, 100, 10)) if (year < limit) append('0')
            append(year).append('-').append(AnimeText.pad(day.monthValue)).append('-').append(AnimeText.pad(day.dayOfMonth))
        }.toString()
    }
    fun between(later: String, earlier: String): Double = round((at(later) - at(earlier)) / DAY)
    /** 0 Sunday to 6 Saturday; null when it is no day. */
    fun weekday(day: String): Int? = at(day).takeIf { it.isFinite() }?.let { weekday((it / DAY).toLong()) }
    fun weekday(epochDay: Long): Int = Math.floorMod(epochDay + 4, 7L).toInt()
    fun add(day: String, count: Int): String = text(at(day) + count * DAY)

    private class Cursor(val text: String) {
        var at = 0
        fun digits(count: Int) = digits(text, at, count).also { if (it >= 0) at += count }
        fun skip(vararg any: Char): Boolean = (at < text.length && text[at] in any).also { if (it) at++ }
        val done get() = at == text.length
    }
    /**
     * Date.parse, for the forms the server and the backend write: a date, or a date and a time with Z or an offset. Emby
     * writes seven digits of a second (2026-01-08T16:00:00.0000000Z). A time without a zone is on this device's clock, as in the script.
     */
    fun parse(value: String?): Double {
        val text = Cursor(value ?: return Double.NaN); val nothing = Double.NaN
        val year = text.digits(4); var month = 1; var date = 1
        if (year < 0) return nothing
        if (text.skip('-')) { month = text.digits(2); if (text.skip('-')) date = text.digits(2) }
        if (month !in 1..12 || date !in 1..31) return nothing
        val midnight = utc(year.toDouble(), month.toDouble(), date.toDouble(), twoDigits = false)
        if (text.done) return midnight
        if (!text.skip('T', 't', ' ')) return nothing
        val hours = text.digits(2); if (hours !in 0..24 || !text.skip(':')) return nothing
        val minutes = text.digits(2); if (minutes !in 0..59) return nothing
        var seconds = 0; var millis = 0
        if (text.skip(':')) {
            seconds = text.digits(2); if (seconds !in 0..59) return nothing
            if (text.skip('.')) {
                var read = 0
                while (true) { val digit = text.digits(1); if (digit < 0) break; if (read < 3) millis = millis * 10 + digit; read++ }
                if (read == 0) return nothing
                repeat(3 - read) { millis *= 10 }
            }
        }
        val inDay = hours * HOUR + minutes * MINUTE + seconds * 1000 + millis
        if (text.skip('Z', 'z')) return if (text.done) midnight + inDay else nothing
        val east = text.skip('+')
        if (east || text.skip('-')) {
            val offsetHours = text.digits(2); text.skip(':'); val offsetMinutes = text.digits(2)
            if (offsetHours < 0 || offsetMinutes < 0 || !text.done) return nothing
            return midnight + inDay - (if (east) 1 else -1) * (offsetHours * HOUR + offsetMinutes * MINUTE)
        }
        if (!text.done) return nothing
        val local = LocalDate.ofEpochDay((midnight / DAY).toLong()).atStartOfDay().plusSeconds(hours * 3600L + minutes * 60L + seconds)
        return local.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli().toDouble() + millis
    }

    /**
     * Emby writes an air date as midnight UTC or as the server's own midnight (16:00 the day before, for UTC+8). Half a
     * day on, both fall on the day meant.
     */
    fun day(value: String?): String = parse(value).let { if (it.isFinite()) text(it + 12 * HOUR) else "" }
    /** A time to the minute, as written. */
    fun minute(value: String?): String = if (value == null) "" else AnimeText.slice(value, 0, 16)
}

/** What a moment is on a clock: weekday 0 Sunday to 6 Saturday. */
internal class AnimeLocalTime(val day: String, val hours: Int, val minutes: Int, val weekday: Int)

/** The moment the index is built for, and the clock its days and weekdays are read on. [now] is in milliseconds since 1970. */
class AnimeClock(val now: Double, val zone: ZoneId) {
    /** The day it is on that clock. */
    val today: String = local(now).day
    internal fun local(ms: Double): AnimeLocalTime {
        val shifted = truncate(ms) + zone.rules.getOffset(Instant.ofEpochMilli(ms.toLong())).totalSeconds * 1000.0
        val days = floor(shifted / AnimeDays.DAY); val inDay = shifted - days * AnimeDays.DAY
        return AnimeLocalTime(AnimeDays.text(days * AnimeDays.DAY), (inDay / AnimeDays.HOUR).toInt(), (inDay % AnimeDays.HOUR / AnimeDays.MINUTE).toInt(), AnimeDays.weekday(days.toLong()))
    }
    /** The day the schedule is on: it begins at five in the morning, so a show at 00:30 belongs to the evening before. */
    val scheduleDay: String get() = local(now - AnimeSlot.DAY_STARTS * AnimeDays.HOUR).day
    /** The quarter the schedule is in, as the backend names it: 2026-10. It begins with the schedule's day. */
    val quarter: String get() = scheduleDay.let { day -> day.take(4) + "-" + AnimeText.pad((AnimeText.number(day.substring(5, 7)).toInt() - 1) / 3 * 3 + 1) }
    /** Neither midnight nor the start of the schedule's day lies between the two. */
    fun isSameDay(other: AnimeClock) = today == other.today && scheduleDay == other.scheduleDay
}

/**
 * A quarter of the anime calendar. A show that starts in the last days of March, June, September or December belongs to
 * the quarter that follows.
 */
internal class AnimeQuarter private constructor(val year: Int, /** The month it starts in. */ val month: Int) {
    /** 'YYYY-MM' */
    val key = "$year-${AnimeText.pad(month)}"
    /** '2026 秋' */
    val label = "$year ${NAMES[month] ?: "undefined"}"
    companion object {
        val NAMES = mapOf(1 to "冬", 4 to "春", 7 to "夏", 10 to "秋")
        // A library has thousands of seasons and some hundred quarters.
        private val known = ConcurrentHashMap<Int, AnimeQuarter>()
        fun of(day: String): AnimeQuarter {
            fun part(from: Int, to: Int) = AnimeText.number(AnimeText.slice(day, from, to)).let { if (it.isFinite() && abs(it) < 1e9) it.toInt() else 0 }
            var year = part(0, 4); val month = part(5, 7); val date = part(8, 10)
            var start = Math.floorDiv(month - 1, 3) * 3 + 1
            if (month % 3 == 0 && date >= 20) { start += 3; if (start > 12) { start = 1; year++ } }
            return if (year !in 0..9999 || start !in 1..12) AnimeQuarter(year, start) else known.getOrPut(year * 100 + start) { AnimeQuarter(year, start) }
        }
    }
}

/**
 * When a weekly broadcast falls on a clock: the weekday of the day it belongs to (01:30 belongs to the day before) and its
 * time. [label] counts the hour on from that day, 25:30 for 01:30.
 */
internal class AnimeSlot private constructor(val weekday: Int, /** From that day's midnight: 1530 for 25:30. */ val minutes: Int, val time: String, val label: String, val late: Boolean) {
    companion object {
        /** The schedule's day runs 05:00 to 05:00. */
        const val DAY_STARTS = 5
        /**
         * [near]: a moment; the broadcast of the week around it is the one read, so that where clocks change in spring and
         * autumn the time is this week's and not the first episode's.
         */
        fun of(start: String?, clock: AnimeClock, near: Double? = clock.now): AnimeSlot? {
            val began = AnimeDays.parse(start); if (!began.isFinite()) return null
            val week = 7 * AnimeDays.DAY; val ms = if (near == null) began else began + AnimeDays.round((near - began) / week) * week
            val at = clock.local(ms); val late = at.hours < DAY_STARTS
            return AnimeSlot(clock.local(ms - DAY_STARTS * AnimeDays.HOUR).weekday, (if (late) 1440 else 0) + at.hours * 60 + at.minutes,
                AnimeText.pad(at.hours) + ":" + AnimeText.pad(at.minutes), AnimeText.pad(at.hours + if (late) 24 else 0) + ":" + AnimeText.pad(at.minutes), late)
        }
    }
}
