// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@Composable internal fun EmptyState(icon: Symbol, title: String, hint: String, button: String = "", action: () -> Unit = {}) {
    Panel(inset = 24) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Gap(14); BoxIcon(icon, size = 54); Gap(16)
            Title(title, size = 18); Gap(7); Label(hint, size = 13, lines = 5)
            if (button.isNotBlank()) { Gap(18); Primary(button, action = action) }
            Gap(14)
        }
    }
}
@Composable internal fun NodesScreen(app: FlowApp, s: Settings, l: Live, groups: List<Group>, add: () -> Unit, profiles: () -> Unit) {
    val testing by app.testing.collectAsStateWithLifecycle()
    val delays by app.delays.collectAsStateWithLifecycle()
    var query by rememberSaveable { mutableStateOf("") }
    var sorted by rememberSaveable { mutableStateOf(false) }
    var chosen by rememberSaveable(s.mode, s.active) { mutableStateOf(if (s.mode == "global") "GLOBAL" else "") }
    val options = remember(groups, s.mode) {
        if (s.mode == "global") groups.sortedByDescending { it.name == "GLOBAL" }
        else groups.filterNot { it.name == "GLOBAL" }.ifEmpty { groups }
    }
    val group = options.find { it.name == chosen } ?: options.firstOrNull()
    Column(Modifier.fillMaxSize().padding(start = 18.dp, end = 18.dp, top = 5.dp)) {
        if (s.profile == null) {
            EmptyState(Symbol.Nodes, tr("no_proxies"), tr("setup_proxies"), tr("add_profile"), add)
            return@Column
        }
        if (group == null) {
            EmptyState(Symbol.Nodes, tr("no_groups"), tr("check_groups"), tr("manage_profiles"), profiles)
            return@Column
        }
        val results = rememberLazyListState()
        CollapsibleSearchHeader(220.dp) {
            if (options.size > 1) {
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(options, key = { it.name }) { opt ->
                        val selected = group.name == opt.name
                        Title(opt.label,
                            Modifier.widthIn(max = 220.dp).clip(CircleShape)
                                .background(if (selected) colors.primary else colors.surface)
                                .clickable { chosen = opt.name; query = ""; results.requestScrollToItem(0) }
                                .padding(horizontal = 16.dp, vertical = 10.dp), size = 14,
                            color = if (selected) colors.onPrimary else colors.onSurface)
                    }
                }
                Gap()
            }
        }
        CollapsibleSearchHeader(302.dp) {
            Panel(inset = 15) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Label(tr("options", typeName(group.type), group.nodes.size))
                        Gap(3)
                        Title(group.activeLabel.ifBlank { tr("waiting") })
                    }
                    Space(6)
                    FilledTonalButton(onClick = { app.test(group.name) }, enabled = testing.isBlank() && group.nodes.isNotEmpty(),
                        shape = RoundedCornerShape(13.dp), contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)) {
                        if (testing.isNotBlank()) CircularProgressIndicator(Modifier.size(17.dp), strokeWidth = 2.dp)
                        else Glyph(Symbol.Test, colors.primary, 18)
                        Space(5); Title(if (testing.isBlank()) tr("test") else tr("testing"), size = 13, color = colors.primary)
                    }
                }
                if (s.mode == "direct" || !group.manual || s.mode == "global" && group.name != "GLOBAL") {
                    Gap(7)
                    Label(when {
                        s.mode == "direct" -> tr("direct_note")
                        !group.manual -> tr("auto_note")
                        else -> tr("global_note")
                    }, size = 12)
                }
            }
            Gap()
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                SearchBox(query, tr("search_proxy")) { query = it; results.requestScrollToItem(0) }
            }
            Space(8)
            Box(Modifier.size(51.dp).clip(RoundedCornerShape(16.dp))
                .background(if (sorted) colors.primaryContainer else colors.surface)
                .clickable { sorted = !sorted; results.requestScrollToItem(0) }, contentAlignment = Alignment.Center) {
                Glyph(Symbol.Sort, if (sorted) colors.primary else muted, 22, if (sorted) tr("original_order") else tr("sort_latency"))
            }
        }
        Gap()
        fun delayFor(n: Node) = delays[n.name] ?: n.delay
        val list = remember(group, query, sorted, delays, Translations.current.tag) {
            val base = group.nodes.filter { query.isEmpty() || it.name.contains(query, true) ||
                it.label.matchesLabel(query) || it.type.contains(query, true) || typeName(it.type).contains(query, true) }
            if (sorted) base.sortedBy { delayFor(it).takeIf { d -> d > 0 } ?: Int.MAX_VALUE } else base
        }
        LazyColumn(state = results, verticalArrangement = Arrangement.spacedBy(8.dp),
            contentPadding = PaddingValues(bottom = 22.dp)) {
            if (list.isEmpty()) item {
                if (query.isEmpty() && l.phase != Phase.On && s.profile!!.providers > 0) {
                    EmptyState(Symbol.Nodes, tr("providers"), tr("fetch_proxies"))
                } else Panel(inset = 16) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        BoxIcon(Symbol.Nodes, size = 36)
                        Space()
                        Column(Modifier.weight(1f)) {
                            Title(tr("no_match_proxy"), size = 15, lines = 2)
                            Gap(3)
                            Label(tr("retry_search"), lines = 3)
                        }
                    }
                }
            } else {
                itemsIndexed(list, key = { i, n -> "$i-${n.name}" }) { _, node ->
                    val selected = node.name == group.now
                    val delay = delayFor(node)
                    val pending = testing == node.name || testing == group.name
                    val color = when {
                        delay < 0 -> colors.error
                        delay == 0 -> muted
                        delay < 300 -> good
                        delay < 700 -> warn
                        else -> colors.error
                    }
                    val shape = RoundedCornerShape(17.dp)
                    Row(Modifier.fillMaxWidth().clip(shape)
                        .background(if (selected) colors.primaryContainer.copy(.80f) else colors.surface)
                        .then(if (selected) Modifier.border(1.dp, colors.primary.copy(.4f), shape) else Modifier)
                        .clickable(enabled = group.manual && !selected && l.phase in listOf(Phase.Off, Phase.On)) { app.choose(group, node) }
                        .padding(start = 15.dp, end = 7.dp, top = 11.dp, bottom = 11.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(20.dp).then(if (selected) Modifier.background(colors.primary, CircleShape)
                            else Modifier.border(1.4.dp, muted.copy(.45f), CircleShape)), contentAlignment = Alignment.Center) {
                            if (selected) Glyph(Symbol.Check, colors.onPrimary, 14, tr("current_proxy"), width = 2.7f)
                        }
                        Space()
                        Column(Modifier.weight(1f)) {
                            Title(node.label, size = 15, lines = 2); Gap(2); Label(typeName(node.type), lines = 1)
                        }
                        Space(4)
                        Row(Modifier.clip(RoundedCornerShape(12.dp))
                            .clickable(enabled = testing.isBlank()) { app.test(group.name, node.name) }
                            .semantics { contentDescription = tr("test_node", node.label) }
                            .heightIn(min = 42.dp).padding(horizontal = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                            if (pending) CircularProgressIndicator(Modifier.size(15.dp), strokeWidth = 2.dp)
                            else {
                                Glyph(Symbol.Signal, color, 15)
                                Space(4)
                                Label(when { delay > 0 -> metric("$delay ms"); delay == 0 -> tr("test"); else -> tr("timeout") }, color = color)
                            }
                        }
                    }
                }
            }
        }
    }
}
