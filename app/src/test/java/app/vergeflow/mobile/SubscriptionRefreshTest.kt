// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import java.io.IOException

class SubscriptionRefreshTest {
    private val remote = Profile("one", "first.flow", "Remote", "https://example.invalid/sub",
        100, 60, 1, 2, 10, 0, 3, 5, 0, mapOf("Group" to "B"))
    private val second = remote.copy(id = "two", revision = "second.flow", name = "Second")
    private val local = remote.copy(id = "local", revision = "local.flow", url = "")
    private val settings = Settings(listOf(remote, local, second), remote.id)
    private val error = Notice("service_unavailable", 503)

    @Before fun language() { Translations.install(testCatalog("zh-Hant")) }

    @Test fun toolbarAndCardTargetRemoteProfilesOnly() {
        val request = SubscriptionRefresh(remote.id)
        val latest = remote.copy(revision = "new.flow")
        assertEquals(listOf(remote, second), SubscriptionRefresh(null).targets(settings))
        assertEquals(listOf(latest), request.targets(settings.update(latest)))
        assertThrows(FlowIssue::class.java) { SubscriptionRefresh(local.id).targets(settings) }
        assertThrows(FlowIssue::class.java) { request.targets(Settings()) }
    }

    @Test fun successClearsOneErrorAndKeepsSelection() {
        val failed = settings.refreshFailed(remote, error).refreshFailed(second, error)
        val saved = Settings.from(JSONObject(failed.toJson().toString()))
        assertEquals(error, saved.profile?.refreshError)
        assertEquals(remote.updated, saved.profile?.updated)
        assertEquals(remote.revision, saved.profile?.revision)
        val fresh = remote.copy(updated = 300, revision = "next.flow", selected = emptyMap(), download = 5)
        val next = saved.replaceSource(remote, fresh, auto = false, interval = null)
        val reopened = Settings.from(JSONObject(next.toJson().toString()))
        assertEquals(fresh.copy(selected = remote.selected), reopened.profile)
        assertFalse(reopened.profile!!.failed)
        assertEquals(error, reopened.profiles.last().refreshError)
        assertEquals(local, reopened.profiles[1])
        assertSame(reopened, reopened.refreshFailed(remote, error))
    }

    @Test fun legacyFailureClearsOnSuccess() {
        val old = Profile.from(remote.toJson().put("failed", true))
        assertEquals(Notice("kept_profile"), old.refreshError)
        val next = settings.update(old).replaceSource(old, old.copy(revision = "next.flow"), false, null)
        assertFalse(next.profile!!.failed)
        assertFalse(next.profile!!.toJson().has("failureKey"))
    }

    @Test fun scheduledRefreshSkipsNewerRevisions() {
        val time = 5000L
        val latest = remote.copy(revision = "next.flow", updated = time)
        val changed = settings.update(latest)
        assertEquals(remote, settings.refreshTarget(remote, true, time))
        assertNull(changed.refreshTarget(remote, true, time))
        assertNull(changed.refreshTarget(latest, true, time))
        assertEquals(latest, changed.refreshTarget(remote, false, time))
        val edited = settings.update(latest.copy(url = "https://example.invalid/other"))
        assertThrows(FlowIssue::class.java) { edited.refreshTarget(remote, false, time) }
    }

    @Test fun staleResultsCannotChangeOtherSources() {
        for (state in listOf(Settings(), settings.update(remote.copy(extra = "MATCH,DIRECT")),
            settings.update(remote.copy(url = "https://example.invalid/other")))) {
            assertSame(state, state.refreshFailed(remote, error))
            assertThrows(FlowIssue::class.java) { state.replaceSource(remote, remote, true, null) }
        }
    }

    @Test fun savedErrorsAreSafeAndLocalized() {
        val reason = subscriptionNotice(403, "sample private response", true)
        val data = settings.refreshFailed(remote, reason).toJson().toString()
        assertFalse(data.contains("sample private response"))
        val saved = Settings.from(JSONObject(data)).profile!!.refreshError!!
        assertEquals(reason, saved)
        assertTrue(saved.text.contains("403"))
        val original = saved.text
        Translations.install(testCatalog("en"))
        assertNotEquals(original, saved.text)
        assertTrue(saved.text.contains("403"))
    }

    @Test fun batchReportsAllThreeOutcomes() = runBlocking {
        val all = listOf(remote, second)
        val recorded = mutableListOf<Notice>()
        val none = refreshBatch(all, { recorded.add(it) }) { throw FlowIssue(error) }
        assertEquals(listOf(error, error), recorded)
        assertTrue(none.contains("503"))
        assertFalse(none.contains(tr("updated_count", 0, 2)))
        recorded.clear()
        val some = refreshBatch(all, { recorded.add(it) }) {
            if (it.id == remote.id) throw IOException("sample private response")
        }
        assertEquals(listOf(Notice("read_failure")), recorded)
        assertTrue(some.contains(tr("updated_count", 1, 2)))
        assertTrue(some.contains(tr("update_failed")))
        val success = refreshBatch(all, { fail() }) { }
        assertEquals(tr("updated_count", 2, 2), success)
    }

    @Test fun cancellationStopsBatchWithoutAnError() {
        var calls = 0
        assertThrows(CancellationException::class.java) {
            runBlocking {
                refreshBatch(listOf(remote, second), { fail() }) {
                    calls++
                    throw CancellationException()
                }
            }
        }
        assertEquals(1, calls)
    }
}
