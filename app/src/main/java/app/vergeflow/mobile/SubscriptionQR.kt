// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import com.google.zxing.*
import com.google.zxing.common.BitMatrix
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

// QR is a single address, never an instruction, a block of prose or a YAML profile.
// Preserve the signed path/query verbatim. Only decode a recognized outer wrapper.
internal object SubscriptionQR {
    private val unsafe = Regex("""[\s\p{Cc}\p{Cf}\\<>"\uFFFD]|%(?![A-Fa-f0-9]{2})""")
    private val web = Regex("""(?i)^https?://[^/?#@]+(?=[/?#]|$)""")
    private val field = Regex("""(?i)(?:\?|&)url=""")
    private fun clean(text: String) = text.length in 1..16384 &&
        text.none { it.isWhitespace() } && !unsafe.containsMatchIn(text)
    fun parse(text: String): String? {
        if (!clean(text)) return null
        if (!isWebLink(text) && field.findAll(text).count() != 1) return null
        val raw = unwrapURL(text) ?: return null
        if (!clean(raw) || !web.containsMatchIn(raw)) return null
        return raw
    }
    // OkHttp's ASCII, normalized host, including the true port when non-standard.
    fun origin(url: String): String {
        val u = url.toHttpUrlOrNull() ?: return ""
        return u.newBuilder().encodedPath("/").query(null).fragment(null)
            .username("").password("").build().toString().removeSuffix("/")
    }
    fun encode(url: String, localNode: Boolean = false): BitMatrix? {
        if (localNode) {
            // A separate, explicitly typed path for links issued by nodeShare.
            if (!clean(url) || !url.startsWith("vless://") || '@' !in url) return null
        } else if (parse(url) != url) return null
        val level = when (url.toByteArray().size) {
            in 1..1200 -> ErrorCorrectionLevel.H
            in 1201..1600 -> ErrorCorrectionLevel.Q
            in 1601..2200 -> ErrorCorrectionLevel.M
            in 2201..2900 -> ErrorCorrectionLevel.L
            else -> return null
        }
        return QRCodeWriter().encode(url, BarcodeFormat.QR_CODE, 0, 0, mapOf(
            EncodeHintType.ERROR_CORRECTION to level, EncodeHintType.CHARACTER_SET to "UTF-8",
            EncodeHintType.MARGIN to 4))
    }
    private val hints = mapOf(DecodeHintType.TRY_HARDER to true, DecodeHintType.CHARACTER_SET to "UTF-8")
    // Finder-pattern detection can miss very dense, perfectly square exports.
    // The pure mode samples their module grid without looking for perspective.
    fun decode(source: LuminanceSource, photo: Boolean = false): String? {
        val reader = QRCodeReader()
        fun read(data: LuminanceSource): String? {
            val binary = BinaryBitmap(HybridBinarizer(data))
            return try {
                reader.decode(binary, hints).text
            } catch (_: ReaderException) {
                if (!photo) null else try {
                    reader.decode(binary, hints + (DecodeHintType.PURE_BARCODE to true)).text
                } catch (_: ReaderException) { null }
            }
        }
        return read(source) ?: if (photo) read(source.invert()) else null
    }
}
