package com.noop.core

import android.content.Context
import android.util.Log
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/**
 * The nightly store compaction's wake, the twin of iOS's `StoreCompactionBackgroundScheduler`. The core decides
 * everything (`storage.compact`, the Swift `StoreCompaction`): whether the free pages are worth a VACUUM, whether
 * the volume has room, whether a strap is handing history over. This worker only asks for the time: once a day,
 * while the phone charges and is idle, with storage not low.
 *
 * When WorkManager stops it because the phone was unplugged or woken, the VACUUM is interrupted
 * (`storage.compactStop`) and rolls back; the store stays as it was and the next night tries again. When it stops
 * it only for its time limit, the VACUUM is left to finish: interrupting it there would make a store that needs
 * longer than the limit never compact, and an interrupted or killed VACUUM loses nothing either way.
 */
class StoreCompactionWorker(
    context: Context,
    params: WorkerParameters,
) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        if (!CoreShadow.openStore(applicationContext)) return Result.success()
        coroutineScope {
            val run = async(Dispatchers.IO) { SwiftCore.call("storage.compact", "{}") }
            try {
                Log.i(TAG, run.await() ?: "no answer")
            } catch (stopped: CancellationException) {
                if (stopReason != WorkInfo.STOP_REASON_TIMEOUT) {
                    SwiftCore.call("storage.compactStop", "{}")
                }
                throw stopped
            }
        }
        // Never Result.retry(): the next period is the retry, and a run with nothing to do costs three pragmas.
        return Result.success()
    }

    companion object {
        private const val TAG = "StoreCompaction"
        private const val WORK = "noop.storeCompaction"

        /** KEEP, so opening NOOP often does not restart the period (the reason `StaleBatteryWorker` gives). */
        fun ensureScheduled(context: Context) {
            val constraints = Constraints.Builder()
                .setRequiresCharging(true)
                .setRequiresDeviceIdle(true)
                .setRequiresStorageNotLow(true)
                .build()
            val request = PeriodicWorkRequestBuilder<StoreCompactionWorker>(1, TimeUnit.DAYS)
                .setConstraints(constraints)
                .build()
            runCatching {
                WorkManager.getInstance(context.applicationContext)
                    .enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
            }
        }
    }
}
