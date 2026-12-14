package top.tigerest.theater

import org.junit.Assert.*
import org.junit.Test

class DanmakuSummaryTest {
    private fun source(id: String,count: Int,enabled: Boolean = true) = DanmakuSource(id,"作品 - 第 $id 话",List(count) { DanmakuComment(it.toDouble(),"弹幕",1,0xffffff) },enabled)
    @Test fun tellsDanmakuSwitchedOffFromDanmakuWithNothingToShow() {
        assertEquals("已关闭",danmakuSummary(false,false,listOf(source("1",600)),"作品\n已加载 600 条弹幕"))
        assertEquals("已开启 · 正在匹配弹幕…",danmakuSummary(true,true,emptyList(),""))
        assertEquals("已开启 · 没有加载到弹幕，可以搜索或导入",danmakuSummary(true,false,emptyList(),""))
        assertEquals("已开启 · 没有加载到弹幕\n弹幕未自动匹配，请手动搜索作品或选择集数",danmakuSummary(true,false,emptyList(),"弹幕未自动匹配，请手动搜索作品或选择集数"))
    }
    @Test fun countsTheCommentsOfTheSourcesThatAreShown() {
        assertEquals("已开启 · 已加载 600 条\n作品 - 第 1 话",danmakuSummary(true,false,listOf(source("1",600)),"作品 - 第 1 话\n已加载 600 条弹幕"))
        assertEquals("已开启 · 已加载 0 条\n作品 - 第 1 话",danmakuSummary(true,false,listOf(source("1",0)),""))
        // Cached sources are in before the match is over: what is loaded counts, not that it is still looking.
        assertEquals("已开启 · 已加载 610 条，来自 2 个来源",danmakuSummary(true,true,listOf(source("1",600),source("2",10)),""))
        assertEquals("已开启 · 已加载 600 条，来自 1 个来源，另有 1 个被屏蔽",danmakuSummary(true,false,listOf(source("1",600),source("2",10,false)),""))
        assertEquals("已开启 · 已加载的来源被屏蔽",danmakuSummary(true,false,listOf(source("1",600,false)),""))
        assertEquals("已开启 · 已加载的 2 个来源都被屏蔽",danmakuSummary(true,false,listOf(source("1",600,false),source("2",10,false)),""))
    }
}
