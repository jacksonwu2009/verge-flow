// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct RulesScreen: View {
    @EnvironmentObject private var store: Store
    @State private var rules: [String] = []
    @State private var shown: [Int] = []
    @State private var query = ""
    @State private var error = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            SearchBox(prompt:tr("search_rules"),query:$query)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            Text(tr("rules_order", shown.count, store.settings.mode.title)).caption()
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(shown,id:\.self) { i in
                        if rules.indices.contains(i) {
                            let rule = rules[i]
                            VStack(alignment:.leading,spacing:8) {
                                HStack { Badge(value:String(rule.prefix(while:{ $0 != "," }).prefix(32))); Spacer(); Text("#\(i+1)").caption(12) }
                                Text(Translations.current.ruleLabel(rule)).font(.subheadline).foregroundStyle(Color.ink).textSelection(.enabled)
                            }.panel(14)
                        }
                    }
                }.padding(.bottom,16)
            }
        }.padding(.horizontal,18).screen(tr("routing"))
            .task { do { rules = try await store.rules(); shown = Array(rules.indices) } catch { self.error = safeError(error) } }
            .task(id:query) {
                let source = rules, value = query, catalog = Translations.current
                let result = await Task.detached(priority:.userInitiated) {
                    source.indices.filter { value.isEmpty || source[$0].localizedCaseInsensitiveContains(value) ||
                        catalog.ruleLabel(source[$0]).matchesLabel(value) }
                }.value
                if !Task.isCancelled && rules.count == source.count { shown = result }
            }
    }
}
struct EventsScreen: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        ScrollView {
            LazyVStack(spacing:10) {
                Text(tr("log_hint")).caption(14).panel()
                ForEach(store.events) { e in
                    VStack(alignment:.leading,spacing:6) {
                        Text(dateText(e.when)).caption(12)
                        Text(e.text).foregroundStyle(Color.ink).font(.subheadline)
                    }.panel(14)
                }
                if store.events.isEmpty { Text(tr("no_events")).caption().padding(.top,10) }
            }.padding(.horizontal,18)
        }.screen(tr("events")).toolbar { Button(tr("clear")) { store.events = [] } }
    }
}
struct ConnectionsScreen: View {
    @EnvironmentObject private var store: Store
    @State private var rows: [HostConnection] = []
    @State private var query = ""
    @State private var confirm = false
    var filtered: [HostConnection] {
        rows.filter { query.isEmpty || $0.host.localizedCaseInsensitiveContains(query) ||
            $0.rule.localizedCaseInsensitiveContains(query) || $0.chain.localizedCaseInsensitiveContains(query) ||
            Translations.current.chainLabel($0.chain).matchesLabel(query) }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            SearchBox(prompt:tr("search_hosts"), query:$query)
            Text(tr("connection_count", filtered.count) + "  ·  " + tr("max_connections")).caption()
            ScrollView {
                LazyVStack(spacing:10) {
                    if filtered.isEmpty {
                        Blank(symbol:"waveform.path.ecg",title:store.connected ? tr("no_connections") : tr("offline"),hint:tr("see_connections"))
                    }
                    ForEach(filtered) { c in
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Text(c.host).titleText(15); Spacer()
                                HeaderButton(icon:"xmark", label:tr("close_connection"),tint:.muted) { store.closeConnections(c.id) }
                            }
                            Text(c.network.uppercased() + " · " + c.rule).caption()
                            Text(Translations.current.chainLabel(c.chain)).font(.footnote).foregroundStyle(Color.flow)
                            Text(metric("↓ \(bytes(c.download))   ↑ \(bytes(c.upload))   ·   \(duration(max(0, now()-c.started)))")).caption(12)
                        }.panel(14)
                    }
                }.padding(.bottom,16)
            }
        }.padding(.horizontal,18).screen(tr("connections"))
            .toolbar { Button(tr("close_all")) { confirm = true }.disabled(rows.isEmpty) }
            .alert(tr("close_confirm"),isPresented:$confirm) {
                Button(tr("close_all"),role:.destructive) { store.closeConnections() }
                Button(tr("cancel"),role:.cancel) { }
            } message: { Text(tr("close_note")) }
            .task {
                while !Task.isCancelled {
                    rows = (try? await store.connections()) ?? []
                    try? await Task.sleep(for:.seconds(1))
                }
            }
    }
}
