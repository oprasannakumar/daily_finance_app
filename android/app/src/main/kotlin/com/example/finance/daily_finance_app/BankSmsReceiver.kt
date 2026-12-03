package com.example.finance.daily_finance_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject

class BankSmsReceiver : BroadcastReceiver() {
    companion object {
        const val PREFS_NAME = "bank_sms_listener_prefs"
        const val KEY_CAPTURED_SMS = "captured_bank_sms_v1"
        private const val MAX_STORED = 25

        var onIncomingBankSms: ((Map<String, Any>) -> Unit)? = null

        private val BANK_KEYWORDS = listOf(
            "debited", "credited", "spent", "withdrawn", "deposited",
            "upi", "a/c", "acct", "account", "rs.", "rs ", "inr", "₹",
            "neft", "imps", "rtgs", "card", "txn", "utr", "ref"
        )

        fun isBankSms(body: String): Boolean {
            val lower = body.lowercase()
            var hits = 0
            for (kw in BANK_KEYWORDS) {
                if (lower.contains(kw)) hits++
                if (hits >= 2) return true
            }
            return false
        }

        fun storeSms(context: Context, sender: String, body: String, timestamp: Long) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val existingRaw = prefs.getString(KEY_CAPTURED_SMS, "[]") ?: "[]"
                val arr = try { JSONArray(existingRaw) } catch (_: Exception) { JSONArray() }
                val next = JSONArray()
                val item = JSONObject().apply {
                    put("sender", sender)
                    put("body", body)
                    put("timestamp", timestamp)
                }
                next.put(item)
                for (i in 0 until arr.length()) {
                    if (next.length() >= MAX_STORED) break
                    val prev = arr.optJSONObject(i) ?: continue
                    if (prev.optString("body") == body &&
                        kotlin.math.abs(prev.optLong("timestamp") - timestamp) < 5000L
                    ) {
                        continue
                    }
                    next.put(prev)
                }
                prefs.edit().putString(KEY_CAPTURED_SMS, next.toString()).apply()
            } catch (_: Exception) {}
        }

        fun getStoredSms(context: Context): List<Map<String, Any>> {
            val list = mutableListOf<Map<String, Any>>()
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_CAPTURED_SMS, "[]") ?: "[]"
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    list.add(
                        mapOf(
                            "sender" to obj.optString("sender", ""),
                            "body" to obj.optString("body", ""),
                            "timestamp" to obj.optLong("timestamp", 0L),
                        )
                    )
                }
            } catch (_: Exception) {}
            return list
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (messages.isEmpty()) return

        val sender = messages[0].displayOriginatingAddress ?: "Bank SMS"
        val body = messages.joinToString(separator = "") { it.messageBody ?: "" }.trim()
        val timestamp = messages[0].timestampMillis

        if (body.isNotEmpty() && isBankSms(body)) {
            storeSms(context, sender, body, timestamp)
            onIncomingBankSms?.invoke(
                mapOf(
                    "sender" to sender,
                    "body" to body,
                    "timestamp" to timestamp,
                )
            )
        }
    }
}
