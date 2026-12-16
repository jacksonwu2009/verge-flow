// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.mobile

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.net.URLDecoder

internal const val DEMO_SUBSCRIPTION = "https://httpbingo.org/base64/cHJveGllczogW10KcnVsZXM6CiAgLSBNQVRDSCxESVJFQ1QK"
internal const val CLIP_LIMIT = 524288
internal data class ImportInput(val choices: List<String> = emptyList(), val config: String = "", val notice: String = "")
private val missing get() = ImportInput(notice = tr("no_paste"))
private val hiddenChars = Regex("[\\u200B\\u2060\\uFEFF\\u200E\\u200F\\u00AD]")
private val address = Regex("""(?i)(?:https?://|clash(?:-verge)?://install-config\?|vergeflow://import\?)[^\s"'<>“”《》【】「」。，、；]+""")
private val configuration = Regex("""(?m)^[ \t]*(?:proxies|proxy-providers|proxy-groups|dns|rules|mode|mixed-port|tun|rule-providers)[ \t]*:""")
private val nodeURI = Regex("""(?im)^(?:ss|ssr|trojan|vless|vmess|hysteria2?|hy2|tuic|snell|wireguard|socks5|anytls|mierus?)://""")
private val encodedList = Regex("""^[A-Za-z0-9=+/_\-\r\n]{48,}$""")
private val wrapper = Regex("""(?i)^(?:clash(?:-verge)?://install-config|vergeflow://import)\?""")

internal fun isWebLink(value: String): Boolean =
    (value.startsWith("https://", true) || value.startsWith("http://", true)) &&
    value.length <= 16384 && value.none { it.isWhitespace() || it.isISOControl() || it == '\\' } && validURL(value)

internal fun safeAddress(value: String): String {
    if (!isWebLink(value)) return tr("invalid_address")
    val u = value.toHttpUrlOrNull() ?: return tr("invalid_address")
    val host = if (u.host.contains(":")) "[${u.host}]" else u.host
    val port = if ((u.isHttps && u.port == 443) || (!u.isHttps && u.port == 80)) "" else ":${u.port}"
    return tr("address_size", u.scheme + "://" + host + port, value.length)
}

internal fun unwrapURL(raw: String): String? {
    if (!wrapper.containsMatchIn(raw)) return raw.takeIf(::isWebLink)
    // '+' is literal token data, not a form space. Decode the wrapper only.
    val query = raw.substringAfter('?')
    val field = Regex("""(?:^|&)url=""", RegexOption.IGNORE_CASE).find(query) ?: return null
    var inner = query.substring(field.range.last + 1)
    if (inner.startsWith("https://",true) || inner.startsWith("http://",true)) return inner.takeIf(::isWebLink)
    inner = inner.substringBefore('&')
    repeat(2) {
        inner = runCatching { URLDecoder.decode(inner.replace("+","%2B"), "UTF-8") }.getOrNull() ?: return null
        if (isWebLink(inner)) return inner
    }
    return null
}

private fun extractedLinks(raw: String): List<String> {
    var input = hiddenChars.replace(raw, "").trim()
    if (input.contains("\\://")) {
        input = input.replace("\\://","://").replace("\\.",".").replace("\\?","?").replace("\\&","&").replace("\\_","_")
    }
    input = input.replace("&amp;","&")
    if (input.startsWith("http%3A",true) || input.startsWith("https%3A",true)) {
        input = runCatching { URLDecoder.decode(input.replace("+","%2B"),"UTF-8") }.getOrDefault(input)
    }
    // Do not split signed query strings, strip trailing '=' or decode percent-encoded token bytes.
    val results = mutableListOf<String>()
    for (part in address.findAll(input)) {
        var value = part.value.trimEnd('）','」','』','》','`')
        if (value.endsWith(")") && value.count { it == ')' } > value.count { it == '(' }) value = value.dropLast(1)
        if (value.endsWith("]") && value.count { it == ']' } > value.count { it == '[' }) value = value.dropLast(1)
        if (part.range.first > 0 && value.lastOrNull() in listOf('.',',',';')) value=value.dropLast(1)
        unwrapURL(value)?.let { results.add(it) }
        if (results.size > 16) break
    }
    return results
}

internal fun importInput(items: List<String>): ImportInput {
    if (items.isEmpty()) return missing
    if (items.size > 32 || items.sumOf { it.length.toLong() } > CLIP_LIMIT * 2L) return ImportInput(notice=tr("one_url"))
    val raw = items.map { it.trim().trim('\uFEFF','\u200B') }.filter { it.isNotEmpty() }.distinct()
    if (raw.isEmpty()) return missing
    if (raw.any { it.length > CLIP_LIMIT }) return ImportInput(notice=tr("use_file"))
    // A YAML file often contains DNS, health check and provider URLs. None of
    // those are the URL of the subscription itself.
    val config = raw.firstOrNull { configuration.containsMatchIn(it) || nodeURI.containsMatchIn(it) ||
        (it.startsWith("{") && ("\"proxies\"" in it || "\"proxy-providers\"" in it)) }
    if (config != null) return ImportInput(config=config,notice=tr("use_text"))
    val links = raw.flatMap(::extractedLinks).distinct()
    if (links.size > 16) return ImportInput(notice=tr("one_url"))
    if (links.isNotEmpty()) return ImportInput(choices=links)
    if (raw.size == 1 && encodedList.matches(raw.first()))
        return ImportInput(config=raw.first(),notice=tr("use_text"))
    return missing
}

internal fun changedAddress(old: String, new: String): String {
    if (new.length <= old.length || old.isEmpty() || new.length - old.length < 8) return new
    val prefix = old.commonPrefixWith(new).length
    val added = new.length - old.length
    if (new.endsWith(old) && isWebLink(new.dropLast(old.length).trim())) return new.dropLast(old.length)
    if (new.startsWith(old) && isWebLink(new.substring(old.length).trim())) return new.substring(old.length)
    if (prefix+added <= new.length && old.substring(prefix)==new.substring(prefix+added)) {
        val insertion = new.substring(prefix,prefix+added)
        if (isWebLink(insertion.trim())) return insertion
    }
    return new
}

// Report only known categories. A subscription server may echo the full URL,
// payment information or tokens in arbitrary error pages.
internal fun subscriptionNotice(status:Int, prefix:String, cached:Boolean): Notice {
    val tokenRejected = prefix.contains("token is error",true) || prefix.contains("invalid token",true) ||
        prefix.contains("token expired",true) || prefix.contains("token is invalid",true)
    val message = when {
        tokenRejected -> Notice("token_rejected", status)
        status==401 || status==403 -> Notice("access_denied", status)
        status==404 -> Notice("not_found")
        status==429 -> Notice("rate_limit")
        status in 300..399 -> Notice("redirect")
        status in 500..599 -> Notice("service_unavailable", status)
        else -> Notice("download_failed", status)
    }
    return message.copy(cached = cached)
}
