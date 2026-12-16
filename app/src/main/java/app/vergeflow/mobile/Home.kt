// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.modifiers.TextAutoSizeLayoutScope
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import kotlin.math.*

@Composable internal fun HomeScreen(s: Settings, l: Live, groups: List<Group>, connect: () -> Unit, mode: (String) -> Unit,
    navigate: (Int) -> Unit, detail: (Detail) -> Unit, add: () -> Unit) {
    val p = s.profile
    val on = l.phase == Phase.On
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(contentPad),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Hero(l, p, connect)
        if (l.error != null) {
            Panel(inset = 15) { Label(l.error.text, color = colors.error, size = 14, lines = 5) }
        }
        if (on && p?.revision != l.revision) {
            Panel(inset = 14) { Label(tr("new_profile_reconnect"), color = warn, size = 13) }
        }
        if (p == null) {
            Panel(inset = 19) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    BoxIcon(Symbol.Files)
                    Space()
                    Column(Modifier.weight(1f)) {
                        Title(tr("first_add"), size = 17)
                        Gap(3)
                        Label(tr("import_hint"), size = 13)
                    }
                }
                Gap(17)
                Primary(tr("add_profile"), Modifier.fillMaxWidth(), Symbol.Add, action = add)
            }
        }
        Segments(modes, s.mode, listOf(Symbol.Rule, Symbol.Globe, Symbol.Direct)) {
            if (l.phase == Phase.On || l.phase == Phase.Off) mode(it)
        }
        if (p != null) {
            Panel(inset = 0) {
                val group = groups.find { if (s.mode == "global") it.name == "GLOBAL" else it.name != "GLOBAL" }
                val direct = s.mode == "direct"
                val path = when {
                    direct -> tr("direct")
                    group != null && group.now.isNotBlank() -> group.activeLabel
                    p.providers > 0 && !on -> tr("on_connect")
                    else -> tr("see_groups")
                }
                Row(Modifier.fillMaxWidth().clickable { navigate(1) }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    BoxIcon(if (direct) Symbol.Direct else Symbol.Nodes)
                    Space()
                    Column(Modifier.weight(1f)) {
                        Label(if (direct) tr("all_traffic") else if (s.mode == "global") tr("global_proxy") else group?.label ?: tr("policy"), lines = 1)
                        Gap(2); Title(path, size = 16, lines = 2)
                    }
                    Space(5)
                    Glyph(Symbol.Next, muted, 16)
                }
                Line()
                Row(Modifier.fillMaxWidth().clickable { navigate(2) }.padding(horizontal = 16.dp, vertical = 13.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Glyph(Symbol.Files, muted, 18); Space(8)
                    Label(p.label, Modifier.weight(1f), colors.onSurface, 14, 1)
                    if (p.expired || p.failed) Tag(if (p.expired) tr("expired") else tr("update_failed"), colors.error)
                    else Label(if (p.total > 0) metric("${bytes(p.usage)} / ${bytes(p.total)}") else if (p.remote) tr("remote") else tr("local"))
                    Space(6); Glyph(Symbol.Next, muted, 15)
                }
            }
        }
        Traffic(l) { detail(Detail.Connections) }
        if (p != null) {
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Panel(Modifier.weight(1f).fillMaxHeight(), 14, { detail(Detail.Rules) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Glyph(Symbol.Rule, colors.primary, 18); Space(8); CompactLabel(tr("routing"), lines = 3)
                    }
                    Gap(6); Label(tr("rule_count", p.rules))
                }
                Panel(Modifier.weight(1f).fillMaxHeight(), 14, { detail(Detail.Apps) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Glyph(Symbol.Apps, colors.primary, 18); Space(8); CompactLabel(tr("per_app"), lines = 3)
                    }
                    Gap(6); Label(aclLabel(s))
                }
            }
        }
    }
}

// Fit the actual glyphs in the space left by the power button. At the
// readability floor allow wrapping, so enlarged text is never cut off.
internal inline fun connectionTitleSp(fits: (Int) -> Boolean): Int {
    if (fits(32)) return 32
    var low = 16
    var high = 31
    while (low < high) {
        val mid = (low + high + 1) / 2
        if (fits(mid)) low = mid else high = mid - 1
    }
    return low
}

private data object ConnectionTitleSize : TextAutoSize {
    override fun TextAutoSizeLayoutScope.getFontSize(constraints: Constraints, text: AnnotatedString): TextUnit =
        connectionTitleSp { size ->
            val result = performLayout(constraints, text, size.sp)
            result.lineCount == 1 && !result.hasVisualOverflow
        }.sp
}

@Composable private fun Hero(l: Live, p: Profile?, click: () -> Unit) {
    val on = l.phase == Phase.On
    val changing = l.phase == Phase.Starting || l.phase == Phase.Stopping
    val title = when (l.phase) {
        Phase.Off -> tr("disconnected")
        Phase.On -> tr("connected")
        Phase.Starting -> tr("connecting")
        Phase.Stopping -> tr("stopping")
    }
    val description = when (l.phase) {
        Phase.Off -> if (p == null) tr("first_profile") else tr("tap_power")
        Phase.On -> tr("duration", duration(l.session))
        Phase.Starting -> tr("loading_profile")
        Phase.Stopping -> tr("closing")
    }
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp))
        .background(Brush.linearGradient(if (on) listOf(Color(0xff164d94),Color(0xff086674),Color(0xff0c827a)) else flowGradient))) {
        Canvas(Modifier.matchParentSize()) {
            val radius = 45.dp.toPx()
            val center = Offset(if (layoutDirection == LayoutDirection.Rtl) 69.dp.toPx() else size.width - 69.dp.toPx(), size.height * .5f)
            (0..6).forEach { i ->
                drawCircle(Color.White.copy(alpha = if (i == 0) .3f else .14f - i * .016f), radius + (i * 15).dp.toPx(), center, style = Stroke(1.dp.toPx()))
            }
            drawCircle(Color.White.copy(.12f), radius + 5.dp.toPx(), center)
            for (i in 0..8) {
                val y = size.height * .92f + i * 3.dp.toPx()
                val path = Path().apply {
                    moveTo(-20f, y)
                    cubicTo(size.width * .19f, y + 15.dp.toPx(), size.width * .48f, y - 48.dp.toPx(), size.width + 35f, y - 8.dp.toPx())
                }
                drawPath(path, Color.White.copy(.08f), style = Stroke(.7.dp.toPx()))
            }
        }
        Row(Modifier.fillMaxWidth().heightIn(min = 163.dp).padding(start = 23.dp, end = 28.dp, top = 20.dp, bottom = 20.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(7.dp).background(if (on) mint else Color.White.copy(.7f), CircleShape))
                    Space(7)
                    Text(tr("system_vpn"), color = Color.White.copy(.88f), fontWeight = FontWeight.Medium, fontSize = 13.sp)
                }
                Gap(8)
                BasicText(
                    text = title,
                    modifier = Modifier.padding(end = 12.dp),
                    autoSize = ConnectionTitleSize,
                    style = LocalTextStyle.current.copy(
                        color = Color.White, fontSize = 32.sp, fontWeight = FontWeight.Bold,
                        lineHeight = 1.22.em
                    )
                )
                Gap(5)
                Label(description, color = Color.White.copy(.9f), size = 13, lines = 4)
            }
            Space(5)
            Box(Modifier.size(82.dp).clip(CircleShape).background(Color.White)
                .clickable(enabled = l.phase != Phase.Stopping, role = Role.Button, onClick = click)
                .semantics { contentDescription = when {
                    on -> tr("vpn_off"); changing -> tr("cancel_connection"); p == null -> tr("import_profile"); else -> tr("vpn_on")
                } }, contentAlignment = Alignment.Center) {
                if (changing) CircularProgressIndicator(Modifier.size(60.dp), color = blue, strokeWidth = 2.dp)
                Glyph(if (changing) Symbol.Close else Symbol.Power, if (on) Color(0xff007766) else blue, if (changing) 28 else 39, width = 2.2f)
            }
        }
    }
}

@Composable private fun Traffic(l: Live, connections: () -> Unit) {
    val down = colors.primary
    val up = good
    val line = colors.outlineVariant
    Panel(inset = 17, click = connections) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Title(tr("traffic"), Modifier.weight(1f), lines = 2)
            Label(tr("connection_count", l.count), Modifier.widthIn(max = 150.dp), size = 13); Space(4); Glyph(Symbol.Next, muted, 15)
        }
        Gap(14)
        Row {
            listOf(true, false).forEach { download ->
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Glyph(if (download) Symbol.Download else Symbol.Up, if (download) down else up, 17, width = 2.3f)
                        Space(4)
                        Title(metric("${bytes(if (download) l.down else l.up)}/s"), size = 18)
                    }
                    Gap(4)
                    Label(if (download) tr("down", bytes(l.download)) else tr("up", bytes(l.upload)))
                }
            }
        }
        Gap(11)
        Canvas(Modifier.fillMaxWidth().height(56.dp)) {
            for (i in 0..2) drawLine(line, Offset(0f, i * size.height / 2f), Offset(size.width, i * size.height / 2f), .65.dp.toPx())
            val scale = max(1024L, l.history.maxOfOrNull { max(it.up, it.down) } ?: 0L)
            for (isDown in listOf(false, true)) {
                val tint = if (isDown) down else up
                val chart = Path()
                val step = size.width / 47f
                var prevY = size.height
                chart.moveTo(0f, prevY)
                for (i in 0..47) {
                    val sample = l.history.getOrNull(i - (48 - l.history.size))
                    val value = if (isDown) sample?.down else sample?.up
                    val y = size.height * (1f - .94f * (value ?: 0L).toFloat() / scale)
                    val x = i * step
                    if (i == 0) chart.moveTo(0f, y)
                    else chart.cubicTo(x - step / 2, prevY, x - step / 2, y, x, y)
                    prevY = y
                }
                drawPath(chart, tint.copy(if (l.phase == Phase.On) .94f else .32f), style = Stroke(1.7.dp.toPx(), cap = StrokeCap.Round))
                chart.lineTo(size.width, size.height); chart.lineTo(0f, size.height); chart.close()
                drawPath(chart, Brush.verticalGradient(listOf(tint.copy(.21f), tint.copy(.02f))))
            }
        }
    }
}
