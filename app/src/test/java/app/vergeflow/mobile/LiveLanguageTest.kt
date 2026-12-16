// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import org.junit.Assert.*
import org.junit.Test

class LiveLanguageTest {
    private val han = Regex("[\\u3400-\\u9fff]")
    private val all = testCatalog("en").names.keys.associateWith { testCatalog(it) }
    private val zh = all.getValue("zh-Hans")
    private val ar = all.getValue("ar")
    private val demo = Profile("a", "r", "仅直连", "", 3, 0, 0, 0, 0, 0, 0, 1, 0)
    private val group = "🚀 节点选择"
    private val node = "Route-新加坡-02"

    @Test fun eventsAndFailuresRerenderInEveryLanguage() {
        Translations.install(zh)
        val events = listOf(Event(5, Notice("added")), Event(9, Notice("mode", argumentKey = "global")))
        val refusal = subscriptionNotice(403, "invalid token", true)
        val failure = FlowIssue("invalid_dns")
        assertTrue(han.containsMatchIn(events.first().message))
        for ((code,catalog) in all) {
            Translations.install(catalog)
            assertEquals(catalog.text("added"), events[0].message)
            assertEquals(catalog.text("mode",catalog.text("global")), events[1].message)
            assertEquals(catalog.text("token_rejected",403)+" "+catalog.text("cache_reply"), refusal.text)
            assertEquals(catalog.text("invalid_dns"), errorText(failure))
            assertEquals(catalog.text("grant"), Live(error = Notice("grant")).error?.text)
            if (code !in setOf("zh-Hans","zh-Hant","ja")) {
                for (line in events.map { it.message } + refusal.text + errorText(failure)) {
                    assertFalse("$code: $line", han.containsMatchIn(line))
                }
            }
        }
    }

    @Test fun preexistingGeneratedLabelsUseTheActiveLanguage() {
        for ((code,catalog) in all) {
            Translations.install(catalog)
            for (source in all.values) {
                assertEquals(code,catalog.text("direct_only"), demo.copy(name = source.text("direct_only")).label)
                assertEquals(code,catalog.text("local_name",17), demo.copy(name = source.text("local_name",17)).label)
                assertEquals(code,catalog.text("demo_group"), catalog.policyLabel(source.text("demo_group")))
            }
            assertEquals(catalog.text("direct_only"),demo.label)
            assertEquals("MATCH,"+catalog.text("demo_group"),catalog.ruleLabel("MATCH,本地直连"))
        }
    }

    @Test fun displayLabelsNeverBecomeIdentifiers() {
        val profile = demo.copy(name="My team", url="https://example.invalid/route", selected=mapOf(group to node))
        val raw = profile.toJson().toString()
        val item = Node(node,"http",10)
        val selected = Group(group, "Selector", node, true, listOf(item))
        for ((code,catalog) in all) {
            Translations.install(catalog)
            val address = "DOMAIN-SUFFIX,新加坡.example,"
            assertEquals(address+selected.label+",no-resolve",catalog.ruleLabel(address+group+",no-resolve"))
            assertEquals(item.label+" ‹ "+selected.label,catalog.chainLabel(node+" ‹ "+group))
            assertEquals(item.label,selected.activeLabel)
            assertEquals(node,profile.selected[selected.name])
            assertEquals(raw,profile.toJson().toString())
            assertEquals("My team",profile.label)
            assertEquals("私有测试网络",catalog.policyLabel("私有测试网络"))
            if (code !in setOf("zh-Hans","zh-Hant","ja")) {
                for (label in listOf("⚡ 自动测速","🔮 节点直连",group,node,"本地直连")) {
                    assertFalse(code,han.containsMatchIn(catalog.policyLabel(label)))
                }
            }
        }
        assertEquals("🚀 "+ar.text("generated_group"),ar.policyLabel(group))
        assertEquals("\u2066Route-\u2068سنغافورة\u2069-02\u2069",ar.policyLabel(node))
        assertTrue(ar.policyLabel(node).matchesLabel("route-سنغافورة-02"))
        assertEquals("Route-私人线路-07",ar.policyLabel("Route-私人线路-07"))
        assertEquals("AWS-新加坡-01",zh.policyLabel("AWS-新加坡-01"))
        assertEquals("IP-CIDR,10.0.0.0/8,DIRECT,no-resolve",ar.ruleLabel("IP-CIDR,10.0.0.0/8,DIRECT,no-resolve"))
        assertEquals("CUSTOM",ar.ruleLabel("CUSTOM"))
    }
}
