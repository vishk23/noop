package com.noop.notif

import android.content.Context
import android.content.Intent
import com.noop.ui.appLaunchIntent

/**
 * Fork (DX23876), training plan phase 3 (Q71): a training notification's tap carries its ledger id, so the core's
 * send ledger knows it was opened and "stay on it" never follows up an opened one (`CoreRhythm.opened`).
 */
object TrainingNotificationOpen {
    private const val EXTRA_ID = "noop.trainingNotificationId"

    /** The app launch intent with [id] attached. */
    fun intent(context: Context, id: String): Intent = appLaunchIntent(context).putExtra(EXTRA_ID, id)

    /** Notes the opened notification, if the intent came from one. Off the main thread. */
    fun accept(context: Context, intent: Intent?) {
        val id = intent?.getStringExtra(EXTRA_ID) ?: return
        intent.removeExtra(EXTRA_ID)
        val app = context.applicationContext
        Thread { runCatching { com.noop.core.CoreRhythm.opened(app, id) } }.start()
    }
}
