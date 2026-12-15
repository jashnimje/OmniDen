package com.jashnm.omniden

import android.content.Context
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject

/**
 * One favourite as the engine's `favourite.tiles` describes it: its name,
 * its state in words ("On, 60%", "Not answering"), whether it is on, whether
 * it can be switched now, and whether the phone must be unlocked first (a
 * lock or a door). The engine decides all of it; this only carries it.
 */
data class FavouriteTile(
    val id: String,
    val name: String,
    val room: String? = null,
    val kind: String = "device",
    val online: Boolean = true,
    val on: Boolean? = null,
    val words: String = "",
    val canToggle: Boolean = false,
    val needsUnlock: Boolean = false,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("name", name)
        .put("room", room ?: JSONObject.NULL)
        .put("kind", kind)
        .put("online", online)
        .put("on", on ?: JSONObject.NULL)
        .put("words", words)
        .put("canToggle", canToggle)
        .put("needsUnlock", needsUnlock)

    companion object {
        fun fromJson(json: JSONObject?): FavouriteTile? {
            val id = json?.optString("id")?.takeIf { it.isNotEmpty() } ?: return null
            return FavouriteTile(
                id = id,
                name = json.optString("name").ifEmpty { id },
                room = json.optString("room").takeIf { it.isNotEmpty() && !json.isNull("room") },
                kind = json.optString("kind").ifEmpty { "device" },
                online = json.optBoolean("online", true),
                on = if (json.has("on") && !json.isNull("on")) json.optBoolean("on") else null,
                words = json.optString("words"),
                canToggle = json.optBoolean("canToggle"),
                needsUnlock = json.optBoolean("needsUnlock"),
            )
        }

        /** The tiles of a `favourite.tiles` reply, or null for a failed one. */
        fun listOf(reply: JSONObject): List<FavouriteTile>? {
            if (!reply.optBoolean("ok")) return null
            val list = reply.optJSONArray("tiles") ?: return emptyList()
            return (0 until list.length()).mapNotNull { fromJson(list.optJSONObject(it)) }
        }
    }
}

/** What a tap on a favourite does. */
enum class TapAction {
    /** Switch it now. */
    TOGGLE,

    /** Ask for the phone's unlock, then switch it. */
    UNLOCK_THEN_TOGGLE,

    /** Open it in the app: it cannot be switched from here. */
    OPEN,
}

/**
 * The few decisions a widget, a tile and a system control share, kept apart
 * from Android so they can be tested.
 */
object FavouriteRules {
    const val SENDING = "Sending"

    fun tapAction(tile: FavouriteTile): TapAction = when {
        !tile.canToggle -> TapAction.OPEN
        tile.needsUnlock -> TapAction.UNLOCK_THEN_TOGGLE
        else -> TapAction.TOGGLE
    }

    /** The line under the name: "Sending" while a switch is on its way,
     * the last error in words, else the engine's words. */
    fun stateLine(tile: FavouriteTile, status: String?): String = status?.takeIf { it.isNotBlank() } ?: tile.words

    /** What a screen reader says for a row: its name, room and state, and
     * what a tap does. No role word: the system adds it. */
    fun description(tile: FavouriteTile, status: String?): String {
        val parts = listOfNotNull(tile.name, tile.room, stateLine(tile, status).takeIf { it.isNotEmpty() })
        val what = when (tapAction(tile)) {
            TapAction.TOGGLE -> if (tile.on == true) "tap to turn off" else "tap to turn on"
            TapAction.UNLOCK_THEN_TOGGLE -> "asks to unlock first"
            TapAction.OPEN -> "opens it"
        }
        return (parts + what).joinToString(", ")
    }

    /** The `favourite.toggle` args for a tap: [on], else the other way
     * round from now, with `unlocked` only after the phone was unlocked. */
    fun toggleArgs(tile: FavouriteTile, unlocked: Boolean, on: Boolean? = null): JSONObject = JSONObject()
        .put("id", tile.id)
        .put("on", on ?: !(tile.on ?: false))
        .apply { if (unlocked) put("unlocked", true) }

    /** The `favourite.tiles` args for a widget: none to follow Home's
     * Favourites, else its own ids. */
    fun tilesArgs(ids: List<String>?): JSONObject = JSONObject().apply {
        if (ids != null) put("ids", JSONArray(ids))
    }
}

/**
 * Which favourites each widget shows, the last tiles the engine sent (so a
 * widget draws at once, and still draws while the engine starts), and the
 * "Sending" or error line of a favourite being switched. Kept in the app's
 * private preferences. Ids and words only: the engine decides what a
 * switch does.
 */
object Favourites {
    private const val PREFS = "omniden_favourites"
    private val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** A widget's own list, or null when it follows Home's Favourites. */
    fun widgetIds(context: Context, widgetId: Int): List<String>? {
        val raw = prefs(context).getString("widget.$widgetId", null) ?: return null
        val array = runCatching { JSONArray(raw) }.getOrNull() ?: return null
        return (0 until array.length()).map { array.optString(it) }.filter { it.isNotEmpty() }
    }

    fun setWidgetIds(context: Context, widgetId: Int, ids: List<String>?) {
        val edit = prefs(context).edit()
        if (ids == null) edit.remove("widget.$widgetId") else edit.putString("widget.$widgetId", JSONArray(ids).toString())
        edit.apply()
    }

    fun removeWidget(context: Context, widgetId: Int) = prefs(context).edit()
        .remove("widget.$widgetId").remove(cacheKey(widgetIds(context, widgetId))).apply()

    private fun cacheKey(ids: List<String>?) = if (ids == null) "tiles.home" else "tiles.${ids.joinToString(",")}"

    /** The last tiles fetched for [ids] (Home's Favourites for null). */
    fun cached(context: Context, ids: List<String>?): List<FavouriteTile> {
        val raw = prefs(context).getString(cacheKey(ids), null) ?: return emptyList()
        val array = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
        return (0 until array.length()).mapNotNull { FavouriteTile.fromJson(array.optJSONObject(it)) }
    }

    private fun keep(context: Context, ids: List<String>?, tiles: List<FavouriteTile>) {
        val array = JSONArray()
        tiles.forEach { array.put(it.toJson()) }
        prefs(context).edit().putString(cacheKey(ids), array.toString()).apply()
    }

    /** A tile from any cached list, for a tap that names only its id. */
    fun cachedTile(context: Context, id: String): FavouriteTile? =
        prefs(context).all.entries.asSequence()
            .filter { it.key.startsWith("tiles.") }
            .flatMap { e ->
                val array = runCatching { JSONArray(e.value as String) }.getOrNull() ?: JSONArray()
                (0 until array.length()).asSequence().mapNotNull { FavouriteTile.fromJson(array.optJSONObject(it)) }
            }
            .firstOrNull { it.id == id }

    fun status(context: Context, id: String): String? = prefs(context).getString("status.$id", null)

    fun setStatus(context: Context, id: String, status: String?) {
        val edit = prefs(context).edit()
        if (status == null) {
            edit.remove("status.$id").remove("statusAt.$id")
        } else {
            edit.putString("status.$id", status).putLong("statusAt.$id", System.currentTimeMillis())
        }
        edit.apply()
    }

    /** Once fresh tiles arrive, drops a "Sending" or an error older than
     * [STATUS_KEEP_MS]: a switch that never answered, or an error already
     * read. A newer one stays, so the error a tap just got is seen. */
    private fun clearStatuses(context: Context) {
        val p = prefs(context)
        val now = System.currentTimeMillis()
        val edit = p.edit()
        p.all.keys.filter { it.startsWith("status.") }.forEach { key ->
            val id = key.removePrefix("status.")
            if (now - p.getLong("statusAt.$id", 0) > STATUS_KEEP_MS) edit.remove(key).remove("statusAt.$id")
        }
        edit.apply()
    }

    /** Fresh tiles for [ids] from the engine, kept for next time. Blocking:
     * call it off the main thread. Null when the engine is not running. */
    fun fetch(context: Context, ids: List<String>?): List<FavouriteTile>? {
        val reply = EngineSocket.callOrFailure(context, TILES, FavouriteRules.tilesArgs(ids))
        val tiles = FavouriteTile.listOf(reply) ?: return null
        keep(context, ids, tiles)
        clearStatuses(context)
        return tiles
    }

    /**
     * Switches [tile] off the main thread: "Sending" at once, then the new
     * state, or the error in words. A tap is a time Android lets the app
     * start its service, so a stopped engine is started and asked again.
     * [done] runs on the main thread with the new tile, or null.
     */
    fun toggle(
        context: Context,
        tile: FavouriteTile,
        unlocked: Boolean,
        on: Boolean? = null,
        done: (FavouriteTile?) -> Unit = {},
    ) {
        val app = context.applicationContext
        setStatus(app, tile.id, FavouriteRules.SENDING)
        FavouriteSurfaces.refresh(app, fetch = false)
        Thread {
            val args = FavouriteRules.toggleArgs(tile, unlocked, on)
            var reply = EngineSocket.callOrFailure(app, TOGGLE, args)
            if (reply.optJSONObject("error")?.optString("type") == EngineSocket.UNREACHABLE) {
                val failed = ServiceStarter.start(app)
                reply = if (failed == null && RunTargets.waitForEngine(app)) {
                    EngineSocket.callOrFailure(app, TOGGLE, args)
                } else {
                    EngineSocket.failure(EngineSocket.UNREACHABLE, failed ?: EngineSocket.NOT_RUNNING)
                }
            }
            val fresh = if (reply.optBoolean("ok")) FavouriteTile.fromJson(reply.optJSONObject("tile")) else null
            if (fresh != null) {
                setStatus(app, tile.id, null)
                replaceCached(app, fresh)
            } else {
                setStatus(app, tile.id, EngineSocket.messageOf(reply))
            }
            main.post {
                FavouriteSurfaces.refresh(app, fetch = false)
                done(fresh)
            }
        }.start()
    }

    private fun replaceCached(context: Context, fresh: FavouriteTile) {
        val edit = prefs(context).edit()
        for ((key, value) in prefs(context).all) {
            if (!key.startsWith("tiles.") || value !is String) continue
            val array = runCatching { JSONArray(value) }.getOrNull() ?: continue
            val out = JSONArray()
            for (i in 0 until array.length()) {
                val t = FavouriteTile.fromJson(array.optJSONObject(i)) ?: continue
                out.put((if (t.id == fresh.id) fresh else t).toJson())
            }
            edit.putString(key, out.toString())
        }
        edit.apply()
    }

    private const val STATUS_KEEP_MS = 30_000L
    const val TILES = "favourite.tiles"
    const val TOGGLE = "favourite.toggle"
}
