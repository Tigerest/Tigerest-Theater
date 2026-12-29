package top.tigerest.tv.core.anime

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.IOException
import java.security.MessageDigest

private data class Sample(val titles: List<String>, val count: Int) {
    companion object : RecordForm<Sample> {
        override val kind = 77
        override fun write(out: RecordWriter, record: Sample) { out.all(record.titles) { out.shared(it) }; out.whole(record.count) }
        override fun read(from: RecordReader) = Sample(from.all { from.shared() }, from.whole())
    }
}

class AnimeIndexStoreTest {
    private val root = temporaryFolder()
    private val store = AnimeIndexStore(root, testSession())
    private val sample = Sample(listOf("进击的巨人", "a", "a"), 7)
    private fun names(folder: File) = folder.list().orEmpty().sorted()
    @After fun clear() { root.deleteRecursively() }

    @Test fun `each user of each server has a folder named by a hash`() {
        assertEquals(root, store.directory.parentFile); assertTrue(store.directory.name.matches(Regex("[0-9a-f]{64}")))
        // The hash of the address and the user, so the folder names neither; and one folder for one address written two ways.
        assertEquals(MessageDigest.getInstance("SHA-256").digest("https://emby.test/emby/|user1".toByteArray()).joinToString("") { "%02x".format(it) }, store.directory.name)
        assertEquals(store.directory, AnimeIndexStore(root, testSession("HTTPS://EMBY.test:443/emby")).directory)
        assertNotEquals(store.directory, AnimeIndexStore(root, testSession(user = "user2")).directory)
        assertNotEquals(store.directory, AnimeIndexStore(root, testSession("https://other.test/emby/")).directory)
    }
    @Test fun `a record is read back with the time it was written`() {
        assertNull(store.read(Sample, AnimeIndexStore.Part.Library("lib1")))
        store.write(Sample, AnimeIndexStore.Part.Library("lib1"), sample, 1_796_810_400_000)
        val read = store.read(Sample, AnimeIndexStore.Part.Library("lib1"))!!
        assertEquals(sample, read.record); assertEquals(1_796_810_400_000, read.saved); assertNull(store.read(Sample, AnimeIndexStore.Part.Library("lib2")))
        store.write(Sample, AnimeIndexStore.Part.Library("lib1"), Sample(emptyList(), -1))
        assertEquals(Sample(emptyList(), -1), store.read(Sample, AnimeIndexStore.Part.Library("lib1"))!!.record); assertEquals(listOf("library-lib1"), names(store.directory))
    }
    @Test fun `numbers and texts of every kind survive`() {
        val whole = listOf(0, 1, -1, 63, 64, -64, -65, 1 shl 20, Int.MAX_VALUE, Int.MIN_VALUE); val numbers = listOf(0.0, -0.0, 7.8, 1.796820e12, Double.NEGATIVE_INFINITY)
        val form = object : RecordForm<Unit> {
            override val kind = 5
            override fun write(out: RecordWriter, record: Unit) { whole.forEach(out::whole); out.long(Long.MAX_VALUE); out.long(Long.MIN_VALUE); numbers.forEach(out::number); out.text("片".repeat(40_000)); out.maybe<String>(null) {}; out.maybe("") { out.shared(it) } }
            override fun read(from: RecordReader) {
                assertEquals(whole, whole.map { from.whole() }); assertEquals(Long.MAX_VALUE, from.long()); assertEquals(Long.MIN_VALUE, from.long()); assertEquals(numbers, numbers.map { from.number() })
                assertEquals("片".repeat(40_000), from.text()); assertNull(from.maybe { from.shared() }); assertEquals("", from.maybe { from.shared() })
            }
        }
        store.write(form, AnimeIndexStore.Part.Metadata, Unit); assertTrue(store.read(form, AnimeIndexStore.Part.Metadata) != null)
    }
    @Test fun `a file that cannot be used reads as nothing`() {
        val part = AnimeIndexStore.Part.Metadata; store.write(Sample, part, sample); val file = File(store.directory, "metadata"); val good = file.readBytes()
        assertEquals(sample, store.read(Sample, part)?.record)
        // Another layout: the record is read from the server again.
        file.writeBytes(good.copyOf().also { it[0] = (it[0] + 2).toByte() }); assertNull(store.read(Sample, part))
        // Cut short anywhere, or with something behind it.
        for (size in good.indices) { file.writeBytes(good.copyOf(size)); assertNull("$size bytes", store.read(Sample, part)) }
        file.writeBytes(good + 0); assertNull(store.read(Sample, part))
        file.writeText("not a record at all"); assertNull(store.read(Sample, part))
        // A record of another shape under the same name.
        store.write(AnimeWorksRecord, part, AnimeWorksRecord()); assertNull(store.read(Sample, part))
    }
    @Test fun `a part that cannot name a file is refused`() {
        for (part in listOf(AnimeIndexStore.Part.Library("../outside"), AnimeIndexStore.Part.Library("a/b"), AnimeIndexStore.Part.Library(""), AnimeIndexStore.Part.Schedule("2026-11"), AnimeIndexStore.Part.Schedule("../2026-10"))) {
            assertThrows(IOException::class.java) { store.write(Sample, part, sample) }; assertNull(store.read(Sample, part))
        }
        assertEquals(emptyList<String>(), names(root))
        store.write(Sample, AnimeIndexStore.Part.Schedule("2026-10"), sample); assertEquals(listOf("schedule-2026-10"), names(store.directory))
    }
    @Test fun `the two settings and signing out remove what is theirs`() {
        val theirs = AnimeIndexStore(root, testSession(user = "user2")); val both = listOf(store, theirs)
        fun fill() = both.forEach { one -> for (part in listOf(AnimeIndexStore.Part.Library("lib1"), AnimeIndexStore.Part.Library("lib2"), AnimeIndexStore.Part.Metadata, AnimeIndexStore.Part.Schedule("2026-10"), AnimeIndexStore.Part.Schedule("2026-07"))) one.write(Sample, part, sample) }
        fill(); store.removeMetadata()
        assertEquals(listOf("library-lib1", "library-lib2"), names(store.directory)); assertEquals(5, names(theirs.directory).size)
        store.remove(AnimeIndexStore.Part.Library("lib2")); assertEquals(listOf("library-lib1"), names(store.directory))
        // 获取番剧资料 off: what the backend sent goes, what Emby sent stays.
        fill(); AnimeIndexStore.removeMetadata(root); for (one in both) assertEquals(listOf("library-lib1", "library-lib2"), names(one.directory))
        // Signing out removes only that user's index.
        AnimeIndexStore.remove(root, testSession()); assertFalse(store.directory.exists()); assertEquals(sample, theirs.read(Sample, AnimeIndexStore.Part.Library("lib1"))?.record)
        // 新海报墙 off: nothing is kept. With nothing stored, none of it is an error.
        AnimeIndexStore.removeAll(root); assertFalse(root.exists())
        AnimeIndexStore.removeMetadata(root); AnimeIndexStore.removeAll(root); AnimeIndexStore.remove(root, testSession()); store.removeMetadata()
    }
}
