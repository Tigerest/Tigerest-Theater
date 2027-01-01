package top.tigerest.theater

import kotlin.random.Random

/**
 * What the player says while a film is waited for, in 妹抖酱's voice. The words are the same on every client:
 * tests/fixtures/wait-words.json has them all, and the tests of both apps hold these against it. Only waiting is said
 * like this; errors, questions, settings and the lists of the pages keep to plain words.
 */
object WaitWords {
    /** The line of a start, from the press to the first picture. The pictures of 妹抖酱 have the same order. */
    val OPENING = listOf(
        "妹抖酱正在全力烧烤~",
        "影片马上出炉，妹抖酱先闻一下~",
        "妹抖酱去搬影片啦，稍等一小下~",
        "妹抖酱准备拉幕啦，偷偷数到三~",
        "妹抖酱端着影片一路小跑~",
        "妹抖酱偷尝了一颗爆米花，马上开演~",
    )
    /** What a screen reader says for any of them. */
    const val OPENING_LABEL = "正在加载"

    /** The way out as this client has it. */
    enum class Way(val leave: String, val long: String) {
        TELEVISION("按返回键就能开溜", "按返回键退出"),
        PHONE("返回就能开溜", "返回后重试");
        /** Below the line of a start that takes some seconds. */
        fun below(line: String) = "$line\n等不及的话，$leave"
    }

    // After some seconds: what is waited for.
    /** The server was asked for the film and has not answered. */
    const val ASKED = "服务器还没有回应，妹抖酱再去敲敲门~"
    /** The server has answered; the beginning of the file is still to come. */
    const val SERVER = "妹抖酱正在哄服务器交出影片~"
    /** The film goes to where it was left, "12:34" when that is known. */
    fun place(clock: String?) = if (clock == null) "正在翻回上次的地方，妹抖酱偷偷夹了书签~" else "正在翻回 $clock，妹抖酱偷偷夹了书签~"
    /** The file is open. */
    const val PICTURE = "影片打开了，妹抖酱先偷看第一眼~"
    /** The same with next to nothing of it here. */
    const val PICTURE_DRY = "影片打开了，画面还在路上，妹抖酱去接~"
    const val JUMP = "妹抖酱正在翻这一段，保证不剧透~"
    const val DATA = "影片送得有点慢，妹抖酱在后面悄悄推~"

    /** It takes the place of the opening line when an episode follows another. */
    const val NEXT = "下一集马上端来，妹抖酱早有准备~"

    // In mid-film.
    const val JUMPING = "正在跳过去，抓稳啦~"
    fun buffering(percent: Int? = null) = if (percent == null) "正在缓冲，妹抖酱在想办法~" else "正在缓冲 $percent%，妹抖酱在想办法~"
    const val SUBTITLE = "妹抖酱正在翻找字幕~"

    // After a long time: what may be the matter, and what to do.
    fun longServer(way: Way) = "服务器很久没有回应，妹抖酱也没辙了。可以再等等，或者${way.long}"
    fun longFile(way: Way) = "影片送得很慢，请检查一下网络和服务器。可以再等等，或者${way.long}"
    const val LONG_PLACE = "这个位置的数据来得很慢，请检查一下网络和服务器"
    const val LONG_PICTURE = "第一个画面还没有出来，这台设备解码这部影片可能很吃力"
    const val LONG_PICTURE_DRY = "画面的数据来得很慢，请检查一下网络和服务器"
    const val LONG_DATA = "数据来得很慢，请检查一下网络和服务器"
    /** The black has ended without a film: a failure, in plain words. */
    const val UNANSWERED = "服务器一直没有回应，请稍后再试"
}

/** One after the other, round and round. It begins anywhere: whoever watches one film an evening is not always told the same. */
class InTurn(private val size: Int, first: Int = Random.nextInt(size)) {
    private var next = first
    /** What [next] says when it is asked. */
    val coming get() = next
    fun next(): Int = next.also { next = (it + 1) % size }
}
