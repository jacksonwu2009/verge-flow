// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.junit.Assert.assertEquals
import org.junit.Test

class NavigationTest {
    @Test fun scrubUsesPhysicalTabPositionIncludingRtl() {
        for (width in listOf(320, 411, 1033, 1680)) for (slot in 0..3) {
            val x = width * (slot + .5f) / 4
            assertEquals(slot, tabAt(x, width, 4, rtl = false))
            assertEquals(3 - slot, tabAt(x, width, 4, rtl = true))
        }
    }

    @Test fun scrubStopsAtEdges() {
        for (x in listOf(-400f, -1f, 0f, 99.9f)) {
            assertEquals(0, tabAt(x, 400, 4, false))
            assertEquals(3, tabAt(x, 400, 4, true))
        }
        assertEquals(1, tabAt(100f, 400, 4, false))
        for (x in listOf(300f, 399f, 400f, 510f)) {
            assertEquals(3, tabAt(x, 400, 4, false))
            assertEquals(0, tabAt(x, 400, 4, true))
        }
    }
}
