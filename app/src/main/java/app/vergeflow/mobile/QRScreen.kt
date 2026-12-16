// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.provider.Settings as OSSettings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.*
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import androidx.lifecycle.*
import androidx.lifecycle.compose.*
import kotlinx.coroutines.*

@Composable internal fun QRScreen(app: FlowApp, profile: Profile?, close: () -> Unit) {
    var pending by remember { mutableStateOf<QRTarget?>(null) }
    val busy by app.busy.collectAsStateWithLifecycle()
    val back = {
        if (pending == null) close()
        else if (busy.isBlank()) { app.problem.value = null; pending = null }
    }
    Dialog(onDismissRequest = back, properties = DialogProperties(
        usePlatformDefaultWidth = false, decorFitsSystemWindows = false,
        securePolicy = SecureFlagPolicy.SecureOn, dismissOnClickOutside = false)) {
        if (profile != null && !profile.remote) NodeShare(app, profile, close)
        else if (profile != null) QRShareScreen(profile.label, profile.url, false, close)
        else QRScanScreen(app, pending, { pending = it }, back)
    }
}

@Composable private fun QRHeader(title: String, back: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(horizontal = 6.dp)) {
        Box(Modifier.align(Alignment.CenterStart)) { Tool(Symbol.Back, tr("back"), Color.White, back) }
        Text(title, Modifier.align(Alignment.Center).padding(horizontal = 48.dp, vertical = 8.dp),
            color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 20.sp,
            lineHeight = 24.sp, textAlign = TextAlign.Center)
    }
}

@Composable internal fun QRShareScreen(label: String, raw: String, localNode: Boolean, close: () -> Unit) {
    val context = LocalContext.current
    val heading = tr(if (localNode) "node_share" else "qr_share")
    val scope = rememberCoroutineScope()
    var image by remember(raw) { mutableStateOf<Bitmap?>(null) }
    var issue by remember(raw) { mutableStateOf("") }
    var writing by remember { mutableStateOf(false) }
    LaunchedEffect(raw) {
        image = withContext(Dispatchers.Default) { runCatching { renderQR(context, raw, localNode) }.getOrNull() }
        if (image == null) issue = if (raw.toByteArray().size > 2900) "qr_long" else "qr_invalid"
    }
    fun export(save: Boolean) {
        val png = image ?: return
        if (writing) return
        writing = true
        issue = ""
        scope.launch {
            try {
                if (save) {
                    withContext(Dispatchers.IO) { saveQR(context, png) }
                    issue = "qr_saved"
                } else {
                    val intent = withContext(Dispatchers.Default) { QRImageProvider.share(png) }
                    context.startActivity(intent)
                }
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { issue = "failed" }
            finally { writing = false }
        }
    }
    Box(Modifier.fillMaxSize().background(colors.background), contentAlignment = Alignment.TopCenter) {
        Canvas(Modifier.fillMaxWidth().fillMaxHeight(.45f)
            .clip(RoundedCornerShape(bottomStart = 36.dp, bottomEnd = 36.dp))
            .background(Brush.linearGradient(flowGradient))) {
            repeat(18) {
                drawCircle(Color.White.copy(.09f), (62 + it * 19).dp.toPx(),
                    Offset(size.width*.85f, size.height*.35f), style = Stroke(1.dp.toPx()))
            }
        }
        Column(Modifier.safeDrawingPadding().widthIn(max = 490.dp).fillMaxSize()
            .verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
            QRHeader(heading, close)
            Gap(12)
            Column(Modifier.padding(horizontal = 22.dp).fillMaxWidth()
                .background(colors.surface, RoundedCornerShape(26.dp)).padding(horizontal = 18.dp, vertical = 22.dp),
                horizontalAlignment = Alignment.CenterHorizontally) {
                Title(label, size = 22, lines = 2)
                Gap(6)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Glyph(if (localNode) Symbol.Nodes else Symbol.Globe, muted, 15); Space(6)
                    val subtitle = if (localNode) remember(raw) {
                        val uri = raw.toUri()
                        listOfNotNull("VLESS", uri.getQueryParameter("security")?.takeUnless { it == "none" }?.uppercase(),
                            uri.getQueryParameter("type")?.uppercase()).joinToString("  ·  ")
                    } else SubscriptionQR.origin(raw).substringAfter("://")
                    Text(subtitle, color = muted,
                        fontSize = 14.sp, style = TextStyle(textDirection = TextDirection.Ltr))
                }
                Gap(14)
                Box(Modifier.widthIn(max = 332.dp).fillMaxWidth().aspectRatio(1f)
                    .background(Color.White, RoundedCornerShape(13.dp)), contentAlignment = Alignment.Center) {
                    val qr = image
                    if (qr != null) Image(qr.asImageBitmap(), heading, Modifier.fillMaxSize(),
                        filterQuality = FilterQuality.None)
                    else if (issue.isBlank()) CircularProgressIndicator(color = blue)
                    else Glyph(Symbol.QR, blue, 70)
                }
                if (image != null) {
                    Gap(12)
                    Text(tr(if (localNode) "node_caption" else "qr_caption"), textAlign = TextAlign.Center, color = colors.onSurface,
                        fontSize = 14.sp, lineHeight = 20.sp)
                }
                if (localNode) {
                    Gap(6)
                    TextButton(onClick = {
                        issue = try { copyNode(context, raw); "node_copied" }
                        catch (_: Exception) { "failed" }
                    }) {
                        Glyph(Symbol.Clipboard, colors.primary, 17); Space(6)
                        CompactLabel(tr("node_copy"), colors.primary, lines = 2, center = true)
                    }
                }
            }
            Row(Modifier.padding(start = 30.dp, end = 30.dp, top = 19.dp), verticalAlignment = Alignment.Top) {
                Glyph(Symbol.Shield, muted, 17); Space(6); Label(tr(if (localNode) "node_private" else "qr_private"), size = 13, lines = 6)
            }
            if (issue.isNotEmpty()) {
                Gap()
                Label(tr(issue), Modifier.padding(horizontal = 24.dp), if (issue == "qr_saved" || issue == "node_copied") good else colors.error, 14, 6)
            }
            Spacer(Modifier.weight(1f).heightIn(min = 16.dp))
            val enabled = image != null && !writing
            Row(Modifier.fillMaxWidth().padding(horizontal = 22.dp, vertical = 24.dp)
                .height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                @Composable fun RowScope.option(save: Boolean) {
                    val tint = if (save) colors.primary else colors.onPrimary
                    Row(Modifier.weight(if (save) 1f else 1.16f).fillMaxHeight().heightIn(min = 54.dp)
                        .clip(RoundedCornerShape(16.dp)).background(if (save) colors.surface else colors.primary)
                        .clickable(enabled = enabled) { export(save) }.padding(9.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
                        Glyph(if (save) Symbol.Download else Symbol.Share, tint, 20); Space(6)
                        CompactLabel(tr(if (save) "qr_save" else "qr_send"), tint, size = 15, lines = 3, center = true)
                    }
                }
                option(true); option(false)
            }
        }
    }
}

@Composable private fun QRScanScreen(app: FlowApp, pending: QRTarget?, accept: (QRTarget) -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val owner = androidx.lifecycle.compose.LocalLifecycleOwner.current
    fun granted() = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    var allowed by remember { mutableStateOf(granted()) }
    var requested by rememberSaveable { mutableStateOf(false) }
    var ready by remember { mutableStateOf(owner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) }
    var unavailable by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf(false) }
    var invalid by remember { mutableStateOf(false) }
    var torch by remember { mutableStateOf(false) }
    var flash by remember { mutableStateOf(false) }
    fun receive(raw: String?) {
        torch = false
        if (pending != null) return
        picking = true
        scope.launch {
            try {
                val target = when {
                    raw == null -> null
                    raw.startsWith("vless://") -> readNodeCode(raw)
                    else -> SubscriptionQR.parse(raw)?.let { QRTarget(it) }
                }
                invalid = target == null
                if (target != null) {
                    app.problem.value = null
                    accept(target)
                }
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { invalid = true }
            finally { picking = false }
        }
    }
    val permission = rememberLauncherForActivityResult(RequestPermission()) { allowed = it }
    val picker = rememberLauncherForActivityResult(PickVisualMedia()) { uri ->
        if (uri == null) picking = false
        else scope.launch {
            picking = true
            val result = withContext(Dispatchers.IO) { runCatching { readQRImage(context, uri) }.getOrNull() }
            receive(result)
        }
    }
    LaunchedEffect(Unit) {
        if (!allowed && !requested) {
            requested = true
            permission.launch(Manifest.permission.CAMERA)
        }
    }
    LifecycleResumeEffect(Unit, lifecycleOwner = owner) {
        allowed = granted()
        unavailable = false
        ready = true
        onPauseOrDispose { ready = false; torch = false }
    }
    val active = allowed && ready && !unavailable && !invalid && pending == null && !picking
    Box(Modifier.fillMaxSize().background(Color(0xff10172b)), contentAlignment = Alignment.Center) {
        if (active) QRCamera(torch, { flash = it }, { unavailable = true; torch = false }, { receive(it) })
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(
            Color.Black.copy(.55f), Color.Transparent, Color.Transparent, Color.Black.copy(.65f)))))
        Column(Modifier.safeDrawingPadding().fillMaxSize()
            .then(if (pending != null) Modifier.clearAndSetSemantics {} else Modifier),
            horizontalAlignment = Alignment.CenterHorizontally) {
            QRHeader(tr("qr_scan"), back)
            Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 24.dp), contentAlignment = Alignment.Center) {
                when {
                    // A usable photo can arrive without camera access. Keep a static
                    // frame under the review sheet, never a stale camera error.
                    pending != null -> Finder(Modifier.widthIn(max = 344.dp).fillMaxWidth(.92f).aspectRatio(1f), paused = true)
                    picking -> CircularProgressIndicator(color = Color.White)
                    invalid || !allowed || unavailable -> Column(Modifier.verticalScroll(rememberScrollState()),
                        horizontalAlignment = Alignment.CenterHorizontally) {
                        Glyph(Symbol.Scan, Color.White, 60)
                        Gap(18)
                        Text(tr(if (invalid) "qr_invalid" else "qr_camera"), color = Color.White,
                            textAlign = TextAlign.Center, lineHeight = 23.sp)
                        Gap(18)
                        if (invalid || allowed) Primary(tr("qr_rescan"), icon = Symbol.Scan) {
                            invalid = false; unavailable = false
                        } else Primary(tr("settings"), icon = Symbol.Settings) {
                            context.startActivity(Intent(OSSettings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", context.packageName, null)))
                        }
                    }
                    else -> Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Finder(Modifier.weight(1f, fill = false).widthIn(max = 344.dp).fillMaxWidth(.92f).aspectRatio(1f))
                        Gap(18)
                        Text(tr("qr_frame"), color = Color.White, textAlign = TextAlign.Center, lineHeight = 23.sp)
                    }
                }
            }
            Row(Modifier.widthIn(max = 390.dp).fillMaxWidth().padding(top = 14.dp, bottom = 24.dp)) {
                @Composable fun RowScope.action(icon: Symbol, title: String, enabled: Boolean, on: Boolean, click: () -> Unit) {
                    val tint = if (enabled) Color.White else Color.White.copy(.42f)
                    Column(Modifier.weight(1f).clickable(enabled = enabled, onClick = click).padding(horizontal = 6.dp),
                        horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(Modifier.size(58.dp).background(if (on) blue else tint.copy(alpha = tint.alpha*.17f), CircleShape)
                            .border(.7.dp, tint.copy(alpha = tint.alpha*.25f), CircleShape), contentAlignment = Alignment.Center) {
                            Glyph(icon, tint, 27)
                        }
                        Gap(6); CompactLabel(title, tint, center = true)
                    }
                }
                action(Symbol.Light, tr("qr_light"), active && flash, torch) { torch = !torch }
                action(Symbol.Photo, tr("qr_album"), !picking, false) {
                    torch = false
                    picking = true
                    try { picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly)) }
                    catch (_: Exception) { picking = false; invalid = true }
                }
            }
        }
        if (pending != null) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(.55f)).clearAndSetSemantics {}.clickable(
                interactionSource = null, indication = null, onClick = back))
            QRConfirm(app, pending, Modifier.align(Alignment.BottomCenter), back)
        }
    }
}

@Composable private fun Finder(modifier: Modifier, paused: Boolean = false) {
    val height = if (paused) null else rememberInfiniteTransition(label = "scanner")
        .animateFloat(.18f, .82f, infiniteRepeatable(tween(2000), RepeatMode.Reverse), label = "line")
    Canvas(modifier) {
        val length = 22.dp.toPx()
        val width = 3.dp.toPx()
        repeat(4) { i ->
            rotate(90f * i) {
                val corner = Path().apply { moveTo(0f, length); lineTo(0f, length*.3f)
                    quadraticTo(0f, 0f, length*.3f, 0f); lineTo(length, 0f) }
                drawPath(corner, Color.White, style = Stroke(width, cap = StrokeCap.Round))
            }
        }
        val y = size.height * (height?.value ?: return@Canvas)
        val glow = 14.dp.toPx()
        drawRect(Brush.verticalGradient(listOf(Color.Transparent, Color(0x553e70ff), Color.Transparent), y-glow, y+glow),
            Offset(0f,y-glow), Size(size.width, 2*glow))
        drawLine(Color(0xff7098ff), Offset(0f,y), Offset(size.width,y), 2.dp.toPx())
    }
}

@Composable private fun QRConfirm(app: FlowApp, target: QRTarget, modifier: Modifier, back: () -> Unit) {
    val url = target.raw
    var name by remember(url) { mutableStateOf(target.name.takeUnless { "://" in it }.orEmpty().take(60)) }
    var reveal by remember(url) { mutableStateOf(false) }
    val issue by app.problem.collectAsStateWithLifecycle()
    val busy by app.busy.collectAsStateWithLifecycle()
    val focus = LocalFocusManager.current
    val enabled = busy.isEmpty()
    LifecycleResumeEffect(url) { onPauseOrDispose { reveal = false } }
    Column(modifier.statusBarsPadding().imePadding().widthIn(max = 540.dp).fillMaxWidth()
        .background(colors.surface, RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp))
        .navigationBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 23.dp, vertical = 11.dp)) {
        Box(Modifier.align(Alignment.CenterHorizontally).size(40.dp,4.dp).background(colors.outlineVariant, CircleShape))
        Gap(7)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Title(tr(if (target.local) "node_add" else "qr_confirm_title"), Modifier.weight(1f), size = 21, lines = 3)
            Tool(Symbol.Close, tr("close"), muted, back)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Glyph(Symbol.Check, good, 17); Space(6); Label(if (target.local) "VLESS  ·  " + tr("local") else tr("qr_found"), color = good, size = 14, lines = 3)
        }
        Gap(18)
        Title(tr(if (target.local) "node_link" else "address"), size = 13, lines = 2)
        Gap(7)
        Row(Modifier.fillMaxWidth().background(colors.background, RoundedCornerShape(14.dp)).padding(start = 12.dp, end = 3.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Glyph(Symbol.Lock, muted, 16); Space(8)
            Text(if (reveal) url else target.masked,
                Modifier.weight(1f).heightIn(max = 180.dp).verticalScroll(rememberScrollState()).padding(vertical = 14.dp),
                color = colors.onSurface, fontSize = 14.sp, lineHeight = 19.sp, style = TextStyle(textDirection = TextDirection.Ltr))
            Tool(Symbol.Eye, tr(if (reveal) "hide" else "show"), colors.primary) { reveal = !reveal }
        }
        Gap(12)
        Field(name, tr("optional_name")) { if (enabled && "://" !in it) name = it.take(60) }
        Gap(14); Label(tr(if (target.local) "node_review" else "qr_review"), size = 13, lines = 5)
        issue?.let { Gap(9); Label(it.text, color = colors.error, size = 14, lines = 6) }
        Gap(16)
        Primary(tr(if (enabled) "qr_confirm" else busy), Modifier.fillMaxWidth(), enabled = enabled) {
            focus.clearFocus(); reveal = false
            if (target.local) app.add(name.trim(), "", url) else app.add(name.trim(), url, "")
        }
        TextButton(back, Modifier.fillMaxWidth(), enabled = enabled) {
            Glyph(Symbol.Scan, colors.primary, 18); Space(6); CompactLabel(tr("qr_rescan"), colors.primary)
        }
    }
}
