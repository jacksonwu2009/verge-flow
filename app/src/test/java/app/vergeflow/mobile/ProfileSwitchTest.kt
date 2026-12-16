// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class ProfileSwitchTest {
    private val target = Profile("b", "b.flow", "B", "", 0, 0, 0, 0, 0, 0, 1, 1, 0)
    private val snapshot = Snapshot(Settings(listOf(target), target.id), target, byteArrayOf(1))

    @Test(timeout = 5000) fun callerWaitsUntilCommit() = runBlocking {
        val service = VpnSession()
        val result = async(start = CoroutineStart.UNDISPATCHED) { service.switchTo(snapshot) }
        val request = service.next()!!
        assertSame(snapshot, request.target)
        assertFalse(result.isCompleted)
        service.handle(request, { assertFalse(result.isCompleted) }, { fail("unexpected rollback") })
        result.await()
    }

    @Test(timeout = 5000) fun activationFailureRecoversBeforeReportingError() = runBlocking {
        val service = VpnSession()
        val result = async(start = CoroutineStart.UNDISPATCHED) { runCatching { service.switchTo(snapshot) } }
        val failure = FlowIssue("blocked_vpn")
        val calls = mutableListOf<String>()
        service.handle(service.next()!!, {
            calls += "replace"
            throw failure
        }, {
            assertFalse(result.isCompleted)
            calls += "recover"
        })
        assertEquals(failure.notice, (result.await().exceptionOrNull() as FlowIssue).notice)
        assertEquals(listOf("replace", "recover"), calls)
    }

    @Test(timeout = 5000) fun recoveryFailureEndsServiceAndReleasesCaller() = runBlocking {
        val service = VpnSession()
        val result = async(start = CoroutineStart.UNDISPATCHED) { runCatching { service.switchTo(snapshot) } }
        val failure = FlowIssue("bad_device")
        val rollback = IllegalStateException("recover")
        val terminal = runCatching { service.handle(service.next()!!, { throw failure }, { throw rollback }) }
        assertSame(rollback, terminal.exceptionOrNull())
        assertEquals(failure.notice, (result.await().exceptionOrNull() as FlowIssue).notice)
    }

    @Test(timeout = 5000) fun stopWinsWhileQueuedOrInFlight() = runBlocking {
        val service = VpnSession()
        val pending = async(start = CoroutineStart.UNDISPATCHED) { service.switchTo(snapshot) }
        service.stop()
        pending.await()
        assertNull(service.next())
        service.switchTo(snapshot)
        val running = VpnSession()
        val active = async(start = CoroutineStart.UNDISPATCHED) { running.switchTo(snapshot) }
        running.handle(running.next()!!, { running.stop(); error("stopped") }, { fail("reconnected") })
        active.await()
    }
}
