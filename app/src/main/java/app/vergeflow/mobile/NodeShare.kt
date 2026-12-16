// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// These values exist only while the secure dialog is visible. Do not log,
// serialize in saved state, or use the URI as a navigation argument.
internal class QRTarget(val raw: String, val name: String = "", val endpoint: String = "") {
    val local get() = endpoint.isNotEmpty()
    val masked get() = if (local) "vless://••••••@$endpoint" else SubscriptionQR.origin(raw) + "/••••••"
}

internal suspend fun readNodeCode(raw: String): QRTarget? = withContext(Dispatchers.Default) {
    if (raw.length > 16384 || !raw.startsWith("vless://")) return@withContext null
    val result = Core.run("nodeQR", body = raw.toByteArray())
    val link = result.optString("url")
    val endpoint = result.optString("endpoint")
    if (link.isEmpty() || endpoint.isEmpty()) null else QRTarget(link, result.optString("name"), endpoint)
}

internal fun copyNode(context: Context, raw: String) {
    require(raw.startsWith("vless://"))
    val clip = ClipData.newPlainText("VLESS", raw)
    // Same key as ClipDescription.EXTRA_IS_SENSITIVE on API 33+, also
    // understood by earlier OEM keyboards. Never include the URI in the label.
    clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
    context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
}

@Composable internal fun NodeShare(app: FlowApp, profile: Profile, close: () -> Unit) {
    var names by remember(profile.revision) { mutableStateOf<List<String>?>(null) }
    var selected by remember(profile.revision) { mutableStateOf("") }
    var link by remember(profile.revision, selected) { mutableStateOf("") }
    var failed by remember(profile.revision, selected) { mutableStateOf(false) }
    var search by remember(profile.revision) { mutableStateOf("") }
    val position = rememberLazyListState()
    LaunchedEffect(profile.revision) {
        try {
            names = app.nodeOptions(profile)
            selected = names?.singleOrNull().orEmpty()
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    LaunchedEffect(profile.revision, selected) {
        if (selected.isNotEmpty()) {
            try {
                link = app.nodeLink(profile, selected)
                failed = link.isBlank()
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { failed = true }
        }
    }
    val all = names.orEmpty()
    val choosing = all.size > 1 && selected.isEmpty()
    val returnToList = all.size > 1 && selected.isNotEmpty()
    val back = { if (returnToList) selected = "" else close() }
    BackHandler(enabled = returnToList, onBack = back)
    if (link.isNotBlank()) {
        key(profile.revision, selected) { QRShareScreen(selected, link, true, back) }
        return
    }
    Column(Modifier.fillMaxSize().background(colors.background).safeDrawingPadding()
        .widthIn(max = 540.dp).padding(horizontal = 18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.fillMaxWidth().heightIn(min = 68.dp), verticalAlignment = Alignment.CenterVertically) {
            Tool(Symbol.Back, tr("back"), colors.onSurface, back)
            Title(tr(if (choosing) "node_choose" else "node_share"), Modifier.weight(1f), size = 20, lines = 3)
        }
        if (choosing) {
            Label(profile.label + "  ·  " + tr("nodes_count", all.size), Modifier.fillMaxWidth(), size = 14)
            Gap(14)
            if (all.size > 6) {
                SearchBox(search, tr("search_proxy")) { search = it }
                Gap(12)
            }
            val visible = remember(all, search) {
                if (search.isBlank() || "vless".contains(search.trim(), true)) all
                else all.filter { it.contains(search.trim(), true) }
            }
            if (visible.isEmpty()) Label(tr("retry_search"), lines = 4)
            LazyColumn(state = position, verticalArrangement = Arrangement.spacedBy(10.dp),
                contentPadding = PaddingValues(bottom = 20.dp)) {
                items(visible, key = { it }) { name ->
                    Panel(Modifier.fillMaxWidth(), inset = 15, click = { selected = name }) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            BoxIcon(Symbol.Nodes, colors.primary, colors.primary.copy(.1f), 40)
                            Space(12)
                            Column(Modifier.weight(1f)) {
                                Title(name, lines = 3)
                                Gap(3); Label("VLESS")
                            }
                            Space(6); Glyph(Symbol.Next, muted, 16)
                        }
                    }
                }
            }
        } else {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                if (failed || names?.isEmpty() == true) Label(tr("bad_node"), lines = 6)
                else CircularProgressIndicator()
            }
        }
    }
}
