package top.tigerest.tv.ui.anime

import org.junit.Assert.assertEquals
import org.junit.Test
import top.tigerest.tv.core.anime.AnimeArrangement
import top.tigerest.tv.core.anime.AnimeFilterGroup
import top.tigerest.tv.core.anime.AnimeOption
import top.tigerest.tv.core.anime.AnimeQuery
import top.tigerest.tv.core.anime.AnimeTagMode

/** The lines of the wall's filter rail. */
class RailItemTest {
    private val status = AnimeFilterGroup("my", "我的状态", false, listOf(AnimeOption("my.following", "在追", 8), AnimeOption("my.onhold", "搁置", 2, selected = true)))
    private val tags = AnimeFilterGroup("tag", "标签", true, listOf(AnimeOption("tag.恋爱", "恋爱", 13)), modes = AnimeTagMode.entries.map { AnimeOption(it.id, it.title, selected = it == AnimeTagMode.ONE) })
    private fun rail(vararg open: String) = RailItem.of(AnimeArrangement(null, AnimeQuery(), emptyList(), listOf(status, tags), emptyList(), emptyList(), emptyList()), open.toSet())

    @Test fun aClosedGroupIsItsHeadingAndSaysWhatIsChosenInIt() =
        assertEquals(listOf(RailItem.Group("my", "我的状态", 1, false), RailItem.Group("tag", "标签", 0, false)), rail())

    @Test fun anOpenGroupHasItsOptionsUnderIt() =
        assertEquals(listOf("group my", "my.following", "my.onhold", "group tag"), rail("my").map { it.key })

    @Test fun theTagsHaveTheirSwitchBeforeTheOptions() {
        val items = rail("tag"); assertEquals(listOf("group my", "group tag", "modes", "tag.恋爱"), items.map { it.key })
        assertEquals(listOf("单选", "同时满足", "满足其一"), (items[2] as RailItem.Modes).modes.map { it.title })
    }

    /** A list follows its lines by these: two alike would take the focus from one to the other. */
    @Test fun everyLineHasAKeyOfItsOwn() { val keys = rail("my", "tag").map { it.key }; assertEquals(keys.distinct(), keys) }
}
