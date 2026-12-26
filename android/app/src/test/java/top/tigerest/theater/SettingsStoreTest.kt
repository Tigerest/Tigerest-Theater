package top.tigerest.theater
import android.content.SharedPreferences
import java.io.File
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
class SettingsStoreTest {
 /** Preferences kept in memory; the store saves one JSON document under "values". */
 private class Prefs : SharedPreferences, SharedPreferences.Editor {
  val saved = mutableMapOf<String, Any?>()
  override fun getAll(): MutableMap<String, *> = saved
  override fun getString(key: String?, fallback: String?): String? = saved[key] as String? ?: fallback
  override fun getStringSet(key: String?, fallback: MutableSet<String>?): MutableSet<String>? = fallback
  override fun getInt(key: String?, fallback: Int) = fallback
  override fun getLong(key: String?, fallback: Long) = fallback
  override fun getFloat(key: String?, fallback: Float) = fallback
  override fun getBoolean(key: String?, fallback: Boolean) = fallback
  override fun contains(key: String?) = saved.containsKey(key)
  override fun edit(): SharedPreferences.Editor = this
  override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
  override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
  override fun putString(key: String?, value: String?): SharedPreferences.Editor { saved[key!!] = value; return this }
  override fun putStringSet(key: String?, value: MutableSet<String>?): SharedPreferences.Editor = this
  override fun putInt(key: String?, value: Int): SharedPreferences.Editor = this
  override fun putLong(key: String?, value: Long): SharedPreferences.Editor = this
  override fun putFloat(key: String?, value: Float): SharedPreferences.Editor = this
  override fun putBoolean(key: String?, value: Boolean): SharedPreferences.Editor = this
  override fun remove(key: String?): SharedPreferences.Editor { saved.remove(key); return this }
  override fun clear(): SharedPreferences.Editor { saved.clear(); return this }
  override fun commit() = true
  override fun apply() {}
 }
 private val description = File("../../resources/settings/settings_description.json").readText()
 private val servers = """{"servers":[{"address":"https://media.example/","mode":"custom"}]}"""
 private fun configured(prefs: Prefs) = SettingsStore(prefs, description).apply {
  set("main", "userWebClient", "https://media.example/"); set("main", "serverConnectionMode", "custom")
  set("main", "knownServers", servers); set("main", "onboardingTour", "done")
 }

 @Test fun previousDebugLoopbackDoesNotTrapTheLauncher() {
  org.junit.Assume.assumeTrue(BuildConfig.DEBUG)
  val prefs = Prefs()
  val old = SettingsStore(prefs, description)
  old.set("main", "userWebClient", "http://127.0.0.1:1610/")
  old.set("main", "knownServers", servers)
  old.set("main", "nativePages", false)
  val upgraded = SettingsStore(prefs, description)
  assertEquals("", upgraded.string("main", "userWebClient"))
  assertEquals(servers, upgraded.string("main", "knownServers"))
  assertFalse(upgraded.bool("main", "nativePages"))
  assertEquals("", SettingsStore(prefs, description).string("main", "userWebClient"))
 }

 @Test fun deliberatelySelectedLocalServerAndLegacyLanAddressArePreserved() {
  for ((address, mode) in listOf("http://127.0.0.1:1610/" to "custom", "http://192.168.0.4:8096/" to "")) {
   val prefs = Prefs()
   val store = SettingsStore(prefs, description)
   store.set("main", "userWebClient", address)
   store.set("main", "serverConnectionMode", mode)
   assertEquals(address, SettingsStore(prefs, description).string("main", "userWebClient"))
  }
 }

 @Test fun debugServerIsTemporaryEvenAfterOtherSettingsChange() {
  org.junit.Assume.assumeTrue(BuildConfig.DEBUG)
  val prefs = Prefs()
  val store = configured(prefs)
  store.openFixture("http://127.0.0.1:1610/")
  assertEquals("http://127.0.0.1:1610/", store.string("main", "userWebClient"))
  assertEquals("", store.string("main", "knownServers"))
  store.set("main", "nativePages", false)
  store.reset("audio")
  val reopened = SettingsStore(prefs, description)
  assertEquals("https://media.example/", reopened.string("main", "userWebClient"))
  assertEquals("custom", reopened.string("main", "serverConnectionMode"))
  assertEquals(servers, reopened.string("main", "knownServers"))
  assertFalse(reopened.bool("main", "nativePages"))
  store.set("main", "userWebClient", "https://new.example/")
  store.set("main", "serverConnectionMode", "custom")
  store.selectionLoaded()
  assertEquals("https://new.example/", SettingsStore(prefs, description).string("main", "userWebClient"))
 }

 @Test fun nativePagesCanBeSwitchedOffAndReset() {
  val prefs = Prefs()
  val store = configured(prefs)
  assertTrue(store.bool("main", "nativePages"))
  val page = store.descriptions.getJSONArray("main")
  assertTrue((0 until page.length()).any { page.getJSONObject(it).getString("key") == "nativePages" })
  store.setFromPage("main", "nativePages", false, false)
  val reopened = SettingsStore(prefs, description)
  assertFalse(reopened.bool("main", "nativePages"))
  reopened.reset("main")
  assertTrue(reopened.bool("main", "nativePages"))
 }

 @Test fun leavingDuringAVideoShrinksItUnlessSwitchedOff() {
  val store = SettingsStore(Prefs(), description)
  assertTrue(store.bool("video", "autoPictureInPicture"))
  val video = store.descriptions.getJSONArray("video")
  val entry = (0 until video.length()).map { video.getJSONObject(it) }.single { it.getString("key") == "autoPictureInPicture" }
  // The shared text is the iPhone's, where the sound goes on.
  assertFalse(entry.getString("help").contains("iPhone")); assertTrue(entry.getString("help").contains("会暂停"))
  store.set("video", "autoPictureInPicture", false)
  assertFalse(store.bool("video", "autoPictureInPicture"))
 }

 @Test fun restoringTheClientPageKeepsTheServerAndTheTour() {
  val prefs = Prefs(); val store = configured(prefs)
  store.set("main", "checkForUpdates", false); store.set("main", "allowBrowserZoom", false); store.set("main", "enableMPV", false)
  val heard = mutableListOf<Pair<String, JSONObject>>(); store.changed = { section, values -> heard += section to values }
  assertTrue(store.reset("main"))
  for (key in listOf("checkForUpdates", "allowBrowserZoom", "enableMPV")) assertEquals(key, true, store.get("main", key))
  assertEquals("https://media.example/", store.string("main", "userWebClient"))
  assertEquals("custom", store.string("main", "serverConnectionMode"))
  assertEquals(servers, store.string("main", "knownServers"))
  assertEquals("done", store.string("main", "onboardingTour"))
  // The page hears the section once, with the server still in it.
  assertEquals(listOf("main"), heard.map { it.first })
  assertEquals("https://media.example/", heard.single().second.getString("userWebClient"))
  assertEquals(true, heard.single().second.getBoolean("checkForUpdates"))
  // The next start reads the same: the server is not asked for again, the tour does not come back.
  val restarted = SettingsStore(prefs, description)
  assertEquals("https://media.example/", restarted.string("main", "userWebClient"))
  assertEquals("custom", restarted.string("main", "serverConnectionMode"))
  assertEquals(servers, restarted.string("main", "knownServers"))
  assertEquals("done", restarted.string("main", "onboardingTour"))
  assertEquals(true, restarted.get("main", "checkForUpdates"))
 }
 @Test fun restoringAPageLeavesItsOtherHiddenSettings() {
  val prefs = Prefs(); val store = configured(prefs)
  val layout = """{"server/user":[{"id":"a","hidden":true}]}"""
  store.set("home", "libraryLayout", layout); store.set("home", "displayOrder", "recent")
  store.set("video", "audio_delay.normal", 120); store.set("video", "cache", 150)
  store.reset("home"); store.reset("video")
  assertEquals("resume", store.string("home", "displayOrder")); assertEquals(layout, store.string("home", "libraryLayout"))
  assertEquals(75, store.get("video", "cache")); assertEquals(120, store.get("video", "audio_delay.normal"))
  // Another page's reset does not touch the client page.
  assertEquals("https://media.example/", store.string("main", "userWebClient"))
 }
 @Test fun aPageResetsEverySettingItShows() {
  val store = SettingsStore(Prefs(), description)
  for (i in 0 until store.sections.length()) {
   val section = store.sections.getJSONObject(i).getString("key"); val page = store.descriptions.getJSONArray(section)
   val before = JSONObject(store.values.getJSONObject(section).toString())
   // Change what can be changed without knowing the setting: a switch flips, a choice moves to its last option,
   // a colour (appearance.accent) moves to another colour.
   val changed = mutableListOf<String>()
   for (j in 0 until page.length()) {
    val entry = page.getJSONObject(j); val key = entry.getString("key"); val current = before.get(key)
    val options = entry.optJSONArray("options")
    val next = when {
     current is Boolean -> !current
     options != null && options.length() > 1 -> (0 until options.length()).map { options.getJSONObject(it).get("value") }.last { it.toString() != current.toString() }
     current is String && Regex("^#[0-9A-Fa-f]{6}$").matches(current) -> if (current.equals("#5CDEC6", true)) "#FFB638" else "#5CDEC6"
     else -> null
    } ?: continue
    store.set(section, key, next); changed += key
   }
   assertTrue("$section has settings to change", changed.isNotEmpty())
   store.reset(section)
   for (key in changed) assertEquals("$section.$key", before.get(key).toString(), store.get(section, key).toString())
  }
 }
 @Test fun aNewInstallStartsTheTourAndAnUpgradeIsToldSo() {
  assertEquals("new", SettingsStore(Prefs(), description).string("main", "onboardingTour"))
  val upgraded = Prefs().apply { putString("values", """{"main":{"checkForUpdates":false}}""") }
  val store = SettingsStore(upgraded, description)
  assertEquals("upgrade", store.string("main", "onboardingTour")); assertEquals(false, store.get("main", "checkForUpdates"))
 }

 @Test fun aServersPageCannotChooseTheServerButMayNameIt() {
  val store = configured(Prefs())
  for ((key, value) in listOf("userWebClient" to "https://evil.example/", "serverConnectionMode" to "tigerest",
    "knownServers" to """{"servers":[{"address":"https://evil.example/","mode":"custom"}]}""",
    "knownServers" to """{"servers":[{"address":"https://media.example/","mode":"custom"},{"address":"https://evil.example/","mode":"custom"}]}""",
    "knownServers" to ""))
   assertThrows(key, IllegalArgumentException::class.java) { store.setFromPage("main", key, value, false) }
  assertEquals("https://media.example/", store.string("main", "userWebClient"))
  assertEquals("custom", store.string("main", "serverConnectionMode"))
  assertEquals(servers, store.string("main", "knownServers"))
  // What nativeshell.js writes on the server's page: the name of the server it is.
  val named = """{"servers":[{"address":"https://media.example/","mode":"custom","name":"Living room","kind":"emby","serverId":"abc"}]}"""
  assertTrue(store.setFromPage("main", "knownServers", named, false))
  assertEquals(named, store.string("main", "knownServers"))
  // The app's own chooser chooses; the page's other settings stay its own.
  assertTrue(store.setFromPage("main", "userWebClient", "https://other.example/", true))
  assertEquals("https://other.example/", store.string("main", "userWebClient"))
  assertTrue(store.setFromPage("main", "animeWall", false, false))
 }

 @Test fun onlyNamesServersComparesTheServersNotTheirNames() {
  val one = """{"servers":[{"key":"custom:https://a.example/","mode":"custom","address":"https://a.example/","lastUsed":1}]}"""
  assertTrue(SettingsStore.onlyNamesServers(one, """{"servers":[{"lastUsed":1,"name":"A","address":"https://a.example/","mode":"custom","key":"custom:https://a.example/"}]}"""))
  assertFalse(SettingsStore.onlyNamesServers(one, """{"servers":[{"key":"custom:https://a.example/","mode":"custom","address":"https://a.example/","lastUsed":2}]}"""))
  assertFalse(SettingsStore.onlyNamesServers(one, """{"version":2,"servers":[{"key":"custom:https://a.example/","mode":"custom","address":"https://a.example/","lastUsed":1}]}"""))
  assertFalse(SettingsStore.onlyNamesServers("", one))
  assertFalse(SettingsStore.onlyNamesServers(one, "not json"))
  assertFalse(SettingsStore.onlyNamesServers("""{"servers":[{"name":"A"}]}""", """{"servers":[{"name":"B"}]}"""))
 }
}
