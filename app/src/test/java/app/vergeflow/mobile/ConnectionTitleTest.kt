// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ConnectionTitleTest {
    @Test fun fitsTheLargestReadableSizeWithoutTruncation() {
        for (limit in 0..40) {
            var measurements = 0
            val size = connectionTitleSp {
                measurements++
                it <= limit
            }
            assertEquals(limit.coerceIn(16, 32), size)
            assertTrue(measurements <= 5)
        }
    }

    @Test fun alreadyFittingTitlesOnlyNeedOneMeasurement() {
        val measured = mutableListOf<Int>()
        assertEquals(32, connectionTitleSp { measured.add(it); true })
        assertEquals(listOf(32), measured)
    }
}
