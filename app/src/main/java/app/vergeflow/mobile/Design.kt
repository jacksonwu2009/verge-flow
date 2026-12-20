// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.modifiers.TextAutoSizeLayoutScope
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.material.ripple.RippleAlpha
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*

// Buttons and icon buttons use Material's own ripple. The custom navigation,
// cards and selectable rows inherit LocalIndication. Both paths must agree.
// Keyboard navigation retains a focus cue without any touch-press effect.
@OptIn(ExperimentalMaterial3Api::class)
@Composable internal fun FlowTheme(dark: Boolean, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (dark) night else day) {
        val keyboard = LocalInputModeManager.current.inputMode == InputMode.Keyboard
        val focusOnly = remember {
            RippleConfiguration(rippleAlpha = RippleAlpha(
                pressedAlpha = 0f, draggedAlpha = 0f, hoveredAlpha = 0f, focusedAlpha = .12f
            ))
        }
        CompositionLocalProvider(
            LocalRippleConfiguration provides if (keyboard) focusOnly else null,
            LocalIndication provides ripple(),
            content = content
        )
    }
}

internal val blue = Color(0xff4356db)
internal val mint = Color(0xff75ffe0)
internal val flowGradient = listOf(Color(0xff3847c5), Color(0xff4b60e7), Color(0xff5381f5))
internal val day = lightColorScheme(primary = blue, onPrimary = Color.White, primaryContainer = Color(0xffe8edff),
    onPrimaryContainer = Color(0xff3244bd), background = Color(0xfff4f6fb), surface = Color.White,
    surfaceContainer = Color(0xffeef1f8), surfaceVariant = Color(0xffeef1f8), onSurface = Color(0xff161f37),
    onBackground = Color(0xff161f37), onSurfaceVariant = Color(0xff66718c), outline = Color(0xff8993ae),
    outlineVariant = Color(0xffe4e8f2), error = Color(0xffbd394d), surfaceTint = Color.Transparent)
internal val night = darkColorScheme(primary = Color(0xffadbaff), onPrimary = Color(0xff11216f),
    primaryContainer = Color(0xff293662), onPrimaryContainer = Color(0xffcbd5ff),
    background = Color(0xff0e1321), surface = Color(0xff191f32), surfaceContainer = Color(0xff242d42),
    surfaceVariant = Color(0xff242d42), onSurface = Color(0xffedf0ff), onBackground = Color(0xffedf0ff),
    onSurfaceVariant = Color(0xffa4afc9), outlineVariant = Color(0xff2c354b), error = Color(0xffffa1ac),
    surfaceTint = Color.Transparent)
internal val colors: ColorScheme @Composable get() = MaterialTheme.colorScheme
internal val muted: Color @Composable get() = colors.onSurfaceVariant
internal val good: Color @Composable get() = if (colors.surface.luminance() > .4f) Color(0xff00886c) else Color(0xff61dfb8)
internal val warn: Color @Composable get() = if (colors.surface.luminance() > .4f) Color(0xffae610c) else Color(0xffffc371)
internal val shape = RoundedCornerShape(22.dp)
internal enum class Symbol(val path: String) {
    Home("M3,10 L12,3 L21,10 V19 Q21,21 19,21 H15 V14 H9 V21 H5 Q3,21 3,19 Z"),
    Nodes("M10,5 a2,2 0,1 0,4 0 a2,2 0,1 0,-4 0 M3,18 a2,2 0,1 0,4 0 a2,2 0,1 0,-4 0 M17,18 a2,2 0,1 0,4 0 a2,2 0,1 0,-4 0 M12,7 V11 M5,16 V13 Q5,11 7,11 H17 Q19,11 19,13 V16"),
    Files("M3,7 Q3,5 5,5 H10 L12,7 H19 Q21,7 21,9 V18 Q21,20 19,20 H5 Q3,20 3,18 Z M3,10 H21"),
    Settings("M12,3 L20,7.5 V16.5 L12,21 L4,16.5 V7.5 Z M8.7,12 a3.3,3.3 0,1 0,6.6 0 a3.3,3.3 0,1 0,-6.6 0"),
    Add("M5,12 H19 M12,5 V19"),
    Back("M19,12 H4 M11,5 L4,12 L11,19"),
    Next("M9,5 L16,12 L9,19"),
    Down("M5,9 L12,16 L19,9"),
    Close("M5,5 L19,19 M19,5 L5,19"),
    Check("M4,12 L9,17 L20,6"),
    Power("M12,3 V11 M6.6,5.8 A8.3,8.3 0,1,0 17.4,5.8"),
    Rule("M9,5 H20 M9,12 H20 M9,19 H20 M3,5 H4 M3,12 H4 M3,19 H4"),
    Globe("M3,12 a9,9 0,1 0,18 0 a9,9 0,1 0,-18 0 M3,12 H21 M12,3 C6.6,8 6.6,16 12,21 C17.4,16 17.4,8 12,3"),
    Direct("M4,18 L18,4 M8,4 H18 V14"),
    Up("M12,20 V4 M6,10 L12,4 L18,10"),
    Download("M12,4 V20 M6,14 L12,20 L18,14"),
    Graph("M2,13 H7 L10,4 L14,20 L17,11 H22"),
    History("M3,10 A9,9 0,1,1 5,17 M3,4 V10 H9 M12,7 V12 L15,14"),
    Test("M4,18 A9.3,9.3 0,1,1 20,18 H4 M12,15 L16,9 M7,10 L8,11 M12,7 V8"),
    More("M4,12 h0.5 M11.75,12 h0.5 M19,12 h0.5"),
    Refresh("M20,10 A8,8 0,0,0 5,8 M20,4 V10 H14 M4,14 A8,8 0,0,0 19,16 M4,20 V14 H10"),
    Edit("M4,16 L16,4 Q17,3 18,4 L20,6 Q21,7 20,8 L8,20 L3,21 Z M14,6 L18,10"),
    Delete("M3,6 H21 M9,6 V3 H15 V6 M6,7 L7,20 H17 L18,7 M10,10 V16 M14,10 V16"),
    Search("M3,10 a7,7 0,1 0,14 0 a7,7 0,1 0,-14 0 M15,15 L21,21"),
    Link("M9,14 L15,8 M8,8 L6,10 C0,16 8,24 14,18 L16,16 M8,8 L10,6 C16,0 24,8 18,14 L16,16"),
    File("M5,4 Q5,3 7,3 H14 L19,8 V20 Q19,21 17,21 H7 Q5,21 5,19 Z M13,3 V9 H19 M8,13 H15 M8,17 H13"),
    Clipboard("M9,6 H7 Q5,6 5,8 V19 Q5,21 7,21 H17 Q19,21 19,19 V8 Q19,6 17,6 H15 M9,4 Q9,3 10,3 H14 Q15,3 15,4 V7 H9 Z M9,12 H15 M9,16 H13"),
    Shield("M12,3 L20,6 V11 Q20,18 12,21 Q4,18 4,11 V6 Z M8,12 L11,15 L16,9"),
    Apps("M4,4 H10 V10 H4 Z M14,4 H20 V10 H14 Z M4,14 H10 V20 H4 Z M14,14 H20 V20 H14 Z"),
    Moon("M20,15 A9,9 0,1,1 9,4 Q7,17 20,15 Z"),
    Info("M3,12 a9,9 0,1 0,18 0 a9,9 0,1 0,-18 0 M12,11 V16 M12,7 V7.5"),
    Sort("M6,4 V20 M3,17 L6,20 L9,17 M12,6 H21 M12,12 H18 M12,18 H15"),
    Time("M3,12 a9,9 0,1 0,18 0 a9,9 0,1 0,-18 0 M12,7 V12 L15.5,14.5"),
    Signal("M4,18 V16 M9,18 V12 M14,18 V8 M19,18 V4"),
    Lock("M5,10 H19 V20 H5 Z M8,10 V7 A4,4 0,0,1 16,7 V10 M12,14 V16"),
    Scan("M3,8 V5 Q3,3 5,3 H9 M15,3 H19 Q21,3 21,5 V8 M21,16 V19 Q21,21 19,21 H15 M9,21 H5 Q3,21 3,19 V16 M3,12 H21"),
    QR("M3,3 H9 V9 H3 Z M15,3 H21 V9 H15 Z M3,15 H9 V21 H3 Z M15,15 H17 V17 M21,15 V18 H19 M15,19 V21 H17 M21,21 H20"),
    Share("M3,12 a3,3 0,1 0,6 0 a3,3 0,1 0,-6 0 M15,5 a3,3 0,1 0,6 0 a3,3 0,1 0,-6 0 M15,19 a3,3 0,1 0,6 0 a3,3 0,1 0,-6 0 M9,10.5 L15,6.5 M9,13.5 L15,17.5"),
    Photo("M5,3 H19 Q21,3 21,5 V19 Q21,21 19,21 H5 Q3,21 3,19 V5 Q3,3 5,3 M3,16 L9,10 L15,16 L18,13 L21,16 M14,8 a1.45,1.45 0,1 0,2.9 0 a1.45,1.45 0,1 0,-2.9 0"),
    Light("M6,3 H18 V8 L15,12 V20 Q15,21 14,21 H10 Q9,21 9,20 V12 L6,8 Z M6,7 H18 M12,14 V16"),
    Eye("M2,12 Q12,-3 22,12 Q12,27 2,12 Z M9,12 a3,3 0,1 0,6 0 a3,3 0,1 0,-6 0")
}

@Composable internal fun Glyph(s: Symbol, tint: Color = colors.onSurface, size: Int = 22, label: String? = null, width: Float = 1.8f) {
    val p = remember(s) { PathParser().parsePathString(s.path).toPath() }
    val flip = Translations.current.rtl && (s == Symbol.Back || s == Symbol.Next)
    Canvas(Modifier.size(size.dp).graphicsLayer { scaleX = if (flip) -1f else 1f }.then(if (label == null) Modifier else Modifier.semantics { contentDescription = label })) {
        scale(this.size.width / 24f, this.size.height / 24f, Offset.Zero) {
            drawPath(p, tint, style = Stroke(if (s == Symbol.More) 3.3f else width, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}
@Composable internal fun Logo(size: Int = 34) = Box(Modifier.size(size.dp)
    .background(Brush.linearGradient(flowGradient), RoundedCornerShape((size * .29f).dp)), contentAlignment = Alignment.Center) {
    Image(androidx.compose.ui.res.painterResource(R.drawable.ic_flow), null, Modifier.fillMaxSize())
}
@Composable internal fun Tool(s: Symbol, label: String, tint: Color = colors.onSurface, click: () -> Unit) {
    IconButton(onClick = click, modifier = Modifier.size(44.dp)) { Glyph(s, tint, label = label) }
}
@Composable internal fun BoxIcon(s: Symbol, tint: Color = colors.primary, bg: Color = colors.primaryContainer, size: Int = 42) {
    Box(Modifier.size(size.dp).background(bg, RoundedCornerShape((size / 3).dp)), contentAlignment = Alignment.Center) {
        Glyph(s, tint, size / 2)
    }
}
@Composable internal fun Panel(modifier: Modifier = Modifier, inset: Int = 16, click: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().clip(shape).background(colors.surface)
        .then(if (click != null) Modifier.clickable(onClick = click) else Modifier).padding(inset.dp), content = content)
}
@Composable internal fun Label(text: String, modifier: Modifier = Modifier, color: Color = muted, size: Int = 12, lines: Int = 2) {
    Text(text, modifier, color = color, fontSize = size.sp, lineHeight = (size + 6).sp, maxLines = lines, overflow = TextOverflow.Ellipsis)
}
@Composable internal fun Title(text: String, modifier: Modifier = Modifier, size: Int = 16, color: Color = colors.onSurface, lines: Int = 1) {
    Text(text, modifier, fontSize = size.sp, fontWeight = FontWeight.SemiBold, color = color, lineHeight = (size + 6).sp,
        maxLines = lines, overflow = TextOverflow.Ellipsis)
}
@Composable internal fun Gap(n: Int = 12) { Spacer(Modifier.height(n.dp)) }
@Composable internal fun Space(n: Int = 12) { Spacer(Modifier.width(n.dp)) }
@Composable internal fun Tag(value: String, color: Color = colors.primary) {
    Label(value, Modifier.background(color.copy(alpha = .1f), RoundedCornerShape(8.dp))
        .padding(horizontal = 8.dp, vertical = 4.dp), color, 11, 1)
}
@Composable internal fun RowItem(icon: Symbol, text: String, modifier: Modifier = Modifier,
    hint: String = "", click: (() -> Unit)? = null, color: Color = colors.onSurface,
    right: @Composable () -> Unit = { if (click != null) Glyph(Symbol.Next, muted, 16) }) {
    Row(modifier.fillMaxWidth().then(if (click != null) Modifier.clickable(onClick = click) else Modifier)
        .heightIn(min = 58.dp).padding(horizontal = 16.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically) {
        Glyph(icon, if (color != colors.onSurface) color else colors.primary, 21)
        Space()
        Column(Modifier.weight(1f)) {
            Title(text, size = 15, color = color, lines = 2)
            if (hint.isNotBlank()) Label(hint, lines = 3)
        }
        Space(6)
        right()
    }
}
@Composable internal fun Line() { HorizontalDivider(Modifier.padding(horizontal = 16.dp), thickness = .7.dp, color = colors.outlineVariant) }
@Composable internal fun Heading(text: String) { Label(text, Modifier.padding(start = 6.dp, top = 5.dp, bottom = 7.dp), size = 13) }
@Composable internal fun Primary(text: String, modifier: Modifier = Modifier, icon: Symbol? = null, enabled: Boolean = true, action: () -> Unit) {
    Button(onClick = action, enabled = enabled, modifier = modifier.heightIn(min = 48.dp), shape = RoundedCornerShape(16.dp)) {
        if (icon != null) { Glyph(icon, LocalContentColor.current, 19); Space(6) }
        Text(text, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 2,
            lineHeight = 18.sp, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}
// Width is measured in the current typeface and font scale. Counting code
// units fails on combined glyphs and may strand a syllable on a second line.
private data class LabelScale(val largest: Int, val smallest: Int) : TextAutoSize {
    override fun TextAutoSizeLayoutScope.getFontSize(constraints: Constraints, text: AnnotatedString): TextUnit {
        var best = smallest
        var bestLines = Int.MAX_VALUE
        for (size in largest downTo smallest) {
            val layout = performLayout(constraints, text, size.sp)
            if (layout.hasVisualOverflow || layout.isLineEllipsized(layout.lineCount - 1)) continue
            if (layout.lineCount == 1) return size.sp
            if (layout.lineCount < bestLines) {
                best = size
                bestLines = layout.lineCount
            }
            val firstBreak = layout.getLineEnd(0)
            if (layout.lineCount == 2 && firstBreak in 1 until text.length &&
                (text[firstBreak - 1].isWhitespace() || text[firstBreak].isWhitespace())) {
                best = size
                break
            }
        }
        return best.sp
    }
}

@Composable internal fun CompactLabel(
    value: String, tint: Color = colors.onSurface,
    size: Int = 14, minimum: Int = 12, lines: Int = 2,
    center: Boolean = false, weight: FontWeight = FontWeight.SemiBold
) {
    val scale = remember(size, minimum) { LabelScale(size, minimum) }
    BasicText(text = value, autoSize = scale, maxLines = lines, overflow = TextOverflow.Ellipsis,
        style = LocalTextStyle.current.copy(
            fontSize = size.sp, fontWeight = weight, color = tint,
            textAlign = if (center) TextAlign.Center else TextAlign.Start,
            lineHeight = (size + 4).sp
        ))
}

@Composable internal fun Segments(values: List<Pair<String,String>>, current: String, icons: List<Symbol> = emptyList(), select: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().background(colors.surfaceContainer, RoundedCornerShape(16.dp)).padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        values.forEachIndexed { index, pair ->
            val active = current == pair.first
            val tint = if (active) colors.primary else muted
            Row(Modifier.weight(1f).clip(RoundedCornerShape(13.dp)).background(if (active) colors.surface else Color.Transparent)
                .clickable(role = Role.Tab) { select(pair.first) }.semantics { selected = active }
                .heightIn(min = 42.dp).padding(vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
                icons.getOrNull(index)?.let { Glyph(it, tint, 17); Space(5) }
                CompactLabel(pair.second, tint, minimum = 11, center = true)
            }
        }
    }
}
// On short windows, make room for the search field and at least one result.
// Keep the field itself outside the animation to retain the input session.
@OptIn(ExperimentalLayoutApi::class)
@Composable internal fun CollapsibleSearchHeader(minHeight: Dp, content: @Composable ColumnScope.() -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        AnimatedVisibility(
            visible = !WindowInsets.isImeVisible || maxHeight >= minHeight,
            enter = expandVertically(tween(150), expandFrom = Alignment.Top),
            exit = shrinkVertically(tween(150), shrinkTowards = Alignment.Top)
        ) { Column(content = content) }
    }
}

@Composable internal fun SearchBox(value: String, placeholder: String, change: (String) -> Unit) {
    OutlinedTextField(value, change, modifier = Modifier.fillMaxWidth(), leadingIcon = { Glyph(Symbol.Search, muted, 19) },
        trailingIcon = { if (value.isNotEmpty()) Tool(Symbol.Close, tr("clear"), muted) { change("") } },
        singleLine = true, keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        placeholder = { Label(placeholder, size = 14) }, shape = RoundedCornerShape(17.dp),
        colors = OutlinedTextFieldDefaults.colors(unfocusedContainerColor = colors.surface, focusedContainerColor = colors.surface,
            unfocusedBorderColor = Color.Transparent))
}
