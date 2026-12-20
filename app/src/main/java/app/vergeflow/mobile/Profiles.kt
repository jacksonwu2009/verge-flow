// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.view.WindowManager
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal val DIRECT_SAMPLE get() = """proxies: []
proxy-groups:
  - name: ${tr("demo_group")}
    type: select
    proxies: [DIRECT]
rules:
  - MATCH,${tr("demo_group")}"""

@Composable private fun EditorHeader(title: String, close: () -> Unit) {
    Row(Modifier.padding(top = 12.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Title(title, Modifier.weight(1f), size = 20, lines = 2)
        Tool(Symbol.Close, tr("close"), muted, close)
    }
}

@Composable internal fun Editor(title: String, close: () -> Unit, protect: Boolean = true,
    centered: Boolean = false, actions: (@Composable () -> Unit)? = null, body: @Composable ColumnScope.() -> Unit) {
    val height = LocalWindowInfo.current.containerSize.height
    val top = if (centered) 12.dp else with(LocalDensity.current) { (height.toDp() / 24).coerceIn(12.dp, 64.dp) }
    Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false,
        decorFitsSystemWindows = false,
        securePolicy = if(protect) SecureFlagPolicy.SecureOn else SecureFlagPolicy.Inherit)) {
        // Android can fade the dialog and its dim layer at different speeds.
        // Draw the backdrop with the panel so both disappear in the same frame,
        // including when the protected editor closes over the import form.
        val window = (LocalView.current.parent as DialogWindowProvider).window
        DisposableEffect(window) {
            window.setWindowAnimations(0)
            window.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            onDispose { /* This window is owned by Dialog and is about to be dismissed. */ }
        }
        // Keep the window and the form's top edge fixed. Only the viewport
        // below it shrinks when the IME opens or its suggestion strip changes.
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = .60f))) {
            Box(Modifier.matchParentSize().clearAndSetSemantics {}
                .clickable(interactionSource = null, indication = null, onClick = close))
            BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)
                .padding(start = 17.dp, end = 17.dp, top = top, bottom = 12.dp),
                contentAlignment = if (centered) Alignment.Center else Alignment.TopCenter) {
                // In a short landscape window the action scrolls with the
                // form, leaving the focused field its entire viewport.
                val pinAction = maxHeight >= 240.dp
                val pinHeader = maxHeight >= 280.dp
                Surface(Modifier.widthIn(max = 500.dp).fillMaxWidth(), shape = RoundedCornerShape(26.dp),
                    color = colors.surface) {
                    Column(Modifier.padding(horizontal = 19.dp)) {
                        if (pinHeader) EditorHeader(title, close)
                        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())
                            .padding(bottom = if (actions == null || !pinAction) 20.dp else 8.dp)) {
                            if (!pinHeader) EditorHeader(title, close)
                            body()
                            if (!pinAction && actions != null) { Gap(12); actions() }
                        }
                        if (pinAction && actions != null) {
                            Gap(6); actions(); Gap(18)
                        }
                    }
                }
            }
        }
    }
}
@Composable internal fun Field(value: String, label: String, multi: Boolean = false, secret: Boolean = false, hint: String = "",
    type: KeyboardType = KeyboardType.Text, next: Boolean = false, change: (String) -> Unit) {
    var masked by remember { mutableStateOf(secret) }
    OutlinedTextField(value, change, modifier = Modifier.fillMaxWidth(), label = { Text(label, fontSize = 13.sp) },
        singleLine = !multi, minLines = if (multi) 4 else 1, maxLines = if (multi) 8 else 1,
        textStyle = LocalTextStyle.current.copy(fontSize = 14.sp, lineHeight = 20.sp,
            textDirection = if (multi || type == KeyboardType.Uri) androidx.compose.ui.text.style.TextDirection.Ltr
                else androidx.compose.ui.text.style.TextDirection.Content),
        shape = RoundedCornerShape(15.dp), placeholder = { Label(hint) },
        keyboardOptions = KeyboardOptions(keyboardType = type, autoCorrectEnabled = if (multi || type == KeyboardType.Uri) false else null,
            imeAction = when { multi -> ImeAction.Default; next -> ImeAction.Next; else -> ImeAction.Done }),
        visualTransformation = if (masked) PasswordVisualTransformation() else VisualTransformation.None,
        trailingIcon = if (secret) { { Tool(Symbol.Eye, if (masked) tr("show") else tr("hide"), if (masked) muted else colors.primary) { masked = !masked } } } else null)
}
@Composable internal fun AddDialog(app: FlowApp, draft: ImportDraft, busy: String, dismiss: () -> Unit,
    file: () -> Unit, save: (String, String, String) -> Unit) {
    val context = LocalContext.current
    var name by remember { mutableStateOf(draft.name.takeUnless { it.contains("://") }.orEmpty()) }
    var link by remember { mutableStateOf(draft.url.trim()) }
    var text by remember { mutableStateOf(draft.text) }
    var source by remember { mutableStateOf(if (draft.text.isNotEmpty()) "text" else "url") }
    val issue by app.problem.collectAsStateWithLifecycle()
    val error = issue?.text.orEmpty()
    var pending by remember { mutableStateOf(draft.pending) }
    var secureEditor by remember { mutableStateOf("") }
    var notice by remember { mutableStateOf("") }
    val done = { if (busy.isBlank()) dismiss() }
    val editable = busy.isBlank()
    fun clearFeedback() {
        pending = ImportInput()
        notice = ""
        app.problem.value = null
    }
    fun useLink(value: String, message: String = "") {
        clearFeedback()
        link = value
        notice = message
        source = "url"
    }
    fun applyPaste(input: ImportInput) {
        clearFeedback()
        if (input.choices.size == 1) {
            val fresh = input.choices.single()
            useLink(fresh, when {
                fresh == link -> tr("same_address")
                link.isEmpty() -> tr("pasted")
                else -> tr("replaced")
            })
        } else {
            // A failed paste cannot accidentally submit a previous URL.
            link = ""
            pending = input
        }
    }
    fun changeInput(raw: String) {
        val next = changedAddress(link,raw).trim()
        if (raw.length-link.length >= 7 || next.length>16384 || next.contains('\n')) {
            val found = importInput(listOf(next))
            if (found.choices.isNotEmpty() || found.config.isNotEmpty() || next.length>16384) {
                applyPaste(found)
                return
            }
        }
        useLink(next.take(16384))
    }
    fun paste() {
        if (!editable) return
        val items = try { readPaste(context) } catch (_: Exception) { emptyList() }
        if (source == "url") applyPaste(importInput(items))
        else {
            clearFeedback()
            val body = items.firstOrNull { it.isNotBlank() }?.trim().orEmpty()
            when {
                body.isEmpty() -> pending = ImportInput(notice=tr("no_paste"))
                body.length > CLIP_LIMIT -> pending = ImportInput(notice=tr("use_file"))
                else -> text = body
            }
        }
    }
    Editor(tr("add_profile"), done, protect = false, actions = if (source == "file") null else ({
        val editorFocus = LocalFocusManager.current
        Primary(if (editable) tr("import_profile") else busy, Modifier.fillMaxWidth(),
            enabled=editable && pending.choices.isEmpty() && pending.notice.isBlank() &&
                (if (source=="url") isWebLink(link) else text.isNotBlank())) {
            editorFocus.clearFocus()
            save(name.trim(),if (source=="url") link else "",if (source=="text") text else "")
        }
    })) {
        val editorFocus = LocalFocusManager.current
        Segments(listOf("url" to tr("subscription"), "file" to tr("file"), "text" to tr("text")), source) {
            if (editable && source != it) { editorFocus.clearFocus(); source = it; clearFeedback() }
        }
        Gap(14)
        if (source == "file") {
            Label(tr("file_hint"), size = 14, lines = 4)
            Gap(17)
            Primary(tr("choose_file"), Modifier.fillMaxWidth(), Symbol.Files, enabled = editable, action = file)
        } else {
            if (source == "url") {
                OutlinedTextField(value=link, onValueChange=::changeInput,
                    enabled=editable, modifier=Modifier.fillMaxWidth(), singleLine=true,
                    label={ Text(tr("address"),fontSize=13.sp) },placeholder={ Label("https://…") },
                    keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Uri,autoCorrectEnabled=false,imeAction=ImeAction.Next),
                    visualTransformation=PasswordVisualTransformation(),
                    textStyle=LocalTextStyle.current.copy(fontSize=14.sp, textDirection = androidx.compose.ui.text.style.TextDirection.Ltr),
                    shape=RoundedCornerShape(15.dp),
                    trailingIcon={ if(link.isNotBlank()) Tool(Symbol.Eye,tr("original"),colors.primary) { editorFocus.clearFocus(); secureEditor="url" } })
                if (link.isNotBlank()) {
                    Gap(7)
                    Label(if(isWebLink(link)) listOf(notice,safeAddress(link)).filter { it.isNotEmpty() }.joinToString(" · ") else tr("enter_url"),
                        Modifier.padding(horizontal=4.dp), if(isWebLink(link)) colors.primary else warn,13,3)
                }
            } else {
                OutlinedButton(onClick={ editorFocus.clearFocus(); secureEditor="text" },enabled=editable,modifier=Modifier.fillMaxWidth(),shape=RoundedCornerShape(15.dp)) {
                    Column(Modifier.weight(1f).padding(vertical=7.dp)) {
                        Title(if(text.isBlank()) tr("body") else tr("edit_body"),size=14)
                        Label(if(text.isBlank()) tr("formats") else tr("hidden_chars", text.length))
                    }
                    Glyph(Symbol.Edit,colors.primary,18)
                }
            }
            Row(verticalAlignment=Alignment.CenterVertically) {
                TextButton(onClick={ editorFocus.clearFocus(); paste() },enabled=editable) { Glyph(Symbol.Clipboard, colors.primary, 16); Space(5); Text(tr("paste")) }
                if ((if(source=="url") link else text).isNotEmpty() || pending.notice.isNotEmpty() || pending.choices.isNotEmpty()) {
                    TextButton(onClick={ clearFeedback(); if(source=="url") link="" else text="" },enabled=editable) { Text(tr("clear")) }
                }
                Spacer(Modifier.weight(1f))
                if (source=="text" && text.isEmpty()) TextButton(onClick={clearFeedback(); name=tr("direct_only"); text=DIRECT_SAMPLE}) { Text(tr("demo_profile")) }
                else if (source=="url" && link.isEmpty() && pending.choices.isEmpty() && pending.config.isEmpty())
                    TextButton(onClick={useLink(DEMO_SUBSCRIPTION)},enabled=editable) { Text(tr("demo_url")) }
            }
            if (pending.choices.isNotEmpty()) {
                Label(tr("many_urls", pending.choices.size),color=colors.primary,lines=3)
                pending.choices.forEachIndexed { index, value ->
                    Gap(5)
                    OutlinedButton(onClick = { useLink(value,tr("selected_link", index+1)) },
                        modifier=Modifier.fillMaxWidth(), shape=RoundedCornerShape(13.dp)) {
                        Label("${index+1}　${safeAddress(value)}",Modifier.weight(1f),colors.primary,13,3)
                    }
                }
            }
            if (pending.config.isNotEmpty()) {
                TextButton(onClick = { text=pending.config; source="text"; clearFeedback() }) { Text(tr("import_text")) }
            }
            if (source=="url" && link==DEMO_SUBSCRIPTION)
                Label(tr("demo_info"),color=warn,lines=4)
            else if (source=="url" && link.startsWith("http://",true))
                Label(tr("insecure"),color=warn,lines=3)
            if(text==DIRECT_SAMPLE && source=="text") Label(tr("direct_info"),color=warn,lines=3)
            Gap(4)
            Field(name, tr("optional_name")) {
                if (it.contains("://") || it.contains("\\://")) {
                    if (source=="url") applyPaste(importInput(listOf(it)))
                    else { clearFeedback(); pending=ImportInput(notice=tr("paste_in_body")) }
                } else name=it.take(60)
            }
            Gap(11)
            if(source=="url") Label(tr("check_domain"),lines=3)
            else Label(tr("privacy_view"),lines=3)
            val problem = pending.notice.ifBlank { error }
            if (problem.isNotEmpty()) { Gap(8); Label(problem,color=colors.error,lines=5) }
        }
    }
    if (secureEditor.isNotEmpty()) {
        val isLink = secureEditor=="url"
        var value by remember(secureEditor) { mutableStateOf(if(isLink) link else text) }
        Editor(if (isLink) tr("confirm_address") else tr("body"), { secureEditor="" }, actions = {
            Primary(tr("done"),Modifier.fillMaxWidth()) {
                clearFeedback()
                if(isLink) {
                    if(value.isBlank()) link="" else applyPaste(importInput(listOf(value)))
                } else text=value.trim()
                secureEditor=""
            }
        }) {
            Label(tr("capture_blocked"),color=warn,lines=7)
            Gap(9)
            Field(value, if(isLink) tr("full_url") else tr("body"),multi=true,
                type=if(isLink) KeyboardType.Uri else KeyboardType.Text) { value=it.take(CLIP_LIMIT) }
        }
    }
}

@Composable internal fun RefreshButton(app: FlowApp, profile: Profile? = null) {
    val pending by app.refreshing.collectAsStateWithLifecycle()
    val active = pending != null && pending?.profileId == profile?.id
    val label = if (profile == null) tr("update_all") else tr("update_item", profile.label)
    val tint = if (profile == null) colors.onSurface else colors.primary
    var showProgress by remember(active) { mutableStateOf(false) }
    if (active) LaunchedEffect(Unit) {
        delay(160)
        showProgress = true
    }
    // Keep the original hit area and avoid flashing a spinner on quick updates.
    IconButton(onClick = { app.refreshSubscriptions(profile?.id) }, enabled = pending == null,
        modifier = Modifier.size(44.dp).semantics { contentDescription = label }) {
        if (showProgress) CircularProgressIndicator(Modifier.size(21.dp), color = tint, strokeWidth = 2.dp)
        else Glyph(Symbol.Refresh, tint)
    }
}

@Composable internal fun ProfilesScreen(app: FlowApp, s: Settings, l: Live, add: () -> Unit, file: () -> Unit,
    scan: () -> Unit, share: (Profile) -> Unit) {
    val pending by app.switchingTo.collectAsStateWithLifecycle()
    var showProgress by remember { mutableStateOf("") }
    LaunchedEffect(pending) {
        showProgress = ""
        if (pending.isNotEmpty()) {
            delay(160)
            showProgress = pending
        }
    }
    var edit by remember { mutableStateOf<Profile?>(null) }
    var remove by remember { mutableStateOf<Profile?>(null) }
    LazyColumn(contentPadding = contentPad, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                @Composable fun RowScope.action(icon: Symbol, title: String, click: () -> Unit) {
                    val tint = if (icon == Symbol.File) good else colors.primary
                    Panel(Modifier.weight(1f).fillMaxHeight(), 6, click) {
                        Column(Modifier.fillMaxWidth().padding(vertical = 9.dp),
                            horizontalAlignment = Alignment.CenterHorizontally) {
                            BoxIcon(icon, tint, tint.copy(.1f), 36)
                            Gap(8)
                            CompactLabel(title, colors.onSurface, lines = 3, center = true)
                        }
                    }
                }
                action(Symbol.Link, tr("subscribe"), add)
                action(Symbol.Scan, tr("qr_scan"), scan)
                action(Symbol.File, tr("import_file"), file)
            }
        }
        if (s.profiles.isEmpty()) {
            item { EmptyState(Symbol.Files, tr("no_profiles"), tr("import_hint"), tr("add_profile"), add) }
        } else {
            item { Label(tr("profiles_count", s.profiles.size), Modifier.padding(start = 4.dp, top = 3.dp), size = 13) }
            items(s.profiles, key = { it.id }) { p ->
                val active = s.active == p.id
                var hasNodes by remember(p.revision) { mutableStateOf(app.canShare(p) == true) }
                LaunchedEffect(p.revision) {
                    if (!p.remote && p.nodes > 0 && app.canShare(p) == null) {
                        try { hasNodes = app.nodeOptions(p).isNotEmpty() }
                        catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
                        catch (_: Exception) { hasNodes = false }
                    }
                }
                val accent = if (active) colors.primary else muted
                val switching = pending == p.id
                val state = when {
                    switching -> tr("switching")
                    active -> tr(if (l.phase == Phase.On) "in_use" else "selected")
                    else -> ""
                }
                Panel(Modifier.semantics { if (state.isNotEmpty()) stateDescription = state }
                    .then(if (active) Modifier.border(1.3.dp, colors.primary.copy(.7f), shape) else Modifier),
                    inset = 0, click = { app.selectProfile(p) }) {
                    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 17.dp, bottom = 9.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (switching && showProgress == p.id) {
                                Box(Modifier.size(42.dp), contentAlignment = Alignment.Center) {
                                    CircularProgressIndicator(Modifier.size(21.dp), strokeWidth = 2.dp)
                                }
                            } else BoxIcon(if (p.remote) Symbol.Globe else Symbol.File, accent, accent.copy(.1f))
                            Space()
                            Column(Modifier.weight(1f)) {
                                Title(p.label, size = 17)
                                Gap(3); Label(if (p.remote) tr("remote") + "  ·  " + tr("updated") + " " + dateText(p.updated)
                                    else if (hasNodes) tr("local") + "  ·  " + tr("imported") + " " + dateText(p.updated)
                                    else tr("local"), lines = 2)
                            }
                            Space(8)
                            if (active) Tag(if (l.phase == Phase.On) tr("in_use") else tr("selected"))
                        }
                        Gap(12)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            // Match the tag's vertical padding so the larger count label
                            // keeps the row height stable across font scales and retries.
                            Label(tr("nodes_count", p.nodes) + (if (p.providers > 0) " + " + tr("provider_count", p.providers) else "") + "  ·  " + tr("rule_count", p.rules),
                                Modifier.weight(1f).padding(vertical = 4.dp), colors.onSurface, 13)
                            p.refreshError?.let { reason ->
                                Box(Modifier.clickable { app.tell(reason.text) }) {
                                    Tag(tr("update_failed"), colors.error)
                                }
                            }
                        }
                        if (p.total > 0) {
                            Gap(8)
                            val progress = (p.usage.toDouble() / p.total).toFloat().coerceIn(0f, 1f)
                            LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth().height(6.dp).clip(CircleShape),
                                color = if (progress > .9f) warn else colors.primary, trackColor = colors.surfaceContainer, drawStopIndicator = {})
                            Gap(7)
                            Row { Label(metric("${bytes(p.usage)} / ${bytes(p.total)}"), Modifier.weight(1f)); Label("${(progress * 100).toInt()}%") }
                        }
                        if (p.expire > 0) {
                            Gap(4)
                            Label("${dateText(p.expire, true)} ${if (p.expired) tr("expired") else tr("expires")}", color = if (p.expired) colors.error else muted)
                        }
                    }
                    Line()
                    Row(Modifier.padding(start = 16.dp, end = 6.dp, top = 3.dp, bottom = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (p.remote || hasNodes) {
                            Row(Modifier.weight(1f).heightIn(min = 46.dp).clickable { share(p) },
                                verticalAlignment = Alignment.CenterVertically) {
                                Glyph(Symbol.QR, colors.primary, 18)
                                Space(6)
                                CompactLabel(tr(if (p.remote) "qr_share" else "node_share"), colors.primary, lines = 3)
                            }
                        } else Label(tr("imported") + "  " + dateText(p.updated), Modifier.weight(1f))
                        if (p.remote) RefreshButton(app, p)
                        Tool(Symbol.Edit, tr("edit_item", p.label), muted) { app.problem.value = null; edit = p }
                        Tool(Symbol.Delete, tr("delete_item", p.label), muted) { remove = p }
                    }
                }
            }
            item {
                Row(Modifier.padding(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Glyph(Symbol.Lock, muted, 15); Space(7); Label(tr("android_storage"), lines = 6)
                }
            }
        }
    }
    edit?.let { p -> EditDialog(app, p) { edit = null } }
    remove?.let { p ->
        AlertDialog(onDismissRequest = { remove = null }, title = { Text(tr("delete_profile")) },
            text = { Text(tr("delete_warning", p.label)) },
            confirmButton = { TextButton(onClick = { app.remove(p); remove = null }) { Text(tr("delete"), color = colors.error) } },
            dismissButton = { TextButton(onClick = { remove = null }) { Text(tr("cancel")) } })
    }
}

@Composable private fun EditDialog(app: FlowApp, p: Profile, close: () -> Unit) {
    val initialName = remember(p.id) { p.label }
    var name by remember(p.id) { mutableStateOf(initialName) }
    var link by remember { mutableStateOf(p.url) }
    var extra by remember { mutableStateOf(p.extra) }
    var local by remember { mutableStateOf<String?>(null) }
    var interval by remember { mutableLongStateOf(p.interval) }
    var advanced by remember { mutableStateOf(false) }
    var intervals by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val busyKey by app.busy.collectAsStateWithLifecycle()
    val busy = if (busyKey.isEmpty()) "" else tr(busyKey)
    val issue by app.problem.collectAsStateWithLifecycle()
    val error = issue?.text.orEmpty()
    Editor(tr("edit_profile"), { if (busy.isBlank()) close() }, actions = {
        val focus = LocalFocusManager.current
        Primary(if (busy.isBlank()) tr("save") else busy, Modifier.fillMaxWidth(), enabled = busy.isEmpty() && name.isNotBlank()) {
            focus.clearFocus()
            app.editProfile(p, if (name == initialName) p.name else name, link, interval, extra.trim(), local, close)
        }
    }) {
        Field(name, tr("name"), next = p.remote || local != null) { name = it.take(60) }
        Gap()
        if (p.remote) {
            Field(link, tr("address"), secret = true, type = KeyboardType.Uri) { link = changedAddress(link,it).trim() }
            if (link.startsWith("http://", true)) Label(tr("insecure"), color = warn)
            Gap()
            Box {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.surfaceContainer)
                    .clickable { intervals = true }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Title(tr("auto_update"), Modifier.weight(1f), size = 14, lines = 3)
                    Label(if (interval == 0L) tr("off") else tr("hours", interval / 60))
                    Space(5); Glyph(Symbol.Down, muted, 15)
                }
                DropdownMenu(intervals, { intervals = false }) {
                    listOf(0L, 60, 360, 720, 1440, 4320, 10080).forEach { n ->
                        DropdownMenuItem(text = { Text(if (n == 0L) tr("off") else tr("hours", n / 60)) },
                            onClick = { interval = n; intervals = false })
                    }
                }
            }
            Gap(5); Label(tr("background"))
        } else {
            if (local == null) OutlinedButton(onClick = {
                scope.launch {
                    try { local = app.localText(p) } catch (e: Exception) { app.fail(e) }
                }
            }) { Text(tr("edit_profile_body")) }
            else Field(local.orEmpty(), tr("body"), multi = true) { local = it }
        }
        Gap(8)
        TextButton(onClick = { advanced = !advanced }) {
            Glyph(Symbol.Rule, colors.primary, 16); Space(7)
            Text(if (advanced) tr("hide_rules") else if (extra.isEmpty()) tr("add_rules") else tr("edit_rules"))
        }
        if (advanced) {
            Field(extra, tr("priority"), multi = true, hint = "DOMAIN-SUFFIX,example.org,DIRECT") { extra = it.take(65536) }
            Gap(6); Label(tr("priority_info"), lines = 3)
        }
        if (error.isNotEmpty()) { Gap(7); Label(error, color = colors.error, lines = 4) }
    }
}
