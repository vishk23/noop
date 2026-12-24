package com.noop.core

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * Records the phone's unlocks and screen-offs in the shared core's store, where the sleep detector reads the
 * wearer as awake while the phone was in use (`PhoneUse` in StrandAnalytics), as on the iPhone. Registered by the
 * connection service, which runs through the night while the strap is connected. Nothing leaves the device.
 */
object CorePhoneUse {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val receiver: BroadcastReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val unlocked = when (intent.action) {
                Intent.ACTION_USER_PRESENT -> true
                Intent.ACTION_SCREEN_OFF -> false
                else -> return
            }
            record(System.currentTimeMillis() / 1000, unlocked)
        }
    }

    /** Registers [receiver] on [context]. Both broadcasts are system ones and reach a runtime receiver only. */
    fun register(context: Context) {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    private fun record(ts: Long, unlocked: Boolean) {
        if (!SwiftCore.available) return
        scope.launch {
            runCatching {
                SwiftCore.call("phone.use", JSONObject().put("ts", ts).put("unlocked", unlocked).toString())
            }
        }
    }
}
