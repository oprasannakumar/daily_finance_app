package com.example.finance.daily_finance_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val SMS_CHANNEL = "com.example.finance.daily_finance_app/sms"
        private const val SMS_EVENTS = "com.example.finance.daily_finance_app/sms_events"
        private const val SHARE_CHANNEL = "com.example.finance.daily_finance_app/share"
        private const val SHARE_EVENTS = "com.example.finance.daily_finance_app/share_events"
        private const val REQ_SMS_PERMISSION = 4109
    }

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var eventSink: EventChannel.EventSink? = null
    private var shareEventSink: EventChannel.EventSink? = null
    private var pendingSharedPaths: List<String>? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractSharedImagesFromIntent(intent)?.let { paths ->
            if (paths.isNotEmpty()) {
                pendingSharedPaths = paths
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractSharedImagesFromIntent(intent)?.let { paths ->
            if (paths.isNotEmpty()) {
                if (shareEventSink != null) {
                    mainHandler.post { shareEventSink?.success(paths) }
                } else {
                    pendingSharedPaths = paths
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_EVENTS)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    shareEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    shareEventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialSharedImages" -> {
                        val paths = pendingSharedPaths ?: emptyList()
                        pendingSharedPaths = null
                        result.success(paths)
                    }
                    else -> result.notImplemented()
                }
            }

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

    @Suppress("DEPRECATION")
    private fun extractSharedImagesFromIntent(intent: Intent?): List<String>? {
        if (intent == null) return null
        val action = intent.action ?: return null
        val type = intent.type ?: ""
        if (!type.startsWith("image/")) return null

        val uris = mutableListOf<Uri>()
        when (action) {
            Intent.ACTION_SEND -> {
                val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (uri != null) uris.add(uri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                if (list != null) uris.addAll(list)
            }
            else -> return null
        }

        if (uris.isEmpty()) return null
        val paths = mutableListOf<String>()
        for ((index, uri) in uris.withIndex()) {
            copyUriToCacheFile(uri, index)?.let { paths.add(it) }
        }
        return paths
    }

    private fun copyUriToCacheFile(uri: Uri, index: Int): String? {
        return try {
            // Downscale & compress shared screenshots to <= 1080px JPEG (~120-200KB)
            // so Vision AI uploads finish in ~1-2s instead of uploading multi-MB PNGs.
            val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { input ->
                BitmapFactory.decodeStream(input, null, boundsOpts)
            }
            val maxDim = maxOf(boundsOpts.outWidth, boundsOpts.outHeight)
            if (maxDim > 0) {
                var sampleSize = 1
                while (maxDim / sampleSize > 1400) {
                    sampleSize *= 2
                }
                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
                val decoded = contentResolver.openInputStream(uri)?.use { input ->
                    BitmapFactory.decodeStream(input, null, decodeOpts)
                }
                if (decoded != null) {
                    val w = decoded.width
                    val h = decoded.height
                    val curMax = maxOf(w, h)
                    val finalBmp = if (curMax > 1080) {
                        val scale = 1080f / curMax.toFloat()
                        Bitmap.createScaledBitmap(
                            decoded,
                            (w * scale).toInt().coerceAtLeast(1),
                            (h * scale).toInt().coerceAtLeast(1),
                            true
                        )
                    } else {
                        decoded
                    }
                    val outFile = File(
                        cacheDir,
                        "shared_upi_${System.currentTimeMillis()}_$index.jpg"
                    )
                    FileOutputStream(outFile).use { output ->
                        finalBmp.compress(Bitmap.CompressFormat.JPEG, 82, output)
                    }
                    if (finalBmp !== decoded) finalBmp.recycle()
                    decoded.recycle()
                    if (outFile.exists() && outFile.length() > 0L) return outFile.absolutePath
                }
            }

            // Fallback to raw copy if bitmap decoding failed
            val ext = contentResolver.getType(uri)?.substringAfterLast('/')?.takeIf {
                it.isNotBlank() && it.length <= 5
            } ?: "jpg"
            val outFile = File(
                cacheDir,
                "shared_upi_${System.currentTimeMillis()}_$index.$ext"
            )
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            }
            if (outFile.exists() && outFile.length() > 0L) outFile.absolutePath else null
        } catch (_: Exception) {
            null
        }
    }
}
