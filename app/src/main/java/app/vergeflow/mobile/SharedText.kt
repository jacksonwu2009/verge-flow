// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.text.Html
import android.text.Spanned
import android.text.style.URLSpan

// Tap-only clipboard access. Never poll in the background, read provider
// contents, follow intents, or log the user's clipboard.
private fun MutableList<String>.collectText(value: CharSequence?) {
    if (value==null || value.isEmpty() || size>32) return
    add(value.toString())
    if (value is Spanned && value.length <= CLIP_LIMIT) {
        value.getSpans(0,value.length,URLSpan::class.java).take(17).forEach { add(it.url) }
    }
}
private fun MutableList<String>.collectHtml(markup: String?) {
    if (markup!=null && markup.length <= 65536 && markup.isNotEmpty()) {
        val display = runCatching { Html.fromHtml(markup,Html.FROM_HTML_MODE_COMPACT) }.getOrNull()
        collectText(display)
    }
}
private fun MutableList<String>.collectItems(clip: ClipData?) {
    if (clip==null) return
    if (clip.itemCount > 16) throw FlowIssue("one_url")
    repeat(clip.itemCount) { index ->
        val it = clip.getItemAt(index)
        collectText(it.text)
        collectHtml(it.htmlText)
        if (it.uri?.scheme?.lowercase() in listOf("https","http","clash","clash-verge","vergeflow"))
            collectText(it.uri.toString())
    }
}
internal fun readPaste(context: Context): List<String> {
    val clip = context.getSystemService(ClipboardManager::class.java)?.primaryClip
    return buildList<String> { collectItems(clip) }.distinct()
}
internal fun sharedInput(intent: Intent): ImportDraft {
    val items = buildList<String> {
        collectText(intent.getCharSequenceExtra(Intent.EXTRA_TEXT))
        collectHtml(intent.getStringExtra(Intent.EXTRA_HTML_TEXT))
        collectItems(intent.clipData)
    }
    val input = importInput(items.distinct())
    return when {
        input.config.isNotEmpty() -> ImportDraft(text=input.config)
        input.choices.size==1 -> ImportDraft(url=input.choices.first())
        else -> ImportDraft(pending=input)
    }
}
