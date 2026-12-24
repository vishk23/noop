package com.noop.ai

import android.content.Context
import com.noop.core.CoreCoachMemory
import java.io.File
import kotlinx.coroutines.launch
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * The coach memory's embedding model on Android (2026-12-12): the same Nomic Embed v2 file the iPhone downloads
 * (`CoachMemoryModelDownload`), loaded once from the fork's own release, in the setup or from the coach's settings, and
 * checked against the pinned SHA-256 (Tools/bootstrap-nomic.sh) before the core may use it. Kept in app storage, which
 * an update over the installed app leaves in place, and out of Android's backup. Nothing about the wearer is sent.
 */
object CoachMemoryModel {
    const val FILE_NAME = "nomic-embed-text-v2-moe.Q4_K_M.gguf"
    const val SHA256 = "b5fb2811647b8ef461519a68a3bf67014a84a66a130c8a2af9413ff9f06d3f22"
    const val SIZE_BYTES = 344_000_000L
    private const val URL = "https://github.com/DX23876/noop_forge/releases/download/coach-memory-model/$FILE_NAME"

    fun file(context: Context): File = File(File(context.filesDir, "coach-memory"), FILE_NAME)

    fun isDownloaded(context: Context): Boolean = file(context).length() > 0

    /** Hands the model to the core when its file is here. Cheap: the core loads the file only when it needs it. */
    fun installIfPresent(context: Context): Boolean =
        isDownloaded(context) && CoreCoachMemory.installModel(file(context).absolutePath)

    /** Downloads, checks and installs the model; [progress] gets 0..1. Returns null on success, else a reason. */
    fun download(context: Context, progress: (Float) -> Unit): String? {
        val target = file(context)
        target.parentFile?.mkdirs()
        val part = File(target.parentFile, "$FILE_NAME.part")
        return try {
            val request = okhttp3.Request.Builder().url(URL)
                .header("User-Agent", "NOOP-Forge/1 (offline-first health app; coach memory model)").build()
            val digest = MessageDigest.getInstance("SHA-256")
            okhttp3.OkHttpClient.Builder().readTimeout(120, TimeUnit.SECONDS).build()
                .newCall(request).execute().use { response ->
                    if (!response.isSuccessful) return "download"
                    val body = response.body ?: return "download"
                    val total = body.contentLength().takeIf { it > 0 } ?: SIZE_BYTES
                    body.byteStream().use { input ->
                        part.outputStream().use { output ->
                            val buffer = ByteArray(1 shl 16)
                            var done = 0L
                            while (true) {
                                if (cancelled) return "cancelled"
                                val n = input.read(buffer)
                                if (n < 0) break
                                output.write(buffer, 0, n)
                                digest.update(buffer, 0, n)
                                done += n
                                progress((done.toFloat() / total).coerceIn(0f, 1f))
                            }
                        }
                    }
                }
            val hex = digest.digest().joinToString("") { "%02x".format(it) }
            if (hex != SHA256) return "checksum"
            if (!part.renameTo(target)) return "storage"
            // The file is checked and stays: a core that cannot use it (built without the runtime) says so, and a
            // second download would not change that.
            if (!CoreCoachMemory.installModel(target.absolutePath)) return "install"
            null
        } catch (e: Exception) {
            "download"
        } finally {
            part.delete()
        }
    }

    /** 0..1 while a download runs (one at a time, for the whole app), else null; it outlives the page that began it. */
    val progress = kotlinx.coroutines.flow.MutableStateFlow<Float?>(null)
    /** Why the last download stopped ("download", "checksum", "storage", "install", "cancelled"), or null. */
    val failure = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)
    /** Whether the model is here, kept current by [start] and [delete] for the pages that show it. */
    val present = kotlinx.coroutines.flow.MutableStateFlow<Boolean?>(null)
    private val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.IO)

    @Volatile private var cancelled = false

    /** Starts the download in the app's own scope, unless one runs or the model is here. */
    fun start(context: Context) {
        val app = context.applicationContext
        if (progress.value != null || isDownloaded(app)) return
        failure.value = null
        cancelled = false
        progress.value = 0f
        scope.launch {
            // A process killed mid-download left its partial file behind; it is never resumed, so it goes.
            File(file(app).parentFile, "$FILE_NAME.part").delete()
            val error = download(app) { f -> progress.value = f }
            progress.value = null
            failure.value = error.takeUnless { it == "cancelled" }
            // What is on the phone decides, not whether the core took it: a refused install keeps its file.
            present.value = isDownloaded(app)
        }
    }

    /** Stops a running download between two reads; its partial file is removed. */
    fun cancel() { cancelled = true }

    /** Removes the model file and takes it from the core (the index stays and waits for a model again). */
    fun delete(context: Context) {
        CoreCoachMemory.removeModel()
        file(context).delete()
        present.value = false
    }
}
