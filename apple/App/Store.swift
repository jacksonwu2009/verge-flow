// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import SwiftUI
import NetworkExtension

struct Draft: Identifiable {
    let id = UUID()
    var name = ""
    var url = ""
    var text = ""
    var original: Profile?
    init(name: String = "", url: String = "", text: String = "", original: Profile? = nil) {
        self.name = name; self.url = url; self.text = text; self.original = original
    }
}
struct Event: Identifiable {
    let id = UUID()
    let when = now()
    let notice: Notice
    var text: String { notice.text }
}
struct Sample: Equatable { let up: Int64; let down: Int64 }

enum RefreshTarget: Equatable {
    case all, profile(String)
    func includes(_ p: Profile) -> Bool {
        p.remote && (self == .all || self == .profile(p.id))
    }
}

struct RefreshFeedback: Identifiable {
    let id = UUID()
    let total: Int
    var saved = 0
    var firstFailure: Notice?
    var reconnect = false

    var text: String {
        if saved == 0, let reason = firstFailure { return tr("kept_profile") + " " + reason.text }
        if total == 1 { return tr(reconnect ? "new_profile_reconnect" : "updated_profile") }
        var summary = tr("updated_count", saved, total)
        if saved < total { summary += " · " + tr("update_failed") + " × " + String(total - saved) }
        if reconnect { summary += " · " + tr("reconnect") }
        return summary
    }
}

private final class SecureRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let next = request.url, webURL(next.absoluteString) != nil,
              !(response.url?.scheme == "https" && next.scheme != "https") else { completionHandler(nil); return }
        completionHandler(request)
    }
}

private struct Source {
    var data: Data
    var disposition: String?
    var usage: String?
    var interval: String?
    static func fetch(_ url: String) async throws -> Source {
        guard let endpoint = webURL(url) else { throw Issue("invalid_url") }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("clash.meta/v1.19.35 VergeFlow/1.0 iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/yaml, text/yaml, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 45
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: SecureRedirect())
        guard let h = response as? HTTPURLResponse else { throw Issue("no_http") }
        guard (200...299).contains(h.statusCode) else {
            let status = h.statusCode
            if status == 401 || status == 403 {
                var prefix = Data()
                do {
                    for try await b in bytes { prefix.append(b); if prefix.count >= 16384 { break } }
                } catch { }
                let result = String(decoding:prefix,as:UTF8.self).lowercased()
                let cache = h.value(forHTTPHeaderField:"CF-Cache-Status")?.lowercased()=="hit"
                if ["token is error","invalid token","token expired","token is invalid"].contains(where:result.contains) {
                    throw Issue(Notice("token_rejected", status, cached: cache))
                }
                throw Issue(Notice("access_denied", status, cached: cache))
            }
            if status == 429 { throw Issue("rate_limit") }
            throw Issue(Notice("download_failed", status))
        }
        guard response.expectedContentLength <= flowLimit else { throw Issue("too_large") }
        var body = Data()
        body.reserveCapacity(Int(max(0, response.expectedContentLength)))
        for try await value in bytes {
            if body.count >= flowLimit { throw Issue("too_large") }
            body.append(value)
        }
        let head = String(decoding:body.prefix(384),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if head.hasPrefix("<html") || head.hasPrefix("<!doctype html") {
            throw Issue("web_page")
        }
        let key = h.allHeaderFields.keys.compactMap { $0 as? String }.first { $0.lowercased().hasSuffix("subscription-userinfo") }
        return Source(data: body, disposition: h.value(forHTTPHeaderField: "Content-Disposition"),
                      usage: key.flatMap { h.value(forHTTPHeaderField: $0) }, interval: h.value(forHTTPHeaderField: "Profile-Update-Interval"))
    }
}

@MainActor final class Store: ObservableObject {
    @Published private(set) var settings = Preferences()
    @Published var page = 0
    @Published var draft: Draft?
    @Published var groups: [Policy] = []
    @Published var phase = Phase.off
    @Published var stats = Reply()
    @Published var history: [Sample] = []
    @Published var events: [Event] = []
    @Published var delays: [String:Int] = [:]
    @Published var testing = ""
    @Published var message: Notice?
    @Published var editorError: Notice?
    @Published private var busyKey = ""
    @Published private(set) var refreshing: RefreshTarget?
    @Published var refreshFeedback: RefreshFeedback?
    private var updatingDue = false
    var busy: String { busyKey.isEmpty ? "" : tr(busyKey) }
    @Published private(set) var switchingTo = ""
    private var cancelSwitch = false
    private var pollEpoch = 0
    @Published var runningRevision = ""
    @Published var lastFailure: Notice?
    @Published var isReady = false
    private let tunnel = Tunnel()
    private var observation: NSObjectProtocol?
    private var pollingEpoch: Int?
    private var loading = false
    private var lastPreview = UUID()
    private var readOnly = false
    private var tick = 0
    private var changingConnection = false
    var current: Profile? { settings.profile }
    var connected: Bool { phase == .on }
    var switching: Bool { phase == .starting || phase == .stopping }

    func record(_ notice: Notice) {
        events.insert(Event(notice: notice), at: 0)
        if events.count > 100 { events.removeLast() }
    }
    func report(_ notice: Notice) {
        if draft == nil { message = notice } else { editorError = notice }
        record(notice)
    }
    func perform(_ titleKey: String = "", block: @escaping () async throws -> Void) {
        guard !loading else { return }
        loading = true; busyKey = titleKey; editorError = nil
        Task { @MainActor in
            defer { busyKey = ""; loading = false }
            do { try await block() }
            catch { report(safeNotice(error)) }
        }
    }
    private func save(_ prefs: Preferences) throws {
        guard !readOnly else { throw Issue("no_writes") }
        // Publish only after both the extension input and the index are saved.
        try writeLaunch(prefs)
        do { try Disk.saveJSON(prefs, "index.json") }
        catch { try? writeLaunch(settings); throw error }
        if settings != prefs { settings = prefs }
    }
    private func writeLaunch(_ prefs: Preferences) throws {
        if let p = prefs.profile {
            let q = CoreRequest("activate", prefs: prefs)
            try Disk.saveJSON(LaunchConfig(revision: p.revision, request: q), "launch.json")
        } else { Disk.discard("launch.json") }
    }
    func update(_ modify: (inout Preferences) -> Void) throws {
        var updated = settings
        modify(&updated)
        try save(updated)
    }
    func open() async {
        guard !isReady else { await poll(); return }
        do {
            if FileManager.default.fileExists(atPath: try Disk.path("index.json").path) {
                settings = try Disk.readJSON("index.json")
            }
        } catch {
            readOnly = true
            lastFailure = safeNotice(error)
        }
        do { try await tunnel.restore() } catch { record(Notice("vpn_config_error")) }
        observation = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.poll() }
        }
        isReady = true
        await poll()
        if !connected { await preview() }
        await refreshDue()
    }
    func refreshDue() async {
        guard !readOnly, !loading, draft == nil else { return }
        loading = true
        updatingDue = true
        defer {
            updatingDue = false
            loading = false
            // A tap during an automatic download waits for that save and
            // then resolves the latest revision. Never race the two writes.
            if let target = refreshing { runRefresh(target) }
        }
        for p in settings.profiles where p.due {
            if Task.isCancelled || refreshing != nil || draft != nil { return }
            do { try await refresh(p) }
            catch is CancellationError { return }
            catch { record(safeNotice(error)) }
        }
    }
    func refreshSubscriptions(_ target: RefreshTarget) {
        guard refreshing == nil else { return }
        guard !loading || updatingDue else { report(Notice("wait")); return }
        refreshing = target
        refreshFeedback = nil
        if !updatingDue { runRefresh(target) }
    }
    private func runRefresh(_ target: RefreshTarget) {
        perform {
            defer { self.refreshing = nil }
            let profiles = self.settings.profiles.filter(target.includes)
            guard !profiles.isEmpty else { throw Issue("changed") }
            var result = RefreshFeedback(total: profiles.count)
            for profile in profiles {
                if Task.isCancelled { return }
                do {
                    try await self.refresh(profile)
                    result.saved += 1
                    if self.connected && self.settings.active == profile.id { result.reconnect = true }
                } catch is CancellationError { return }
                catch {
                    let reason = safeNotice(error)
                    if result.firstFailure == nil { result.firstFailure = reason }
                    self.record(reason)
                }
            }
            self.refreshFeedback = result
        }
    }
    private func body(_ profile: Profile) throws -> Data { try Disk.read(profile.revision + ".flow") }
    func nodeInfo(_ profile: Profile, name: String = "") async throws -> Reply {
        guard !profile.remote, settings.profiles.contains(where: {
            !$0.remote && $0.id == profile.id && $0.revision == profile.revision
        }) else { throw Issue("changed") }
        var q = CoreRequest("nodeShare")
        q.node = name
        let bytes = try await Task.detached(priority:.userInitiated) {
            try Disk.read(profile.revision + ".flow")
        }.value
        try Task.checkCancellation()
        return try await Engine.run(q, body:bytes)
    }
    func localText(_ profile: Profile) throws -> String {
        let data = try body(profile)
        if data.count > 512 * 1024 { throw Issue("external_edit") }
        return String(decoding: data, as: UTF8.self)
    }
    func preview() async {
        guard let p = current, phase == .off else { if current == nil { groups = [] }; return }
        let requestID = UUID(); lastPreview = requestID
        do {
            let result = try await Engine.run(CoreRequest("preview", prefs: settings), body: body(p))
            if current == p && phase == .off && lastPreview == requestID { groups = result.groups ?? [] }
        } catch { record(safeNotice(error)) }
    }
    func openURL(_ incoming: URL) {
        Task {
            do {
                var q = CoreRequest("link")
                if incoming.scheme == "vergeflow" && incoming.host == "import" {
                    q.url = incoming.absoluteString.replacingOccurrences(of: "vergeflow://import?", with: "clash://install-config?")
                } else {
                    guard incoming.host == "install-config" else { throw Issue("invalid_url") }
                    q.url = incoming.absoluteString
                }
                let info = try await Engine.run(q)
                guard let url = info.url, webURL(url) != nil else { throw Issue("invalid_url") }
                editorError = nil
                draft = Draft(name: String((info.name ?? "").prefix(60)), url: url)
            } catch { report(safeNotice(error)) }
        }
    }
    func importFile(_ url: URL) {
        perform("reading") {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= flowLimit else { throw Issue("too_large") }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: flowLimit + 1) ?? Data()
            try await self.store(name: url.deletingPathExtension().lastPathComponent, url: "", data: data)
            self.draft = nil; self.page = 2
        }
    }
    func store(name: String, url: String, data: Data?, old: Profile? = nil, interval: Int64? = nil, extra: String? = nil) async throws {
        let source: Source
        if let data { source = Source(data: data) } else { source = try await Source.fetch(url) }
        guard !source.data.isEmpty && source.data.count <= flowLimit else { throw Issue("invalid_body") }
        var q = CoreRequest("inspect", prefs: settings, profile: old)
        q.url = url; q.interval = source.interval; q.disposition = source.disposition; q.usage = source.usage
        q.selected = old?.selected ?? [:]; q.extra = extra ?? old?.extra ?? ""
        let info = try await Engine.run(q, body: source.data)
        var p = old ?? Profile()
        p.revision = UUID().uuidString
        let fileName = (info.name ?? "") as NSString
        let guess = (fileName.lastPathComponent as NSString).deletingPathExtension
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        p.name = String((!title.isEmpty ? title : !guess.isEmpty ? guess : webURL(url)?.host ?? tr("local")).prefix(60))
        p.url = url; p.updated = now(); p.setRefreshError(nil)
        p.interval = url.isEmpty ? 0 : interval ?? old?.interval ?? ((info.interval ?? 0) > 0 ? min(43200, max(60, info.interval ?? 1440)) : 1440)
        p.upload = info.upload ?? 0; p.download = info.download ?? 0; p.expire = info.expire ?? 0
        p.total = info.total ?? 0; p.nodes = info.nodes ?? 0; p.providers = info.providers ?? 0
        p.ruleCount = info.ruleCount ?? 0; p.extra = q.extra ?? ""
        var prefs = settings
        if let old {
            guard let index = prefs.profiles.firstIndex(where: { $0.revision == old.revision }) else { throw Issue("changed") }
            p.selected = prefs.profiles[index].selected
            prefs.profiles[index] = p
        } else {
            prefs.profiles.insert(p, at: 0)
            if prefs.active.isEmpty { prefs.active = p.id }
        }
        try Task.checkCancellation()
        try Disk.save(source.data, p.revision + ".flow")
        do { try save(prefs) }
        catch { Disk.discard(p.revision + ".flow"); throw error }
        if let old { Disk.discard(old.revision + ".flow") }
        if settings.active == p.id && !connected { groups = info.groups ?? []; delays = [:]; lastFailure = nil }
        record(Notice(old == nil ? "added" : "updated_profile"))
    }
    private func refresh(_ p: Profile) async throws {
        guard p.remote, settings.profiles.contains(where: { $0.id == p.id && $0.revision == p.revision })
        else { throw Issue("changed") }
        do { try await store(name: p.name, url: p.url, data: nil, old: p) }
        catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if !readOnly, let i = settings.profiles.firstIndex(where: { $0.id == p.id && $0.revision == p.revision }) {
                var next = settings
                next.profiles[i].setRefreshError(safeNotice(error))
                // A failure changes metadata only. Keep the last working launch input.
                if next != settings {
                    try Disk.saveJSON(next, "index.json")
                    settings = next
                }
            }
            throw error
        }
    }

    func edit(_ p: Profile, name: String, url: String, text: String?, interval: Int64, extra: String) async throws {
        guard let index = settings.profiles.firstIndex(where: { $0.revision == p.revision }) else { throw Issue("changed") }
        if text != nil || url != p.url {
            try await store(name: name, url: url, data: text.map { Data($0.utf8) }, old: p, interval: interval, extra: extra)
        } else {
            var edited = p
            edited.name = String(name.prefix(60)); edited.interval = interval; edited.extra = extra
            if extra != p.extra {
                let info = try await Engine.run(CoreRequest("preview", prefs: settings, profile: edited), body: body(p))
                edited.ruleCount = info.ruleCount ?? p.ruleCount
                if settings.active == p.id && !connected { groups = info.groups ?? [] }
            }
            try update { $0.profiles[index] = edited }
        }
        record(Notice("saved"))
    }
    func choose(_ p: Profile) {
        guard settings.active != p.id, !loading, !switching, isReady else { return }
        let original = phase
        switchingTo = p.id
        cancelSwitch = false
        pollEpoch &+= 1
        lastPreview = UUID()
        perform {
            defer { self.switchingTo = ""; self.cancelSwitch = false }
            guard !self.readOnly else { throw Issue("no_writes") }
            guard let target = self.settings.profiles.first(where: { $0.id == p.id }) else { throw Issue("changed") }
            var next = self.settings
            next.active = target.id
            let info: Reply
            do { info = try await Engine.run(CoreRequest("preview", prefs: next), body: self.body(target)) }
            catch {
                if self.cancelSwitch && self.tunnel.phase == .on { try await self.tunnel.stop() }
                throw error
            }
            guard self.tunnel.phase == original else { throw Issue("wait") }
            if original == .on {
                guard try await self.replaceTunnel(next, target: target) else { return }
            } else {
                try self.save(next)
            }
            self.groups = info.groups ?? []
            self.delays = [:]; self.lastFailure = nil
            self.record(Notice("switched"))
            if original == .on { self.record(Notice("vpn_connected")) }
        }
    }

    // Stage the extension's input separately. A failed launch never commits
    // the new selection to the profile index. An explicit stop always wins.
    private func replaceTunnel(_ next: Preferences, target: Profile) async throws -> Bool {
        phase = .stopping
        do { try await tunnel.stopAndWait() }
        catch { phase = tunnel.phase; throw error }
        record(Notice("vpn_disconnected"))
        runningRevision = ""; stats = Reply(); history = []; tick = 0
        phase = .off
        if cancelSwitch { return false }
        Disk.discard("failure")
        try writeLaunch(next)
        phase = .starting
        do {
            try await tunnel.start(autoConnect: next.autoConnect)
            let status = try await tunnel.waitForConnection(revision: target.revision, cancelled: { self.cancelSwitch })
            guard !cancelSwitch, tunnel.phase == .on else { throw CancellationError() }
            try Disk.saveJSON(next, "index.json")
            settings = next
            runningRevision = target.revision
            stats = status
            phase = .on
            return true
        } catch {
            // Also turn off on-demand retries if the target cannot start.
            defer { phase = tunnel.phase }
            let stopError: Error?
            do { try await tunnel.stopAndWait(); stopError = nil }
            catch { stopError = error }
            try writeLaunch(settings)
            Disk.discard("failure")
            if let stopError { throw stopError }
            if cancelSwitch { return false }
            lastFailure = safeNotice(error)
            throw error
        }
    }
    func delete(_ p: Profile) {
        perform {
            if p.id == self.settings.active && self.phase != .off { throw Issue("disconnect_first") }
            try self.update {
                $0.profiles.removeAll { $0.id == p.id }
                if $0.active == p.id { $0.active = $0.profiles.first?.id ?? "" }
            }
            Disk.discard(p.revision + ".flow")
            self.delays = [:]
            await self.preview()
        }
    }
    func setMode(_ mode: RouteMode) {
        guard settings.mode != mode, !switching else { return }
        perform {
            if self.connected {
                var q = CoreRequest("mode"); q.mode = mode.rawValue
                _ = try await self.tunnel.send(q)
                if self.settings.closeOld { _ = try await self.tunnel.send(CoreRequest("close")) }
            }
            try self.update { $0.mode = mode }
            self.record(Notice("mode", mode: mode))
        }
    }
    func choose(_ group: Policy, node: Node) {
        guard group.manual, !switching, var p = current else { return }
        perform {
            p.selected[group.name] = node.name
            let result: Reply
            if self.connected {
                var q = CoreRequest("select"); q.group = group.name; q.node = node.name
                result = try await self.tunnel.send(q)
                if self.settings.closeOld { _ = try await self.tunnel.send(CoreRequest("close")) }
            } else {
                result = try await Engine.run(CoreRequest("preview", prefs: self.settings, profile: p), body: self.body(p))
            }
            guard result.groups?.first(where: { $0.name == group.name })?.now == node.name else { throw Issue("cannot_select") }
            try self.update { if let i = $0.profiles.firstIndex(where: { $0.id == p.id }) { $0.profiles[i].selected = p.selected } }
            self.groups = result.groups ?? []
            self.record(Notice("switched_proxy"))
        }
    }
    func test(_ group: Policy, node: Node? = nil) {
        guard let p = current, testing.isEmpty, switchingTo.isEmpty else { return }
        testing = node?.name ?? group.name
        Task {
            defer { testing = "" }
            do {
                var q = CoreRequest("test", prefs: settings)
                q.group = group.name; q.node = node?.name
                let info: Reply
                if connected { info = try await tunnel.send(q) }
                else { info = try await Engine.run(q, body: body(p)) }
                if current?.revision == p.revision { delays.merge(info.delays ?? [:]) { _, new in new } }
                if info.partial == true { report(Notice("test_timeout")) }
            } catch { report(safeNotice(error)) }
        }
    }
    func startOrStop() {
        if !switchingTo.isEmpty {
            if phase != .off { cancelSwitch = true }
            return
        }
        if current == nil { editorError = nil; draft = Draft(); return }
        guard !switching else { return }
        perform {
            // Ignore old provider replies and intermediate notifications while
            // NetworkExtension is applying the command. stopVPNTunnel returns
            // before the old session actually leaves the connected state.
            let stopping = self.connected
            self.pollEpoch &+= 1
            self.changingConnection = true
            do {
                if stopping {
                    self.phase = .stopping
                    try await self.tunnel.stopAndWait()
                } else {
                    self.lastFailure = nil
                    try self.save(self.settings)
                    self.phase = .starting
                    try await self.tunnel.startAndWaitForStatus(autoConnect: self.settings.autoConnect)
                    self.runningRevision = self.current?.revision ?? ""
                }
            } catch {
                self.changingConnection = false
                self.phase = self.tunnel.phase
                throw error
            }
            self.changingConnection = false
            await self.poll()
        }
    }
    func poll() async {
        guard pollingEpoch != pollEpoch && !changingConnection && switchingTo.isEmpty else { return }
        let epoch = pollEpoch
        pollingEpoch = epoch
        defer { if pollingEpoch == epoch { pollingEpoch = nil } }
        let previous = phase
        let observed = tunnel.phase
        if observed != previous { phase = observed }
        if connected {
            do {
                let currentStats = try await tunnel.send(CoreRequest("status"))
                guard epoch == pollEpoch else { return }
                stats = currentStats
                if let revision = currentStats.revision, revision != runningRevision { runningRevision = revision }
                history.append(Sample(up: currentStats.up ?? 0, down: currentStats.down ?? 0))
                if history.count > 48 { history.removeFirst() }
                if previous != .on || tick % 12 == 0 {
                    let fresh = try await tunnel.send(CoreRequest("groups")).groups ?? []
                    guard epoch == pollEpoch else { return }
                    if groups != fresh { groups = fresh }
                }
                tick += 1
                if previous != .on {
                    record(Notice("vpn_connected"))
                    if runningRevision.isEmpty { runningRevision = current?.revision ?? "" }
                }
            } catch { if epoch == pollEpoch && previous != .on { record(safeNotice(error)) } }
        } else if phase == .off && previous != .off {
            runningRevision = ""; stats = Reply(); history = []
            if let failure = try? Disk.read("failure") {
                // Older extensions saved a localized sentence here. Do not echo
                // stale language, file contents, or an unrecognized diagnostic.
                lastFailure = (try? JSONDecoder().decode(Notice.self, from: failure)) ?? Notice("extension_error")
                Disk.discard("failure")
            }
            record(lastFailure ?? Notice("vpn_disconnected"))
            await preview()
        }
    }
    func rules() async throws -> [String] {
        if connected { return try await tunnel.send(CoreRequest("rules")).rules ?? [] }
        guard let p = current else { return [] }
        return try await Engine.run(CoreRequest("rules", prefs: settings), body: body(p)).rules ?? []
    }
    func connections() async throws -> [HostConnection] {
        if !connected { return [] }
        return try await tunnel.send(CoreRequest("connections")).connections ?? []
    }
    func closeConnections(_ id: String? = nil) {
        perform {
            var q = CoreRequest("close"); q.id = id
            _ = try await self.tunnel.send(q)
        }
    }
    #if targetEnvironment(simulator)
    // This checks the simulator's real native IP stack, without claiming a system VPN session.
    func validateOnSimulator() {
        guard let p = current else { return }
        perform("self_testing") {
            do {
                let info = try await Engine.run(CoreRequest("activate", prefs: self.settings), body: self.body(p))
                let result = try await Engine.run(CoreRequest("attach"))
                guard result.running == true else { throw Issue("core_failed") }
                _ = try await Engine.run(CoreRequest("stop"))
                self.report(Notice("test_passed", info.nodes ?? 0))
            } catch {
                _ = try? await Engine.run(CoreRequest("stop"))
                throw error
            }
        }
    }
    #endif
}
