// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.text.SimpleDateFormat
import java.util.Date

internal const val LIMIT = 8 * 1024 * 1024
internal const val TEST_URL = "https://www.gstatic.com/generate_204"
// Do not capture the interface language at the time of an event. The
// same history and live session can outlast several locale changes.
internal data class Notice(val key: String, val number: Int? = null,
    val argumentKey: String? = null, val cached: Boolean = false) {
    val text: String get() {
        val catalog = Translations.current
        val body = when {
            argumentKey != null -> catalog.text(key, catalog.text(argumentKey))
            number != null -> catalog.text(key, number)
            else -> catalog.text(key)
        }
        return if (cached) body + " " + catalog.text("cache_reply") else body
    }
}
internal class FlowIssue(val notice: Notice) : Exception() {
    constructor(key: String) : this(Notice(key))
    override val message get() = notice.text
}
internal fun json(vararg values: Pair<String, Any?>) = JSONObject().also { out -> values.forEach { out.put(it.first, it.second) } }
internal inline fun <T> JSONArray?.items(block: (JSONObject) -> T): List<T> =
    if (this == null) emptyList() else List(length()) { block(getJSONObject(it)) }
internal fun JSONArray?.strings() = if (this == null) emptyList() else List(length()) { getString(it) }
internal fun JSONObject?.strings() = this?.keys()?.asSequence()?.associateWith { getString(it) }.orEmpty()
internal fun now() = System.currentTimeMillis() / 1000
internal fun dateText(sec: Long, full: Boolean = false): String {
    if (sec <= 0 || sec > 253402300799L) return tr("unset")
    val locale = Translations.current.locale
    val format = android.text.format.DateFormat.getBestDateTimePattern(locale, if (full) "yMd" else "MdHm")
    return SimpleDateFormat(format, locale).format(Date(sec * 1000))
}
internal fun duration(sec: Long): String =
    String.format(Locale.ROOT, "%02d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60)
internal fun bytes(amount: Long): String {
    var n = amount.coerceAtLeast(0).toDouble()
    val units = listOf("B", "KB", "MB", "GB", "TB", "PB", "EB")
    var i = 0
    while (n >= 1024 && i < units.lastIndex) { n /= 1024; i++ }
    return (if (i == 0 || n >= 100) String.format(Locale.ROOT, "%.0f", n) else String.format(Locale.ROOT, "%.1f", n)) + " " + units[i]
}

internal data class Profile(
    val id: String, val revision: String, val name: String, val url: String,
    val updated: Long, val interval: Long, val upload: Long, val download: Long,
    val total: Long, val expire: Long, val nodes: Int, val rules: Int, val providers: Int,
    val selected: Map<String, String> = emptyMap(), val extra: String = "", val refreshError: Notice? = null
) {
    val failed get() = refreshError != null
    val label get() = if (remote) name else Translations.current.localProfileLabel(name, nodes == 0 && providers == 0 && rules == 1)
    val usage get() = if (Long.MAX_VALUE - upload < download) Long.MAX_VALUE else upload + download
    val remote get() = url.isNotBlank()
    val expired get() = expire in 1..now()
    fun due(now: Long) = remote && interval > 0 && now - updated >= interval * 60
    fun toJson() = json(
        "id" to id, "revision" to revision, "name" to name, "url" to url, "updated" to updated,
        "interval" to interval, "upload" to upload, "download" to download, "total" to total, "expire" to expire,
        "nodes" to nodes, "rules" to rules, "providers" to providers, "selected" to JSONObject(selected),
        "extra" to extra, "failed" to failed,
        // Store only the local message key and safe response metadata.
        "failureKey" to refreshError?.key, "failureStatus" to refreshError?.number,
        "failureCached" to refreshError?.cached
    )
    companion object {
        fun from(j: JSONObject) = Profile(j.getString("id"), j.getString("revision"), j.getString("name"), j.optString("url"),
            j.optLong("updated"), j.optLong("interval"), j.optLong("upload"), j.optLong("download"),
            j.optLong("total"), j.optLong("expire"), j.optInt("nodes"), j.optInt("rules"), j.optInt("providers"),
            j.optJSONObject("selected").strings(), j.optString("extra"),
            if (j.optBoolean("failed")) Notice(
                j.optString("failureKey").ifBlank { "kept_profile" },
                j.optInt("failureStatus").takeIf { it in 100..599 },
                cached = j.optBoolean("failureCached")
            ) else null)
    }
}
internal data class Settings(
    val profiles: List<Profile> = emptyList(), val active: String = "", val mode: String = "rule",
    val theme: String = "system", val ipv6: Boolean = false, val dns: String = "",
    val boot: Boolean = false, val acl: String = "all", val packages: Set<String> = emptySet(),
    val testURL: String = TEST_URL, val closeOnChange: Boolean = false
) {
    val profile: Profile? get() = profiles.find { it.id == active }
    fun update(p: Profile) = copy(profiles = profiles.map { if (it.id == p.id) p else it })
    private fun matchingSource(p: Profile) = profiles.firstOrNull {
        it.id == p.id && it.revision == p.revision && it.url == p.url && it.extra == p.extra
    }
    fun refreshTarget(p: Profile, auto: Boolean, time: Long): Profile? {
        if (auto) return matchingSource(p)?.takeIf { it.due(time) }
        return profiles.firstOrNull { it.id == p.id && it.remote && it.url == p.url }
            ?: throw FlowIssue("changed")
    }
    fun refreshFailed(p: Profile, error: Notice): Settings {
        val current = matchingSource(p) ?: return this
        return update(current.copy(refreshError = error))
    }
    fun replaceSource(old: Profile, fresh: Profile, auto: Boolean, interval: Long?): Settings {
        val current = matchingSource(old) ?: throw FlowIssue("changed")
        return update(fresh.copy(id = current.id, name = if (auto) current.name else fresh.name,
            selected = current.selected, interval = interval ?: current.interval, refreshError = null))
    }
    fun toJson() = json("profiles" to JSONArray(profiles.map { it.toJson() }), "active" to active,
        "mode" to mode, "theme" to theme, "ipv6" to ipv6, "dns" to dns, "boot" to boot, "acl" to acl,
        "packages" to JSONArray(packages.sorted()), "testURL" to testURL, "closeOnChange" to closeOnChange)
    companion object {
        fun from(j: JSONObject) = Settings(j.optJSONArray("profiles").items(Profile::from), j.optString("active"),
            j.optString("mode", "rule"), j.optString("theme", "system"), j.optBoolean("ipv6"), j.optString("dns"),
            j.optBoolean("boot"), j.optString("acl", "all"), j.optJSONArray("packages").strings().toSet(),
            j.optString("testURL", TEST_URL), j.optBoolean("closeOnChange"))
    }
}
internal data class Node(val name: String, val type: String, val delay: Int, val generated: Boolean = false) {
    val label get() = if (generated) tr("generated_group") else Translations.current.policyLabel(name)
}
internal data class Group(val name: String, val type: String, val now: String, val manual: Boolean, val nodes: List<Node>, val generated: Boolean = false) {
    val label get() = when {
        generated -> tr("generated_group")
        name == "GLOBAL" -> tr("global_proxy")
        else -> Translations.current.policyLabel(name)
    }
    val activeLabel get() = nodes.firstOrNull { it.name == now }?.label ?: Translations.current.policyLabel(now)
}
internal fun JSONObject.groups() = optJSONArray("groups").items { j ->
    Group(j.getString("name"), j.getString("type"), j.optString("now"), j.optBoolean("manual"),
        j.optJSONArray("items").items { Node(it.getString("name"), it.getString("type"), it.optInt("delay"), it.optBoolean("generated")) },
        j.optBoolean("generated"))
}
internal data class Connection(val id: String, val address: String, val network: String, val app: String,
    val rule: String, val chain: String, val up: Long, val down: Long, val started: Long)
internal fun JSONObject.connections() = optJSONArray("connections").items { j ->
    Connection(j.getString("id"), j.optString("host"), j.optString("network"), j.optString("app"),
        j.optString("rule"), j.optString("chain"), j.optLong("upload"), j.optLong("download"), j.optLong("started"))
}
internal enum class Phase { Off, Starting, On, Stopping }
internal data class Sample(val up: Long, val down: Long)
internal data class Live(
    val phase: Phase = Phase.Off, val name: String = "", val revision: String = "",
    val session: Long = 0, val up: Long = 0, val down: Long = 0,
    val upload: Long = 0, val download: Long = 0, val count: Int = 0,
    val history: List<Sample> = emptyList(), val error: Notice? = null, val protected: Long = 0
) {
    fun measure(j: JSONObject): Live {
        val u = j.optLong("up")
        val d = j.optLong("down")
        return copy(session = j.optLong("seconds"), up = u, down = d, upload = j.optLong("upload"),
            download = j.optLong("download"), count = j.optInt("count"), protected = j.optLong("protected"),
            history = (history + Sample(u, d)).takeLast(48))
    }
}
internal data class ImportDraft(val name: String = "", val url: String = "", val text: String = "",
    val pending: ImportInput = ImportInput(), val key: Any = Any())
internal data class Event(val at: Long, val notice: Notice) {
    val message get() = notice.text
}
internal val modes get() = listOf("rule" to tr("rule"), "global" to tr("global"), "direct" to tr("direct"))
internal fun modeName(key: String) = modes.find { it.first == key }?.second ?: tr("rule")
internal fun typeName(key: String) = when (key.lowercase()) {
    "selector", "select" -> tr("manual")
    "urltest" -> tr("auto_test")
    "fallback" -> tr("fallback")
    "loadbalance" -> tr("balance")
    "direct" -> tr("direct")
    "reject" -> tr("reject")
    else -> key
}
