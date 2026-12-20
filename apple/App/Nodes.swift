// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct NodesScreen: View {
    @EnvironmentObject private var store: Store
    @State private var chosen = ""
    @State private var search = ""
    @State private var sorted = false
    private var options: [Policy] {
        let groups = store.groups
        let standard = groups.filter { $0.name != "GLOBAL" }
        if store.settings.mode == .global { return groups.filter { $0.name == "GLOBAL" } + standard }
        return standard.isEmpty ? groups : standard
    }
    private var current: Policy? { options.first(where: { $0.name == chosen }) ?? options.first }
    private func delay(_ node: Node) -> Int { store.delays[node.name] ?? node.delay }
    private func shown(_ group: Policy) -> [Node] {
        var list = group.items.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.label.matchesLabel(search) || $0.type.localizedCaseInsensitiveContains(search) || $0.kind.localizedCaseInsensitiveContains(search) }
        if sorted {
            list.sort { (delay($0) <= 0 ? Int.max : delay($0)) < (delay($1) <= 0 ? Int.max : delay($1)) }
        }
        return list
    }
    var body: some View {
        VStack(spacing: 12) {
            Header(title: tr("proxies")) {
                if store.current != nil {
                    NavigationLink(value: FlowDestination.rules) {
                        Image(systemName:"list.bullet").font(.system(size:20,weight:.medium)).foregroundStyle(Color.ink)
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(tr("routing"))
                }
            }
            if store.current == nil {
                Blank(symbol:"point.3.connected.trianglepath.dotted",title:tr("no_proxies"),hint:tr("setup_proxies"),label:tr("add_profile")) {
                    store.editorError = nil; store.draft = Draft()
                }
            } else if let group = current {
                if options.count > 1 {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:8) {
                            ForEach(options) { item in
                                let selected = item.name == group.name
                                Button { chosen = item.name; search = "" } label: {
                                    Text(item.label).font(.system(size:14, weight:.semibold))
                                        .foregroundStyle(selected ? Color.white : Color.ink)
                                        .lineLimit(1).frame(maxWidth:220)
                                        .padding(.horizontal,16).padding(.vertical,11)
                                        .background(selected ? Color(hex:0x4356db) : Color.flowPanel,in:Capsule())
                                }.buttonStyle(FlowButtonStyle())
                            }
                        }
                    }.contentMargins(.bottom,0,for:.scrollContent)
                }
                VStack(alignment:.leading,spacing:7) {
                    HStack {
                        VStack(alignment:.leading,spacing:5) {
                            Text(tr("options", group.kind, group.items.count)).caption(12)
                            Text(group.activeLabel.nonEmpty ?? tr("waiting")).titleText().lineLimit(1)
                        }
                        Spacer()
                        Button { store.test(group) } label: {
                            if store.testing.isEmpty { Label(tr("test"),systemImage:"speedometer").font(.system(size:14,weight:.semibold)) }
                            else { ProgressView().controlSize(.small) }
                        }.buttonStyle(FlowButtonStyle(tinted:true)).disabled(!store.testing.isEmpty || group.items.isEmpty)
                            .accessibilityIdentifier("benchmark")
                    }
                    if store.settings.mode == .direct { Text(tr("direct_note")).caption(12) }
                    else if !group.manual { Text(tr("auto_note")).caption(12) }
                }.panel(15)
                HStack(spacing:8) {
                    SearchBox(prompt: tr("search_proxy"), query: $search)
                        .accessibilityIdentifier("proxy-search")
                    Button { sorted.toggle() } label: {
                        Image(systemName:"arrow.up.arrow.down").frame(width:46,height:46)
                            .foregroundStyle(sorted ? Color.flow : Color.muted)
                            .background(sorted ? Color.flowTint : Color.flowPanel,in:RoundedRectangle(cornerRadius:15))
                    }.accessibilityLabel(sorted ? tr("original_order") : tr("sort_latency"))
                }
                ScrollView {
                    let list = shown(group)
                    if group.items.isEmpty {
                        Blank(symbol:"network", title:tr("no_proxies"), hint:tr("fetch_proxies"))
                    } else if list.isEmpty {
                        HStack(spacing:12) {
                            SymbolTile(symbol:"network",size:36)
                            VStack(alignment:.leading,spacing:4) {
                                Text(tr("no_match_proxy")).titleText(15)
                                Text(tr("retry_search")).caption(13)
                            }
                        }.panel(16)
                    }
                    LazyVStack(spacing:9) {
                        ForEach(Array(list.enumerated()), id: \.offset) { _, node in
                            NodeRow(group:group, node: node, latency: delay(node))
                        }
                    }.padding(.bottom,24)
                }.scrollDismissesKeyboard(.interactively)
            } else {
                Blank(symbol:"network",title:tr("no_groups"),hint:tr("check_groups"),label:tr("manage_profiles")) { store.page = 2 }
            }
        }
        .padding(.horizontal,18).frame(maxWidth:680).tabScreen()
        .onChange(of:store.settings.mode) { _, _ in chosen = "" }
        .onChange(of:store.settings.active) { _, _ in chosen = ""; search = "" }
    }
}
private struct NodeRow: View {
    @EnvironmentObject private var store: Store
    let group: Policy
    let node: Node
    let latency: Int
    var selected: Bool { group.now == node.name }
    var tint: Color {
        switch latency { case ..<0: .red; case 0: .muted; case 1..<300: .okay; case 300..<700: .orange; default: .red }
    }
    var body: some View {
        HStack(spacing:6) {
            Button {
                if !selected && group.manual { store.choose(group,node:node) }
            } label: {
                HStack(spacing:12) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.system(size:20))
                        .foregroundStyle(selected ? Color.flow : Color.muted.opacity(0.5))
                    VStack(alignment:.leading,spacing:4) {
                        Text(node.label).titleText(15).lineLimit(2)
                        Text(node.kind).caption(12)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(FlowButtonStyle()).accessibilityLabel(node.label).accessibilityAddTraits(selected ? .isSelected : [])
            Button { store.test(group,node:node) } label: {
                if store.testing == node.name || store.testing == group.name { ProgressView().controlSize(.small) }
                else {
                    HStack(spacing:4) {
                        Image(systemName:"cellularbars")
                        Text(latency > 0 ? metric("\(latency) ms") : latency == 0 ? tr("test") : tr("timeout"))
                    }.font(.system(size:12,weight:.medium)).foregroundStyle(tint).frame(minWidth:50,minHeight:40)
                }
            }.disabled(!store.testing.isEmpty).accessibilityLabel(tr("test_node", node.label))
                .accessibilityValue(latency > 0 ? metric("\(latency) ms") : latency == 0 ? tr("untested") : tr("timeout"))
        }.padding(.horizontal,15).padding(.vertical,12)
            .background(selected ? Color.flowTint : Color.flowPanel,in:RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).stroke(selected ? Color.flow.opacity(0.4) : .clear,lineWidth:1))
    }
}
