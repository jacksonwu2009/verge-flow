// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile
import org.junit.Assert.*
import org.junit.Test

class ImportInputTest {
    @org.junit.Before fun language() { Translations.install(testCatalog("zh-Hans")) }
    private val address = "https://alpha.invalid/link/abc?key=a+b%2F%3D==&flag=1"
    private fun links(vararg values: String)=importInput(values.toList()).choices
    @Test fun preserveTokenBytes() {
        for (s in listOf(address, "　$address\r\n", "订阅地址：$address", "复制 <$address>", "[复制订阅]($address)", "\uFEFF$address\u200B", address.replace("&","&amp;"), address.replace("://","\\://").replace(".","\\."))) {
            assertEquals(listOf(address),links(s))
        }
        assertEquals(listOf("https://demo.invalid/?q=https://docs.invalid/page"),links("https://demo.invalid/?q=https://docs.invalid/page"))
        assertEquals(listOf("http://[::1]:8080"),links("http://[::1]:8080"))
        assertEquals(listOf(DEMO_SUBSCRIPTION),links(DEMO_SUBSCRIPTION))
    }
    @Test fun resolveWrapperWithoutDecodingTokens() {
        val outer = "https%3A%2F%2Falpha.invalid%2Flink%2Fabc%3Fkey%3Da%2Bb%252F%253D%3D%3D%26flag%3D1"
        for (type in listOf("clash://install-config?", "clash-verge://install-config?", "vergeflow://import?")) {
            assertEquals(listOf(address),links(type+"name=demo&url="+outer))
            assertEquals(listOf(address),links(type+"url=$outer&name=demo"))
            assertEquals(listOf(address),links(type+"url=$address"))
        }
    }
    @Test fun multipleAndStale() {
        val old = "https://old.invalid/a"
        assertEquals(listOf(old,address),links("$old\n$address", "复制", address))
        assertEquals(listOf(address),links("标题",address,address))
        assertEquals(address, changedAddress(old,old+address))
        assertEquals(address, changedAddress(old,address+old))
        assertEquals(old+"7", changedAddress(old,old+"7"))
        assertEquals(address, changedAddress("",address))
        assertTrue(links("file:///tmp/abc","unrelated","").isEmpty())
        assertTrue(links("http://user:pass@demo.invalid/").isEmpty())
        assertTrue(links("x".repeat(CLIP_LIMIT+1)).isEmpty())
    }
    @Test fun configNeverYieldsEmbeddedUrls() {
        for (s in listOf("mode: rule\nproxies:\n  - name: Example\n    url: $address",
            "dns:\n  nameserver: [$address]\nrules: []", "vless://example.invalid?a=$address", "mode: rule\\\n&#x20; \\- $address")) {
            val result=importInput(listOf(s))
            assertTrue(result.choices.isEmpty())
            assertEquals(s,result.config)
        }
    }
    @Test fun safePreview() {
        val display=safeAddress(address)
        assertTrue(display.contains("https://alpha.invalid"))
        assertFalse(display.contains("abc"))
        assertFalse(display.contains("key"))
        assertFalse(display.contains("?"))
        assertFalse(display.contains("flag"))
        assertFalse(safeAddress("not-a-secret-url").contains("secret"))
        assertTrue(safeAddress("http://localhost:8000/private").contains("localhost:8000"))
    }
    @Test fun errorPageDoesNotLeakPrivateData() {
        val message = subscriptionNotice(403, "<html>token is error $address</html>",true).text
        assertTrue(message.contains("403") && message.contains("缓存") && message.contains("令牌"))
        assertFalse(message.contains("alpha"))
        assertFalse(message.contains("key"))
        assertFalse(subscriptionNotice(403, address,false).text.contains("alpha"))
        assertTrue(subscriptionNotice(429, "",false).text.contains("频繁"))
    }
}
