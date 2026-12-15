package com.jashnm.omniden

import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.service.controls.Control
import android.service.controls.ControlsProviderService
import android.service.controls.DeviceTypes
import android.service.controls.actions.BooleanAction
import android.service.controls.actions.ControlAction
import android.service.controls.templates.ControlButton
import android.service.controls.templates.ControlTemplate
import android.service.controls.templates.ToggleTemplate
import androidx.annotation.RequiresApi
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Flow
import java.util.function.Consumer

/**
 * Home's Favourites in the system's device controls: each one on, off or
 * sending, with its state in words, switched from the controls panel. A
 * lock or a door is marked auth-required, so Android asks for the unlock
 * before it reaches [performControlAction]. A favourite that cannot be
 * switched shows its state and opens in the app.
 *
 * Exported only to the system, which binds it with BIND_CONTROLS.
 */
@RequiresApi(Build.VERSION_CODES.R)
class FavouriteControls : ControlsProviderService() {
    override fun createPublisherForAllAvailable(): Flow.Publisher<Control> = Flow.Publisher { subscriber ->
        val app = applicationContext
        subscriber.onSubscribe(Quiet)
        Thread {
            val tiles = Favourites.fetch(app, null) ?: Favourites.cached(app, null)
            tiles.forEach { subscriber.onNext(stateless(app, it)) }
            subscriber.onComplete()
        }.start()
    }

    override fun createPublisherFor(controlIds: List<String>): Flow.Publisher<Control> = Flow.Publisher { subscriber ->
        val app = applicationContext
        val live = Live(subscriber, controlIds)
        subscriber.onSubscribe(object : Flow.Subscription {
            override fun request(n: Long) {}

            override fun cancel() {
                watchers.remove(live)
            }
        })
        watchers.add(live)
        live.push(app, Favourites.cached(app, null))
        Thread { Favourites.fetch(app, null)?.let { live.push(app, it) } }.start()
    }

    override fun performControlAction(controlId: String, action: ControlAction, consumer: Consumer<Int>) {
        val app = applicationContext
        val tile = Favourites.cachedTile(app, controlId)
        if (tile == null || !tile.canToggle) {
            consumer.accept(ControlAction.RESPONSE_FAIL)
            return
        }
        consumer.accept(ControlAction.RESPONSE_OK)
        // Android asked for the unlock before an auth-required control got
        // here, so a lock or a door goes out unlocked.
        Favourites.toggle(
            app,
            tile,
            unlocked = tile.needsUnlock,
            on = (action as? BooleanAction)?.newState,
        )
    }

    private class Live(val subscriber: Flow.Subscriber<in Control>, val ids: List<String>) {
        fun push(context: Context, tiles: List<FavouriteTile>) {
            val byId = tiles.associateBy { it.id }
            ids.forEach { id ->
                val tile = byId[id] ?: Favourites.cachedTile(context, id)
                subscriber.onNext(if (tile == null) gone(context, id) else stateful(context, tile))
            }
        }
    }

    private object Quiet : Flow.Subscription {
        override fun request(n: Long) {}

        override fun cancel() {}
    }

    companion object {
        private val watchers = CopyOnWriteArrayList<Live>()

        /** Pushes the current states to every open controls panel. */
        fun refresh(context: Context, fetch: Boolean) {
            if (watchers.isEmpty()) return
            val app = context.applicationContext
            if (!fetch) {
                watchers.forEach { it.push(app, Favourites.cached(app, null)) }
                return
            }
            Thread {
                val tiles = Favourites.fetch(app, null) ?: Favourites.cached(app, null)
                watchers.forEach { it.push(app, tiles) }
            }.start()
        }

        private fun open(context: Context, id: String?): PendingIntent = PendingIntent.getActivity(
            context,
            id.hashCode(),
            FavouriteSurfaces.openIntent(context, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun typeOf(kind: String) = when (kind) {
            "light" -> DeviceTypes.TYPE_LIGHT
            "plug" -> DeviceTypes.TYPE_OUTLET
            "lock" -> DeviceTypes.TYPE_LOCK
            "media" -> DeviceTypes.TYPE_TV
            "switch" -> DeviceTypes.TYPE_SWITCH
            else -> DeviceTypes.TYPE_GENERIC_ON_OFF
        }

        private fun stateless(context: Context, tile: FavouriteTile): Control =
            Control.StatelessBuilder(tile.id, open(context, tile.id))
                .setTitle(tile.name)
                .setSubtitle(tile.room ?: "")
                .setZone(tile.room ?: "Favourites")
                .setDeviceType(typeOf(tile.kind))
                .build()

        private fun stateful(context: Context, tile: FavouriteTile): Control {
            val status = Favourites.status(context, tile.id)
            val template = if (tile.canToggle) {
                ToggleTemplate(
                    tile.id,
                    ControlButton(tile.on == true, if (tile.on == true) "Turn off" else "Turn on"),
                )
            } else {
                ControlTemplate.getNoTemplateObject()
            }
            return Control.StatefulBuilder(tile.id, open(context, tile.id))
                .setTitle(tile.name)
                .setSubtitle(tile.room ?: "")
                .setZone(tile.room ?: "Favourites")
                .setDeviceType(typeOf(tile.kind))
                .setStatus(Control.STATUS_OK)
                .setStatusText(FavouriteRules.stateLine(tile, status))
                .setControlTemplate(template)
                .setAuthRequired(tile.needsUnlock)
                .build()
        }

        /** A control for a device the engine no longer lists. */
        private fun gone(context: Context, id: String): Control =
            Control.StatefulBuilder(id, open(context, null))
                .setTitle(id)
                .setStatus(Control.STATUS_NOT_FOUND)
                .setStatusText("Not in Omni Den any more")
                .build()
    }
}
