// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.app.Application
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.net.VpnService
import android.os.Build
import androidx.core.content.ContextCompat
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.OkHttpClient
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.TimeUnit

internal fun validURL(value: String): Boolean {
    val u = value.toHttpUrlOrNull() ?: return false
    return value.length <= 16384 && u.username.isEmpty() && u.password.isEmpty()
}
internal fun errorNotice(e: Throwable): Notice = when (e) {
    is FlowIssue -> e.notice
    is java.net.UnknownHostException -> Notice("resolve_failure")
    is java.net.SocketTimeoutException -> Notice("timed_out")
    is javax.net.ssl.SSLException -> Notice("tls_failure")
    is java.io.FileNotFoundException -> Notice("read_file_failed")
    is java.io.IOException -> Notice("read_failure")
    is java.security.GeneralSecurityException -> Notice("decrypt_failed")
    else -> Notice("failed")
}
internal fun errorText(e: Throwable): String = errorNotice(e).text
internal data class Snapshot(val config: Settings, val profile: Profile, val body: ByteArray)
private data class Source(val body: ByteArray, val disposition: String = "", val usage: String = "", val interval: String = "")
class FlowApp : Application() {
    internal val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    internal val config = MutableStateFlow(Settings())
    internal val live = MutableStateFlow(Live())
    internal val groups = MutableStateFlow<List<Group>>(emptyList())
    internal val events = MutableStateFlow<List<Event>>(emptyList())
    internal val delays = MutableStateFlow<Map<String, Int>>(emptyMap())
    internal val testing = MutableStateFlow("")
    internal val busy = MutableStateFlow("")
    internal val messages = MutableSharedFlow<String>(extraBufferCapacity = 12)
    internal val problem = MutableStateFlow<Notice?>(null)
    internal val ready = MutableStateFlow(false)
    internal val broken = MutableStateFlow(false)
    internal val dialog = MutableStateFlow<ImportDraft?>(null)
    // An import may complete while the activity is being recreated. Keep
    // the navigation request pending and let the pager own the selected tab.
    internal val openProfiles = Channel<Unit>(Channel.CONFLATED)
    internal val transition = Mutex()
    internal val switchingTo = MutableStateFlow("")
    internal val refreshing = MutableStateFlow<SubscriptionRefresh?>(null)
    @Volatile internal var session: VpnSession? = null
    private val refreshLock = Mutex()
    private val stateLock = Mutex()
    private val uiLock = Mutex()
    private val vault by lazy { Vault(this) }
    private val corePath by lazy {
        val home = File(noBackupFilesDir, "mihomo").apply { mkdirs() }
        for ((name, size) in listOf("geoip.metadb" to 8518834L, "GeoSite.dat" to 4375397L)) {
            val dest = File(home, name)
            if (dest.length() == size) continue
            val data = assets.open("$name.lzma").use { it.readBytes() }
            Core.run("bundledRules", json("home" to home.absolutePath, "id" to name), data)
            if (dest.length() != size) throw FlowIssue("rules_missing")
        }
        home.absolutePath
    }
    private val client by lazy {
        OkHttpClient.Builder()
            .callTimeout(35, TimeUnit.SECONDS).connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS).followSslRedirects(false).build()
    }
    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        Translations.sync(this)
    }
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= 33) {
            // Recheck the committed per-app choice when Android signals it.
            // The first configuration callback during startup can miss it.
            // The receiver lives with this process and sync skips unchanged catalogs.
            registerReceiver(object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    Translations.sync(this@FlowApp)
                }
            }, IntentFilter(Intent.ACTION_LOCALE_CHANGED), Context.RECEIVER_NOT_EXPORTED)
        }
        Translations.sync(this, migrate = true)
        scope.launch {
            try {
                config.value = vault.load()
                schedule()
            } catch (_: Exception) {
                broken.value = true
                live.value = Live(error = Notice("locked"))
            }
            ready.value = true
            preview()
        }
    }

    internal fun request(s: Settings = config.value, p: Profile? = s.profile) =
        json("home" to corePath, "mode" to s.mode, "ipv6" to s.ipv6, "dns" to s.dns, "testURL" to s.testURL,
            "selected" to JSONObject(p?.selected.orEmpty()), "extra" to p?.extra.orEmpty())

    internal fun record(message: Notice) { events.update { (listOf(Event(now(), message)) + it).take(100) } }
    internal fun tell(message: String) { messages.tryEmit(message) }
    internal fun fail(e: Throwable) {
        val message = errorNotice(e)
        problem.value = message
        record(message)
        if (dialog.value == null) tell(message.text)
    }
    internal fun task(labelKey: String = "", switchId: String = "", block: suspend () -> Unit) {
        if (!uiLock.tryLock()) {
            if (switchId.isEmpty() || switchingTo.value.isEmpty()) tell(tr("wait"))
            return
        }
        switchingTo.value = switchId
        scope.launch {
            try {
                problem.value = null; busy.value = labelKey
                ready.first { it }
                block()
            } catch (e: CancellationException) { throw e }
              catch (e: Throwable) { fail(e) }
            finally { busy.value = ""; switchingTo.value = ""; uiLock.unlock() }
        }
    }
    internal suspend fun change(edit: (Settings) -> Settings) = stateLock.withLock {
        if (broken.value) throw FlowIssue("no_writes")
        val new = edit(config.value)
        if (config.value != new) {
            vault.save(new)
            config.value = new
        }
    }
    // Keep only an availability bit between visits. Existing local profiles
    // gain the action without decrypting, rewriting or migrating the index.
    private val shareable = android.util.LruCache<String, Boolean>(64)
    internal fun canShare(p: Profile): Boolean? = shareable.get(p.revision)
    private suspend fun localNodeRequest(p: Profile, name: String) = withContext(Dispatchers.IO) {
        val bytes = stateLock.withLock {
            if (p.remote || config.value.profiles.none { it.id == p.id && it.revision == p.revision && !it.remote })
                throw FlowIssue("changed")
            vault.read(p)
        }
        try { Core.run("nodeShare", json("node" to name), bytes) }
        finally { bytes.fill(0) }
    }
    internal suspend fun nodeOptions(p: Profile): List<String> {
        val options = localNodeRequest(p, "").optJSONArray("shareNodes").strings()
        shareable.put(p.revision, options.isNotEmpty())
        return options
    }
    internal suspend fun nodeLink(p: Profile, name: String) =
        localNodeRequest(p, name).optString("url").takeIf { it.startsWith("vless://") } ?: throw FlowIssue("bad_node")

    internal suspend fun snapshot(): Snapshot = stateLock.withLock {
        val s = config.value
        val p = s.profile ?: throw FlowIssue("need_profile")
        Snapshot(s, p, vault.read(p))
    }
    internal suspend fun preview() {
        if (live.value.phase != Phase.Off) return
        val p = config.value.profile
        if (p == null) { groups.value = emptyList(); return }
        try {
            val s = snapshot()
            val data = Core.run("preview", request(s.config), s.body)
            if (config.value.profile == p && live.value.phase == Phase.Off) groups.value = data.groups()
        } catch (e: Exception) { if (live.value.phase == Phase.Off) { groups.value = emptyList(); record(errorNotice(e)) } }
    }
    internal fun loadLink(uri: Uri) = task {
        val result = Core.run("link", json("url" to uri.toString()))
        val url = result.getString("url")
        if (!validURL(url)) throw FlowIssue("invalid_url")
        dialog.value = ImportDraft(result.optString("name").take(60), url)
    }
    internal fun importFile(uri: Uri) = task("reading") {
        val data = contentResolver.openInputStream(uri)?.use { it.limited() } ?: throw FlowIssue("read_file_failed")
        var title = ""
        runCatching { contentResolver.query(uri, arrayOf("_display_name"), null, null, null)?.use {
            if (it.moveToFirst()) title = it.getString(0).substringBeforeLast('.').take(60)
        } }
        importConfig(title, "", data)
        dialog.value = null
        openProfiles.trySend(Unit)
    }
    internal fun add(name: String, rawURL: String, text: String) = task(if (rawURL.isBlank()) "checking" else "downloading") {
        val url = rawURL.trim()
        if (url.startsWith("clash://") || url.startsWith("clash-verge://")) {
            val link = Core.run("link", json("url" to url))
            dialog.value = ImportDraft(name.ifBlank { link.optString("name") }, link.getString("url"))
            return@task
        }
        importConfig(name, url, if (url.isBlank()) text.trim().toByteArray() else null)
        dialog.value = null
        openProfiles.trySend(Unit)
    }
    private fun fetch(url: String): Source {
        if (!isWebLink(url)) throw FlowIssue("enter_url")
        val req = Request.Builder().url(url)
            .header("User-Agent", "clash.meta/v1.19.35 VergeFlow/1.0 Android")
            .header("Cache-Control","no-cache")
            .header("Accept", "application/yaml, text/yaml, text/plain, */*").build()
        client.newCall(req).execute().use { res ->
            if (!res.isSuccessful) {
                val preview = if (res.code==401 || res.code==403) runCatching {
                    res.peekBody(16384L).string()
                }.getOrDefault("") else ""
                val cached = res.header("CF-Cache-Status").equals("HIT",true) || (res.header("Age")?.toLongOrNull() ?: 0L) > 0L
                throw FlowIssue(subscriptionNotice(res.code,preview,cached))
            }
            val input = res.body ?: throw FlowIssue("empty_profile")
            if (input.contentLength() > LIMIT) throw FlowIssue("too_large")
            val bytes = input.byteStream().use { it.limited() }
            val prefix = String(bytes,0,minOf(bytes.size,384),Charsets.UTF_8).trimStart()
            if (prefix.startsWith("<!doctype html", true) || prefix.startsWith("<html",true))
                throw FlowIssue("web_page")
            val usage = res.headers.names().firstOrNull { it.endsWith("subscription-userinfo", true) }
            return Source(bytes, res.header("content-disposition").orEmpty(),
                usage?.let { res.header(it) }.orEmpty(), res.header("profile-update-interval").orEmpty())
        }
    }
    private suspend fun importConfig(name: String, url: String, data: ByteArray?, old: Profile? = null,
        modified: Profile? = null) = refreshLock.withLock {
        tell(storeProfile(name, url, data, old, modified = modified).text)
    }

    // Called under refreshLock. Announce success only after the new index is durable.
    private suspend fun storeProfile(name: String, url: String, data: ByteArray?, old: Profile?,
        auto: Boolean = false, modified: Profile? = null): Notice {
        val src = if (data == null) fetch(url) else Source(data)
        currentCoroutineContext().ensureActive()
        val r = request(config.value, modified ?: old).put("url", url).put("disposition", src.disposition)
            .put("usage", src.usage).put("interval", src.interval)
        val info = Core.run("inspect", r, src.body)
        val interval = if (url.isEmpty()) 0L else old?.interval
            ?: info.optLong("interval").let { if (it > 0) it.coerceIn(60, 43200) else 1440L }
        val label = name.trim().ifBlank {
            info.optString("name").substringAfterLast('/').substringBeforeLast('.').ifBlank {
                url.toHttpUrlOrNull()?.host ?: tr("local_name", config.value.profiles.size + 1)
            }
        }.take(60)
        val id = old?.id ?: UUID.randomUUID().toString()
        val rev = vault.write(src.body)
        val p = Profile(id, rev, label, url, now(), interval, info.optLong("upload"), info.optLong("download"),
            info.optLong("total"), info.optLong("expire"), info.optInt("nodes"), info.optInt("ruleCount"),
            info.optInt("providers"), old?.selected.orEmpty(), modified?.extra ?: old?.extra.orEmpty())
        try {
            change { s ->
                if (old == null) s.copy(profiles = listOf(p) + s.profiles, active = s.active.ifEmpty { p.id })
                else s.replaceSource(old, p, auto, modified?.interval)
            }
        } catch (e: Throwable) { vault.delete(rev); throw e }
        if (old != null) vault.delete(old.revision)
        schedule()
        val active = config.value.active == p.id
        if (active && live.value.phase == Phase.Off) {
            groups.value = info.groups()
            delays.value = emptyMap()
            live.value = Live()
        }
        val message = when {
            old == null -> Notice("added")
            active && live.value.phase != Phase.Off -> Notice("new_profile_reconnect")
            else -> Notice("updated_profile")
        }
        record(message)
        return message
    }

    internal fun refreshSubscriptions(profileId: String?) {
        if (refreshing.value != null) return
        task {
            val request = SubscriptionRefresh(profileId)
            refreshing.value = request
            try {
                val targets = request.targets(config.value)
                if (targets.size == 1) {
                    refresh(targets.single(), auto = false)?.let { tell(it.text) }
                } else {
                    val summary = refreshBatch(targets, ::record) { refresh(it, auto = false) }
                    tell(summary)
                }
            } finally { refreshing.value = null }
        }
    }
    internal suspend fun refresh(p: Profile, auto: Boolean): Notice? = refreshLock.withLock {
        // Manual and scheduled requests can queue behind one another. Validate
        // the source here, so an old job cannot flag a newer successful update.
        val current = config.value.refreshTarget(p, auto, now()) ?: return@withLock null
        try {
            storeProfile(current.name, current.url, null, current, auto)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            val reason = errorNotice(e)
            change { it.refreshFailed(current, reason) }
            if (!auto) throw e
            record(reason)
            null
        }
    }

    internal fun schedule() {
        runCatching {
            val scheduler = getSystemService(JobScheduler::class.java)
            if (config.value.profiles.any { it.remote && it.interval > 0 }) {
                if (scheduler.getPendingJob(7341) == null) scheduler.schedule(JobInfo.Builder(7341, ComponentName(this, RefreshJob::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)
                    .setPeriodic(60 * 60 * 1000L).build())
            } else scheduler.cancel(7341)
        }
    }

    internal fun editProfile(p: Profile, name: String, url: String, interval: Long, extra: String,
        localContent: String?, done: () -> Unit) = task("saving") {
        if (name.isBlank()) throw FlowIssue("need_name")
        val old = config.value.profiles.find { it.id == p.id && it.revision == p.revision } ?: throw FlowIssue("changed")
        val modified = old.copy(name = name.trim().take(60), interval = if (old.remote) interval else 0, extra = extra)
        if (url != old.url || localContent != null) {
            if (old.remote && url.isBlank()) throw FlowIssue("url_required")
            importConfig(name, url, localContent?.toByteArray(), old, modified = modified)
        } else {
            val count = if (extra == old.extra) old.rules else Core.run("preview", request(config.value, modified), vault.read(old)).optInt("ruleCount")
            change { s ->
                if (s.profiles.none { it.id == p.id && it.revision == p.revision }) throw FlowIssue("changed")
                s.update(modified.copy(rules = count))
            }
        }
        schedule()
        if (p.id == config.value.active) {
            if (live.value.phase == Phase.Off) preview() else if (p.extra != extra) tell(tr("reconnect"))
        }
        withContext(Dispatchers.Main) { done() }
    }
    internal suspend fun localText(p: Profile): String = withContext(Dispatchers.IO) {
        val body = vault.read(p)
        if (body.size > 512 * 1024) throw FlowIssue("external_edit")
        String(body, Charsets.UTF_8)
    }
    internal fun selectProfile(p: Profile) {
        if (p.id == config.value.active || switchingTo.value.isNotEmpty()) return
        val phase = live.value.phase
        val running = session
        if (phase != Phase.Off && (phase != Phase.On || running == null)) {
            tell(tr("wait"))
            return
        }
        // The target card owns feedback. Never insert the global progress row.
        task(switchId = p.id) {
            refreshLock.withLock {
                val next = stateLock.withLock {
                    val s = config.value
                    if (s.active == p.id) return@task
                    val target = s.profiles.firstOrNull { it.id == p.id } ?: throw FlowIssue("changed")
                    Snapshot(s.copy(active = target.id), target, vault.read(target))
                }
                // A bad file must never tear down a healthy tunnel.
                val preview = Core.run("preview", request(next.config), next.body).groups()
                if (phase == Phase.On) {
                    if (running != null && running === session && live.value.phase == Phase.On)
                        running.switchTo(next)
                } else {
                    if (live.value.phase != Phase.Off) throw FlowIssue("wait")
                    commitProfile(next, preview)
                    live.value = Live()
                }
            }
        }
    }

    internal suspend fun commitProfile(next: Snapshot, policies: List<Group>) {
        change { s ->
            if (s.profiles.none { it == next.profile }) throw FlowIssue("changed")
            s.copy(active = next.profile.id)
        }
        groups.value = policies
        delays.value = emptyMap()
        record(Notice("switched"))
    }

    internal fun remove(p: Profile) = task {
        if (config.value.active == p.id && live.value.phase != Phase.Off) throw FlowIssue("disconnect_first")
        var deleted: Profile? = null
        change { s ->
            deleted = s.profiles.firstOrNull { it.id == p.id }
            val list = s.profiles.filterNot { it.id == p.id }
            s.copy(profiles = list, active = if (s.active == p.id) list.firstOrNull()?.id.orEmpty() else s.active,
                boot = s.boot && list.isNotEmpty())
        }
        deleted?.let { vault.delete(it.revision) }
        schedule()
        delays.value = emptyMap()
        preview()
        record(Notice("removed"))
    }
    internal fun setMode(mode: String) = task {
        val old = config.value.mode
        if (mode == old) return@task
        if (live.value.phase == Phase.On) {
            Core.run("mode", json("mode" to mode))
            if (config.value.closeOnChange) Core.run("close")
        }
        try { change { it.copy(mode = mode) } }
        catch (e: Throwable) { if (live.value.phase == Phase.On) Core.run("mode", json("mode" to old)); throw e }
        record(Notice("mode", argumentKey = mode))
    }
    internal fun choose(g: Group, node: Node) = task {
        if (!g.manual) throw FlowIssue("auto_note")
        val data = snapshot()
        val old = data.profile
        val new = old.copy(selected = old.selected + (g.name to node.name))
        val reply = if (live.value.phase == Phase.On) Core.run("select", json("group" to g.name, "node" to node.name))
            else Core.run("preview", request(data.config, new), data.body)
        if (reply.groups().none { it.name == g.name && it.now == node.name }) throw FlowIssue("cannot_select")
        change { s -> s.profile?.let { s.update(it.copy(selected = new.selected)) } ?: s }
        if (live.value.phase == Phase.On && config.value.closeOnChange) Core.run("close")
        groups.value = reply.groups()
        record(Notice("switched_proxy"))
    }
    internal fun test(group: String, node: String = "") {
        if (switchingTo.value.isNotEmpty()) return
        if (!testing.compareAndSet("", node.ifBlank { group })) return
        scope.launch {
            try {
                val s = snapshot()
                val v = Core.run("test", request(s.config).put("group", group).put("node", node),
                    if (live.value.phase == Phase.On) null else s.body)
                val d = v.getJSONObject("delays")
                if (s.profile.revision == config.value.profile?.revision) {
                    val results = d.keys().asSequence().associateWith { d.getInt(it) }
                    delays.update { it + results }
                    if (v.optBoolean("partial")) tell(tr("test_timeout"))
                    else if (node.isBlank()) tell(tr("test_result", results.size, results.values.count { it > 0 }))
                }
            } catch (e: Exception) { fail(e) }
            finally { testing.value = "" }
        }
    }
    internal suspend fun rules(): List<String> = withContext(Dispatchers.IO) {
        if (live.value.phase == Phase.On) Core.run("rules").optJSONArray("rules").strings()
        else snapshot().let { Core.run("rules", request(it.config), it.body).optJSONArray("rules").strings() }
    }
    internal fun launchVPN() {
        if (live.value.phase != Phase.Off) return
        if (switchingTo.value.isNotEmpty()) { tell(tr("wait")); return }
        if (config.value.profile == null) { dialog.value = ImportDraft(); return }
        if (VpnService.prepare(this) != null) { tell(tr("grant")); return }
        live.value = Live(Phase.Starting)
        try { ContextCompat.startForegroundService(this, Intent(this, FlowVpn::class.java).setAction(FlowVpn.START)) }
        catch (_: Exception) { live.value = Live(error = Notice("background_restricted")) }
    }
    internal fun disconnect() {
        if (live.value.phase !in listOf(Phase.On, Phase.Starting)) return
        live.update { it.copy(phase = Phase.Stopping) }
        session?.let { it.stop(); return }
        runCatching { startService(Intent(this, FlowVpn::class.java).setAction(FlowVpn.STOP)) }
            .onFailure { stopService(Intent(this, FlowVpn::class.java)) }
    }
}
