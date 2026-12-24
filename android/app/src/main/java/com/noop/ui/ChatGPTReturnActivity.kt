package com.noop.ui

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Where the browser lands after Sign in with ChatGPT (`noop://chatgpt-signed-in`, sent by the core's callback page).
 * Brings NOOP's existing task back to the front and closes itself; the sign-in was already handled by the loopback
 * listener ([com.noop.ai.ChatGPTLogin]), so nothing here reads the URL.
 */
class ChatGPTReturnActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            startActivity(it)
        }
        finish()
    }
}
