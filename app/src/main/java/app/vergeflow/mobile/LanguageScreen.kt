// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import java.text.Collator
import java.text.Normalizer
import java.util.Locale

private data class Language(val code: String, val native: String, val local: String, val search: String)
private fun searchable(text: String) = Normalizer.normalize(text.lowercase(Locale.ROOT), Normalizer.Form.NFD)
    .replace(Regex("\\p{Mn}+"), "")

@Composable internal fun LanguageScreen(app: FlowApp, back: () -> Unit) {
    val catalog = Translations.current
    var query by rememberSaveable { mutableStateOf("") }
    val list = remember(catalog.tag) {
        val collator = Collator.getInstance(catalog.locale)
        catalog.names.map { (code, name) ->
            val locale = Locale.forLanguageTag(code)
            val label = locale.getDisplayName(catalog.locale)
            val english = locale.getDisplayName(Locale.ENGLISH)
            Language(code, name, label, searchable("$name $label $code $english"))
        }.sortedWith { a, b -> collator.compare(a.local, b.local) }
    }
    val filtered = remember(query, list) {
        val needle = searchable(query.trim())
        list.filter { needle in it.search }
    }
    val choose: (String) -> Unit = { code ->
        back()
        if (code != catalog.choice) Translations.select(app, code)
    }
    val results = rememberLazyListState()
    Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
        SearchBox(query, tr("search_language")) { query = it; results.requestScrollToItem(0) }
        Gap()
        if (query.isBlank()) {
            Panel(inset = 0) {
                LanguageOption(tr("system_language"), Locale.forLanguageTag(catalog.systemTag).getDisplayName(catalog.locale),
                    catalog.choice.isBlank()) { choose("") }
            }
            Gap()
        }
        if (filtered.isEmpty()) Label(tr("no_language"), Modifier.padding(14.dp), size = 15)
        else Surface(shape = shape, modifier = Modifier.weight(1f).padding(bottom = 12.dp)) {
            LazyColumn(state = results) {
                itemsIndexed(filtered, key = { _, row -> row.code }) { index, row ->
                    if (index > 0) Line()
                    LanguageOption(row.native, row.local, row.code == catalog.choice) { choose(row.code) }
                }
            }
        }
    }
}

@Composable private fun LanguageOption(title: String, note: String, selected: Boolean, choose: () -> Unit) {
    Row(Modifier.fillMaxWidth().selectable(selected = selected, onClick = choose, role = Role.RadioButton)
        .heightIn(min = 58.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Title(title, color = if (selected) colors.primary else colors.onSurface, lines = 2)
            if (!note.equals(title, ignoreCase = true)) Label(note)
        }
        Space()
        RadioButton(selected = selected, onClick = null)
    }
}
