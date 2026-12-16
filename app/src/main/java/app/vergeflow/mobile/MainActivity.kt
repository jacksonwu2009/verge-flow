// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.*
import androidx.core.content.edit
import android.content.pm.PackageManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.collectLatest

class MainActivity : ComponentActivity() {
    private val app get() = application as FlowApp
    private val notifications = registerForActivityResult(RequestPermission()) { app.launchVPN() }
    private val permission = registerForActivityResult(StartActivityForResult()) {
        if (it.resultCode == Activity.RESULT_OK && VpnService.prepare(this) == null) connect()
        else {
            app.live.value = Live(error = Notice("grant"))
            app.record(Notice("permission_cancelled"))
        }
    }
    private fun connect() {
        if (app.config.value.profile == null) { app.dialog.value = ImportDraft(); return }
        try {
            val intent = VpnService.prepare(this)
            if (intent != null) { permission.launch(intent); return }
            val prefs = getSharedPreferences("permissions", MODE_PRIVATE)
            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                !prefs.getBoolean("asked", false)) {
                prefs.edit { putBoolean("asked", true) }
                notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
            } else app.launchVPN()
        } catch (_: Exception) { app.live.value = Live(error = Notice("blocked_vpn")) }
    }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A locale change in Android Settings may recreate this Activity
        // before the process receives the matching configuration callback.
        Translations.sync(this)
        enableEdgeToEdge()
        // The app already paints an opaque surface below the bottom inset.
        // Do not add a second system scrim on three-button navigation.
        window.isNavigationBarContrastEnforced = false
        setContent {
            val direction = if (Translations.current.rtl) LayoutDirection.Rtl else LayoutDirection.Ltr
            CompositionLocalProvider(androidx.compose.ui.platform.LocalLayoutDirection provides direction) {
                FlowMain(app, ::connect)
            }
        }
        if (savedInstanceState == null) handle(intent)
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }
    private fun handle(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND) {
            app.problem.value = null
            app.dialog.value = runCatching { sharedInput(intent) }.getOrElse {
                ImportDraft(pending = ImportInput(notice = tr("no_paste")))
            }
            return
        }
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        when (uri.scheme) {
            "clash", "clash-verge" -> if (uri.host == "install-config") app.loadLink(uri)
            "vergeflow" -> if (uri.host == "import") app.dialog.value =
                ImportDraft(uri.getQueryParameter("name").orEmpty().take(60), uri.getQueryParameter("url").orEmpty())
        }
    }
}
internal enum class Detail(private val titleKey: String) {
    Events("events"), Connections("connections"), Rules("routing"), Apps("per_app"),
    About("about_title"), Language("language");
    val label get() = tr(titleKey)
}
internal val tabs get() = listOf(tr("home") to Symbol.Home, tr("proxies") to Symbol.Nodes, tr("profiles") to Symbol.Files, tr("settings") to Symbol.Settings)
@Composable internal fun FlowMain(app: FlowApp, connect: () -> Unit) {
    val s by app.config.collectAsStateWithLifecycle()
    val l by app.live.collectAsStateWithLifecycle()
    val pager = rememberPagerState { 4 }
    val pageState = rememberSaveableStateHolder()
    val focus = LocalFocusManager.current
    val groups by app.groups.collectAsStateWithLifecycle()
    val ready by app.ready.collectAsStateWithLifecycle()
    val busyKey by app.busy.collectAsStateWithLifecycle()
    val busy = if (busyKey.isEmpty()) "" else tr(busyKey)
    val dialog by app.dialog.collectAsStateWithLifecycle()
    var detail by rememberSaveable { mutableStateOf<Detail?>(null) }
    val navigate: (Int) -> Unit = { target ->
        focus.clearFocus()
        detail = null
        pager.requestScrollToPage(target)
    }
    // Keep only the profile id (or the scanner marker), never a URL, in saved state.
    var qr by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(app) { for (request in app.openProfiles) { qr = null; navigate(2) } }
    LaunchedEffect(pager.settledPage) { focus.clearFocus() }
    val snack = remember { SnackbarHostState() }
    val dark = when (s.theme) { "dark" -> true; "light" -> false; else -> isSystemInDarkTheme() }
    val view = LocalView.current
    val pick = rememberLauncherForActivityResult(OpenDocument()) { it?.let(app::importFile) }
    val add = { app.problem.value = null; app.dialog.value = ImportDraft() }
    LaunchedEffect(Translations.current.tag) { app.messages.collectLatest { snack.showSnackbar(it, duration = SnackbarDuration.Short) } }
    LaunchedEffect(dialog) { if (dialog != null) { qr = null; detail = null } }
    SideEffect {
        val window = (view.context as Activity).window
        WindowCompat.getInsetsController(window, view).let {
            it.isAppearanceLightStatusBars = !dark
            it.isAppearanceLightNavigationBars = !dark
        }
    }
    BackHandler(detail != null || pager.currentPage != 0) { if (detail != null) detail = null else navigate(0) }
    FlowTheme(dark) {
        Scaffold(containerColor = colors.background, snackbarHost = { SnackbarHost(snack) },
            contentWindowInsets = WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Top),
            bottomBar = { if (detail == null) FlowNav(pager.currentPage, navigate) }
        ) { padding ->
            Box(Modifier.fillMaxSize().padding(padding).imePadding(), contentAlignment = Alignment.TopCenter) {
                val current = detail
                if (current != null) {
                    // A full-width row on a detail page can otherwise read
                    // a sideways swipe as a click, e.g. selecting a language.
                    Column(Modifier.widthIn(max = 680.dp).fillMaxSize().navigationBarsPadding()
                        .pointerInput(Unit) { detectHorizontalDragGestures { change, _ -> change.consume() } }) {
                        Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(start = 6.dp, end = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Tool(Symbol.Back, tr("back")) { detail = null }
                            Space(4); Title(current.label, Modifier.weight(1f), size = 21, lines = 2)
                        }
                        ProgressLabel(busy)
                        if (ready) when (current) {
                            Detail.Rules -> RulesScreen(app, s, l)
                            Detail.Events -> EventsScreen(app, l)
                            Detail.Connections -> ConnectionsScreen(app, l)
                            Detail.Apps -> AppsScreen(app, s) { detail = null }
                            Detail.About -> AboutScreen()
                            Detail.Language -> LanguageScreen(app) { detail = null }
                        }
                    }
                } else if (!ready) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                } else pageState.SaveableStateProvider("main") {
                    HorizontalPager(state = pager, modifier = Modifier.fillMaxSize(),
                        userScrollEnabled = dialog == null) { page ->
                        Column(Modifier.fillMaxSize().wrapContentWidth(Alignment.CenterHorizontally)
                            .widthIn(max = 680.dp).fillMaxWidth()) {
                            Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(start = 20.dp, end = 10.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                if (page == 0) {
                                    Logo(33); Space(9)
                                    Text("Verge Flow", fontSize = 23.sp, fontWeight = FontWeight.Bold, letterSpacing = (-.8).sp, color = colors.onSurface)
                                    Spacer(Modifier.weight(1f))
                                } else Title(tabs[page].first, Modifier.weight(1f), size = 25, lines = 2)
                                when (page) {
                                    0 -> {
                                        Tool(Symbol.History, tr("events")) { detail = Detail.Events }
                                        Tool(Symbol.Add, tr("add_profile"), colors.primary, add)
                                    }
                                    1 -> if (s.profile != null) Tool(Symbol.Rule, tr("see_rules")) { detail = Detail.Rules }
                                    2 -> {
                                        if (s.profiles.any { it.remote }) Tool(Symbol.Refresh, tr("update_all")) {
                                            app.task("update_all") {
                                                var n = 0
                                                val remote = s.profiles.filter { it.remote }
                                                remote.forEach { profile -> runCatching { app.refresh(profile, false) }.onSuccess { n++ } }
                                                app.tell(tr("updated_count", n, remote.size))
                                            }
                                        }
                                        Tool(Symbol.Add, tr("add_profile"), colors.primary, add)
                                    }
                                    3 -> Tool(Symbol.Info, tr("about")) { detail = Detail.About }
                                }
                            }
                            ProgressLabel(busy)
                            when (page) {
                                0 -> HomeScreen(s, l, groups, {
                                    when (l.phase) {
                                        Phase.On, Phase.Starting -> app.disconnect()
                                        Phase.Off -> connect()
                                        Phase.Stopping -> Unit
                                    }
                                }, app::setMode, navigate, { detail = it }, add)
                                1 -> NodesScreen(app, s, l, groups, add) { navigate(2) }
                                2 -> ProfilesScreen(app, s, l, add, { pick.launch(arrayOf("*/*")) },
                                    { app.problem.value = null; qr = "" }, { qr = it.id })
                                3 -> SettingsScreen(app, s, l) { detail = it }
                            }
                        }
                    }
                }
            }
        }
        qr?.let { id ->
            val profile = s.profiles.find { id.isNotEmpty() && it.id == id }
            if (id.isNotEmpty() && profile == null) LaunchedEffect(id, ready) { if (ready) qr = null }
            else QRScreen(app, profile) { qr = null }
        }
        dialog?.let { draft ->
            key(draft) {
                AddDialog(app, draft, busy, { app.dialog.value = null }, { pick.launch(arrayOf("*/*")) }, app::add)
            }
        }
    }
}
@Composable private fun ProgressLabel(busy: String) {
    if (busy.isEmpty()) return
    Row(Modifier.fillMaxWidth().padding(start = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        CircularProgressIndicator(Modifier.size(15.dp), strokeWidth = 2.dp)
        Space(8); Label(busy, color = colors.primary)
    }
}

internal fun tabAt(x: Float, width: Int, count: Int, rtl: Boolean): Int {
    val slot = (x / width.coerceAtLeast(1) * count).toInt().coerceIn(0, count - 1)
    return if (rtl) count - 1 - slot else slot
}
@Composable private fun FlowNav(page: Int, select: (Int) -> Unit) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val items = tabs
    val keyboard = LocalInputModeManager.current.inputMode == InputMode.Keyboard
    val commit by rememberUpdatedState(select)
    var preview by remember(page, rtl) { mutableIntStateOf(-1) }
    Surface(color = colors.surface) {
        Column {
            HorizontalDivider(thickness = .6.dp, color = colors.outlineVariant)
            Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 12.dp, vertical = 6.dp)
                .pointerInput(page, rtl, items.size) {
                    // Only take ownership after horizontal touch slop. A normal
                    // tap remains a single accessible click on the child.
                    detectHorizontalDragGestures(
                        onDragCancel = { preview = -1 },
                        onDragEnd = {
                            val target = preview
                            preview = -1
                            if (target >= 0 && target != page) commit(target)
                        }
                    ) { change, _ ->
                        val position = change.position
                        preview = if (position.y in -size.height * .5f..size.height * 1.5f)
                            tabAt(position.x, size.width, items.size, rtl) else -1
                    }
                }) {
                items.forEachIndexed { i, pair ->
                    val active = i == (preview.takeIf { it >= 0 } ?: page)
                    val tint = if (active) colors.primary else muted
                    // Touch and drag feedback comes only from the text and glyph.
                    // Keep keyboard focus visible without a background or ripple.
                    val interaction = remember { MutableInteractionSource() }
                    val focused by interaction.collectIsFocusedAsState()
                    Column(Modifier.weight(1f)
                        .clickable(interactionSource = interaction, indication = null, role = Role.Tab) { select(i) }
                        .semantics { selected = i == page }
                        .drawBehind {
                            if (focused && keyboard) {
                                val y = size.height - 1.dp.toPx()
                                drawLine(tint, Offset(size.width * .35f, y), Offset(size.width * .65f, y), 2.dp.toPx())
                            }
                        }.padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(Modifier.size(55.dp, 30.dp), contentAlignment = Alignment.Center) {
                            Glyph(pair.second, tint, 22, width = if (active) 2.1f else 1.7f)
                        }
                        Gap(2)
                        CompactLabel(pair.first, tint, size = 12, minimum = 10, center = true,
                            weight = if (active) FontWeight.SemiBold else FontWeight.Normal)
                    }
                }
            }
        }
    }
}
internal val contentPad = PaddingValues(start = 18.dp, end = 18.dp, top = 5.dp, bottom = 22.dp)
