package top.tigerest.theater

import java.io.ByteArrayOutputStream
import java.io.InputStream

/** At most [limit] bytes. InputStream.readNBytes does the same, but came with Android 13, and the television edition runs on 9. */
fun InputStream.readAtMost(limit: Int): ByteArray {
    val out = ByteArrayOutputStream(minOf(limit, 64 * 1024))
    val part = ByteArray(16 * 1024)
    var left = limit
    while (left > 0) {
        val count = read(part, 0, minOf(part.size, left))
        if (count < 0) break
        out.write(part, 0, count); left -= count
    }
    return out.toByteArray()
}
