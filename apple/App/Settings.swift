// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var language: InterfaceLanguage
    @EnvironmentObject private var store: Store
    @State private var edit: AddressKind?
    private func setting<T>(_ keyPath: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get: { store.settings[keyPath:keyPath] }, set: { v in
            do { try store.update { $0[keyPath:keyPath] = v } }
            catch { store.report(safeNotice(error)) }
        })
    }
    var body: some View {
        VStack(spacing:4) {
            Header(title:tr("settings")) {
                NavigationLink(value: FlowDestination.about) {
                    Image(systemName:"info.circle").font(.system(size:20,weight:.medium)).foregroundStyle(Color.ink)
                        .frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel(tr("about")).accessibilityIdentifier("flow-settings-info")
            }.padding(.horizontal,18)
            List {
                Section {
                    Button { edit = .dns } label: {
                        SettingLabel(icon:"globe",title:tr("dns_server"),note:store.settings.dns.isEmpty ? tr("profile_default") : tr("custom"),chevron:true)
                    }
                    Toggle(isOn:setting(\.ipv6)) {
                        SettingLabel(icon:"network",title:"IPv6",note: store.settings.ipv6 ? tr("dual_stack") : tr("ipv4_only"))
                    }.accessibilityIdentifier("flow-switch-ipv6")
                    Button { edit = .test } label: {
                        SettingLabel(icon:"speedometer",title:tr("test_address"),note:store.settings.testURL == defaultTest ? tr("default_gstatic") : tr("custom"),chevron:true)
                    }
                    Toggle(isOn:setting(\.closeOld)) {
                        SettingLabel(icon:"arrow.triangle.2.circlepath",title:tr("close_old"),note:tr("reconnect_hint"))
                    }.accessibilityIdentifier("flow-switch-close")
                } header: { Text(tr("network")) } footer: { Text(tr("reconnect")) }
                    .listRowBackground(Color.flowPanel)
                Section {
                    NavigationLink(value: FlowDestination.language) {
                        SettingLabel(icon:"character.bubble", title:tr("language"), note:language.subtitle)
                    }.accessibilityIdentifier("select-language")
                    #if !targetEnvironment(simulator)
                    Toggle(isOn:setting(\.autoConnect)) {
                        SettingLabel(icon:"power",title:tr("on_demand"),note:tr("on_demand_note"))
                    }.accessibilityIdentifier("flow-switch-auto").disabled(store.phase != .off)
                    #else
                    Button { store.validateOnSimulator() } label: {
                        SettingLabel(icon:"checkmark.shield",title:tr("self_test"),note:tr("test_scope"),chevron:true)
                    }.disabled(store.current == nil)
                    #endif
                    Picker(selection:setting(\.theme)) {
                        Text(tr("system")).tag("system")
                        Text(tr("light")).tag("light")
                        Text(tr("dark")).tag("dark")
                    } label: { SettingLabel(icon:"moon",title:tr("appearance")) }
                } header: { Text(tr("system_section")) }
                    .listRowBackground(Color.flowPanel)
                Section {
                    NavigationLink(value: FlowDestination.connections) { SettingLabel(icon:"waveform.path.ecg",title:tr("connections")) }
                    NavigationLink(value: FlowDestination.events) { SettingLabel(icon:"clock.arrow.circlepath",title:tr("events")) }
                    NavigationLink(value: FlowDestination.about) { SettingLabel(icon:"info.circle",title:tr("about_title"),note:"1.0.0 beta 5") }
                        .accessibilityIdentifier("flow-settings-about")
                } header: { Text(tr("diagnostics")) }.listRowBackground(Color.flowPanel)
            }.toggleStyle(SettingSwitchStyle()).buttonStyle(FlowButtonStyle()).scrollContentBackground(.hidden).listSectionSpacing(16)
        }.tabScreen()
            .sheet(item:$edit) { kind in
                AddressEditor(kind:kind, initial:kind == .dns ? store.settings.dns : store.settings.testURL).buttonStyle(FlowButtonStyle())
            }
    }
}
// Use the platform's interactive glass thumb where available. The older
// track keeps the same thumb diameter in both states on iOS 17 and 18.
private struct SettingSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing:0) {
            Button { configuration.isOn.toggle() } label: {
                configuration.label.padding(.trailing,12).frame(maxWidth:.infinity, minHeight:44, alignment:.leading)
            }
            if #available(iOS 26.0, *) {
                Toggle(isOn:configuration.$isOn) { configuration.label }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Color.adaptive(0x4356db,0x6378ed))
                    .fixedSize().frame(minHeight:44)
            } else {
                SwitchTrack(isOn:configuration.$isOn)
                    .sensoryFeedback(.selection, trigger:configuration.isOn)
            }
        }
        .accessibilityRepresentation {
            Toggle(isOn:configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct SwitchTrack: View {
    @Binding var isOn: Bool
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @GestureState private var drag: CGFloat?
    @State private var showMarks = UIAccessibility.isOnOffSwitchLabelsEnabled
    private let travel: CGFloat = 20

    private func fraction(_ dx: CGFloat) -> CGFloat {
        let delta = (direction == .rightToLeft ? -dx : dx) / travel
        return min(1, max(0, (isOn ? 1 : 0) + delta))
    }

    var body: some View {
        let position = drag ?? (isOn ? CGFloat(1) : 0)
        let slide = Animation.timingCurve(0.4,0,0.2,1,duration:0.19)
        ZStack(alignment:.leading) {
            Capsule().fill(Color.adaptive(0x909bb3,0x596580))
            Capsule().fill(Color.adaptive(0x4356db,0x6378ed)).opacity(position)
            if showMarks {
                Capsule().fill(.white).frame(width:2,height:10)
                    .padding(.leading,11).opacity(position)
                Circle().stroke(.white,lineWidth:1.5).frame(width:8,height:8)
                    .padding(.leading,36).opacity(1-position)
            }
            Circle().fill(.white).frame(width:26,height:26)
                .shadow(color:.black.opacity(0.11),radius:1,y:1)
                .padding(.leading,3 + travel * position)
        }
        .frame(width:52,height:32)
        .animation(reduceMotion || drag != nil ? nil : slide, value:position)
        .frame(height:44).contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.55)
        .allowsHitTesting(enabled)
        .onReceive(NotificationCenter.default.publisher(for:UIAccessibility.onOffSwitchLabelsDidChangeNotification)) { _ in
            showMarks = UIAccessibility.isOnOffSwitchLabelsEnabled
        }
        .gesture(DragGesture(minimumDistance:6)
            .updating($drag) { value, state, _ in
                let d = value.translation
                if abs(d.width) > abs(d.height) { state = fraction(d.width) }
            }
            .onEnded { value in
                let d = value.translation
                guard abs(d.width) > abs(d.height) else { return }
                let next = fraction(d.width) >= 0.5
                if isOn != next { isOn = next }
            }.exclusively(before:TapGesture().onEnded { isOn.toggle() }))
    }
}

private struct SettingLabel: View {
    var icon: String
    var title: String
    var note: String = ""
    var chevron = false
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:icon).frame(width:22,height:25).font(.system(size:18)).foregroundStyle(Color.flow)
            VStack(alignment:.leading,spacing:4) {
                Text(title).titleText(15)
                if !note.isEmpty { Text(note).caption(12) }
            }
            if chevron { Spacer(); Chev() }
        }.padding(.vertical,5).contentShape(Rectangle())
    }
}
private enum AddressKind: String, Identifiable { case dns, test; var id: String { rawValue } }
private struct AddressEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let kind: AddressKind
    let initial: String
    @State private var value = ""
    @State private var error = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                addressForm.padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .screen(kind == .dns ? tr("dns_server") : tr("test_address"))
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(tr("cancel")) { dismiss() } } }
        }.onAppear { value = initial }
    }
    private var addressForm: some View {
        VStack(alignment:.leading,spacing:14) {
            TextField(kind == .dns ? tr("leave_empty") : defaultTest, text:$value, axis:.vertical)
                .lineLimit(1...5)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).environment(\.layoutDirection, .leftToRight).formField()
                .accessibilityIdentifier("address-input")
            Text(kind == .dns ? tr("dns_help") : tr("test_help")).caption(14)
            HStack {
                Button(tr("reset")) { value = kind == .dns ? "" : defaultTest }
                Spacer()
                Button(tr("clear")) { value = "" }.accessibilityIdentifier("clear-address")
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.subheadline) }
            Button {
                Task { @MainActor in
                    do {
                        let raw = value.trimmingCharacters(in:.whitespacesAndNewlines)
                        if kind == .dns {
                            var q = CoreRequest("dns"); q.dns = raw
                            _ = try await Engine.run(q)
                            try store.update { $0.dns = raw }
                        } else {
                            guard webURL(raw) != nil else { throw Issue("invalid_test") }
                            try store.update { $0.testURL = raw }
                        }
                        dismiss()
                    } catch { self.error = safeError(error) }
                }
            } label: { Text(tr("save")).filledButton() }
        }
    }
}
struct AboutScreen: View {
    var body: some View {
        ScrollView {
            VStack(spacing:14) {
                VStack(spacing:7) {
                    Logo(size:70).padding(.vertical,6)
                    Text("Verge Flow").titleText(22)
                    Text("iOS · 1.0.0 beta 5").caption()
                    Text(tr("intro"))
                        .caption(14).padding(.top,9)
                }.frame(maxWidth:.infinity).panel()
                VStack(alignment:.leading,spacing:12) {
                    Text(tr("privacy")).titleText()
                    Text(tr("privacy_apple"))
                    Text(tr("privacy_network"))
                    Text(tr("remove_vpn"))
                }.caption(14).panel()
                VStack(alignment:.leading,spacing:18) {
                    Text(tr("source_code")).caption()
                    Link("GNU GPL v3",destination:URL(string:"https://www.gnu.org/licenses/gpl-3.0.html")!)
                    Link("Clash Verge Rev",destination:URL(string:"https://github.com/clash-verge-rev/clash-verge-rev")!)
                    Link("Mihomo",destination:URL(string:"https://github.com/MetaCubeX/mihomo")!)
                }.panel()
            }.padding(18).frame(maxWidth:680)
        }.screen(tr("about_title"))
    }
}

// The network session lives in Store and survives an interface-language change.
@MainActor final class InterfaceLanguage: ObservableObject {
    @Published private(set) var value = Translations.current
    func select(_ code: String) {
        Translations.select(code)
        value = Translations.current
    }
    func refresh() {
        Translations.refresh()
        let next = Translations.current
        if value.choice != next.choice || value.tag != next.tag || value.systemTag != next.systemTag { value = next }
    }
    var subtitle: String {
        let name = Catalog.names[value.tag] ?? value.tag
        return value.choice.isEmpty ? tr("system_language") + " · " + name : name
    }
}

struct LanguageScreen: View {
    @EnvironmentObject private var language: InterfaceLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pendingChoice: String?

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let local: String
    }
    private var options: [Entry] {
        let active = language.value.locale
        let english = Locale(identifier:"en")
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Catalog.names.compactMap { code, native -> Entry? in
            let local = active.localizedString(forIdentifier:code) ?? native
            let words = [native, local, code, english.localizedString(forIdentifier:code) ?? ""].joined(separator:" ")
            guard search.isEmpty || words.range(of:search, options:[.diacriticInsensitive, .caseInsensitive], locale:active) != nil else { return nil }
            return Entry(id:code, name:native, local:local)
        }.sorted { lhs, rhs in lhs.local.compare(rhs.local, options:[.caseInsensitive], locale:active) == .orderedAscending }
    }

    private func row(_ code: String, _ name: String, _ note: String) -> some View {
        let selected = language.value.choice == code
        return Button {
            pendingChoice = selected ? nil : code
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading,spacing:4) {
                    Text(verbatim:name).titleText(16).foregroundStyle(selected ? Color.flow : Color.ink)
                    if !note.isEmpty && note.caseInsensitiveCompare(name) != .orderedSame {
                        Text(verbatim:note).caption(13)
                    }
                }
                Spacer(minLength:4)
                if selected { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.flow).font(.title3) }
            }.frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(FlowButtonStyle())
        .accessibilityIdentifier("lang-" + (code.isEmpty ? "system" : code))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    var body: some View {
        let items = options
        List {
            if query.isEmpty {
                Section { row("", tr("system_language"), language.value.locale.localizedString(forIdentifier:language.value.systemTag) ?? language.value.systemTag) }
                    .listRowBackground(Color.flowPanel)
            }
            Section { ForEach(items) { item in row(item.id, item.name, item.local) } }
                .listRowBackground(Color.flowPanel)
        }
        .buttonStyle(FlowButtonStyle())
        .overlay { if items.isEmpty { ContentUnavailableView(tr("no_language"), systemImage:"magnifyingglass") } }
        .scrollContentBackground(.hidden)
        .background(Color.flowBase)
        .navigationTitle(tr("language")).navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text:$query,placement:.navigationBarDrawer(displayMode:.always),prompt:Text(tr("search_language")))
        .onDisappear {
            // Do not replace localized content during an interactive pop.
            if let pendingChoice { language.select(pendingChoice) }
        }
    }
}
