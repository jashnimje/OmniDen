package com.jashnm.omniden

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import androidx.core.content.ContextCompat
import com.pravera.flutter_foreground_task.FlutterForegroundTaskLifecycleListener
import com.pravera.flutter_foreground_task.FlutterForegroundTaskStarter
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * Broadcasts Omni Den's proximity BLE service UUID in the background so an
 * armed `omniden-presence` ESP32 node detects walk-up arrival without relying on
 * Android's randomized BLE MAC address.
 */
class BleAdvertiserBridge(context: Context) : FlutterForegroundTaskLifecycleListener {
    private val app = context.applicationContext
    private var btReceiver: BroadcastReceiver? = null
    private var channel: MethodChannel? = null

    override fun onEngineCreate(flutterEngine: FlutterEngine?) {
        val messenger = flutterEngine?.dartExecutor?.binaryMessenger ?: return
        channel = attachChannel(app, messenger)
    }

    override fun onTaskStart(starter: FlutterForegroundTaskStarter) {
        registerReceiver()
        sync(app)
    }

    override fun onTaskRepeatEvent() {}

    override fun onTaskDestroy() {
        unregisterReceiver()
        stopAdvertising()
    }

    override fun onEngineWillDestroy() {
        unregisterReceiver()
        stopAdvertising()
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun registerReceiver() {
        if (btReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                    val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                    if (state == BluetoothAdapter.STATE_ON) {
                        sync(app)
                    } else if (state == BluetoothAdapter.STATE_OFF || state == BluetoothAdapter.STATE_TURNING_OFF) {
                        isAdvertising = false
                        activeAdvertiser = null
                    }
                }
            }
        }
        btReceiver = receiver
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            app.registerReceiver(receiver, filter)
        }
    }

    private fun unregisterReceiver() {
        btReceiver?.let {
            runCatching { app.unregisterReceiver(it) }
            btReceiver = null
        }
    }

    companion object {
        const val CHANNEL = "omniden/ble_beacon"
        private const val PREFS = "omniden_ble_beacon"
        private const val KEY_ENABLED = "enabled"
        val SERVICE_UUID: UUID = UUID.fromString("12345678-1234-1234-1234-1234567890ab")

        @Volatile private var isAdvertising = false
        @Volatile private var activeAdvertiser: BluetoothLeAdvertiser? = null
        private var activeCallback: AdvertiseCallback? = null

        fun attachChannel(context: Context, messenger: BinaryMessenger): MethodChannel {
            val app = context.applicationContext
            return MethodChannel(messenger, CHANNEL).apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "status" -> result.success(status(app))
                        "setEnabled" -> {
                            val enabled = call.argument<Boolean>("enabled") ?: false
                            setEnabled(app, enabled)
                            result.success(status(app))
                        }
                        "sync" -> {
                            sync(app)
                            result.success(status(app))
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        }

        fun isEnabled(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getBoolean(KEY_ENABLED, true)

        fun setEnabled(context: Context, enabled: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_ENABLED, enabled)
                .apply()
            sync(context)
        }

        fun advertiseAllowed(context: Context): Boolean =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.BLUETOOTH_ADVERTISE,
                ) == PackageManager.PERMISSION_GRANTED

        fun status(context: Context): Map<String, Any?> {
            val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter = manager?.adapter
            val supported = adapter?.bluetoothLeAdvertiser != null
            return mapOf(
                "enabled" to isEnabled(context),
                "allowed" to advertiseAllowed(context),
                "supported" to (adapter != null && (adapter.isMultipleAdvertisementSupported || supported)),
                "bluetoothOn" to (adapter?.isEnabled == true),
                "advertising" to isAdvertising,
                "uuid" to SERVICE_UUID.toString(),
            )
        }

        @Synchronized
        fun sync(context: Context) {
            val app = context.applicationContext
            if (!isEnabled(app) || !advertiseAllowed(app)) {
                stopAdvertising()
                return
            }
            val manager = app.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter = manager?.adapter
            if (adapter == null || !adapter.isEnabled) {
                isAdvertising = false
                activeAdvertiser = null
                return
            }
            val advertiser = adapter.bluetoothLeAdvertiser
            if (advertiser == null) {
                isAdvertising = false
                activeAdvertiser = null
                return
            }
            if (isAdvertising && activeAdvertiser === advertiser) return
            stopAdvertising()

            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_POWER)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .setConnectable(false)
                .setTimeout(0)
                .build()
            val data = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .setIncludeTxPowerLevel(false)
                .addServiceUuid(ParcelUuid(SERVICE_UUID))
                .build()
            val cb = object : AdvertiseCallback() {
                override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                    isAdvertising = true
                }

                override fun onStartFailure(errorCode: Int) {
                    isAdvertising = false
                    activeCallback = null
                    activeAdvertiser = null
                }
            }
            activeAdvertiser = advertiser
            activeCallback = cb
            try {
                advertiser.startAdvertising(settings, data, cb)
            } catch (_: SecurityException) {
                isAdvertising = false
                activeCallback = null
                activeAdvertiser = null
            } catch (_: IllegalStateException) {
                isAdvertising = false
                activeCallback = null
                activeAdvertiser = null
            }
        }

        @Synchronized
        fun stopAdvertising() {
            val advertiser = activeAdvertiser
            val cb = activeCallback
            activeAdvertiser = null
            activeCallback = null
            isAdvertising = false
            if (advertiser != null && cb != null) {
                try {
                    advertiser.stopAdvertising(cb)
                } catch (_: SecurityException) {
                } catch (_: IllegalStateException) {
                }
            }
        }
    }
}
