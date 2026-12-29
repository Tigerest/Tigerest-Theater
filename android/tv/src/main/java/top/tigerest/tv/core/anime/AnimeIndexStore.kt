package top.tigerest.tv.core.anime

import top.tigerest.theater.ServerAddress
import top.tigerest.tv.core.EmbyRules
import top.tigerest.tv.core.Session
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.security.MessageDigest

/** How a record is laid out in its file. [kind] tells it from the records of other parts. */
internal interface RecordForm<T> { val kind: Int; fun write(out: RecordWriter, record: T); fun read(from: RecordReader): T }

/**
 * Where the anime wall keeps what it has read, for one user of one server: each library's series, seasons and episodes
 * with the user's watch state, and the anime details the backend answered with.
 *
 * The files are a cache in a form of their own: forty thousand episodes are 1.5 MB of it, read in place, where the same in
 * JSON would be a tree of some forty megabytes on its way in. The system may clear the caches at any time, and a file that
 * is missing, unreadable or of another format reads as nothing; the index is then read from the server again.
 */
internal class AnimeIndexStore private constructor(val directory: File) {
    sealed class Part(/** null for a library id or a quarter that cannot name a file. */ internal val file: String?) {
        /** What the server holds for one library, with the user's watch state. */
        class Library(id: String) : Part(if (EmbyRules.isId(id)) "library-$id" else null)
        /** The backend's answers, by TMDB id. */
        data object Metadata : Part("metadata")
        /** The backend's schedule for one quarter, named by its first month ("2026-10"). */
        class Schedule(quarter: String) : Part(if (AnimeMetadataClient.isQuarter(quarter)) "schedule-$quarter" else null)
    }
    class Stored<T>(val record: T, /** When it was written, in ms. */ val saved: Long)

    constructor(root: File, session: Session) : this(File(root, folder(session)))

    /** The stored record; null when there is none that can be used. */
    fun <T> read(form: RecordForm<T>, part: Part): Stored<T>? {
        val file = File(directory, part.file ?: return null)
        // A file cut short or written by another version can fail in any of the reader's ways.
        return runCatching {
            val from = RecordReader(file.takeIf { it.isFile }?.readBytes() ?: return null)
            if (from.whole() != FORMAT || from.whole() != form.kind) return null
            val saved = from.long(); val record = form.read(from)
            if (from.done) Stored(record, saved) else null
        }.getOrNull()
    }
    /** Throws IOException when it cannot be kept. */
    fun <T> write(form: RecordForm<T>, part: Part, record: T, now: Long = System.currentTimeMillis()) {
        val name = part.file ?: throw IOException("no file for it")
        val out = RecordWriter().apply { whole(FORMAT); whole(form.kind); long(now); form.write(this, record) }
        if (!directory.isDirectory && !directory.mkdirs() && !directory.isDirectory) throw IOException("no folder")
        val fresh = File(directory, "$name.new")
        try { fresh.outputStream().use { out.writeTo(it) }; Files.move(fresh.toPath(), File(directory, name).toPath(), ATOMIC_MOVE, REPLACE_EXISTING) } finally { fresh.delete() }
    }
    fun remove(part: Part) { part.file?.let { File(directory, it).delete() } }
    /** Turning 获取番剧资料 off removes what the backend sent and keeps what the server sent. */
    fun removeMetadata() { directory.listFiles()?.forEach { if (it.name.startsWith("metadata") || it.name.startsWith("schedule-")) it.delete() } }
    fun removeAll() { directory.deleteRecursively() }

    companion object {
        /** Raised when the layout of a stored record changes; older files then read as nothing. */
        const val FORMAT = 1
        /** Names a user's folder: the SHA-256 of the server's address and the user, so it names neither. */
        fun folder(session: Session): String {
            val address = runCatching { ServerAddress.base(session.address) }.getOrDefault(session.address)
            return MessageDigest.getInstance("SHA-256").digest("$address|${session.userId}".toByteArray()).joinToString("") { "%02x".format(it) }
        }
        /** Turning 新海报墙 off removes the index of every user this device has kept one for. */
        fun removeAll(root: File) { root.deleteRecursively() }
        /** Turning 获取番剧资料 off removes what the backend sent, for every user. */
        fun removeMetadata(root: File) { root.listFiles()?.forEach { AnimeIndexStore(it).removeMetadata() } }
        /** Signing out, or forgetting the server, removes the index from the device. */
        fun remove(root: File, session: Session) = AnimeIndexStore(root, session).removeAll()
    }
}

/** Writes numbers in as many bytes as they need, and a text named before ([shared]) as its number. */
internal class RecordWriter {
    private var bytes = ByteArray(64 * 1024); private var size = 0
    private val known = HashMap<String, Int>()
    private fun room(count: Int) { if (size + count > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, size + count)) }
    fun long(value: Long) {
        // Small negative numbers (-1, "without one") stay short: the sign goes to the last bit.
        var left = (value shl 1) xor (value shr 63); room(10)
        while (left and 0x7fL.inv() != 0L) { bytes[size++] = (left and 0x7f or 0x80).toByte(); left = left ushr 7 }
        bytes[size++] = left.toByte()
    }
    fun whole(value: Int) = long(value.toLong())
    fun flag(value: Boolean) = whole(if (value) 1 else 0)
    fun number(value: Double) { val bits = value.toRawBits(); room(8); for (at in 0 until 8) bytes[size++] = (bits ushr at * 8).toByte() }
    fun text(value: String) { val part = value.toByteArray(); whole(part.size); room(part.size); part.copyInto(bytes, size); size += part.size }
    fun shared(value: String) { val at = known[value]; if (at != null) whole(at) else { whole(known.size); known[value] = known.size; text(value) } }
    /** [write] puts one that is there; null is a mark. */
    fun <T : Any> maybe(value: T?, write: (T) -> Unit) { flag(value != null); if (value != null) write(value) }
    fun <T> all(values: Collection<T>, write: (T) -> Unit) { whole(values.size); values.forEach(write) }
    fun writeTo(out: java.io.OutputStream) = out.write(bytes, 0, size)
}
/** Reads what [RecordWriter] wrote; a [shared] text comes back as one object however often it was named. */
internal class RecordReader(private val bytes: ByteArray) {
    private var at = 0
    private val known = ArrayList<String>()
    val done get() = at == bytes.size
    fun long(): Long {
        var value = 0L; var shift = 0
        while (true) { val byte = bytes[at++].toInt(); value = value or ((byte and 0x7f).toLong() shl shift); if (byte >= 0) break; shift += 7; if (shift > 63) throw IOException("no number") }
        return (value ushr 1) xor -(value and 1)
    }
    fun whole(): Int = long().toInt()
    fun flag() = whole() != 0
    fun number(): Double { var bits = 0L; for (part in 0 until 8) bits = bits or ((bytes[at++].toLong() and 0xff) shl part * 8); return Double.fromBits(bits) }
    fun text(): String { val size = whole(); if (size < 0 || size > bytes.size - at) throw IOException("cut short"); return String(bytes, at, size, Charsets.UTF_8).also { at += size } }
    fun shared(): String { val place = whole(); return if (place == known.size) text().also { known += it } else known[place] }
    fun <T> maybe(read: () -> T): T? = if (flag()) read() else null
    fun <T> all(read: () -> T): List<T> { val size = whole(); if (size < 0 || size > bytes.size - at) throw IOException("cut short"); return if (size == 0) emptyList() else ArrayList<T>(size).apply { repeat(size) { add(read()) } } }
}
