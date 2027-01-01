package com.cocoorders.coco_pay

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Telephony
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The phone side of CoCo Pay (channel "coco/device"): the senders in the SMS inbox, and the linking
 * code the app was opened with. Permissions are asked from Dart (permission_handler) before these are called; a
 * missing permission answers an empty list.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "coco/device").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "takeLink" -> result.success(takeLink())
                    "smsSenders" -> result.success(smsSenders())
                    "startService" -> { CocoService.start(this); result.success(null) }
                    "kick" -> { CocoService.drain(this); result.success(null) }
                    "setSenders" -> { SmsSenders.choose(this, call.argument<List<String>>("senders") ?: emptyList()); result.success(null) }
                    "stopService" -> { CocoService.stop(this); result.success(null) }
                    "deviceName" -> result.success("${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}")
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("device", e.message, null)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** The cocopay://pair link that opened the app, once. Opened again from the recent apps, it is an old one. */
    private fun takeLink(): String? {
        val opened = intent ?: return null
        val link = opened.dataString
        opened.data = null
        return if (opened.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) null else link
    }

    private fun granted(p: String) = ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    /** Who sends SMS to this phone, newest first, with their last message (to recognise the wallet). */
    private fun smsSenders(): List<Map<String, Any?>> {
        if (!granted(Manifest.permission.READ_SMS)) return emptyList()
        val senders = LinkedHashMap<String, MutableMap<String, Any?>>()
        contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
            null, null, "${Telephony.Sms.DATE} DESC LIMIT 3000",
        )?.use { c ->
            while (c.moveToNext()) {
                val address = c.getString(0) ?: continue
                val s = senders.getOrPut(address) {
                    mutableMapOf("address" to address, "lastBody" to (c.getString(1) ?: ""), "lastDate" to c.getLong(2), "count" to 0)
                }
                s["count"] = (s["count"] as Int) + 1
            }
        }
        return senders.values.toList()
    }

}
