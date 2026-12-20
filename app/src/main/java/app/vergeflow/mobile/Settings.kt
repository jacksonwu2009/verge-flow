// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.content.Intent
import androidx.core.net.toUri
import android.net.VpnService
import android.provider.Settings as AndroidSettings
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.graphics.drawable.toBitmap
import kotlinx.coroutines.*
import java.util.Locale

internal fun aclLabel(s: Settings) = when (s.acl) {
    "include" -> tr("include_count", s.packages.size)
    "exclude" -> tr("exclude_count", s.packages.size)
    else -> tr("all_apps")
}
@Composable private fun Toggle(icon: Symbol, title: String, hint: String, checked: Boolean, set: (Boolean) -> Unit) {
    // A single switch for touch, keyboard and TalkBack. Only drags that
    // begin on the track belong to the switch; the rest of the row can page.
    val toggle = Modifier.toggleable(value = checked, role = Role.Switch, onValueChange = set)
    RowItem(icon, title, modifier = toggle, hint = hint) { SwitchTrack(checked, set) }
}

@Composable private fun SwitchTrack(checked: Boolean, set: (Boolean) -> Unit) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val dark = colors.surface.luminance() < .4f
    val off = if (dark) Color(0xff596580) else Color(0xff909bb3)
    val on = if (dark) Color(0xff6378ed) else blue
    val current by rememberUpdatedState(checked)
    val change by rememberUpdatedState(set)
    var drag by remember(rtl) { mutableStateOf<Float?>(null) }
    // One progress value drives both position and color. There is no
    // scale animation on press and no second copy of the saved setting.
    val position by animateFloatAsState(
        targetValue = drag ?: if (checked) 1f else 0f,
        animationSpec = if (drag == null) tween(190, easing = FastOutSlowInEasing) else snap(),
        label = "Switch position"
    )
    val trackHeight = 32.dp
    Canvas(Modifier.size(52.dp, 48.dp).pointerInput(rtl) {
        val travel = size.width - trackHeight.toPx()
        detectHorizontalDragGestures(
            onDragStart = { drag = position },
            onDragCancel = { drag = null },
            onDragEnd = {
                val target = (drag ?: position) >= .5f
                drag = null
                if (target != current) change(target)
            }
        ) { _, dx ->
            val delta = (if (rtl) -dx else dx) / travel
            drag = ((drag ?: position) + delta).coerceIn(0f, 1f)
        }
    }) {
        val height = trackHeight.toPx()
        val radius = height / 2
        val fraction = if (rtl) 1f - position else position
        val thumb = Offset(radius + (size.width - height) * fraction, center.y)
        drawRoundRect(lerp(off, on, position), Offset(0f, center.y - radius),
            Size(size.width, height), CornerRadius(radius))
        val thumbRadius = radius - 3.dp.toPx()
        drawCircle(Color.Black.copy(alpha = .09f), thumbRadius, thumb + Offset(0f, 1.dp.toPx()))
        drawCircle(Color.White, thumbRadius, thumb)
    }
}

@Composable internal fun SettingsScreen(app: FlowApp, s: Settings, l: Live, detail: (Detail) -> Unit) {
    val context = LocalContext.current
    var dialog by remember { mutableStateOf("") }
    val changed = { if (l.phase != Phase.Off) app.tell(tr("reconnect")) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPad)) {
        val language = Translations.current
        Heading(tr("network"))
        Panel(inset = 0) {
            RowItem(Symbol.Apps, tr("per_app"), hint = aclLabel(s), click = { detail(Detail.Apps) })
            Line()
            RowItem(Symbol.Globe, tr("dns_server"), hint = if (s.dns.isEmpty()) tr("profile_default") else tr("custom"), click = { dialog = "dns" })
            Line()
            Toggle(Symbol.Nodes, "IPv6", if (s.ipv6) tr("dual_stack") else tr("ipv4_only"), s.ipv6) { v ->
                app.task { app.change { it.copy(ipv6 = v) }; changed() }
            }
            Line()
            RowItem(Symbol.Test, tr("test_address"), hint = if (s.testURL == TEST_URL) tr("default_gstatic") else tr("custom"), click = { dialog = "test" })
            Line()
            Toggle(Symbol.Refresh, tr("close_old"), tr("reconnect_hint"), s.closeOnChange) { v ->
                app.task { app.change { it.copy(closeOnChange = v) } }
            }
        }
        Gap(15)
        Heading(tr("system_section"))
        Panel(inset = 0) {
            RowItem(Symbol.Globe, tr("language"),
                hint = listOfNotNull(tr("system_language").takeIf { language.choice.isBlank() },
                    language.names[language.tag]).joinToString(" · "), click = { detail(Detail.Language) })
            Line()
            Toggle(Symbol.Power, tr("boot"), tr("boot_hint"), s.boot) { v ->
                if (v && (s.profile == null || VpnService.prepare(context) != null)) app.tell(tr("grant"))
                else app.task { app.change { it.copy(boot = v) } }
            }
            Line()
            RowItem(Symbol.Shield, tr("vpn_settings"), hint = tr("vpn_settings_hint"), click = {
                runCatching { context.startActivity(Intent(AndroidSettings.ACTION_VPN_SETTINGS)) }
                    .onFailure { app.tell(tr("open_vpn")) }
            })
            Line()
            RowItem(Symbol.Moon, tr("appearance"), click = { dialog = "theme" }) {
                Label(when (s.theme) { "light" -> tr("light"); "dark" -> tr("dark"); else -> tr("system") }, size = 14)
                Space(6); Glyph(Symbol.Next, muted, 16)
            }
        }
        Gap(15)
        Heading(tr("diagnostics"))
        Panel(inset = 0) {
            RowItem(Symbol.Graph, tr("connections"), click = { detail(Detail.Connections) })
            Line()
            RowItem(Symbol.History, tr("events"), click = { detail(Detail.Events) })
            Line()
            RowItem(Symbol.Info, tr("about_title"), hint = BuildConfig.VERSION_NAME, click = { detail(Detail.About) })
        }
    }
    when (dialog) {
        "theme" -> Editor(tr("appearance"), { dialog = "" }, centered = true) {
            Segments(listOf("system" to tr("system"), "light" to tr("light"), "dark" to tr("dark")), s.theme) { v ->
                app.task { app.change { it.copy(theme = v) } }; dialog = ""
            }
        }
        "dns", "test" -> {
            val dns = dialog == "dns"
            var value by remember(dialog) { mutableStateOf(if (dns) s.dns else s.testURL) }
            var message by remember(dialog) { mutableStateOf("") }
            val scope = rememberCoroutineScope()
            Editor(if (dns) tr("dns_server") else tr("test_address"), { dialog = "" }) {
                Field(value, if (dns) tr("dns_address") else tr("test_url"), hint = if (dns) tr("leave_empty") else TEST_URL,
                    type = KeyboardType.Uri) { value = it.trim() }
                Gap(8)
                Label(if (dns) tr("dns_help")
                    else tr("test_help"), lines = 5)
                if (message.isNotBlank()) { Gap(7); Label(message, color = colors.error) }
                Gap()
                Row(verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = { value = if (dns) "" else TEST_URL }) { Text(tr("reset")) }
                    Spacer(Modifier.weight(1f))
                    Primary(tr("save")) {
                        scope.launch {
                            try {
                                withContext(Dispatchers.IO) {
                                    if (dns) Core.run("dns", json("dns" to value))
                                    else if (!validURL(value)) throw FlowIssue("invalid_test")
                                    app.change { if (dns) it.copy(dns = value) else it.copy(testURL = value) }
                                }
                                if (dns) changed()
                                dialog = ""
                            } catch (e: Exception) { message = errorText(e) }
                        }
                    }
                }
            }
        }
    }
}
private data class Installed(val packageId: String, val label: String)
@Suppress("DEPRECATION")
@Composable internal fun AppsScreen(app: FlowApp, s: Settings, back: () -> Unit) {
    var packages by remember { mutableStateOf<List<Installed>?>(null) }
    var mode by remember { mutableStateOf(s.acl) }
    var selected by remember { mutableStateOf(s.packages) }
    var filter by remember { mutableStateOf("") }
    val manager = app.packageManager
    LaunchedEffect(app) {
        packages = withContext(Dispatchers.IO) {
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            manager.queryIntentActivities(intent, 0).asSequence()
                .filter { it.activityInfo.packageName != app.packageName }
                .map { Installed(it.activityInfo.packageName, it.loadLabel(manager).toString()) }
                .distinctBy { it.packageId }
                .sortedWith(compareByDescending<Installed> { it.packageId in s.packages }.thenBy { it.label.lowercase(Locale.ROOT) }).toList()
        }
        selected = selected.intersect(packages.orEmpty().map { it.packageId }.toSet())
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
        CollapsibleSearchHeader(if (mode == "all") 0.dp else 444.dp) {
            Segments(listOf("all" to tr("all_apps"), "include" to tr("only_selected"), "exclude" to tr("bypass_selected")), mode) { mode = it }
            Gap(10)
            Label(when (mode) {
                "include" -> tr("include_note")
                "exclude" -> tr("exclude_note")
                else -> tr("all_note")
            } + " " + tr("reconnect"), lines = 4, size = 13)
            Gap()
        }
        if (mode != "all") {
            SearchBox(filter, tr("search_apps")) { filter = it }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Label(tr("apps_count", selected.size), Modifier.weight(1f))
                TextButton(onClick = { selected = emptySet() }) { Text(tr("clear")) }
            }
            val list = remember(filter, packages) {
                packages?.filter { it.label.contains(filter, true) || it.packageId.contains(filter, true) }.orEmpty()
            }
            if (packages == null) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
            LazyColumn(Modifier.weight(1f).clip(shape).background(colors.surface)) {
                items(list, key = { it.packageId }) { item ->
                    val checked = selected.contains(item.packageId)
                    val image by produceState<ImageBitmap?>(null, item.packageId) {
                        value = withContext(Dispatchers.IO) {
                            runCatching { manager.getApplicationIcon(item.packageId).toBitmap(88, 88).asImageBitmap() }.getOrNull()
                        }
                    }
                    Row(Modifier.fillMaxWidth().clickable { selected = if (checked) selected - item.packageId else selected + item.packageId }
                        .padding(start = 14.dp, end = 15.dp, top = 11.dp, bottom = 11.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (image != null) Image(image!!, null, Modifier.size(37.dp)) else BoxIcon(Symbol.Apps, size = 37)
                        Space()
                        Column(Modifier.weight(1f)) {
                            Title(item.label, size = 15)
                            Label(item.packageId, size = 11, lines = 1)
                        }
                        Space(6)
                        Checkbox(checked, onCheckedChange = null)
                    }
                }
                if (list.isEmpty() && packages != null) item { Label(tr("no_apps"), Modifier.padding(16.dp)) }
            }
            Gap(6); Label(tr("available_apps"))
        } else {
            Panel { RowItem(Symbol.Shield, tr("all_apps"), hint = tr("app_rules")) }
            Spacer(Modifier.weight(1f))
        }
        Gap(8)
        Primary(tr("save_settings"), Modifier.fillMaxWidth(), enabled = (mode == "all" || packages != null) &&
            (mode != "include" || selected.isNotEmpty())) {
            app.task {
                app.change { it.copy(packages = selected, acl = mode) }
                withContext(Dispatchers.Main) { back() }
                if (app.live.value.phase == Phase.On) app.tell(tr("reconnect"))
            }
        }
        Gap(8)
    }
}
@Composable internal fun AboutScreen() {
    val context = LocalContext.current
    fun browse(url: String) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, url.toUri())) } }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPad)) {
        Panel {
            Gap(9)
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Logo(70); Gap(12); Title("Verge Flow", size = 22); Gap(4)
                Label("Android · ${BuildConfig.VERSION_NAME}")
            }
            Gap(18)
            Label(tr("intro"), size = 14, lines = 6)
        }
        Gap()
        Panel {
            Title(tr("privacy")); Gap(8)
            Label(tr("privacy_android"), size = 13, lines = 8)
            Gap(8)
            Label(tr("privacy_network"), size = 13, lines = 8)
            Gap(8)
            Label(tr("remove_data"), size = 13, lines = 4)
        }
        Gap()
        Panel(inset = 0) {
            RowItem(Symbol.File, "GNU GPL v3", hint = tr("source_code"), click = { browse("https://www.gnu.org/licenses/gpl-3.0.html") })
            Line()
            RowItem(Symbol.Link, "Clash Verge Rev", hint = tr("parser"), click = { browse("https://github.com/clash-verge-rev/clash-verge-rev") })
            Line()
            RowItem(Symbol.Link, "Mihomo", hint = tr("core"), click = { browse("https://github.com/MetaCubeX/mihomo") })
        }
    }
}
