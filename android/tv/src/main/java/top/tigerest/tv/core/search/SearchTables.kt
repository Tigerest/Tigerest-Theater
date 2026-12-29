package top.tigerest.tv.core.search

import java.text.Normalizer
import java.util.Locale

/**
 * The character tables of the title search: the two strings of native/librarySearchData.js, read the way
 * native/librarySearch.js reads them (a port by way of AppleCore/Search/SearchTables.swift). The system's own pinyin
 * would give one reading a character and find other titles than every other client does. Some 400 KB in memory: flat
 * arrays, no object for each character.
 */
class SearchTables(fold: String, pinyin: String) {
    /** Changes when the tables do; a kept list made with other tables is read again. */
    val version = "${fold.length}:${pinyin.length}"
    /** For each character from [HAN], the simplified one it is read as; 0: itself. */
    private val variants = CharArray(LAST - HAN + 1)
    /** The toneless readings. */
    private val names: Array<String>
    /** The readings of slot s are [readings] from [readingAt][s] to [readingAt][s + 1], as places in [names]. */
    private val readingAt = IntArray(SLOTS + 1)
    private val readings: ShortArray
    /** For each slot, one bit for each first letter of its readings. */
    private val letters = IntArray(SLOTS)
    /** The slots read as name n are [sounds] from [soundAt][n] to [soundAt][n + 1]. */
    private val soundAt: IntArray
    private val sounds: ShortArray

    init {
        for (at in 0 until fold.length - 1 step 2) if (fold[at].code in HAN..LAST) variants[fold[at].code - HAN] = fold[at + 1]
        val found = ArrayList<String>(); val nameOf = ShortArray(pinyin.length); val slotOf = ShortArray(pinyin.length); var pairs = 0
        fun letter(char: Char) = char in 'a'..'z'
        var at = 0
        // A reading is a run of a–z; the characters read that way follow it.
        while (at < pinyin.length) {
            if (!letter(pinyin[at])) { at++; continue }
            var end = at; while (end < pinyin.length && letter(pinyin[end])) end++
            val name = pinyin.substring(at, end)
            at = end; while (at < pinyin.length && !letter(pinyin[at])) at++
            if (at == end) continue
            for (place in end until at) { val slot = slot(pinyin[place]); if (slot >= 0) { nameOf[pairs] = found.size.toShort(); slotOf[pairs++] = slot.toShort(); readingAt[slot + 1]++; letters[slot] = letters[slot] or (1 shl name[0] - 'a') } }
            found += name
        }
        names = found.toTypedArray(); readings = ShortArray(pairs); sounds = ShortArray(pairs); soundAt = IntArray(names.size + 1)
        for (slot in 0 until SLOTS) readingAt[slot + 1] += readingAt[slot]
        val next = readingAt.copyOf()
        // The pairs come name by name, so the sounds are in order already; a slot's readings keep the order of the names.
        for (pair in 0 until pairs) { sounds[pair] = slotOf[pair]; soundAt[nameOf[pair] + 1]++; readings[next[slotOf[pair].toInt()]++] = nameOf[pair] }
        for (name in names.indices) soundAt[name + 1] += soundAt[name]
    }

    /** The readings of one character, sorted; for checking the tables. */
    fun readings(char: Char): List<String> = slot(char).let { slot -> if (slot < 0) emptyList() else (readingAt[slot] until readingAt[slot + 1]).map { names[readings[it].toInt()] }.sorted() }
    /** What a variant character is read as; null when it is read as itself. */
    fun variant(char: Char): Char? = if (char.code in HAN..LAST) variants[char.code - HAN].takeIf { it.code != 0 } else null
    /** Whether a reading of the character begins with the letter of [bit]. */
    internal fun begins(slot: Int, bit: Int) = letters[slot] and bit != 0

    /**
     * The form titles and searches are compared in: letters and digits only, lower case, full-width forms and accents
     * removed, and traditional or Japanese characters as their simplified ones.
     */
    fun fold(text: String?): String {
        val value = text.orEmpty(); val out = StringBuilder(value.length)
        if (value.all { it in ' '..'~' }) {
            for (char in value) { val low = if (char in 'A'..'Z') char + 32 else char; if (low in 'a'..'z' || low in '0'..'9') out.append(low) }
            return out.toString()
        }
        for (char in Normalizer.normalize(value, Normalizer.Form.NFKD)) if (char !in '\u0300'..'\u036f') out.append(char)
        // As JavaScript's toLowerCase: no language's own rules, and a Σ that ends a word becomes ς.
        val lower = Normalizer.normalize(out, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
        out.setLength(0); var at = 0
        while (at < lower.length) {
            val code = lower.codePointAt(at); at += Character.charCount(code)
            when (Character.getType(code).toByte()) {
                Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER, Character.MODIFIER_LETTER, Character.OTHER_LETTER,
                Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER,
                Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK -> if (code in HAN..LAST) out.append(variant(code.toChar()) ?: code.toChar()) else out.appendCodePoint(code)
            }
        }
        return out.toString()
    }

    /**
     * Where a pinyin search that has reached [query] at [from] ends in the text when it continues at [at], or -1. A
     * character takes a whole syllable of one of its readings. From [loose] 1 the last syllable may still be half typed;
     * at 2 a character may also give just its first letter (or zh, ch, sh). Anything that is not a Chinese character has
     * to be typed as it is.
     */
    internal fun walk(text: CharArray, at: Int, query: String, from: Int, loose: Int): Int {
        if (from == query.length) return at
        if (at >= text.size) return -1
        val slot = slot(text[at]); val first = if (slot < 0) 0 else readingAt[slot]; val last = if (slot < 0) 0 else readingAt[slot + 1]
        if (first == last) return if (text[at] == query[from]) walk(text, at + 1, query, from + 1, loose) else -1
        val left = query.length - from; val letter = query[from]; var heard = false; var double = false
        for (place in first until last) {
            val name = names[readings[place].toInt()]
            if (name[0] != letter) continue
            heard = true
            if (name.length <= left) {
                if (query.startsWith(name, from)) walk(text, at + 1, query, from + name.length, loose).let { if (it >= 0) return it }
            } else if (loose > 0 && name.regionMatches(0, query, from, left)) return at + 1
            if (name.length > 2 && name[1] == 'h') double = true
        }
        if (loose < 2 || !heard) return -1
        val end = walk(text, at + 1, query, from + 1, loose)
        if (end >= 0 || !double || from + 1 >= query.length || query[from + 1] != 'h') return end
        return walk(text, at + 1, query, from + 2, loose)
    }

    /** One bit for each slot. */
    internal class Marks { private val bits = LongArray((SLOTS + 63) / 64); fun add(slot: Int) { bits[slot shr 6] = bits[slot shr 6] or (1L shl slot) }; operator fun contains(slot: Int) = bits[slot shr 6] ushr slot and 1L != 0L }
    /**
     * For a search with Chinese characters in it: for each of its characters, which characters share one of its readings,
     * tone aside (鲁, 路 and 露 all read lu). null where a character has no reading, and for the whole search when it has
     * nothing to hear or is a single character.
     */
    internal fun soundsLike(query: String): Array<Marks?>? {
        if (query.length < 2) return null
        val same = Array(query.length) { at ->
            val slot = slot(query[at])
            if (slot < 0 || readingAt[slot] == readingAt[slot + 1]) null
            else Marks().also { marks -> for (place in readingAt[slot] until readingAt[slot + 1]) { val name = readings[place].toInt(); for (other in soundAt[name] until soundAt[name + 1]) marks.add(sounds[other].toInt()) } }
        }
        return same.takeIf { all -> all.any { it != null } }
    }

    companion object {
        private const val BASE = 0x3007; private const val HAN = 0x3400; private const val LAST = 0x9fff
        private const val SLOTS = LAST - BASE + 1
        /** The character's place in the tables, or -1. */
        internal fun slot(char: Char) = if (char.code in BASE..LAST) char.code - BASE else -1
        /** From the text of native/librarySearchData.js. */
        fun of(script: String): SearchTables {
            fun value(name: String): String { val start = script.indexOf("$name: '").also { require(it >= 0) { "no $name in the search tables" } } + name.length + 3; return script.substring(start, script.indexOf('\'', start)) }
            return SearchTables(value("fold"), value("pinyin"))
        }
    }
}
