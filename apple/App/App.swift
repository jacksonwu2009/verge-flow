// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import BackgroundTasks

@main
@MainActor struct VergeFlowApp: App {
    @StateObject private var store: Store
    @StateObject private var language = InterfaceLanguage()
    @Environment(\.scenePhase) private var scene
    static var identifier: String { Disk.appID + ".refresh" }

    init() {
        let model = Store()
        _store = StateObject(wrappedValue: model)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            let refresh = Task { @MainActor in
                if model.isReady { await model.refreshDue() } else { await model.open() }
                Self.schedule(model.settings)
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { refresh.cancel() }
        }
    }
    static func schedule(_ settings: Preferences) {
        #if !targetEnvironment(simulator)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard let next = settings.profiles.filter({ $0.remote && $0.interval > 0 }).map({ $0.updated + $0.interval * 60 }).min() else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSince1970: Double(max(next, now() + 900)))
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                .buttonStyle(FlowButtonStyle())
                .id(language.value.tag)
                .environmentObject(store)
                .environmentObject(language)
                .environment(\.locale, language.value.locale)
                .environment(\.layoutDirection, language.value.rtl ? .rightToLeft : .leftToRight)
                .preferredColorScheme(store.settings.theme == "dark" ? .dark : store.settings.theme == "light" ? .light : nil)
                .onOpenURL { store.openURL($0) }
                .task {
                    await store.open()
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(1))
                        if scene == .active && store.phase != .off { await store.poll() }
                    }
                }
                .onChange(of: scene) { _, value in
                    if value == .active { language.refresh() }
                    if value == .active, store.isReady { Task { await store.poll(); await store.refreshDue() } }
                    if value == .background { Self.schedule(store.settings) }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @State private var barHeight: CGFloat = 72

    // Inset the scroll content, not the page controller's bounds. Rows
    // pass behind the glass while scrolling and clear it at the end.
    private func page(_ root: some View) -> some View {
        NavigationStack { root }
            .contentMargins(.bottom, barHeight + 8, for:.scrollContent)
            .contentMargins(.bottom, barHeight, for:.scrollIndicators)
    }

    var body: some View {
        TabView(selection:$store.page) {
            page(HomeScreen()).tag(0)
            page(NodesScreen()).tag(1)
            page(ProfilesScreen()).tag(2)
            page(SettingsScreen()).tag(3)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.flowBase.ignoresSafeArea())
        .overlay(alignment:.bottom) {
            FlowTabs(selection:$store.page)
                .onGeometryChange(for:CGFloat.self) { $0.size.height } action: { barHeight = $0 }
        }
        .tint(.flow)
        .overlay(alignment: .top) {
            if !store.busy.isEmpty && store.draft == nil {
                HStack { ProgressView().controlSize(.small); Text(store.busy).font(.footnote.weight(.medium)) }
                    .padding(.horizontal, 16).padding(.vertical, 10).flowGlass()
                    .allowsHitTesting(false)
            }
        }
        .sheet(item: $store.draft) { draft in
            ProfileEditor(draft: draft).environmentObject(store).buttonStyle(FlowButtonStyle())
        }
        .alert("Verge Flow", isPresented: Binding(get: { store.message != nil }, set: { isPresented in
            // SwiftUI clears this binding while updating its presentation hierarchy.
            // Wait one actor turn before changing a shared ObservableObject.
            guard !isPresented, let previous = store.message else { return }
            Task { @MainActor in
                if store.message == previous { store.message = nil }
            }
        })) {
            Button(tr("ok"), role: .cancel) {}
        } message: { Text(store.message?.text ?? "") }
    }
}
