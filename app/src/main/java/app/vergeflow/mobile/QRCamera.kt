// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.os.SystemClock
import android.util.Size
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.Observer
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.PlanarYUVLuminanceSource
import java.util.concurrent.Executors

// Reuse the luminance plane and ignore the UV planes. Restrict the search to
// the centre so an unrelated nearby code cannot win over the one in the guide.
private class QRAnalyzer(private val found: (String) -> Unit) : ImageAnalysis.Analyzer {
    private var last = 0L
    private var buffer = ByteArray(0)
    override fun analyze(image: ImageProxy) {
        try {
            val now = SystemClock.elapsedRealtime()
            if (now - last < 170) return
            last = now
            val plane = image.planes.first()
            if (plane.pixelStride != 1) return
            val length = plane.rowStride * image.height
            if (buffer.size < length) buffer = ByteArray(length)
            val src = plane.buffer.duplicate()
            src.get(buffer, 0, minOf(src.remaining(), length))
            val side = minOf(image.width, image.height)
            val y = PlanarYUVLuminanceSource(buffer, plane.rowStride, image.height,
                (image.width-side)/2, (image.height-side)/2, side, side, false)
            SubscriptionQR.decode(y)?.let(found)
        } catch (_: RuntimeException) {
            // A camera can close while a frame is in flight.
        } finally { image.close() }
    }
}

@Composable internal fun QRCamera(torch: Boolean, available: (Boolean) -> Unit, error: () -> Unit, found: (String) -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val view = remember(context) { PreviewView(context).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE } }
    val main = remember(context) { ContextCompat.getMainExecutor(context) }
    val onCode by rememberUpdatedState(found)
    val onError by rememberUpdatedState(error)
    var camera by remember { mutableStateOf<Camera?>(null) }
    AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
    DisposableEffect(owner, view) {
        val worker = Executors.newSingleThreadExecutor()
        val analysis = ImageAnalysis.Builder()
            .setResolutionSelector(ResolutionSelector.Builder().setResolutionStrategy(
                ResolutionStrategy(Size(1280, 720), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)).build())
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
        val preview = Preview.Builder().build()
        var provider: ProcessCameraProvider? = null
        var active = true
        var accepted = false
        val observer = Observer<CameraState> { state ->
            if (active && state.error != null) onError()
        }
        analysis.setAnalyzer(worker, QRAnalyzer { text ->
            main.execute {
                if (active && !accepted) {
                    accepted = true
                    onCode(text)
                }
            }
        })
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            if (active) try {
                val cameras = future.get()
                provider = cameras
                val selector = if (cameras.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA))
                    CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
                preview.setSurfaceProvider(view.surfaceProvider)
                val bound = cameras.bindToLifecycle(owner, selector, preview, analysis)
                camera = bound
                available(bound.cameraInfo.hasFlashUnit())
                bound.cameraInfo.cameraState.observe(owner, observer)
            } catch (_: Exception) { onError() }
        }, main)
        onDispose {
            active = false
            camera?.cameraInfo?.cameraState?.removeObserver(observer)
            if (camera?.cameraInfo?.hasFlashUnit() == true) camera?.cameraControl?.enableTorch(false)
            analysis.clearAnalyzer()
            provider?.unbind(analysis, preview)
            camera = null
            worker.shutdown()
        }
    }
    LaunchedEffect(camera, torch) {
        if (camera?.cameraInfo?.hasFlashUnit() == true) camera?.cameraControl?.enableTorch(torch)
    }
}
