// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ProfilesScreen: View {
    @EnvironmentObject private var store: Store
    @State private var remove: Profile?
    @State private var picker = false
    @State private var qr: QRRoute?
    private func add(_ p: Profile? = nil) {
        store.editorError = nil; store.draft = Draft(name:p?.label ?? "",url:p?.url ?? "",original:p)
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:13) {
                Header(title:tr("profiles")) {
                    if store.settings.profiles.contains(where:\.remote) {
                        SubscriptionRefreshButton(target: .all, label: tr("update_all"))
                    }
                    HeaderButton(icon:"plus",label:tr("add_profile"),tint:.flow) { add() }
                        .accessibilityIdentifier("flow-profiles-add")
                }
                HStack(alignment:.top,spacing:10) {
                    QRShortcut(icon:"link",key:"subscribe") { add() }
                    QRShortcut(icon:"viewfinder",key:"qr_scan") { qr = .scan }
                    QRShortcut(icon:"doc",key:"import_file") { picker = true }
                }.fixedSize(horizontal:false,vertical:true)
                if store.settings.profiles.isEmpty {
                    Blank(symbol:"folder",title:tr("no_profiles"),hint:tr("import_hint"),label:tr("add_profile")) { add() }
                } else {
                    Text(tr("profiles_count", store.settings.profiles.count)).caption().padding(.leading,5)
                    ForEach(store.settings.profiles) { p in
                        ProfileCard(p: p,edit: { add(p) },remove: { remove = p }, share: { qr = .share(p) })
                    }
                    Label(tr("apple_storage"),systemImage:"lock").caption(12).padding(6)
                }
            }.padding(.horizontal,18).padding(.bottom,24).frame(maxWidth:680)
        }
        .tabScreen()
        .fullScreenCover(item:$qr) { route in
            switch route {
            case .share(let profile):
                if profile.remote { QRShareScreen(title:profile.label,raw:profile.url) }
                else { NodeShareScreen(profile:profile) }
            case .scan: QRScanScreen()
            }
        }
        .fileImporter(isPresented:$picker,allowedContentTypes:[.data]) { result in
            if case let .success(url) = result { store.importFile(url) }
        }
        .alert(tr("delete_profile"),isPresented:Binding(get:{ remove != nil },set:{ if !$0 { remove = nil } }),presenting:remove) { p in
            Button(tr("delete"),role:.destructive) { store.delete(p) }
            Button(tr("cancel"),role:.cancel) { }
        } message: { p in Text(tr("delete_warning", p.label)) }
    }
}

private struct SubscriptionRefreshButton: View {
    @EnvironmentObject private var store: Store
    let target: RefreshTarget
    let label: String
    @State private var progress = false
    private var active: Bool { store.refreshing == target }
    var body: some View {
        Button { store.refreshSubscriptions(target) } label: {
            ZStack {
                if active && progress { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise").font(.system(size:20,weight:.medium)) }
            }
            .foregroundStyle(target == .all ? Color.ink : Color.flow)
            .frame(width:44,height:44).contentShape(Rectangle())
        }
        .buttonStyle(FlowButtonStyle(dimWhenDisabled:false))
        .disabled(store.refreshing != nil)
        .accessibilityLabel(label)
        .accessibilityValue(active ? tr("update_sub") : "")
        .task(id:active) {
            progress = false
            guard active else { return }
            try? await Task.sleep(for:.milliseconds(160))
            if !Task.isCancelled { progress = true }
        }
    }
}

private struct ProfileCard: View {
    @EnvironmentObject private var store: Store
    var p: Profile
    var edit, remove, share: () -> Void
    private var active: Bool { store.settings.active == p.id }
    private var switching: Bool { store.switchingTo == p.id }
    @State private var showProgress = false
    @State private var canShareNode = false
    private var sourceLabel: String {
        if p.remote { return tr("remote") + "  ·  " + tr("updated") + " " + dateText(p.updated) }
        return canShareNode ? tr("local") + "  ·  " + tr("imported") + " " + dateText(p.updated) : tr("local")
    }
    var body: some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                Button { store.choose(p) } label: {
                    HStack(spacing:12) {
                        SymbolTile(symbol:p.remote ? "globe" : "doc",tint:active ? .flow : .muted)
                            .opacity(switching && showProgress ? 0 : 1)
                            .overlay {
                                if switching && showProgress { ProgressView().controlSize(.small).tint(Color.flow) }
                            }
                            .task(id:switching) {
                                showProgress = false
                                if switching {
                                    try? await Task.sleep(for:.milliseconds(160))
                                    if !Task.isCancelled { showProgress = true }
                                }
                            }
                        VStack(alignment:.leading,spacing:4) {
                            Text(p.label).titleText(17).lineLimit(2)
                            Text(sourceLabel).caption().lineLimit(2)
                        }
                        Spacer(minLength:4)
                        ZStack(alignment:.trailing) {
                            Badge(value:tr("selected")).hidden()
                            Badge(value:tr("in_use")).hidden()
                            if active { Badge(value:store.connected ? tr("in_use") : tr("selected")) }
                        }.accessibilityHidden(!active)
                    }.contentShape(Rectangle())
                }.buttonStyle(FlowButtonStyle())
                    .accessibilityIdentifier("profile-card")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityValue(switching ? tr("switching") : "")
                HStack {
                    Text(tr("nodes_count", p.nodes) + (p.providers > 0 ? " + " + tr("provider_count", p.providers) : "") + "  ·  " + tr("rule_count", p.ruleCount))
                        .font(.system(size:13)).foregroundStyle(Color.ink)
                        .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        .onTapGesture { store.choose(p) }
                    if p.remote {
                        // Reserve the same space on success, failure and retry.
                        Badge(value:tr("update_failed")).hidden().overlay {
                            if let reason = p.refreshError {
                                Button { store.message = reason } label: {
                                    Badge(value:tr("update_failed"),tint:.red)
                                }.accessibilityIdentifier("profile-refresh-error")
                            }
                        }
                    }
                }
                Group {
                    if p.total > 0 {
                        let progress = min(1,Double(p.usage)/Double(p.total))
                        VStack(spacing:7) {
                            ProgressView(value:progress).tint(progress > 0.9 ? Color.orange : Color.flow)
                            HStack {
                                Text(metric("\(bytes(p.usage)) / \(bytes(p.total))"))
                                Spacer()
                                Text("\(Int(progress * 100))%")
                            }.caption(12)
                        }
                    }
                    if p.expire > 0 {
                        Text("\(dateText(p.expire,full:true)) \(p.expired ? tr("expired") : tr("expires"))").font(.caption)
                            .foregroundStyle(p.expired ? Color.red : Color.muted)
                    }
                }.contentShape(Rectangle()).onTapGesture { store.choose(p) }
            }.padding(.top,17).padding(.bottom,14)
            Divider()
            HStack(spacing:6) {
                if p.remote || canShareNode {
                    Button(action:share) {
                        Label(tr(p.remote ? "qr_share" : "node_share"),systemImage:"qrcode").font(.system(size:14,weight:.semibold))
                            .foregroundStyle(Color.flow).lineLimit(3).minimumScaleFactor(0.8)
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.buttonStyle(FlowButtonStyle()).accessibilityIdentifier(p.remote ? "qr-share" : "node-share")
                } else {
                    Text(tr("imported") + "  " + dateText(p.updated)).caption(12)
                }
                Spacer(minLength:2)
                if p.remote {
                    SubscriptionRefreshButton(target: .profile(p.id), label: tr("update_item", p.label))
                }
                HeaderButton(icon:"square.and.pencil",label:tr("edit_item", p.label),tint:.muted,action:edit)
                HeaderButton(icon:"trash",label:tr("delete_item", p.label),tint:.muted,action:remove)
            }.padding(.vertical,3)
        }.padding(.horizontal,16).panel(0)
            .task(id:p.revision) {
                canShareNode = false
                guard !p.remote, p.nodes > 0 else { return }
                let reply = try? await store.nodeInfo(p)
                if !Task.isCancelled { canShareNode = !(reply?.shareNodes ?? []).isEmpty }
            }
            .overlay(RoundedRectangle(cornerRadius:22).stroke(active ? Color.flow.opacity(0.7) : .clear,lineWidth:1.2))
    }
}

// Replacing a SecureField with a TextField ends the input session and can
// trigger a password-save sheet. Keep one URL field and its selection alive.
private struct SubscriptionAddress: UIViewRepresentable {
    @Binding var text: String
    var revealed: Bool
    var focusRequest: Int

    final class Coordinator: NSObject, UITextFieldDelegate {
        var field: SubscriptionAddress
        init(_ field: SubscriptionAddress) { self.field = field }
        @objc func changed(_ sender: UITextField) {
            let value = sender.text ?? ""
            if value != field.text { field.text = value }
        }
        func textFieldDidBeginEditing(_ textField: UITextField) {
            preserveSecureText(textField)
        }
        // UIKit can discard a pre-filled secure value on the next keystroke.
        // Seed the editing buffer without clearing or re-parsing the binding.
        func preserveSecureText(_ input: UITextField) {
            guard input.isSecureTextEntry, input.isFirstResponder,
                  let value = input.text, !value.isEmpty else { return }
            let selection = input.selectedTextRange
            input.text = ""
            input.insertText(value)
            if let selection { input.selectedTextRange = selection }
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
    private final class URLField: UITextField {
        override func willMove(toWindow newWindow: UIWindow?) {
            // A disappearing secure input is interpreted as a submitted login.
            // The draft owns the link. Discard the departing view's copy before
            // UIKit removes it, including when changing import methods.
            if newWindow == nil { text = nil }
            super.willMove(toWindow:newWindow)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextField {
        let field = URLField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action:#selector(Coordinator.changed(_:)), for:.editingChanged)
        field.textContentType = .URL
        field.keyboardType = .URL
        field.returnKeyType = .done
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.semanticContentAttribute = .forceLeftToRight
        field.font = .preferredFont(forTextStyle:.body)
        field.adjustsFontForContentSizeCategory = true
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.accessibilityIdentifier = "profile-url"
        return field
    }
    func updateUIView(_ field: UITextField, context: Context) {
        let focus = context.coordinator.field.focusRequest != focusRequest
        context.coordinator.field = self
        field.placeholder = tr("address")
        if field.isSecureTextEntry != !revealed {
            let selection = field.selectedTextRange
            field.isSecureTextEntry = !revealed
            context.coordinator.preserveSecureText(field)
            if field.isFirstResponder, let selection { field.selectedTextRange = selection }
        }
        if field.text != text && field.markedTextRange == nil { field.text = text }
        if focus { field.becomeFirstResponder() }
    }
}

struct ProfileEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    @State private var source = "url"
    @State private var extra = ""
    @State private var interval: Int64 = 1440
    @State private var expanded = false
    @State private var editText = false
    @State private var showURL = false
    @State private var urlFocusRequest = 0
    @State private var picker = false
    private var old: Profile? { draft.original }
    private var disabled: Bool {
        if !store.busy.isEmpty { return true }
        if old != nil && draft.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return true }
        if source == "url" { return draft.url.isEmpty }
        return source == "text" && draft.text.isEmpty && (old == nil || editText)
    }
    private func commit() {
        let url = source == "url" ? draft.url.trimmingCharacters(in:.whitespacesAndNewlines) : ""
        if old == nil, let u = URL(string:url), ["clash","clash-verge","vergeflow"].contains(u.scheme) {
            store.openURL(u); return
        }
        store.perform(url.isEmpty ? "checking" : "downloading") {
            if let old {
                let name = draft.name == old.label ? old.name : draft.name
                try await store.edit(old,name:name,url:url,text:editText ? draft.text : nil,interval:interval,extra:extra)
            } else {
                let data = url.isEmpty ? Data(draft.text.utf8) : nil
                try await store.store(name:draft.name,url:url,data:data)
            }
            store.draft = nil; store.page = 2
        }
    }
    @State private var candidates: [String] = []
    @State private var proposedText = ""
    private let sampleURL = "https://httpbingo.org/base64/cHJveGllczogW10KcnVsZXM6CiAgLSBNQVRDSCxESVJFQ1QK"
    private var isSample: Bool { source == "url" && draft.url == sampleURL }
    private func setLink(_ url: String) {
        draft.url = url
        showURL = false
        candidates = []
        proposedText = ""
        store.editorError = nil
    }
    private func summary(_ address: String) -> String {
        guard let parsed = webURL(address),let host = parsed.host, let scheme = parsed.scheme else { return tr("enter_url") }
        let port = parsed.port.map { ":\($0)" } ?? ""
        return tr("address_size", scheme + "://" + host + port, address.count)
    }
    private func pasted(_ values: [String]) {
        let list = values.map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if source == "url" { setLink("") }
        store.editorError = nil
        guard let first = list.first, list.count <= 16, list.reduce(0,{ $0+$1.utf8.count }) <= 524288 else {
            store.editorError = Notice("one_url")
            return
        }
        if source == "text" { draft.text = first;return }
        if let document = list.first(where:{ $0.range(of:#"(?im)^[ \t]*(?:(?:mode|dns|proxies|proxy-providers|proxy-groups|rules|tun)[ \t]*:|(?:ss|ssr|vmess|vless|trojan|tuic|hy2|hysteria2|anytls)://)"#,options:.regularExpression) != nil }){
            proposedText = document
            store.editorError = Notice("use_text")
            return
        }
        guard let re = try? NSRegularExpression(pattern:#"(?i)(?:https?://|clash(?:-verge)?://install-config\?|vergeflow://import\?)[^\s"'<>“”《》【】「」。，、；]+"#) else {return}
        var found = [String]()
        for value in list {
            var clean = value.replacingOccurrences(of:#"[\x{200B}\x{FEFF}\x{2060}\x{200E}\x{200F}]"#,with:"",options:.regularExpression)
            if clean.contains("\\://") {
                clean = clean.replacingOccurrences(of:"\\://",with:"://").replacingOccurrences(of:"\\.",with:".")
            }
            clean = clean.replacingOccurrences(of:"&amp;",with:"&")
            for match in re.matches(in:clean,range:NSRange(clean.startIndex...,in:clean)).prefix(17) {
                guard let range = Range(match.range,in:clean) else { continue }
                var item = String(clean[range])
                if item.hasSuffix(")") && item.filter({$0==")"}).count > item.filter({$0=="("}).count {item.removeLast()}
                if item.hasSuffix("）") || item.hasSuffix("`") {item.removeLast()}
                if webURL(item) == nil {
                    if let query = URLComponents(string:item)?.percentEncodedQuery,
                       let start = query.range(of:#"(?:^|&)url="#,options:.regularExpression) {
                        var value = String(query[start.upperBound...])
                        if webURL(value) == nil {
                            value = String(value.prefix(while:{$0 != "&"}))
                            for _ in 0..<2 where webURL(value) == nil {
                                value = value.removingPercentEncoding ?? value
                            }
                        }
                        item = value
                    }
                }
                if webURL(item) != nil && !found.contains(item) { found.append(item) }
            }
        }
        if found.count == 1 { setLink(found[0]) }
        else if (2...16).contains(found.count) { candidates = found }
        else { store.editorError = Notice("enter_url") }
    }
    private var linkBinding: Binding<String> {
        Binding(get: { draft.url }, set: { new in
            let previous = draft.url
            store.editorError = nil; candidates = []; proposedText = ""
            if new.count > previous.count+7 {
                if !previous.isEmpty && new.hasPrefix(previous) && webURL(String(new.dropFirst(previous.count))) != nil {
                    pasted([String(new.dropFirst(previous.count))])
                } else if !previous.isEmpty && new.hasSuffix(previous) && webURL(String(new.dropLast(previous.count))) != nil {
                    pasted([String(new.dropLast(previous.count))])
                } else { pasted([new]) }
            } else { draft.url = String(new.prefix(16384)) }
        })
    }
    @ViewBuilder private var linkPreview: some View {
        if !draft.url.isEmpty { Text(summary(draft.url)).font(.footnote).foregroundStyle(Color.flow).accessibilityIdentifier("link-summary") }
        if !candidates.isEmpty {
            Text(tr("choose_url")).font(.subheadline.weight(.semibold))
            ForEach(Array(candidates.enumerated()),id:\.offset) { index, item in
                Button("\(index+1)　\(summary(item))") { setLink(item) }.buttonStyle(FlowButtonStyle(tinted:true))
            }
        }
        if old == nil && !proposedText.isEmpty {
            Button(tr("import_text")) { draft.text = proposedText; source = "text"; setLink("") }
        }
        if isSample { Text(tr("demo_info")).font(.footnote).foregroundStyle(.orange) }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if old == nil {
                        SourceSelector(selection:$source)
                            .onChange(of:source) { _, _ in showURL = false; store.editorError = nil }
                    }
                    if source == "file" {
                        Text(tr("files_hint")).caption(14)
                        Button { picker = true } label: { Label(tr("choose_file"), systemImage:"folder").filledButton() }
                    } else {
                        TextField(old == nil ? tr("optional_name") : tr("name"),text:$draft.name)
                            .submitLabel(source == "url" ? .next : .done)
                            .onSubmit { if source == "url" { urlFocusRequest += 1 } }
                            .formField().accessibilityIdentifier("profile-name")
                        if source == "url" {
                            HStack {
                                SubscriptionAddress(text:linkBinding,revealed:showURL,focusRequest:urlFocusRequest)
                                Button { showURL.toggle() } label: { Image(systemName:showURL ? "eye.slash":"eye") }
                                    .accessibilityLabel(showURL ? tr("hide") : tr("show"))
                            }.formField()
                            linkPreview
                            if draft.url.lowercased().hasPrefix("http://") {
                                Text(tr("insecure")).font(.footnote).foregroundStyle(.orange)
                            }
                            if let old {
                                Picker(tr("auto_update"),selection:$interval) {
                                    let values = Array(Set([0,60,360,720,1440,4320,10080,old.interval])).sorted()
                                    ForEach(values,id:\.self) { n in Text(n == 0 ? tr("off") : tr("hours", n / 60)).tag(n) }
                                }.pickerStyle(.menu)
                                Text(tr("background")).caption()
                            }
                        } else if old == nil || editText {
                            TextField(tr("formats"),text:$draft.text,axis:.vertical)
                                .lineLimit(6...12).environment(\.layoutDirection, .leftToRight).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .font(.system(size:14,design:.monospaced)).formField().accessibilityIdentifier("profile-text")
                        } else if let old {
                            Button(tr("edit_profile_body")) {
                                do { draft.text = try store.localText(old); editText = true }
                                catch { store.editorError = safeNotice(error) }
                            }
                        }
                        if old == nil {
                            HStack {
                                PasteButton(payloadType:String.self) { pasted($0) }
                                    .labelStyle(.iconOnly)
                                    .accessibilityLabel(tr("paste"))
                                    .buttonBorderShape(.roundedRectangle)
                                Spacer()
                                if source == "url" {
                                    if !draft.url.isEmpty || !candidates.isEmpty {
                                        Button(tr("clear")) { setLink("") }
                                    } else {
                                        Button(tr("demo_url")) { setLink(sampleURL) }.accessibilityIdentifier("sample-link")
                                    }
                                } else if source == "text" {
                                    Button(tr("demo_profile")) { draft.text = exampleProfile; draft.name = tr("direct_only") }
                                }
                            }
                            if source == "text" && draft.text == exampleProfile { Text(tr("direct_info")).caption() }
                        } else {
                            DisclosureGroup(tr("priority"),isExpanded:$expanded) {
                                TextField("DOMAIN-SUFFIX,example.org,DIRECT",text:$extra,axis:.vertical)
                                    .lineLimit(4...10).environment(\.layoutDirection, .leftToRight).textInputAutocapitalization(.never).autocorrectionDisabled().formField()
                                Text(tr("priority_info")).caption()
                            }
                        }
                        Text(tr("trust")).caption()
                    }
                    if let issue = store.editorError { Text(issue.text).foregroundStyle(.red).font(.subheadline) }
                }.padding(20)
            }.scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge:.bottom,spacing:0) {
                    if source != "file" {
                        Button(action:commit) {
                            if store.busy.isEmpty { Text(old == nil ? tr("import_profile") : tr("save")).filledButton() }
                            else { HStack { ProgressView().tint(.white); Text(store.busy) }.filledButton() }
                        }.accessibilityIdentifier("save-profile").disabled(disabled)
                            .padding(.horizontal,20).padding(.vertical,10).background(Color.flowBase)
                    }
                }
                .screen(old == nil ? tr("add_profile"):tr("edit_profile"))
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button(tr("cancel")) { dismiss() }.disabled(!store.busy.isEmpty) }
                }
                .fileImporter(isPresented:$picker,allowedContentTypes:[.data]) { result in
                    if case let .success(url) = result { store.importFile(url) }
                }
        }
        .interactiveDismissDisabled(!store.busy.isEmpty)
        .onAppear {
            store.editorError = nil
            if let old { source = old.remote ? "url" : "text"; interval = old.interval; extra = old.extra }
            else if !draft.text.isEmpty { source = "text" }
        }
    }
}
