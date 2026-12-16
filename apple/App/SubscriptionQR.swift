// SPDX-License-Identifier: GPL-3.0-only
import Foundation

// Parse only one address. Percent decoding is for a known import wrapper,
// never the subscription's own path, query, '+' characters or trailing '='.
enum SubscriptionQR {
    private static let prefixes = ["clash://install-config?", "clash-verge://install-config?", "vergeflow://import?"]
    private static func clean(_ raw: String) -> Bool {
        !raw.isEmpty && raw.utf8.count <= 16384 &&
        raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn:"\\<>\"\u{FFFD}"))) == nil &&
        raw.range(of:"%(?![A-Fa-f0-9]{2})",options:.regularExpression) == nil
    }
    private static func isWeb(_ raw: String) -> Bool {
        guard clean(raw), let url = webURL(raw),
              raw.range(of:"(?i)^https?://[^/?#@]+(?=[/?#]|$)",options:.regularExpression) != nil,
              let host = url.host, !host.isEmpty, !host.contains("%"),
              (1...65535).contains(url.port ?? 443) else { return false }
        return true
    }
    static func parse(_ raw: String) -> String? {
        guard clean(raw) else { return nil }
        if isWeb(raw) { return raw }
        guard let prefix = prefixes.first(where:{ raw.lowercased().hasPrefix($0) }) else { return nil }
        let query = String(raw.dropFirst(prefix.count))
        let keys = query.split(separator:"&").filter { $0.lowercased().hasPrefix("url=") }
        guard keys.count == 1, let field = query.range(of:"(?:^|&)url=",options:[.regularExpression,.caseInsensitive]) else { return nil }
        var value = String(query[field.upperBound...])
        if isWeb(value) { return value }
        value = String(value.prefix(while: { $0 != "&" }))
        for _ in 0..<2 {
            guard let inner = value.removingPercentEncoding else { return nil }
            if isWeb(inner) { return inner }
            value = inner
        }
        return nil
    }
    static func authority(_ raw: String) -> String {
        guard let url = webURL(raw), let host = url.host else { return "" }
        return host + (url.port.map { ":" + String($0) } ?? "")
    }
    static func masked(_ raw: String) -> String {
        guard let scheme = webURL(raw)?.scheme else { return "" }
        return scheme.lowercased() + "://" + authority(raw) + "/••••••"
    }
}
