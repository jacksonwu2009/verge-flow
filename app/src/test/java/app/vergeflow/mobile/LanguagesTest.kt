// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.junit.Assert.*
import org.junit.Test

internal fun testCatalog(choice: String, vararg system: String) = Catalog.load(choice, system.asList()) {
    requireNotNull(Catalog::class.java.classLoader?.getResourceAsStream(it)) { it }
}

class LanguagesTest {
    @Test fun languageMatching() {
        val names = testCatalog("en").names.keys
        for (tag in names) assertEquals(tag, Catalog.match(tag, names))
        for (tag in listOf("zh-TW","zh-HK","zh-MO","zh_Hant_TW")) assertEquals("zh-Hant", Catalog.match(tag,names))
        for (tag in listOf("zh","zh_CN","zh-SG","zh-Hans-HK")) assertEquals("zh-Hans", Catalog.match(tag,names))
        assertEquals("he", Catalog.match("iw-IL",names))
        assertEquals("id", Catalog.match("in-ID",names))
        assertEquals("fil", Catalog.match("tl",names))
        assertEquals("nb", Catalog.match("no-NO",names))
        assertEquals("es", Catalog.match("es-MX",names))
        assertNull(Catalog.match("../errors", names))
        assertEquals("en", testCatalog("", "eo").tag)
        assertEquals("zh-Hans", testCatalog("", "eo", "zh-CN", "en").tag)
        val manual = testCatalog("en","zh-TW")
        assertEquals("en", manual.tag)
        assertEquals("zh-Hant", manual.systemTag)
    }
    @Test fun formatDataOnce() {
        val english = testCatalog("en")
        val original = "demo {1} %s 🚀"
        assertEquals("$original · Options · 5", english.text("options",original,5))
        assertFalse(english.error("secret").contains("secret"))
        assertEquals(english.text("bad_yaml"), english.error("YAML 格式有误，请检查缩进和字段类型"))
    }
    @Test fun everyCatalogIsComplete() {
        val base = testCatalog("en")
        assertEquals(45, base.names.size)
        val regex = Regex("""\{[0-9]\}""")
        fun fields(s: String) = regex.findAll(s).map { it.value }.sorted().toList()
        for (code in base.names.keys) {
            val current = testCatalog(code)
            assertEquals(code, current.tag)
            assertEquals(code, current.english.keys, current.labels.keys)
            assertEquals(code, code in setOf("ar","he","ur","fa"), current.rtl)
            for ((id,s) in current.labels) {
                assertTrue("$code/$id", s.isNotBlank())
                assertEquals("$code/$id", fields(base.text(id)), fields(s))
            }
            for (key in current.errors.values) assertTrue("$code/$key", current.labels.containsKey(key))
            assertTrue(current.text("token_rejected", 403).contains("403"))
        }
    }
}
