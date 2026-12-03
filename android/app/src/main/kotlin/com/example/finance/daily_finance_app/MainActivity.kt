package com.example.finance.daily_finance_app

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val SMS_CHANNEL = "com.example.finance.daily_finance_app/sms"
        private const val SMS_EVENTS = "com.example.finance.daily_finance_app/sms_events"
        private const val REQ_SMS_PERMISSION = 4109
    }

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SMS_EVENTS)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    BankSmsReceiver.onIncomingBankSms = { sms ->
                        mainHandler.post { eventSink?.success(sms) }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    BankSmsReceiver.onIncomingBankSms = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SMS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasSmsPermission" -> {
                        result.success(hasSmsPermissions())
                    }
                    "requestSmsPermission" -> {
                        if (hasSmsPermissions()) {
                            result.success(true)
                        } else {
                            pendingPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.READ_SMS,
                                    Manifest.permission.RECEIVE_SMS
                                ),
                                REQ_SMS_PERMISSION
                            )
                        }
                    }
                    "getRecentBankSms" -> {
                        result.success(fetchRecentBankSms())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasSmsPermissions(): Boolean {
        val readGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_SMS
        ) == PackageManager.PERMISSION_GRANTED
        val receiveGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECEIVE_SMS
        ) == PackageManager.PERMISSION_GRANTED
        return readGranted && receiveGranted
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_SMS_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun fetchRecentBankSms(): List<Map<String, Any>> {
        val merged = mutableListOf<Map<String, Any>>()
        val seenBodies = mutableSetOf<String>()

        for (item in BankSmsReceiver.getStoredSms(this)) {
            val body = (item["body"] as? String) ?: ""
            if (body.isNotEmpty() && seenBodies.add(body)) {
                merged.add(item)
            }
        }

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            try {
                val uri = Uri.parse("content://sms/inbox")
                val projection = arrayOf("address", "body", "date")
                contentResolver.query(uri, projection, null, null, "date DESC LIMIT 40")
                    ?.use { cursor ->
                        val idxAddr = cursor.getColumnIndex("address")
                        val idxBody = cursor.getColumnIndex("body")
                        val idxDate = cursor.getColumnIndex("date")
                        while (cursor.moveToNext()) {
                            val sender = if (idxAddr >= 0) cursor.getString(idxAddr) ?: "" else ""
                            val body = if (idxBody >= 0) cursor.getString(idxBody) ?: "" else ""
                            val ts = if (idxDate >= 0) cursor.getLong(idxDate) else 0L
                            if (body.isNotEmpty() &&
                                BankSmsReceiver.isBankSms(body) &&
                                seenBodies.add(body)
                            ) {
                                merged.add(
                                    mapOf(
                                        "sender" to sender,
                                        "body" to body,
                                        "timestamp" to ts,
                                    )
                                )
                            }
                        }
                    }
            } catch (_: Exception) {}
        }

        merged.sortByDescending { (it["timestamp"] as? Long) ?: 0L }
        return merged.take(25)
    }
}
