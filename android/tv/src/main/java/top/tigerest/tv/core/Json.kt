package top.tigerest.tv.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * Readers for the server's answers. Unlike optString and friends they answer null for a field that is absent, null or
 * of another kind, on the device and in the unit tests alike. An item's object is shared between pages: never change
 * one that came from the server, make a copy ([with]).
 */
fun JSONObject.text(name: String): String? = opt(name) as? String
/** A text that says something: neither empty nor only spaces. */
fun JSONObject.words(name: String): String? = text(name)?.trim()?.takeIf { it.isNotEmpty() }
fun JSONObject.number(name: String): Double? = (opt(name) as? Number)?.toDouble()?.takeIf { it.isFinite() }
fun JSONObject.whole(name: String): Int? = number(name)?.takeIf { it == Math.rint(it) && it in -2147483648.0..2147483647.0 }?.toInt()
fun JSONObject.flag(name: String): Boolean? = opt(name) as? Boolean
fun JSONObject.child(name: String): JSONObject? = opt(name) as? JSONObject
fun JSONObject.list(name: String): JSONArray? = opt(name) as? JSONArray
fun JSONArray.objects(): List<JSONObject> = (0 until length()).mapNotNull { opt(it) as? JSONObject }
fun JSONArray.texts(): List<String> = (0 until length()).mapNotNull { opt(it) as? String }
fun JSONObject.objects(name: String): List<JSONObject> = list(name)?.objects().orEmpty()
fun JSONObject.texts(name: String): List<String> = list(name)?.texts().orEmpty()

/** A copy (of the first level) with these fields set; null takes a field out. */
fun JSONObject.with(vararg fields: Pair<String, Any?>): JSONObject {
    val copy = JSONObject()
    for (name in keys()) copy.put(name, get(name))
    for ((name, value) in fields) if (value == null) copy.remove(name) else copy.put(name, value)
    return copy
}

/** The fields every page asks for. */
val JSONObject.itemId: String get() = text("Id").orEmpty()
val JSONObject.itemType: String get() = text("Type").orEmpty()
val JSONObject.itemName: String get() = words("Name").orEmpty()
val JSONObject.userData: JSONObject? get() = child("UserData")
val JSONObject.played: Boolean get() = userData?.flag("Played") == true
val JSONObject.favorite: Boolean get() = userData?.flag("IsFavorite") == true
val JSONObject.resumeTicks: Long get() = userData?.number("PlaybackPositionTicks")?.takeIf { it > 0 && it < 9.0e18 }?.toLong() ?: 0L
val JSONObject.runTimeTicks: Long get() = number("RunTimeTicks")?.takeIf { it > 0 && it < 9.0e18 }?.toLong() ?: 0L
/** How far the item was watched, 0…1; null when it was not begun or is watched. */
val JSONObject.watchedPart: Double? get() = if (played || resumeTicks <= 0 || runTimeTicks <= 0) null else (resumeTicks.toDouble() / runTimeTicks).coerceIn(0.0, 1.0)
