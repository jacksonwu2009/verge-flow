// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.*

@Composable internal fun RulesScreen(app: FlowApp, s: Settings, l: Live) {
    var query by remember { mutableStateOf("") }
    var raw by remember { mutableStateOf<List<String>?>(null) }
    var error by remember { mutableStateOf("") }
    LaunchedEffect(s.active, s.profile?.revision, l.phase) {
        try { raw = app.rules() } catch (e: Exception) { error = errorText(e) }
    }
    val catalog = Translations.current
    val filtered by produceState(raw.orEmpty(), raw, query, catalog.tag) {
        value = withContext(Dispatchers.Default) {
            if (query.isBlank()) raw.orEmpty() else raw.orEmpty().filter {
                it.contains(query, true) || catalog.ruleLabel(it).matchesLabel(query)
            }
        }
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
        SearchBox(query, tr("search_rules")) { query = it }
        Gap(10)
        Label(if (error.isNotEmpty()) error else if (raw == null) tr("loading") else tr("rules_order", filtered.size, modeName(s.mode)),
            color = if (error.isNotEmpty()) colors.error else muted, size = 13)
        Gap(10)
        LazyColumn(verticalArrangement = Arrangement.spacedBy(7.dp), contentPadding = PaddingValues(bottom = 20.dp)) {
            itemsIndexed(filtered) { index, rule ->
                Panel(inset = 14) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Tag(rule.substringBefore(',').take(28))
                        Spacer(Modifier.weight(1f)); Label("#${index + 1}")
                    }
                    Gap(6); Label(catalog.ruleLabel(rule), color = colors.onSurface, size = 14, lines = 8)
                }
            }
        }
    }
}
@Composable internal fun EventsScreen(app: FlowApp, l: Live) {
    val events by app.events.collectAsStateWithLifecycle()
    LazyColumn(contentPadding = contentPad, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item {
            Panel {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Title(tr("session"), Modifier.weight(1f))
                    TextButton(onClick = { app.events.value = emptyList() }) { Text(tr("clear_log")) }
                }
                Label(tr("log_hint"), lines = 3)
                if (l.phase == Phase.On) { Gap(6); Label(tr("protected", l.protected), color = good, lines = 3) }
            }
        }
        if (events.isEmpty()) item { Label(tr("no_events"), Modifier.padding(9.dp)) }
        items(events) { e ->
            Panel(inset = 14) {
                Label(dateText(e.at))
                Gap(4); Label(e.message, color = colors.onSurface, size = 15, lines = 5)
            }
        }
    }
}
@Composable internal fun ConnectionsScreen(app: FlowApp, l: Live) {
    var query by remember { mutableStateOf("") }
    var confirm by remember { mutableStateOf(false) }
    var rows by remember { mutableStateOf<List<Connection>>(emptyList()) }
    LaunchedEffect(l.phase) {
        if (l.phase != Phase.On) { rows = emptyList(); return@LaunchedEffect }
        while (isActive) {
            rows = withContext(Dispatchers.IO) { runCatching { Core.run("connections").connections() }.getOrDefault(emptyList()) }
            delay(1100)
        }
    }
    val list = remember(rows, query) { rows.filter {
        it.address.contains(query, true) || it.rule.contains(query, true) || it.chain.contains(query, true) || Translations.current.chainLabel(it.chain).matchesLabel(query) || it.app.contains(query, true)
    } }
    Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
        SearchBox(query, tr("search_hosts")) { query = it }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Label(if (l.count > 300) tr("max_connections") else tr("connection_count", list.size), Modifier.weight(1f))
            TextButton(onClick = { confirm = true }, enabled = rows.isNotEmpty()) { Text(tr("close_all")) }
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(9.dp), contentPadding = PaddingValues(bottom = 18.dp)) {
            if (list.isEmpty()) item { EmptyState(Symbol.Graph, if (l.phase == Phase.On) tr("no_connections") else tr("offline"),
                tr("see_connections")) }
            items(list, key = { it.id }) { c ->
                Panel(inset = 14) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Title(c.address, size = 15, lines = 2)
                            Label(listOf(c.network.uppercase(), c.app, c.rule).filter { it.isNotBlank() }.joinToString(" · "))
                        }
                        Tool(Symbol.Close, tr("close_connection"), muted) { app.task { Core.run("close", json("id" to c.id)) } }
                    }
                    if (c.chain.isNotBlank()) Label(Translations.current.chainLabel(c.chain), color = colors.primary, lines = 3)
                    Gap(6); Label(metric("↓ ${bytes(c.down)}   ↑ ${bytes(c.up)}   ·   ${duration((now() - c.started).coerceAtLeast(0))}"))
                }
            }
        }
    }
    if (confirm) AlertDialog(onDismissRequest = { confirm = false }, title = { Text(tr("close_confirm")) },
        text = { Text(tr("close_note")) },
        confirmButton = { TextButton(onClick = { confirm = false; app.task { Core.run("close") } }) { Text(tr("close_all")) } },
        dismissButton = { TextButton(onClick = { confirm = false }) { Text(tr("cancel")) } })
}
