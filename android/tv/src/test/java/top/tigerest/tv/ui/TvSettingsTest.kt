package top.tigerest.tv.ui

import android.content.SharedPreferences
import org.junit.Assert.*
import org.junit.Test
import top.tigerest.theater.PlayerAccent
import top.tigerest.theater.SettingsStore
import top.tigerest.tv.ui.settings.TvSettings
import java.io.File
import java.lang.reflect.Proxy

class TvSettingsTest {
    private val description = generateSequence(File("").absoluteFile) { it.parentFile }.map { it.resolve("resources/settings/settings_description.json") }.first { it.isFile }.readText()
    /** Only what SettingsStore uses. */
    private class Kept {
        val texts = HashMap<String, String?>()
        val prefs: SharedPreferences = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, method, args ->
            when (method.name) { "getString" -> texts[args[0]] ?: args[1]; "contains" -> args[0] in texts; "edit" -> editor; else -> error(method.name) }
        } as SharedPreferences
        private val editor: SharedPreferences.Editor by lazy {
            Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { proxy, method, args -> if (method.name == "putString") { texts[args[0] as String] = args[1] as String?; proxy } else null } as SharedPreferences.Editor
        }
    }
    private val kept = Kept()
    private fun store() = SettingsStore(kept.prefs, description)
    private fun TvSettings.all() = picture + sound + subtitles + danmaku + speed

    @Test fun `every choice is one the store takes, keeps and shows`() {
        val settings = TvSettings(store())
        for (setting in settings.all()) {
            assertTrue(setting.key, setting.title.isNotBlank() && !setting.title.contains("uosc"))
            if (setting.isSwitch) { val was = setting.on; setting.set(!was); assertEquals(setting.key, !was, TvSettings(store()).all().first { it.key == setting.key && it.section == setting.section }.on); continue }
            assertTrue("${setting.key} starts with a choice", setting.at >= 0)
            assertEquals(setting.key, setting.choices.size, setting.choices.map { it.title }.distinct().size)
            for ((at, choice) in setting.choices.withIndex()) {
                setting.set(choice.value); assertEquals("${setting.key} ${choice.value}", at, setting.at); assertEquals(choice.title, setting.shown)
                assertEquals(setting.key, at, TvSettings(store()).all().first { it.key == setting.key && it.section == setting.section }.at)
            }
        }
    }
    @Test fun `the reset leaves the danmaku server and the interface alone`() {
        val store = store(); val settings = TvSettings(store); val first = settings.all().map { it.shown }
        for (setting in settings.all()) setting.set(if (setting.isSwitch) !setting.on else setting.choices[(setting.at + 1) % setting.choices.size].value)
        assertNull(settings.setApiServer(" https://example.com/token ")); assertTrue(settings.setAccent("#5cdec6"))
        settings.reset()
        assertEquals(first, settings.all().map { it.shown }); assertEquals("https://example.com/token", settings.apiServer); assertEquals("#5CDEC6", settings.accent)
    }
    @Test fun `wrong texts change nothing`() {
        val settings = TvSettings(store())
        assertNotNull(settings.setApiServer("ftp://example.com")); assertNotNull(settings.setApiServer("https://name:secret@example.com")); assertEquals("", settings.apiServer)
        for (text in listOf("", "#12345", "red", "#GGGGGG")) assertFalse(text, settings.setAccent(text)); assertEquals("#FFB638", settings.accent)
    }
    @Test fun `the colours need no lightening`() { for ((hex, _) in TvSettings.ACCENTS) assertEquals(hex, "#%06X".format(PlayerAccent.of(hex) and 0xFFFFFF)) }
}
