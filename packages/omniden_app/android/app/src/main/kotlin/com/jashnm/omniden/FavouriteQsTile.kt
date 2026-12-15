package com.jashnm.omniden

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Three Quick Settings tiles for the first three of Home's Favourites, in
 * Home's order: each is on or off with the state in words under its name,
 * and a tap switches it. A lock or a door asks for the unlock first, and a
 * favourite that cannot be switched opens in the app. The scene and
 * automation tiles ([RunTile]) stay as they are.
 *
 * Exported only to the system, which binds tiles with the
 * BIND_QUICK_SETTINGS_TILE permission that no other app holds.
 */
abstract class FavouriteQsTile : TileService() {
    protected abstract val slot: Int
    private val main = Handler(Looper.getMainLooper())

    private fun current(): FavouriteTile? = Favourites.cached(this, null).getOrNull(slot - 1)

    override fun onStartListening() {
        super.onStartListening()
        show(current())
        Thread {
            val fresh = Favourites.fetch(this, null)?.getOrNull(slot - 1)
            main.post { show(fresh ?: current()) }
        }.start()
    }

    override fun onClick() {
        super.onClick()
        val tile = current() ?: return startCollapsed(FavouriteSurfaces.openIntent(this, null))
        when (FavouriteRules.tapAction(tile)) {
            TapAction.OPEN -> startCollapsed(FavouriteSurfaces.openIntent(this, tile.id))
            // An unlocked phone already passed its lock; a locked one
            // unlocks first, so a door never opens from the lock screen.
            TapAction.UNLOCK_THEN_TOGGLE -> if (isLocked) unlockAndRun { send(tile) } else send(tile)
            TapAction.TOGGLE -> if (isSecure && isLocked) unlockAndRun { send(tile) } else send(tile)
        }
    }

    private fun send(tile: FavouriteTile) {
        Favourites.toggle(this, tile, unlocked = tile.needsUnlock) { show(it ?: current()) }
        show(current())
    }

    private fun show(tile: FavouriteTile?) {
        val qs = qsTile ?: return
        qs.label = tile?.name ?: getString(R.string.favourites_tile_empty)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            qs.subtitle = if (tile == null) getString(R.string.favourites_tile_star) else FavouriteRules.stateLine(tile, Favourites.status(this, tile.id))
        }
        qs.contentDescription = tile?.let { FavouriteRules.description(it, Favourites.status(this, it.id)) }
            ?: getString(R.string.favourites_tile_star)
        qs.icon = Icon.createWithResource(this, R.drawable.ic_notification)
        qs.state = when {
            tile == null || !tile.canToggle -> Tile.STATE_UNAVAILABLE
            tile.on == true -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        qs.updateTile()
    }

    // The old call runs only before Android 14, behind the version check.
    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun startCollapsed(intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, slot, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    companion object {
        private val TILES = listOf(FavouriteQsTile1::class.java, FavouriteQsTile2::class.java, FavouriteQsTile3::class.java)

        fun refreshAll(context: Context) {
            TILES.forEach { requestListeningState(context, ComponentName(context, it)) }
        }
    }
}

class FavouriteQsTile1 : FavouriteQsTile() {
    override val slot = 1
}

class FavouriteQsTile2 : FavouriteQsTile() {
    override val slot = 2
}

class FavouriteQsTile3 : FavouriteQsTile() {
    override val slot = 3
}
