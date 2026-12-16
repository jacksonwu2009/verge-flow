// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import com.google.zxing.RGBLuminanceSource
import org.junit.Assert.*
import org.junit.Test

class SubscriptionQRTest {
    private val sample = "https://sub.example:8443/api?token=demo+q%2Fa%3D&x=42#lab"
    @Test fun exactAddressWithMask() {
        assertEquals(sample, SubscriptionQR.parse(sample))
        assertEquals("https://sub.example:8443", SubscriptionQR.origin(sample))
        assertEquals("http://[::1]:9000", SubscriptionQR.origin("http://[::1]:9000/key"))
        val enc = java.net.URLEncoder.encode(sample, "UTF-8")
        for (prefix in listOf("clash://install-config", "clash-verge://install-config", "vergeflow://import")) {
            assertEquals(sample, SubscriptionQR.parse(prefix + "?url=" + enc + "&name=Lab"))
            assertEquals(sample, SubscriptionQR.parse(prefix + "?url=" + sample))
        }
    }
    @Test fun rejectUnsafe() {
        for (raw in listOf("", "abc", "http:", "https:////sub.example", "file:///x", "vless://demo",
            "https://user:pass@sub.example", "https://@sub.example", "https://a\\@b.example",
            "https://sub.example:80000", "https://sub.example/\u202E", "https://sub.example/%XY",
            "Visit $sample", "$sample\n$sample", "clash://install-config?url=https://x&url=https://y",
            "clash://install-config?url=file%3A%2F%2Fz", "http://x/a b", "https://x/a\tb",
            "vergeflow://import?url=https%3A%2F%2Fa%2F%0Akey", "data:,https://x")) {
            assertNull(raw, SubscriptionQR.parse(raw))
        }
        assertNull(SubscriptionQR.encode("https://example.com/"+"a".repeat(3000)))
    }
    @Test fun denseExportHasFallback() {
        val url = "https://sub.example/qr?token=demo+q%2Fa%3D&check=42&x=" + "4xVjtr3".repeat(52)
        val matrix = requireNotNull(SubscriptionQR.encode(url))
        val width = matrix.width * 5
        val pixels = IntArray(width*width) { if (matrix[it%width/5,it/width/5]) 0xff14213d.toInt() else -1 }
        val original = RGBLuminanceSource(width,width,pixels)
        assertEquals(url, SubscriptionQR.decode(original, photo = true))
        assertEquals(url, SubscriptionQR.decode(original.invert(), photo = true))
    }
    @Test fun roundTrip() {
        for (address in listOf(sample, "http://10.0.2.2:18080/?x=demo+/==", "https://sub.example/パス?name=😀",
            *listOf(1200, 1201, 1600, 1601, 2200, 2201, 2900).map { sample.padEnd(it,'x') }.toTypedArray())) {
            val matrix = requireNotNull(SubscriptionQR.encode(address))
            val w = matrix.width * 6
            val pixels = IntArray(w*w) { if (matrix[it%w/6,it/w/6]) 0xff14213d.toInt() else -1 }
            assertEquals(address, SubscriptionQR.decode(RGBLuminanceSource(w,w,pixels)))
        }
    }
    @Test fun nodeAndSubscriptionPayloadsStaySeparate() {
        val raw = "vless://00000000-0000-4000-8000-000000000001@[2001:db8::7]:443?security=tls&type=tcp#A%20%2B"
        assertNull(SubscriptionQR.parse(raw))
        assertNull(SubscriptionQR.encode(raw))
        assertNull(SubscriptionQR.encode(sample, true))
        assertNull(SubscriptionQR.encode(raw + "\\n" + sample, true))
        val target = QRTarget(raw, "A +", "[2001:db8::7]:443")
        assertTrue(target.local)
        assertEquals("vless://••••••@[2001:db8::7]:443", target.masked)
        assertFalse(target.toString().contains(raw))
        assertFalse(QRTarget(sample).local)
        val cells = requireNotNull(SubscriptionQR.encode(raw, true))
        val size = cells.width * 6
        val pixels = IntArray(size * size) { if (cells[(it % size) / 6, (it / size) / 6]) 0xff14213d.toInt() else -1 }
        assertEquals(raw, SubscriptionQR.decode(RGBLuminanceSource(size, size, pixels), true))
    }
}
