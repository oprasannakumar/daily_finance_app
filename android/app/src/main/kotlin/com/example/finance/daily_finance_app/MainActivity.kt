package com.example.finance.daily_finance_app

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.CalendarContract
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "daily_finance_app/calendar"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "addToCalendar" -> {
                        try {
                            val title = call.argument<String>("title") ?: "Finance Reminder"
                            val description = call.argument<String>("description") ?: ""
                            val beginMillis = (call.argument<Number>("beginMillis"))?.toLong() ?: System.currentTimeMillis()
                            val endMillis = (call.argument<Number>("endMillis"))?.toLong() ?: (beginMillis + 3600000L)
                            val allDay = call.argument<Boolean>("allDay") ?: true

                            val intent = Intent(Intent.ACTION_INSERT).apply {
                                data = CalendarContract.Events.CONTENT_URI
                                putExtra(CalendarContract.Events.TITLE, title)
                                putExtra(CalendarContract.Events.DESCRIPTION, description)
                                putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginMillis)
                                putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endMillis)
                                putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, allDay)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("CALENDAR_ERR", e.message, null)
                        }
                    }
                    "scheduleReminder" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                val granted = ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.POST_NOTIFICATIONS
                                ) == PackageManager.PERMISSION_GRANTED
                                if (!granted) {
                                    ActivityCompat.requestPermissions(
                                        this,
                                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                        901
                                    )
                                }
                            }
                            val id = call.argument<Int>("id") ?: 100
                            val title = call.argument<String>("title") ?: "Finance Reminder"
                            val body = call.argument<String>("body") ?: ""
                            val triggerAtMillis = (call.argument<Number>("triggerAtMillis"))?.toLong()
                                ?: System.currentTimeMillis()

                            val alarmIntent = Intent(this, ReminderReceiver::class.java).apply {
                                putExtra("id", id)
                                putExtra("title", title)
                                putExtra("body", body)
                            }
                            val pending = PendingIntent.getBroadcast(
                                this,
                                id,
                                alarmIntent,
                                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                            )
                            val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                            alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("REMINDER_ERR", e.message, null)
                        }
                    }
                    "cancelReminder" -> {
                        try {
                            val id = call.argument<Int>("id") ?: 100
                            val alarmIntent = Intent(this, ReminderReceiver::class.java)
                            val pending = PendingIntent.getBroadcast(
                                this,
                                id,
                                alarmIntent,
                                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                            )
                            if (pending != null) {
                                val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                                alarmManager.cancel(pending)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("CANCEL_ERR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
