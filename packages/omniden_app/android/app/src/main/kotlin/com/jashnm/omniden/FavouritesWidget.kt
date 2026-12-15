package com.jashnm.omniden

import android.app.Activity
import android.app.AlertDialog
import android.app.KeyguardManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import android.widget.Toast

/**
 * The Favourites widget: each favourite with its state in words, switched
 * in place by a tap ("Sending", then the new state, or the error in words).
 * It shows Home's Favourites in Home's order unless the person gave it its
 * own list in [FavouritesConfigActivity]. A lock or a door asks for the
 * phone's unlock first ([FavouriteUnlockActivity]); a favourite that cannot
 * be switched opens in the app.
 *
 * The provider is exported only for the launcher's widget broadcasts. A tap
 * goes to [FavouriteReceiver], which is not exported.
 */
class FavouritesWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { render(context, manager, it) }
        FavouriteSurfaces.refresh(context, fetch = true)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val manager = AppWidgetManager.getInstance(context)
        ids.filter { manager.getAppWidgetInfo(it) == null }.forEach { Favourites.removeWidget(context, it) }
    }

    companion object {
        fun render(context: Context, manager: AppWidgetManager, widgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.widget_favourites)
            val list = Intent(context, FavouritesWidgetService::class.java)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            // A distinct data per widget, so each gets its own list factory.
            list.data = Uri.parse(list.toUri(Intent.URI_INTENT_SCHEME))
            views.setRemoteAdapter(R.id.favourites_list, list)
            views.setEmptyView(R.id.favourites_list, R.id.favourites_empty)
            val tap = Intent(context, FavouriteReceiver::class.java).setAction(FavouriteReceiver.ACTION_TAP)
            // Mutable: each row fills in its own favourite's id.
            views.setPendingIntentTemplate(
                R.id.favourites_list,
                PendingIntent.getBroadcast(
                    context,
                    widgetId,
                    tap,
                    PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
                ),
            )
            val open = PendingIntent.getActivity(
                context,
                widgetId,
                FavouriteSurfaces.openIntent(context, null),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            views.setOnClickPendingIntent(R.id.favourites_title, open)
            views.setOnClickPendingIntent(R.id.favourites_empty, open)
            manager.updateAppWidget(widgetId, views)
        }

        fun ids(context: Context): IntArray = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, FavouritesWidget::class.java))
    }
}

/** The rows of one Favourites widget, read from the engine. */
class FavouritesWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory = Rows(
        applicationContext,
        intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID),
    )

    private class Rows(private val context: Context, private val widgetId: Int) : RemoteViewsFactory {
        private var tiles: List<FavouriteTile> = emptyList()
        private var fetched = -1

        override fun onCreate() {}

        override fun onDataSetChanged() {
            val ids = Favourites.widgetIds(context, widgetId)
            // Runs on a binder thread, so the engine can be asked here. A
            // redraw for a "Sending" line reads only what is kept.
            val wanted = FavouriteSurfaces.generation
            tiles = if (wanted != fetched) {
                fetched = wanted
                Favourites.fetch(context, ids) ?: Favourites.cached(context, ids)
            } else {
                Favourites.cached(context, ids)
            }
        }

        override fun onDestroy() {}

        override fun getCount() = tiles.size

        override fun getViewAt(position: Int): RemoteViews {
            val tile = tiles.getOrNull(position) ?: return getLoadingView()
            val status = Favourites.status(context, tile.id)
            val row = RemoteViews(context.packageName, if (tile.on == true && tile.online) R.layout.widget_favourite_row_on else R.layout.widget_favourite_row)
            row.setTextViewText(R.id.favourite_name, tile.name)
            row.setTextViewText(R.id.favourite_state, FavouriteRules.stateLine(tile, status))
            row.setContentDescription(R.id.favourite_row, FavouriteRules.description(tile, status))
            row.setOnClickFillInIntent(R.id.favourite_row, Intent().putExtra(FavouriteReceiver.EXTRA_ID, tile.id))
            return row
        }

        override fun getLoadingView(): RemoteViews = RemoteViews(context.packageName, R.layout.widget_favourite_row)

        override fun getViewTypeCount() = 2

        override fun getItemId(position: Int) = tiles.getOrNull(position)?.id?.hashCode()?.toLong() ?: position.toLong()

        override fun hasStableIds() = true

    }
}

/**
 * A tap on a favourite in the widget. Not exported: only this app's own
 * pending intents reach it.
 */
class FavouriteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_TAP) return
        val id = intent.getStringExtra(EXTRA_ID) ?: return
        val tile = Favourites.cachedTile(context, id) ?: return
        when (FavouriteRules.tapAction(tile)) {
            TapAction.OPEN -> context.startActivity(FavouriteSurfaces.openIntent(context, tile.id))
            TapAction.UNLOCK_THEN_TOGGLE -> context.startActivity(FavouriteUnlockActivity.intent(context, tile.id))
            TapAction.TOGGLE -> {
                val pending = goAsync()
                Favourites.toggle(context, tile, unlocked = false) { pending.finish() }
            }
        }
    }

    companion object {
        const val ACTION_TAP = "com.jashnm.omniden.FAVOURITE_TAP"
        const val EXTRA_ID = "id"
    }
}

/**
 * Asks for the phone's unlock before a lock or a door is switched from the
 * widget: the lock screen's own unlock when the phone is locked, else its
 * screen lock again, else a plain question when the phone has no screen
 * lock. Then it sends with `unlocked: true`. Not exported.
 */
class FavouriteUnlockActivity : Activity() {
    private var tile: FavouriteTile? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tile = intent.getStringExtra(FavouriteReceiver.EXTRA_ID)?.let { Favourites.cachedTile(this, it) }
            ?: return finish()
        if (savedInstanceState != null) return
        val keyguard = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
        when {
            keyguard.isKeyguardLocked -> keyguard.requestDismissKeyguard(
                this,
                object : KeyguardManager.KeyguardDismissCallback() {
                    override fun onDismissSucceeded() = send()

                    override fun onDismissCancelled() = finish()

                    override fun onDismissError() = finish()
                },
            )
            keyguard.isDeviceSecure -> {
                @Suppress("DEPRECATION")
                val confirm = keyguard.createConfirmDeviceCredentialIntent(
                    getString(R.string.favourites_unlock_title, tile!!.name),
                    getString(R.string.favourites_unlock_body),
                )
                if (confirm == null) send() else startActivityForResult(confirm, CONFIRM)
            }
            else -> AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
                .setTitle(getString(R.string.favourites_unlock_title, tile!!.name))
                .setPositiveButton(if (tile!!.on == true) "Turn off" else "Turn on") { _, _ -> send() }
                .setNegativeButton("Not now") { _, _ -> finish() }
                .setOnCancelListener { finish() }
                .show()
        }
    }

    @Deprecated("The confirm intent answers through the old result call")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == CONFIRM && resultCode == RESULT_OK) send() else finish()
    }

    private fun send() {
        val t = tile ?: return finish()
        Favourites.toggle(this, t, unlocked = true) { fresh ->
            if (fresh == null) {
                Toast.makeText(this, "${t.name}: ${Favourites.status(this, t.id) ?: "That did not work"}", Toast.LENGTH_LONG).show()
            }
        }
        finish()
    }

    companion object {
        private const val CONFIRM = 1

        fun intent(context: Context, id: String): Intent = Intent(context, FavouriteUnlockActivity::class.java)
            .putExtra(FavouriteReceiver.EXTRA_ID, id)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}

/**
 * What a Favourites widget shows: Home's Favourites, or its own list. The
 * launcher starts it when the widget is added (so it is exported, as Android
 * requires); Android 12 and later let the person skip it, and the widget
 * then follows Home. It only saves the choice for a widget of this app.
 */
class FavouritesConfigActivity : Activity() {
    private var widgetId = AppWidgetManager.INVALID_APPWIDGET_ID
    private var dialog: AlertDialog? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        val info = AppWidgetManager.getInstance(this).getAppWidgetInfo(widgetId)
        if (info == null || info.provider.packageName != packageName) return finish()
        val own = Favourites.widgetIds(this, widgetId) != null
        show(
            builder()
                .setSingleChoiceItems(
                    arrayOf(getString(R.string.favourites_follow), getString(R.string.favourites_choose)),
                    if (own) 1 else 0,
                ) { _, which -> if (which == 0) save(null) else choose() }
                .create(),
        )
    }

    private fun builder() = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
        .setTitle(R.string.favourites_config_title)
        .setOnCancelListener { finish() }

    private fun show(built: AlertDialog) {
        dialog?.setOnDismissListener(null)
        dialog?.dismiss()
        dialog = built
        built.setOnDismissListener { if (!isChangingConfigurations && dialog === built) finish() }
        built.show()
    }

    /** Every device the engine has, the widget's own picks ticked. */
    private fun choose() {
        Thread {
            val reply = EngineSocket.callOrFailure(this, "device.list")
            val list = reply.optJSONArray("devices")
            val devices = if (!reply.optBoolean("ok") || list == null) null else (0 until list.length())
                .mapNotNull { list.optJSONObject(it) }
                .filter { it.optString("driver") !in setOf("person", "phone") }
                .map { it.optString("id") to it.optString("name").ifEmpty { it.optString("id") } }
            runOnUiThread {
                if (isFinishing) return@runOnUiThread
                if (devices == null) {
                    Toast.makeText(this, EngineSocket.NOT_RUNNING, Toast.LENGTH_LONG).show()
                    return@runOnUiThread finish()
                }
                val chosen = Favourites.widgetIds(this, widgetId).orEmpty().toMutableList()
                val checked = BooleanArray(devices.size) { devices[it].first in chosen }
                show(
                    builder()
                        .setTitle(R.string.favourites_choose)
                        .setMultiChoiceItems(devices.map { it.second }.toTypedArray(), checked) { _, i, on ->
                            val id = devices[i].first
                            if (on) chosen.add(id) else chosen.remove(id)
                        }
                        .setPositiveButton("Save") { _, _ -> save(chosen.toList()) }
                        .setNegativeButton("Cancel") { _, _ -> finish() }
                        .create(),
                )
            }
        }.start()
    }

    private fun save(ids: List<String>?) {
        Favourites.setWidgetIds(this, widgetId, ids)
        FavouritesWidget.render(this, AppWidgetManager.getInstance(this), widgetId)
        FavouriteSurfaces.refresh(this, fetch = true)
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        dialog?.setOnDismissListener(null)
        finish()
    }

    override fun onDestroy() {
        dialog?.setOnDismissListener(null)
        dialog?.dismiss()
        super.onDestroy()
    }
}

/**
 * Redraws every surface that shows favourites: the widgets, the Quick
 * Settings tiles and the system's device controls. A redraw with [fetch]
 * reads fresh tiles from the engine; without it, only a "Sending" or an
 * error line changed.
 */
object FavouriteSurfaces {
    /** Bumped for each redraw that should read the engine again. */
    @Volatile
    var generation = 0
        private set

    fun refresh(context: Context, fetch: Boolean) {
        val app = context.applicationContext
        if (fetch) generation++
        val manager = AppWidgetManager.getInstance(app)
        val ids = FavouritesWidget.ids(app)
        if (ids.isNotEmpty()) {
            @Suppress("DEPRECATION")
            manager.notifyAppWidgetViewDataChanged(ids, R.id.favourites_list)
        }
        FavouriteQsTile.refreshAll(app)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) FavouriteControls.refresh(app, fetch)
    }

    /** Opens the app on [id]'s page, or on Home. */
    fun openIntent(context: Context, id: String?): Intent = Intent(
        Intent.ACTION_VIEW,
        Uri.parse(if (id == null) "omniden://open/home" else "omniden://open/device/${Uri.encode(id)}"),
    ).setClass(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
}
