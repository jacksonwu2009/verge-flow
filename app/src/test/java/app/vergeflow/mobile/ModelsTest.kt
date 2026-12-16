// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.IOException

class ModelsTest {
    @org.junit.Before fun language() { Translations.install(testCatalog("zh-Hans")) }
    private val example = Profile("one", "local.flow", "🐋 海蓝", "https://example.invalid/sub", 100, 60,
        40, 70, 300, 10000, 3, 4, 1, mapOf("手动" to "绿线 🌿"), "DOMAIN,flow.test,DIRECT")
    @Test fun profileRoundTrip() {
        val s = Settings(listOf(example), example.id, "rule", "dark", true, "1.1.1.1", true, "include",
            setOf("org.first", "org.second"), "https://example.invalid/status", true)
        assertEquals(s, Settings.from(JSONObject(s.toJson().toString())))
        assertEquals(110L, s.profile?.usage)
        assertEquals("updated", s.update(example.copy(name = "updated")).profile?.name)
        assertEquals(Long.MAX_VALUE, example.copy(upload = Long.MAX_VALUE, download = 5).usage)
    }
    @Test fun updateWindow() {
        assertFalse(example.due(3699))
        assertTrue(example.due(3700))
        assertFalse(example.copy(interval = 0).due(10000))
        assertFalse(example.copy(url = "").due(10000))
        assertFalse(example.copy(updated = 5000).due(1000))
    }
    @Test fun safeInputs() {
        assertTrue(validURL("https://example.invalid/a?a=ü"))
        assertTrue(validURL("http://127.0.0.1:8080/"))
        assertFalse(validURL("file:///tmp/no"))
        assertFalse(validURL("javascript:noop"))
        assertFalse(validURL("https://user:password@example.invalid"))
        assertThrows(FlowIssue::class.java) { ByteArrayInputStream(ByteArray(0)).limited() }
        assertThrows(FlowIssue::class.java) { ByteArrayInputStream(ByteArray(LIMIT + 1)).limited() }
        assertEquals(321,ByteArrayInputStream(ByteArray(321)).limited().size)
        assertFalse(errorText(IOException("password:test")).contains("password"))
    }
    @Test fun measurements() {
        var l = Live(phase=Phase.On)
        for (i in 1..66) l = l.measure(json("up" to i, "down" to 2*i, "seconds" to 3601, "count" to 2))
        assertEquals(48, l.history.size)
        assertEquals(19L, l.history.first().up)
        assertEquals(132L, l.down)
        assertEquals("01:00:01", duration(l.session))
        assertEquals("3.0 GB", bytes(3L*1024*1024*1024))
    }
    @Test fun coreSchema() {
        val reply = JSONObject("""{"groups":[{"name":"选择","type":"Selector","now":"🌿","manual":true,
          "items":[{"name":"🌿","type":"Http","delay":97}]}],"connections":[{"id":"x","host":"flow.test:81","upload":57}]}""")
        assertEquals("🌿", reply.groups().single().nodes.single().name)
        assertEquals(97, reply.groups().single().nodes.first().delay)
        assertEquals(57L,reply.connections().single().up)
        assertEquals(Settings(), Settings.from(JSONObject()))
    }
}
