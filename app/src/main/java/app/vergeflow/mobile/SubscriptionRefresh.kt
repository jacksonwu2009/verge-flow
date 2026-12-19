// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

// A null profile ID identifies the toolbar action. Resolve the latest revision
// after acquiring the UI task lock, not from a captured card or pager state.
internal data class SubscriptionRefresh(val profileId: String?) {
    fun targets(settings: Settings): List<Profile> = settings.profiles
        .filter { it.remote && (profileId == null || it.id == profileId) }
        .ifEmpty { throw FlowIssue("changed") }
}

internal suspend fun refreshBatch(profiles: List<Profile>, record: (Notice) -> Unit,
    refresh: suspend (Profile) -> Unit): String {
    var updated = 0
    var firstFailure: Notice? = null
    for (profile in profiles) {
        currentCoroutineContext().ensureActive()
        try {
            refresh(profile)
            updated++
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val reason = errorNotice(e)
            if (firstFailure == null) firstFailure = reason
            record(reason)
        }
    }
    if (updated == 0 && firstFailure != null) return tr("kept_profile") + " " + firstFailure.text
    val summary = tr("updated_count", updated, profiles.size)
    return if (firstFailure == null) summary
        else summary + " · " + tr("update_failed") + " × " + (profiles.size - updated)
}
