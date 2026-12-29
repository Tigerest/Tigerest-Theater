package top.tigerest.tv.core.search

/**
 * The titles one user can see on one server, in the form the search reads them. A port of TitleIndex in
 * native/librarySearch.js: the same input gives the same titles in the same order on every client. Immutable; one long
 * text and flat arrays, about 100 bytes a title.
 */
class TitleIndex private constructor(
    val ids: Array<String>,
    /** One code an item, a place in [TYPES]. */
    private val types: ByteArray,
    /** For each item its folded title, then [NAME_END] and the folded original title when that differs, then [ITEM_END]. */
    private val text: CharArray, private val tables: SearchTables,
) {
    data class Item(val id: String, val type: String, val name: String, val originalTitle: String = "")
    /** [positions] of the items that match, best first; [typed] of them, from the front, hold the search as it was typed. */
    class Match(val positions: IntArray, val typed: Int)

    private val starts = IntArray(ids.size + 1)
    private val splits = IntArray(ids.size)
    init {
        var item = 0; var split = -1
        for (at in text.indices) when (text[at]) {
            NAME_END -> split = at
            ITEM_END -> { require(item < ids.size) { MISMATCH }; splits[item] = if (split < 0) at else split; starts[++item] = at + 1; split = -1 }
        }
        require(item == ids.size && types.size == ids.size && ids.size < ITEM_BITS) { MISMATCH }
    }

    val size get() = ids.size
    /** The kept forms of the types and the text. */
    val typeCodes: String get() = String(CharArray(size) { '0' + types[it].toInt() })
    val titles: String get() = String(text)
    fun typeName(position: Int) = TYPES.getOrElse(types[position].toInt()) { "" }

    /** Notes the best rank of every item; the places come in rising order. */
    private inner class Ranks {
        val of = ByteArray(size) { NONE }
        private var item = 0
        fun rewind() { item = 0 }
        fun note(at: Int, end: Int, base: Int) {
            while (starts[item + 1] <= at) item++
            val split = splits[item]; val original = at > split
            val from = if (original) split + 1 else starts[item]; val to = if (original) starts[item + 1] - 1 else split
            val rank = base + (if (at > from) 4 else if (end < to) 2 else 0) + if (original) 1 else 0
            if (rank < of[item]) of[item] = rank.toByte()
        }
    }

    /** The rank of every item for one folded word; [NONE] where it is absent. */
    private fun scan(query: String): ByteArray {
        val ranks = Ranks(); val length = query.length
        if (length == 0 || size == 0) return ranks.of
        val last = text.size - length; val typed = query[0]
        // The search as it was typed, anywhere in a title.
        for (at in 0..last) if (text[at] == typed) {
            var step = 1; while (step < length && text[at + step] == query[step]) step++
            if (step == length) ranks.note(at, at + length, 0)
        }
        tables.soundsLike(query)?.let { same ->
            // 鲁鲁修 finds 鲁路修: every character is the one typed or sounds like it.
            ranks.rewind(); val first = same[0]
            for (at in 0..last) {
                if (first == null) { if (text[at] != typed) continue } else { val slot = SearchTables.slot(text[at]); if (slot < 0 || slot !in first) continue }
                var differing = 0; var step = 0
                while (step < length) {
                    val have = text[at + step]
                    if (have != query[step]) { val marks = same[step] ?: break; val slot = SearchTables.slot(have); if (slot < 0 || slot !in marks) break; differing++ }
                    step++
                }
                if (step == length && differing > 0) ranks.note(at, at + length, SOUNDS + 8 * minOf(differing - 1, 3))
            }
        }
        // Pinyin: at least two letters or digits, one of them a letter.
        if (length < 2 || !query.all { it in 'a'..'z' || it in '0'..'9' } || query.none { it in 'a'..'z' }) return ranks.of
        ranks.rewind(); val bit = if (typed >= 'a') 1 shl (typed - 'a') else 0
        for (at in text.indices) {
            val slot = SearchTables.slot(text[at])
            if (if (slot >= 0) !tables.begins(slot, bit) else text[at] != typed) continue
            // Whole syllables rank before a half-typed one, and that before initials.
            for (loose in 0..2) { val end = tables.walk(text, at, query, 0, loose); if (end >= 0) { ranks.note(at, end, PINYIN + 8 * loose); break } }
        }
        return ranks.of
    }

    /** Words separated by spaces may also match apart from each other, in any order, unless one of them is a single letter. [types] null: any. */
    fun match(term: String?, types: List<String>? = null, limit: Int = 200): Match {
        val words = term.orEmpty().split(SPACES).map(tables::fold).filter { it.isNotEmpty() }
        val allowed = types?.map(::code)?.filter { it != 0.toByte() }?.toSet()
        if (words.isEmpty() || size == 0 || allowed?.isEmpty() == true) return Match(IntArray(0), 0)
        val ranks = scan(words.joinToString(""))
        // A letter alone is no word of its own: nearly every title holds it somewhere. It is a syllable an input method
        // has still to finish, which sends the letters it has not yet turned into characters with spaces between them.
        if (words.size > 1 && words.none { it.length == 1 && it[0] in 'a'..'z' }) {
            val each = words.map(::scan)
            for (item in ranks.indices) if (ranks[item] == NONE) {
                val worst = each.maxOf { it[item] }
                if (worst != NONE) ranks[item] = (if (worst < SOFT) APART + (worst.toInt() and 1) else WORDS + worst).toByte()
            }
        }
        val found = LongArray(ranks.count { it != NONE }); var count = 0
        for (item in ranks.indices) {
            if (ranks[item] == NONE || allowed != null && this.types[item] !in allowed) continue
            found[count++] = (ranks[item] * (LENGTH_CAP + 1L) + minOf(LENGTH_CAP, splits[item] - starts[item])) * ITEM_BITS + item
        }
        found.sort(0, count)
        val shown = minOf(count, maxOf(0, limit))
        return Match(IntArray(shown) { (found[it] % ITEM_BITS).toInt() }, (0 until shown).count { found[it] < SOFT * (LENGTH_CAP + 1L) * ITEM_BITS })
    }

    /** This index with the given server items added or replaced. */
    fun merged(items: List<Item>): TitleIndex {
        if (items.isEmpty()) return this
        val fresh = LinkedHashMap<String, Item>(); for (item in items) fresh[item.id] = item
        val build = Builder(tables, size + fresh.size, text.size + fresh.size * 24)
        for (position in ids.indices) fresh.remove(ids[position])?.let(build::add) ?: build.copy(this, position)
        fresh.values.forEach(build::add)
        return build.index()
    }
    /** This index without the given ids. */
    fun without(gone: Set<String>): TitleIndex {
        if (ids.none { it in gone }) return this
        val build = Builder(tables, size, text.size)
        for (position in ids.indices) if (ids[position] !in gone) build.copy(this, position)
        return build.index()
    }

    /** Puts an index together, page by page. */
    class Builder(private val tables: SearchTables, titles: Int = 2000, characters: Int = titles * 24) {
        private val ids = ArrayList<String>(titles); private val types = java.io.ByteArrayOutputStream(titles); private val text = StringBuilder(characters)
        fun add(item: Item) {
            val name = tables.fold(item.name); val original = tables.fold(item.originalTitle)
            ids += item.id; types.write(code(item.type).toInt()); text.append(name); if (original.isNotEmpty() && original != name) text.append(NAME_END).append(original); text.append(ITEM_END)
        }
        internal fun copy(from: TitleIndex, position: Int) { ids += from.ids[position]; types.write(from.types[position].toInt()); text.append(from.text, from.starts[position], from.starts[position + 1] - from.starts[position]) }
        fun index() = TitleIndex(ids.toTypedArray(), types.toByteArray(), CharArray(text.length).also { text.toCharArray(it) }, tables)
        private fun StringBuilder.toCharArray(into: CharArray) = getChars(0, length, into, 0)
    }

    companion object {
        val TYPES = listOf("", "Movie", "Series", "BoxSet", "Video")
        const val NAME_END = '\u0001'; const val ITEM_END = '\u0000'
        // A match's rank, lower first: where it sits (whole title, start, inside), then the title before the original
        // title, on top of how it matched. A search typed in Chinese that only sounds like the title starts at SOUNDS and
        // loses a step of 8 for each further character that differs. Below SOFT a title holds the search as it was typed,
        // all of it or its words apart (APART); from SOFT on it was reached by pinyin or by sound.
        private const val APART = 6; private const val SOFT = 8; private const val PINYIN = 8; private const val SOUNDS = 8; private const val WORDS = 40
        private const val NONE: Byte = Byte.MAX_VALUE
        const val ITEM_BITS = 1 shl 21
        private const val LENGTH_CAP = 1023
        private const val MISMATCH = "the parts of the title list do not match"
        /** What JavaScript's \s takes for white space. */
        private val SPACES = Regex("[\\u0009-\\u000d\\u0020\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000\\ufeff]+")
        private fun code(type: String): Byte = TYPES.indexOf(type).coerceAtLeast(0).toByte()
        fun of(items: List<Item>, tables: SearchTables): TitleIndex = Builder(tables, items.size).apply { items.forEach(::add) }.index()
        /** From the kept forms; refuses parts that do not belong together. */
        fun of(ids: List<String>, types: String, text: String, tables: SearchTables) = TitleIndex(ids.toTypedArray(), ByteArray(types.length) { (types[it] - '0').toByte() }, text.toCharArray(), tables)
    }
}
