package com.noop.ai

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.noop.core.CoreCoach
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException

/**
 * Sign in with ChatGPT on Android: a loopback listener on `127.0.0.1` for the length of one attempt, and the system
 * browser, which OpenAI requires instead of a web view. Transport only: the shared core builds the authorize URL,
 * checks the callback, exchanges the code and stores the sign-in (`ChatGPTLoginFlow`), and hands back the page to
 * answer the browser with. That page redirects to `noop://chatgpt-signed-in` ([com.noop.ui.ChatGPTReturnActivity]),
 * which brings NOOP back to the front.
 */
object ChatGPTLogin {
    /** The port OpenAI's examples use, tried first; any free port works after that, since only the port may vary. */
    private const val PREFERRED_PORT = 1455
    /** How long the listener waits for the wearer to finish in the browser. */
    private const val WAIT_MS = 5 * 60 * 1000

    sealed class Result {
        data class SignedIn(val account: String) : Result()
        object Cancelled : Result()
        data class Failed(val message: String) : Result()
    }

    @Volatile private var server: ServerSocket? = null

    /** Runs one sign-in to its end. Blocks an IO thread while the wearer is in the browser; [cancel] ends it early. */
    suspend fun signIn(context: Context): Result = withContext(Dispatchers.IO) {
        val socket = open() ?: return@withContext Result.Failed("")
        server = socket
        try {
            val url = CoreCoach.chatGptBegin(socket.localPort) ?: return@withContext Result.Failed("")
            withContext(Dispatchers.Main) {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            serve(socket)
        } finally {
            runCatching { socket.close() }
            server = null
        }
    }

    /** Ends a sign-in the wearer abandoned. */
    fun cancel() {
        runCatching { server?.close() }
        CoreCoach.chatGptCancel()
    }

    /** Loopback only, never reachable from the network. */
    private fun open(): ServerSocket? {
        val loopback = InetAddress.getByName("127.0.0.1")
        return runCatching { ServerSocket(PREFERRED_PORT, 4, loopback) }.getOrNull()
            ?: runCatching { ServerSocket(0, 4, loopback) }.getOrNull()
    }

    /** Answers requests until the callback arrives. Anything else the browser asks for (a favicon) gets 404. */
    private fun serve(socket: ServerSocket): Result {
        socket.soTimeout = WAIT_MS
        while (true) {
            val client = try {
                socket.accept()
            } catch (_: SocketTimeoutException) {
                CoreCoach.chatGptCancel()
                return Result.Cancelled
            } catch (_: Exception) {
                // Closed by [cancel].
                return Result.Cancelled
            }
            client.use { c ->
                // Short: a browser opens spare connections to the listener that never send a request, and this loop
                // serves one at a time, so an idle one must not hold up the callback behind it.
                c.soTimeout = 2_000
                val line = runCatching { BufferedReader(InputStreamReader(c.getInputStream())).readLine() }.getOrNull()
                val target = requestTarget(line)
                if (target == null || !CoreCoach.chatGptIsCallback(target)) {
                    respond(c, "404 Not Found", "")
                    return@use
                }
                val finish = CoreCoach.chatGptFinish(target)
                respond(c, "200 OK", finish.page)
                return when (finish.outcome) {
                    "signedIn" -> Result.SignedIn(finish.message)
                    "cancelled" -> Result.Cancelled
                    else -> Result.Failed(finish.message)
                }
            }
        }
    }

    /** The target of a request line, `GET /auth/callback?… HTTP/1.1`. */
    internal fun requestTarget(line: String?): String? {
        val parts = line?.trim()?.split(" ") ?: return null
        if (parts.size < 2 || parts[0] != "GET") return null
        return parts[1]
    }

    private fun respond(client: Socket, status: String, body: String) {
        val bytes = body.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $status\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ${bytes.size}\r\n" +
            "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        runCatching {
            client.getOutputStream().apply { write(head.toByteArray(Charsets.US_ASCII)); write(bytes); flush() }
        }
    }
}
