// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select

/** A switch belongs to one running VpnService. It cannot re-open a stopped service. */
internal class VpnSession {
    private val stopped = CompletableDeferred<Unit>()
    private val requests = Channel<Change>(1, onUndeliveredElement = { it.done.complete(Unit) })
    val ending get() = stopped.isCompleted

    class Change(val target: Snapshot) {
        val done = CompletableDeferred<Unit>()
    }

    fun stop() {
        stopped.complete(Unit)
        requests.cancel()
    }

    suspend fun switchTo(target: Snapshot) {
        if (ending) return
        val request = Change(target)
        if (!requests.trySend(request).isSuccess) {
            if (!ending) throw FlowIssue("wait")
            return
        }
        request.done.await()
    }

    // Wake immediately on a switch or stop. The timeout is only for the stats tick.
    @OptIn(ExperimentalCoroutinesApi::class)
    suspend fun next(): Change? = select {
        stopped.onAwait { null }
        requests.onReceiveCatching { it.getOrNull() }
        onTimeout(1000) { null }
    }

    /** The service loop alone owns the native core, including failure recovery. */
    suspend fun handle(request: Change, replace: suspend () -> Unit, recover: suspend () -> Unit) {
        try {
            if (!ending) replace()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!ending) {
                try { recover() }
                finally { request.done.completeExceptionally(e) }
            }
        } finally {
            request.done.complete(Unit)
        }
    }
}
