// SPDX-License-Identifier: GPL-3.0-only
import Foundation

let flowLimit = 8 << 20
let defaultTest = "https://www.gstatic.com/generate_204"
var exampleProfile: String { """
proxies: []
proxy-groups:
  - name: \(tr("demo_group"))
    type: select
    proxies: [DIRECT]
rules:
  - MATCH,\(tr("demo_group"))
"""
}

// Events and extension failures may outlive the language in which they
// were produced. Retain only known keys and numeric values, never a URL.
struct Notice: Codable, Equatable {
    let key: String
    let numbers: [Int]
    let mode: RouteMode?
    let cached: Bool

    init(_ key: String, _ numbers: Int..., mode: RouteMode? = nil, cached: Bool = false) {
        self.key = key
        self.numbers = numbers
        self.mode = mode
        self.cached = cached
    }
    var text: String {
        let catalog = Translations.current
        guard Catalog.english[key] != nil else { return catalog.text("core_failed") }
        let args: [Any] = mode.map { [catalog.text($0.rawValue)] } ?? numbers.map { $0 as Any }
        let body = catalog.text(key, args)
        return cached ? body + " " + catalog.text("cache_reply") : body
    }
}

struct Issue: LocalizedError {
    let notice: Notice
    init(_ key: String) { notice = Notice(key) }
    init(_ notice: Notice) { self.notice = notice }
    var errorDescription: String? { notice.text }
}
func safeError(_ error: Error) -> String { safeNotice(error).text }
func safeNotice(_ error: Error) -> Notice {
    if let issue = error as? Issue { return issue.notice }
    if let e = error as? URLError {
        switch e.code {
        case .notConnectedToInternet: return Notice("no_network")
        case .cannotFindHost, .dnsLookupFailed: return Notice("resolve_failure")
        case .timedOut: return Notice("timed_out")
        case .serverCertificateUntrusted, .secureConnectionFailed: return Notice("tls_failure")
        case .appTransportSecurityRequiresSecureConnection: return Notice("https_required")
        default: return Notice("fetch_failed")
        }
    }
    return Notice("read_failure")
}
func now() -> Int64 { Int64(Date().timeIntervalSince1970) }
func duration(_ seconds: Int64) -> String { String(format: "%02lld:%02lld:%02lld", seconds/3600, seconds%3600/60, seconds%60) }
func bytes(_ n: Int64) -> String {
    var v = Double(max(0, n))
    var i = 0
    let units = ["B","KB","MB","GB","TB","PB","EB"]
    while v >= 1024 && i < units.count - 1 { i += 1; v /= 1024 }
    return String(format: i == 0 || v >= 100 ? "%.0f" : "%.1f", v) + " " + units[i]
}
func dateText(_ seconds: Int64, full: Bool = false) -> String {
    guard (1...253402300799).contains(seconds) else { return tr("unset") }
    let df = DateFormatter()
    df.locale = Translations.current.locale
    df.setLocalizedDateFormatFromTemplate(full ? "yMd" : "MdHm")
    return df.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
}
func webURL(_ raw: String) -> URL? {
    guard raw.utf8.count <= 16384, raw.rangeOfCharacter(from:.whitespacesAndNewlines) == nil, let u = URL(string: raw), ["https", "http"].contains(u.scheme?.lowercased()),
          u.user == nil, u.password == nil, !(u.host ?? "").isEmpty else { return nil }
    return u
}

enum RouteMode: String, Codable, CaseIterable, Identifiable {
    case rule, global, direct
    var id: String { rawValue }
    var title: String {
        switch self { case .rule: tr("rule"); case .global: tr("global"); case .direct: tr("direct") }
    }
    var image: String {
        switch self { case .rule: "list.bullet"; case .global: "globe"; case .direct: "arrow.up.right" }
    }
}
struct Profile: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var revision = UUID().uuidString
    var name = ""
    var url = ""
    var updated: Int64 = now()
    var interval: Int64 = 1440
    var upload: Int64 = 0
    var download: Int64 = 0
    var total: Int64 = 0
    var expire: Int64 = 0
    var nodes = 0
    var providers = 0
    var ruleCount = 0
    var selected: [String:String] = [:]
    var extra = ""
    // Older indexes have just the flag. Store a localized key and numbers
    // for new failures, never a transport error string or a subscription URL.
    var failed = false
    var refreshFailure: Notice?
    var refreshError: Notice? {
        remote && failed ? (refreshFailure ?? Notice("kept_profile")) : nil
    }
    mutating func setRefreshError(_ reason: Notice?) {
        failed = reason != nil
        refreshFailure = reason
    }
    var remote: Bool { !url.isEmpty }
    var label: String {
        remote ? name : Translations.current.localProfileLabel(name, demo:nodes == 0 && providers == 0 && ruleCount == 1)
    }
    var expired: Bool { expire > 0 && expire < now() }
    var usage: Int64 { upload > Int64.max - download ? .max : upload + download }
    var due: Bool { remote && interval > 0 && now() - updated >= interval * 60 }
}
struct Preferences: Codable, Equatable {
    var profiles: [Profile] = []
    var active = ""
    var mode = RouteMode.rule
    var theme = "system"
    var ipv6 = false
    var dns = ""
    var testURL = defaultTest
    var closeOld = false
    var autoConnect = false
    var profile: Profile? { profiles.first { $0.id == active } }
}
struct Node: Codable, Hashable, Identifiable {
    var name: String
    var type: String
    var delay: Int
    var generated: Bool?
    var label: String { generated == true ? tr("generated_group") : Translations.current.policyLabel(name) }
    var kind: String {
        switch type.lowercased() {
        case "selector", "select": tr("manual")
        case "urltest": tr("auto_test")
        case "fallback": tr("fallback")
        case "loadbalance": tr("balance")
        case "direct": tr("direct")
        case "reject": tr("reject")
        default: type
        }
    }
    var id: String { name }
}
struct Policy: Codable, Equatable, Identifiable {
    var name: String
    var type: String
    var now: String
    var manual: Bool
    var items: [Node]
    var id: String { name }
    var generated: Bool?
    var label: String { generated == true ? tr("generated_group") : (name == "GLOBAL" ? tr("global_proxy") : Translations.current.policyLabel(name)) }
    var activeLabel: String { items.first { $0.name == now }?.label ?? Translations.current.policyLabel(now) }
    var kind: String {
        switch type.lowercased() {
        case "selector": tr("manual")
        case "urltest": tr("auto_test")
        case "fallback": tr("fallback")
        case "loadbalance": tr("balance")
        default: type
        }
    }
}
struct HostConnection: Codable, Identifiable, Equatable {
    let id, host, network, app, rule, chain: String
    let upload, download, started: Int64
}
struct Reply: Codable {
    var shareNodes: [String]?
    var endpoint: String?
    var error, name, url, mode, revision: String?
    var failure: Notice?
    var nodes, providers, ruleCount, count: Int?
    var interval, upload, download, total, expire, up, down, seconds: Int64?
    var groups: [Policy]?
    var rules: [String]?
    var delays: [String:Int]?
    var connections: [HostConnection]?
    var running, partial: Bool?
}
struct CoreRequest: Codable {
    var op: String
    var home, url, usage, interval, disposition, mode, group, node, testURL, id, dns, extra: String?
    var selected: [String:String]?
    var ipv6: Bool?
    init(_ op: String, prefs: Preferences? = nil, profile: Profile? = nil) {
        self.op = op
        if let prefs {
            self.mode = prefs.mode.rawValue
            ipv6 = prefs.ipv6; dns = prefs.dns; testURL = prefs.testURL
            let p = profile ?? prefs.profile
            selected = p?.selected; extra = p?.extra
        }
    }
}
struct LaunchConfig: Codable {
    let revision: String
    var request: CoreRequest
}
enum Disk {
    static var appID: String { Bundle.main.object(forInfoDictionaryKey: "FlowIdentifier") as? String ?? "app.vergeflow.mobile" }
    static var group: String { Bundle.main.object(forInfoDictionaryKey: "FlowGroup") as? String ?? "group." + appID }
    static func root() throws -> URL {
        let fm = FileManager.default
        #if targetEnvironment(simulator)
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        #else
        guard let dir = fm.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw Issue("app_group")
        }
        #endif
        var url = dir.appendingPathComponent("VergeFlow", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return url
    }
    static func path(_ name: String) throws -> URL {
        guard !name.isEmpty, !name.contains("/"), !name.contains("..") else { throw Issue("bad_id") }
        return try root().appendingPathComponent(name)
    }
    static func save(_ data: Data, _ name: String) throws {
        try data.write(to: path(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func saveJSON<T: Encodable>(_ value: T, _ name: String) throws {
        try save(JSONEncoder().encode(value), name)
    }
    static func read(_ name: String) throws -> Data {
        try Data(contentsOf: path(name), options: [.mappedIfSafe])
    }
    static func readJSON<T: Decodable>(_ name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: read(name))
    }
    static func discard(_ name: String) { try? FileManager.default.removeItem(at: path(name)) }
    static func writeFailure(_ notice: Notice) { try? saveJSON(notice, "failure") }
}

enum Engine {
    private static let base: Result<URL, Error> = Result {
        let location = try Disk.path("app-core")
        try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
        for (name, ext, size) in [("geoip","metadb",8518834),("GeoSite","dat",4375397)] {
            let target = location.appendingPathComponent(name + "." + ext)
            if (try? target.resourceValues(forKeys:[.fileSizeKey]).fileSize) == size { continue }
            let id = name + "." + ext
            guard let path = Bundle.main.url(forResource: id, withExtension: "lzma") else { throw Issue("rules_missing") }
            var unpack = CoreRequest("bundledRules")
            unpack.home = location.path
            unpack.id = id
            _ = try Engine.call(unpack, body: Data(contentsOf:path,options:[.mappedIfSafe]))
            guard try target.resourceValues(forKeys:[.fileSizeKey]).fileSize == size else { throw Issue("rules_missing") }
            try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath:target.path)
        }
        return location
    }
    static func call(_ request: CoreRequest, body: Data = Data()) throws -> Reply {
        guard body.count <= flowLimit else { throw Issue("too_large") }
        let requestData = try JSONEncoder().encode(request)
        guard requestData.count <= (2 << 20) else { throw Issue("bad_request") }
        let ptr: UnsafeMutablePointer<CChar>? = requestData.withUnsafeBytes { r in
            body.withUnsafeBytes { b in
                VFCall(UnsafeMutablePointer(mutating: r.bindMemory(to: CChar.self).baseAddress), Int32(r.count),
                       UnsafeMutablePointer(mutating: b.bindMemory(to: CChar.self).baseAddress), Int32(b.count), -1)
            }
        }
        guard let ptr else { throw Issue("core_failed") }
        defer { free(ptr) }
        let value = try JSONDecoder().decode(Reply.self, from: Data(bytesNoCopy: ptr, count: strlen(ptr), deallocator: .none))
        if let error = value.error { throw Issue(Catalog.errors[error] ?? "core_failed") }
        return value
    }
    static func run(_ request: CoreRequest, body: Data = Data()) async throws -> Reply {
        try await Task.detached(priority: .userInitiated) {
            var q = request
            q.home = try base.get().path
            return try call(q, body: body)
        }.value
    }
}
