package com.cocoorders.coco_pay

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Keeps CoCo Pay running for good (owner, 2026-11-26): a foreground service with a permanent
 * notification that says it is working, and says so when the internet is cut. It restarts after a
 * reboot while the phone is linked. Reading runs inside it.
 */
class CocoService : Service() {
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var engine: io.flutter.embedding.engine.FlutterEngine? = null
    private var bg: io.flutter.plugin.common.MethodChannel? = null
    private var online = false
    private var line = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.channel), NotificationManager.IMPORTANCE_LOW).apply {
                description = getString(R.string.channel_why)
                setShowBadge(false)
            },
        )
        val type = if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
        online = isOnline()
        ServiceCompat.startForeground(this, ID, build(online), type)

        val cm = getSystemService(ConnectivityManager::class.java)
        callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = update(isOnline())
            override fun onLost(network: Network) = update(isOnline())
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) =
                update(caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
        }
        instance = this
        startReader()
        // On the main thread: without a handler Android calls back on its own thread, where waking the
        // reader (a Flutter channel) throws and closes the app just as the internet returns.
        cm.registerDefaultNetworkCallback(callback!!, Handler(Looper.getMainLooper()))
    }

    /**
     * The background reader: the app's Dart code (backgroundMain in lib/reader/background.dart) in
     * its own engine, alive while the service runs. It takes the queued messages, reads the
     * amount and the last digits of each, sends them to the server, and sets the notification's last line.
     */
    private fun startReader() {
        val loader = io.flutter.FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val e = io.flutter.embedding.engine.FlutterEngine(applicationContext)
        bg = io.flutter.plugin.common.MethodChannel(e.dartExecutor.binaryMessenger, "coco/bg").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "readInbox" -> result.success(Inbox.read(applicationContext))
                    "dropInbox" -> { Inbox.drop(applicationContext, call.argument<List<String>>("ids") ?: emptyList()); result.success(null) }
                    "smsSince" -> result.success(
                        SmsInbox.since(applicationContext, call.argument<List<String>>("senders") ?: emptyList(), call.argument<Number>("since")?.toLong() ?: Long.MAX_VALUE)
                    )
                    "status" -> { line = call.argument<String>("line") ?: ""; update(online); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        }
        e.dartExecutor.executeDartEntrypoint(
            io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundMain"),
        )
        engine = e
    }

    private fun stopReader() {
        bg = null
        engine?.destroy()
        engine = null
    }

    private fun drainNow() {
        bg?.invokeMethod("drain", null)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        instance = null
        stopReader()
        callback?.let { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        super.onDestroy()
    }

    private fun isOnline(): Boolean {
        val cm = getSystemService(ConnectivityManager::class.java)
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        // Validated, not merely connected: a captive portal or a dead uplink must read as
        // offline, or receipts are sent into it and the notification claims all is well.
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private fun update(online: Boolean) {
        val cameBack = online && !this.online
        this.online = online
        if (cameBack) drainNow() // send what waited offline
        getSystemService(NotificationManager::class.java).notify(ID, build(online))
    }

    private fun build(online: Boolean): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_status)
            .setContentTitle(getString(if (online) R.string.running else R.string.offline))
            .setContentText(
                if (online) line.ifEmpty { getString(R.string.running_line) }
                else getString(R.string.offline_line),
            )
            .setColor(0xFFC6F432.toInt())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(open)
            .build()
    }

    companion object {
        private const val CHANNEL = "coco_running"
        private const val ID = 7001
        private const val PREFS = "coco_service"
        private const val ON = "on"

        /** Starts the service and remembers it, so it comes back after a reboot. */
        fun start(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(ON, true).apply()
            ContextCompat.startForegroundService(context, Intent(context, CocoService::class.java))
        }

        /** Stops it for good (unlinked). */
        fun stop(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(ON, false).apply()
            Inbox.clear(context)
            // At once: Android stops the service later, and a pass still running would write the old
            // store's transfers back after they are cleared.
            instance?.stopReader()
            context.stopService(Intent(context, CocoService::class.java))
        }

        private var instance: CocoService? = null

        /** Wakes the reader for new messages, starting the service when it is not running. */
        fun drain(context: Context) {
            val s = instance
            if (s != null) {
                s.drainNow()
            } else if (wanted(context)) {
                // Android may refuse a foreground service started from the background
                // (the phone killed it): the queue is kept and read on the next open or boot.
                try {
                    ContextCompat.startForegroundService(context, Intent(context, CocoService::class.java))
                } catch (_: Exception) {
                }
            }
        }

        fun wanted(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(ON, false)
    }
}

/** Starts the service again after the phone restarts or the app is updated, while the phone is linked. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (CocoService.wanted(context)) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, CocoService::class.java))
            } catch (_: Exception) {
                // Read on the next open instead of crashing the receiver.
            }
        }
    }
}
