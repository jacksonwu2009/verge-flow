// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.app.*
import android.app.job.JobParameters
import android.app.job.JobService
import android.content.*
import android.net.ConnectivityManager
import android.net.Network
import android.net.VpnService
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.withLock
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicBoolean

class FlowVpn : VpnService() {
    companion object {
        const val START = "app.vergeflow.mobile.CONNECT"
        const val STOP = "app.vergeflow.mobile.DISCONNECT"
        private const val NOTIFICATION = 148
        private const val CHANNEL = "tunnel"
    }
    private val app get() = application as FlowApp
    private val notified by lazy { getSystemService(NotificationManager::class.java) }
    private val network by lazy { getSystemService(ConnectivityManager::class.java) }
    private val immutable = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    private val home by lazy { PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), immutable) }
    private val stopAction by lazy {
        PendingIntent.getService(this, 1, Intent(this, FlowVpn::class.java).setAction(STOP), immutable)
    }
    private val session = VpnSession()
    private var device: android.os.ParcelFileDescriptor? = null
    private val changed = AtomicBoolean()
    private var started = false
    @Volatile private var revoked = false
    private val monitor = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) { changed.set(true) }
        override fun onLost(network: Network) { changed.set(true) }
    }
    private fun notification(title: String, text: String): Notification =
        Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification).setContentTitle(title).setContentText(text)
            .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setContentIntent(home)
            .setCategory(Notification.CATEGORY_SERVICE).setVisibility(Notification.VISIBILITY_PRIVATE)
            .addAction(Notification.Action.Builder(null, tr("disconnect"), stopAction).build()).build()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            session.stop()
            if (!started) { app.live.value = Live(); stopSelf() }
            return START_NOT_STICKY
        }
        if (started) return START_NOT_STICKY
        try {
            notified.createNotificationChannel(NotificationChannel(CHANNEL, tr("notification"), NotificationManager.IMPORTANCE_LOW))
            startForeground(NOTIFICATION, notification("Verge Flow", tr("preparing")))
        } catch (_: Exception) {
            app.live.value = Live(error = Notice("vpn_start_failed"))
            stopSelf()
            return START_NOT_STICKY
        }
        started = true
        app.scope.launch { app.transition.withLock { serve() } }
        return START_NOT_STICKY
    }
    private fun checkActive() {
        if (session.ending) throw CancellationException("stopped")
        if (prepare(this) != null) throw FlowIssue("revoked")
    }
    private fun build(s: Settings): Builder {
        val v = Builder().setSession("Verge Flow").setMtu(1400).setConfigureIntent(home).setMetered(false)
            .addAddress("172.29.18.1", 30).addDnsServer("172.29.18.2").addRoute("0.0.0.0", 0)
        if (s.ipv6) {
            v.addAddress("fd51:46:4c::1", 126).addRoute("::", 0).addDnsServer("fd51:46:4c::2")
        }
        val apps = s.packages.filter { it != packageName }
        if (s.acl == "include") {
            var n = 0
            for (pkg in apps) runCatching { v.addAllowedApplication(pkg) }.onSuccess { n++ }
            if (n == 0) throw FlowIssue("no_selected_apps")
        } else {
            // Subscription fetches and the embedded core should not re-enter this VPN.
            v.addDisallowedApplication(packageName)
            if (s.acl == "exclude") for (pkg in apps) runCatching { v.addDisallowedApplication(pkg) }
        }
        return v
    }
    private fun activate(data: Snapshot): List<Group> {
        checkActive()
        app.live.value = Live(Phase.Starting, data.profile.name, data.profile.revision)
        val builder = build(data.config)
        val result = Core.run("activate", app.request(data.config), data.body)
        checkActive()
        // Native attach duplicates the fd. Keep our copy until the replacement
        // interface is established, including while the old core is stopping.
        val previous = device
        val next = builder.establish() ?: throw FlowIssue("blocked_vpn")
        device = next
        runCatching { previous?.close() }
        checkActive()
        val reply = Core.run("attach", fd = next.fd)
        if (!reply.optBoolean("running")) throw FlowIssue("bad_device")
        checkActive()
        return result.groups()
    }
    private fun connected(data: Snapshot) {
        checkActive()
        app.live.value = Live(Phase.On, data.profile.name, data.profile.revision)
        app.record(Notice("vpn_connected"))
    }
    private suspend fun replaceProfile(request: VpnSession.Change) {
        val revision = app.live.value.revision
        session.handle(request, replace = {
            checkActive()
            app.live.update { it.copy(phase = Phase.Stopping) }
            Core.run("stop")
            app.record(Notice("vpn_disconnected"))
            val policies = activate(request.target)
            app.commitProfile(request.target, policies)
            connected(request.target)
        }, recover = {
            checkActive()
            Core.run("stop")
            // Selection is persisted only after a successful attach. Never
            // implicitly connect a newer, untested revision during rollback.
            val old = app.snapshot()
            if (old.profile.revision != revision) throw FlowIssue("changed")
            app.groups.value = activate(old)
            connected(old)
        })
    }
    private suspend fun serve() {
        var error: Notice? = null
        var registered = false
        var bound = false
        try {
            app.ready.first { it }
            checkActive()
            val data = app.snapshot()
            app.session = session
            if (!Core.bindService(this)) throw FlowIssue("bind_failed")
            bound = true
            app.groups.value = activate(data)
            registered = runCatching { network.registerDefaultNetworkCallback(monitor) }.isSuccess
            connected(data)
            var locale = Translations.current.tag
            var tick = 0
            while (!session.ending) {
                if (changed.getAndSet(false)) Core.run("reset")
                val status = Core.run("status")
                if (!status.optBoolean("running")) throw FlowIssue("stopped")
                app.live.update { it.measure(status) }
                val l = app.live.value
                if (locale != Translations.current.tag) {
                    locale = Translations.current.tag
                    notified.createNotificationChannel(NotificationChannel(CHANNEL, tr("notification"), NotificationManager.IMPORTANCE_LOW))
                }
                if (tick % 3 == 0) {
                    val mode = modeName(app.config.value.mode)
                    notified.notify(NOTIFICATION, notification("Verge Flow · $mode", metric("↑ ${bytes(l.up)}/s      ↓ ${bytes(l.down)}/s      ${duration(l.session)}")))
                }
                if (tick > 0 && tick % 12 == 0) app.groups.value = Core.run("groups").groups()
                tick++
                val request = session.next() ?: continue
                replaceProfile(request)
                tick = 0
            }
        } catch (_: CancellationException) { }
          catch (e: Throwable) { error = errorNotice(e) }
        finally {
            session.stop()
            if (app.session === session) app.session = null
            app.live.update { it.copy(phase = Phase.Stopping) }
            if (registered) runCatching { network.unregisterNetworkCallback(monitor) }
            if (bound) {
                runCatching { Core.run("stop") }
                runCatching { Core.bindService(null) }
            }
            runCatching { device?.close() }
            device = null
            if (revoked) error = Notice("revoked")
            withContext(NonCancellable + Dispatchers.Main) {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            app.live.value = Live(error = error)
            app.record(error ?: Notice("vpn_disconnected"))
            app.scope.launch { app.preview() }
        }
    }
    // Called through JNI only when a PROCESS-NAME rule requires an owner.
    @Suppress("unused")
    fun ownerPackage(proto: Int, source: String, sport: Int, dest: String, dport: Int): String? = runCatching {
        val uid = network.getConnectionOwnerUid(proto, InetSocketAddress(source, sport), InetSocketAddress(dest, dport))
        if (uid < 0) null else packageManager.getPackagesForUid(uid)?.firstOrNull()
    }.getOrNull()

    override fun onRevoke() { revoked = true; session.stop() }
    override fun onDestroy() { session.stop(); super.onDestroy() }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val result = goAsync()
        val app = context.applicationContext as FlowApp
        app.scope.launch {
            try {
                app.ready.first { it }
                val s = app.config.value
                if (s.boot && s.profile != null && VpnService.prepare(app) == null) app.launchVPN()
            } finally { result.finish() }
        }
    }
}
class RefreshJob : JobService() {
    private var job: Job? = null
    override fun onStartJob(params: JobParameters): Boolean {
        val app = application as FlowApp
        job = app.scope.launch {
            app.ready.first { it }
            for (p in app.config.value.profiles.filter { it.due(now()) }) {
                ensureActive()
                app.refresh(p, true)
            }
            jobFinished(params, false)
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean { job?.cancel(); return true }
}
