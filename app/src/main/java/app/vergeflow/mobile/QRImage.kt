// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.content.*
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.*
import android.net.Uri
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.OpenableColumns
import com.google.zxing.RGBLuminanceSource
import androidx.core.graphics.createBitmap
import androidx.core.net.toUri
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.util.UUID

internal fun Bitmap.readQR(photo: Boolean = true): String? {
    val pixels = IntArray(width * height)
    getPixels(pixels, 0, width, 0, 0, width, height)
    return SubscriptionQR.decode(RGBLuminanceSource(width, height, pixels), photo)
}

internal fun readQRImage(context: Context, uri: Uri): String? {
    if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
    val image = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
        val size = info.size
        val side = maxOf(size.width, size.height)
        require(side in 1..65535 && minOf(size.width, size.height) >= 24)
        if (side > 2048) decoder.setTargetSize(maxOf(1, size.width * 2048 / side), maxOf(1, size.height * 2048 / side))
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
    }
    return try { image.readQR() } finally { image.recycle() }
}

// Integer module scale and four white modules around the code, even in dark mode.
// Decorate only short, high-redundancy codes. Verify the actual rendered pixels
// locally and fall back to the unmarked code if a reader cannot recover it.
internal fun renderQR(context: Context, url: String, localNode: Boolean = false): Bitmap? {
    val cells = SubscriptionQR.encode(url, localNode) ?: return null
    val scale = 1280 / cells.width
    val size = scale * cells.width
    val image = createBitmap(size, size)
    val canvas = Canvas(image)
    val ink = Paint().apply { color = 0xff14213d.toInt() }
    fun drawCells() {
        canvas.drawColor(Color.WHITE)
        for (y in 0 until cells.height) for (x in 0 until cells.width) if (cells[x,y]) {
            val left = (x * scale).toFloat()
            val top = (y * scale).toFloat()
            canvas.drawRect(left, top, left + scale, top + scale, ink)
        }
    }
    drawCells()
    if (cells.width <= 73) {
        val c = size / 2f
        val half = ((cells.width - 8) * .078f) * scale
        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val pad = half * 1.22f
        canvas.drawRoundRect(c-pad, c-pad, c+pad, c+pad, pad*.52f, pad*.52f, bg)
        bg.shader = LinearGradient(c-half, c-half, c+half, c+half,
            0xff3847c5.toInt(), 0xff5381f5.toInt(), Shader.TileMode.CLAMP)
        canvas.drawRoundRect(c-half, c-half, c+half, c+half, half*.52f, half*.52f, bg)
        context.getDrawable(R.drawable.ic_flow)?.apply {
            setBounds((c-half).toInt(), (c-half).toInt(), (c+half).toInt(), (c+half).toInt())
            draw(canvas)
        }
        if (image.readQR() == url) return image
        drawCells()
    }
    return image.takeIf { it.readQR() == url }
}

internal fun saveQR(context: Context, image: Bitmap) {
    val resolver = context.contentResolver
    val data = ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME, "VergeFlow-" + System.currentTimeMillis() + ".png")
        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Verge Flow")
        put(MediaStore.Images.Media.IS_PENDING, 1)
    }
    val uri = checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, data))
    try {
        checkNotNull(resolver.openOutputStream(uri)).use { check(image.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        data.clear()
        data.put(MediaStore.Images.Media.IS_PENDING, 0)
        check(resolver.update(uri, data, null, null) == 1)
    } catch (error: Exception) {
        resolver.delete(uri, null, null)
        throw error
    }
}

// A URI grant conveys read-only access to one random, short-lived PNG. Never
// persist a share copy in the gallery, a public cache, logs or the clipboard.
class QRImageProvider : ContentProvider() {
    companion object {
        private data class Item(val bytes: ByteArray, val expires: Long)
        private val shares = linkedMapOf<Uri, Item>()
        fun share(image: Bitmap): Intent {
            val bytes = ByteArrayOutputStream().use {
                check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
                it.toByteArray()
            }
            val uri = ("content://app.vergeflow.mobile.qr/" + UUID.randomUUID() + "/VergeFlow.png").toUri()
            synchronized(shares) {
                while (shares.size >= 4) shares.remove(shares.keys.first())
                shares[uri] = Item(bytes, SystemClock.elapsedRealtime() + 600000L)
            }
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                synchronized(shares) { shares.remove(uri) }
            }, 600000L)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData("Verge Flow", arrayOf("image/png"), ClipData.Item(uri))
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            return Intent.createChooser(intent, null)
        }
    }
    private fun item(uri: Uri) = synchronized(shares) {
        shares[uri]?.takeIf { it.expires > SystemClock.elapsedRealtime() }
    }
    override fun onCreate() = true
    override fun getType(uri: Uri) = if (item(uri) != null) "image/png" else null
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                       selectionArgs: Array<out String>?, sortOrder: String?): Cursor? {
        val data = item(uri) ?: return null
        val cols = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE).filter { projection?.contains(it) != false }
        val cursor = MatrixCursor(cols.toTypedArray())
        val row = cursor.newRow()
        for (col in cols) row.add(if (col == OpenableColumns.SIZE) data.bytes.size else "VergeFlow.png")
        return cursor
    }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException()
        val data = item(uri) ?: throw FileNotFoundException()
        return openPipeHelper(uri, "image/png", null, data.bytes) { fd, _, _, _, bytes ->
            runCatching { ParcelFileDescriptor.AutoCloseOutputStream(fd).use { it.write(bytes) } }
        }
    }
    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}
