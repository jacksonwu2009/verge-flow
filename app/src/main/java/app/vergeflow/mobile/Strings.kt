// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.app.LocaleManager
import android.content.Context
import android.os.Build
import android.os.LocaleList
import androidx.core.content.edit
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.InputStream
import java.util.Locale
import org.json.JSONObject

/** The resource keys never come from a profile. Only known core errors cross
 * the native error boundary, and inserted text is never formatted twice. */
internal data class Catalog(
    val tag: String, val choice: String, val systemTag: String, val names: Map<String, String>,
    val labels: Map<String, String>, val english: Map<String, String>,
    val errors: Map<String, String>, val display: Map<String, String>
) {
    val locale: Locale = Locale.forLanguageTag(tag)
    val rtl = tag in setOf("ar", "fa", "he", "ur")
    fun text(key: String, vararg values: Any?): String {
        val format = labels[key] ?: english[key] ?: key
        if (values.isEmpty()) return format
        return slot.replace(format) { match ->
            val value = values.getOrNull(match.groupValues[1].toInt())?.toString().orEmpty()
            if (rtl) "\u2068$value\u2069" else value
        }
    }
    fun error(raw: String): String = errors[raw]?.let { text(it) } ?: text("core_failed")
    // Presentation only. The underlying profile, selector names and rule
    // targets must continue to match exactly when passed back to the core.
    fun policyLabel(raw: String): String {
        if (raw.isEmpty()) return raw
        display["group/$raw"]?.let { return text(it) }
        if (tag == "zh-Hans" || raw.none { it in '\u3400'..'\u9fff' }) return raw
        // A Latin identifier can wrap an RTL region and end in digits.
        // Isolate the translated part so the suffix stays after the region.
        val mixed = rtl && raw.any { it in 'a'..'z' || it in 'A'..'Z' }
        val localized = han.replace(raw) { run ->
            val term = run.value
            val key = display["term/$term"]
            val region = display["region/$term"]
            val translated = when {
                key != null -> text(key)
                region != null -> Locale.Builder().setRegion(region).build()
                    .getDisplayCountry(locale).takeIf { it.isNotBlank() } ?: region
                else -> term
            }
            if (mixed && translated != term) "\u2068$translated\u2069" else translated
        }
        return if (mixed && localized != raw) "\u2066$localized\u2069" else localized
    }
    fun localProfileLabel(name: String, demo: Boolean): String {
        display["profile/$name"]?.let { key ->
            if (key == "local" || key == "direct_only" && demo) return text(key)
        }
        val match = numberAtEnd.find(name) ?: return name
        val pattern = name.substring(0, match.range.first) + "{0}"
        return if (display["profile/$pattern"] == "local_name") text("local_name", match.groupValues[1]) else name
    }
    fun chainLabel(raw: String): String =
        raw.split(" ‹ ").joinToString(" ‹ ") { policyLabel(it) }
    fun ruleLabel(raw: String): String {
        // A rule's domain, process and payload are data, even if they
        // contain a recognized term. Localize the final policy only.
        val end = if (raw.endsWith(",no-resolve", true)) raw.length - ",no-resolve".length else raw.length
        val start = raw.lastIndexOf(',', end - 1) + 1
        if (start == 0 || start >= end) return raw
        val target = raw.substring(start, end).trim()
        val title = policyLabel(target)
        return if (target == title) raw else raw.substring(0, start) + title + raw.substring(end)
    }

    companion object {
        private val han = Regex("[\\u3400-\\u9fff]+")
        private val numberAtEnd = Regex("\\u2068?([0-9]{1,10})\\u2069?$")
        private val slot = Regex("""\{([0-9])\}""")
        fun match(tag: String, supported: Set<String>): String? {
            val locale = Locale.forLanguageTag(tag.replace('_', '-'))
            return when (val base = locale.language) {
                "zh" -> when (locale.script) {
                    "Hans" -> "zh-Hans"
                    "Hant" -> "zh-Hant"
                    else -> if (locale.country in setOf("TW", "HK", "MO")) "zh-Hant" else "zh-Hans"
                }
                "iw" -> "he"
                "in" -> "id"
                "no" -> "nb"
                "tl" -> "fil"
                else -> base
            }.takeIf { it in supported }
        }
        fun load(choice: String, system: List<String>, open: (String) -> InputStream): Catalog {
            fun read(id: String) = open("strings/$id.json").bufferedReader().use {
                JSONObject(it.readText()).strings()
            }
            val names = read("languages")
            val selected = match(choice, names.keys).orEmpty()
            val systemTag = system.firstNotNullOfOrNull { match(it, names.keys) } ?: "en"
            val tag = selected.ifEmpty { systemTag }
            val fallback = read("en")
            val words = if (tag == "en") fallback else runCatching { read(tag) }.getOrDefault(fallback)
            return Catalog(tag, selected, systemTag, names, words, fallback, read("errors"), read("display"))
        }
    }
}

internal object Translations {
    private const val PREFS = "interface"
    private const val LANGUAGE = "language"
    private var active by mutableStateOf<Catalog?>(null)
    val current: Catalog get() = checkNotNull(active)
    fun install(catalog: Catalog) { active = catalog }

    // API 33+ stores per-app locales in Android Settings. Earlier releases
    // keep only this non-sensitive language tag in private preferences.
    fun sync(context: Context, migrate: Boolean = false) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val locales: LocaleList
        val choice: String
        if (Build.VERSION.SDK_INT >= 33) {
            val manager = context.getSystemService(LocaleManager::class.java)
            if (migrate && prefs.contains(LANGUAGE)) {
                val previous = prefs.getString(LANGUAGE, "").orEmpty()
                if (previous.isNotEmpty() && manager.applicationLocales.isEmpty) {
                    manager.applicationLocales = LocaleList.forLanguageTags(previous)
                }
                prefs.edit { remove(LANGUAGE) }
            }
            choice = manager.applicationLocales.toLanguageTags().substringBefore(',')
            locales = manager.systemLocales
        } else {
            choice = prefs.getString(LANGUAGE, "").orEmpty()
            locales = context.resources.configuration.locales
        }
        val available = locales.toLanguageTags().split(',')
        active?.let { previous ->
            val tag = Catalog.match(choice, previous.names.keys).orEmpty()
            val systemTag = available.firstNotNullOfOrNull { Catalog.match(it, previous.names.keys) } ?: "en"
            if (previous.systemTag == systemTag && previous.choice == tag) return
        }
        install(Catalog.load(choice, available) { context.assets.open(it) })
    }
    fun select(context: Context, tag: String) {
        require(tag.isEmpty() || tag in current.names)
        if (Build.VERSION.SDK_INT >= 33) {
            context.getSystemService(LocaleManager::class.java).applicationLocales =
                LocaleList.forLanguageTags(tag)
        } else {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit { putString(LANGUAGE, tag) }
        }
        sync(context)
    }
}

internal fun tr(key: String, vararg values: Any?) = Translations.current.text(key, *values)

// Keep number-unit pairs, counters and transfer rates in reading order.
internal fun metric(value: String) = if (Translations.current.rtl) "\u2066$value\u2069" else value

// Direction isolates only affect rendering, not search.
internal fun String.matchesLabel(query: String): Boolean =
    filterNot { it in '\u2066'..'\u2069' }.contains(query.filterNot { it in '\u2066'..'\u2069' }, true)
