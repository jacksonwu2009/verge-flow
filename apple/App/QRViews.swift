// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import PhotosUI
import AVFoundation

enum QRRoute: Identifiable {
    case scan, share(Profile)
    var id: String {
        switch self { case .scan: "scan"; case .share(let profile): profile.id }
    }
}

struct QRShortcut: View {
    let icon: String
    let key: String
    let action: () -> Void
    var body: some View {
        Button(action:action) {
            VStack(spacing:9) {
                SymbolTile(symbol:icon,tint:key == "import_file" ? .okay : .flow,size:36)
                Text(tr(key)).font(.system(size:14,weight:.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .padding(.horizontal,4).padding(.vertical,15).background(Color.flowPanel,in:RoundedRectangle(cornerRadius:20))
        }.buttonStyle(FlowButtonStyle()).accessibilityIdentifier(key)
    }
}

private struct QRHeader: View {
    @Environment(\.dismiss) private var dismiss
    let key: String
    var onBack: (() -> Void)? = nil
    var body: some View {
        Text(tr(key)).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            .padding(.horizontal,52).frame(maxWidth:.infinity,minHeight:59)
            .overlay(alignment:.leading) {
                Button { if let onBack { onBack() } else { dismiss() } } label: {
                    Image(systemName:"arrow.backward").font(.title3).foregroundStyle(.white).frame(width:44,height:44).contentShape(Circle())
                }.accessibilityLabel(tr("back")).accessibilityIdentifier("qr-back").padding(.leading,5)
            }.foregroundStyle(.white)
    }
}

struct NodeShareScreen: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let profile: Profile
    @State private var names: [String]?
    @State private var selected = ""
    @State private var raw = ""
    @State private var search = ""
    @State private var failed = false

    private func back() {
        if !selected.isEmpty && (names?.count ?? 0) > 1 {
            raw = ""
            selected = ""
            failed = false
        } else { dismiss() }
    }
    private var visible: [String] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = names ?? []
        if query.isEmpty || "VLESS".localizedCaseInsensitiveContains(query) { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) }
    }
    private var picker: some View {
        VStack(spacing:14) {
            HStack {
                Button(action:back) {
                    Image(systemName:"arrow.backward").font(.title3).frame(width:44,height:44).contentShape(Circle())
                }.accessibilityLabel(tr("back")).accessibilityIdentifier("node-back")
                Text(tr("node_choose")).titleText(20)
                Spacer()
            }
            if failed {
                Text(tr("bad_node")).caption(14)
            } else if let names, names.count > 1, selected.isEmpty {
                Text(profile.label + "  ·  " + tr("nodes_count",names.count)).caption(14)
                    .frame(maxWidth:.infinity,alignment:.leading)
                if names.count > 6 {
                    TextField(tr("search_proxy"),text:$search).autocorrectionDisabled()
                        .textInputAutocapitalization(.never).padding(14).panel(0)
                }
                ScrollView {
                    LazyVStack(spacing:10) {
                        if visible.isEmpty { Text(tr("retry_search")).caption(14) }
                        ForEach(visible,id:\.self) { name in
                            Button {
                                selected = name
                            } label: {
                                HStack(spacing:12) {
                                    SymbolTile(symbol:"point.3.connected.trianglepath.dotted",tint:.flow,size:40)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(verbatim:name).titleText(16).multilineTextAlignment(.leading)
                                        Text(verbatim:"VLESS").caption(12)
                                    }
                                    Spacer()
                                    Image(systemName:"chevron.forward").foregroundStyle(Color.muted)
                                }.panel(15).contentShape(Rectangle())
                            }.accessibilityIdentifier("node-option")
                        }
                    }
                }
            } else { ProgressView() }
            Spacer(minLength:0)
        }.buttonStyle(FlowButtonStyle()).padding(.horizontal,18).frame(maxWidth:540)
            .frame(maxWidth:.infinity).background(Color.flowBase.ignoresSafeArea())
    }
    var body: some View {
        Group {
            if raw.isEmpty {
                picker
            } else {
                QRShareScreen(title:selected, raw:raw, localNode:true, onBack:back)
            }
        }
        .task(id:profile.revision) {
            do {
                let list = try await store.nodeInfo(profile).shareNodes ?? []
                guard !Task.isCancelled else { return }
                names = list
                failed = list.isEmpty
                if list.count == 1 { selected = list[0] }
            } catch { if !Task.isCancelled { failed = true } }
        }
        .task(id:selected) {
            guard !selected.isEmpty else { return }
            do {
                let name = selected
                let response = try await store.nodeInfo(profile, name:name)
                guard !Task.isCancelled, name == selected else { return }
                guard let link = response.url, link.hasPrefix("vless://") else { failed = true; return }
                raw = link
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct QRShareScreen: View {
    let title: String
    let raw: String
    var localNode: Bool = false
    var onBack: (() -> Void)? = nil
    private var heading: String { localNode ? "node_share" : "qr_share" }
    private var subtitle: String {
        if !localNode { return SubscriptionQR.authority(raw) }
        let params = URLComponents(string:raw)?.queryItems ?? []
        let info = ["security","type"].compactMap { name in
            params.first(where: { $0.name == name })?.value
        }.filter { $0 != "none" }.map { $0.uppercased() }
        return (["VLESS"] + info).joined(separator:"  ·  ")
    }
    @Environment(\.scenePhase) private var scene
    @State private var image: UIImage?
    @State private var status = ""
    @State private var saving = false
    @State private var sharing = false
    @State private var denied = false
    private var card: some View {
        VStack(spacing:10) {
            Text(verbatim:title).titleText(22).lineLimit(2)
            Label(subtitle,systemImage:localNode ? "point.3.connected.trianglepath.dotted" : "globe")
                .environment(\.layoutDirection,.leftToRight).caption(14)
            if let image {
                Image(uiImage:image).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth:320).accessibilityLabel(tr(heading)).privacySensitive()
                Text(tr(localNode ? "node_caption" : "qr_caption")).font(.subheadline).foregroundStyle(Color.ink)
            } else if status.isEmpty { ProgressView().frame(height:230) }
            else { Image(systemName:"qrcode").font(.system(size:80)).foregroundStyle(Color.muted).padding(24) }
            if localNode {
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text":raw]], options:[
                        .localOnly:true, .expirationDate:Date().addingTimeInterval(120)
                    ])
                    status = "node_copied"
                } label: {
                    Label(tr("node_copy"),systemImage:"doc.on.doc")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.flow).frame(minHeight:40)
                }.accessibilityIdentifier("node-copy")
            }
        }.multilineTextAlignment(.center).frame(maxWidth:.infinity).padding(.vertical,8).panel(18,radius:26)
    }
    private func saveImage() {
        guard let image, !saving else { return }
        saving = true
        denied = false
        status = ""
        Task {
            defer { saving = false }
            do { try await QRImage.save(image); status = "qr_saved" }
            catch {
                denied = PHPhotoLibrary.authorizationStatus(for:.addOnly) == .denied
                status = "failed"
            }
        }
    }
    private var buttons: some View {
        HStack(spacing:12) {
            Button(action:saveImage) {
                Label(tr("qr_save"),systemImage:"square.and.arrow.down")
                    .foregroundStyle(Color.flow).padding(9).frame(maxWidth:.infinity,minHeight:54,maxHeight:.infinity)
                    .background(Color.flowPanel,in:RoundedRectangle(cornerRadius:16))
            }.accessibilityIdentifier("qr-save")
            Button { sharing = true } label: {
                Label(tr("qr_send"),systemImage:"square.and.arrow.up")
                    .padding(9).frame(maxWidth:.infinity,minHeight:54,maxHeight:.infinity)
                    .foregroundStyle(.white).background(Color(hex:0x4356db),in:RoundedRectangle(cornerRadius:16))
            }.accessibilityIdentifier("qr-send")
        }.fixedSize(horizontal:false,vertical:true).font(.system(size:15,weight:.semibold))
            .lineLimit(3).minimumScaleFactor(0.8).disabled(image == nil || saving)
    }
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment:.top) {
                Color.flowBase.ignoresSafeArea()
                LinearGradient(colors:Color.flowHero,startPoint:.topLeading,endPoint:.bottomTrailing)
                    .overlay {
                        Canvas { ctx,size in
                            let x = size.width*0.86
                            let y = size.height*0.36
                            for i in 0..<19 {
                                let r = CGFloat(i*19+62)
                                ctx.stroke(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)),
                                    with:.color(.white.opacity(0.1)),lineWidth:1)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius:38)).ignoresSafeArea()
                    .frame(height:max(200,proxy.size.height*0.44))
                ScrollView {
                    VStack(spacing:0) {
                        QRHeader(key:heading,onBack:onBack)
                        card.padding(.horizontal,22).padding(.top,14)
                        Label(tr(localNode ? "node_private" : "qr_private"),systemImage:"checkmark.shield").caption(13)
                            .padding(.horizontal,28).padding(.top,18)
                        if !status.isEmpty {
                            Text(tr(status)).font(.footnote).foregroundStyle((status == "qr_saved" || status == "node_copied") ? Color.okay : .red)
                                .padding(.horizontal,22).padding(.top,14)
                            if denied { QRSettingsButton() }
                        }
                        Spacer(minLength:22)
                        buttons.padding(.horizontal,22).padding(.bottom,20)
                    }.frame(maxWidth:490,minHeight:proxy.size.height)
                        .frame(maxWidth:.infinity)
                }
            }
        }
        .buttonStyle(FlowButtonStyle())
        .overlay { if scene == .background { Color.flowBase.ignoresSafeArea() } }
        .task(id:raw) {
            let value = raw, isNode = localNode
            let rendered = await Task.detached(priority:.userInitiated) { QRImage.make(value,localNode:isNode) }.value
            guard !Task.isCancelled else { return }
            image = rendered
            if rendered == nil { status = raw.utf8.count > 2900 ? "qr_long" : "qr_invalid" }
        }
        .sheet(isPresented:$sharing) {
            if let image { QRActivity(image:image).presentationDetents([.medium,.large]) }
        }
    }
}

private struct QRSettingsButton: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button {
            if let settings = URL(string:UIApplication.openSettingsURLString) { openURL(settings) }
        } label: { Text(tr("settings")).foregroundStyle(.white) }.font(.headline).padding(.horizontal,18).padding(.vertical,12).foregroundStyle(.white)
            .background(Color(hex:0x4356db),in:Capsule())
    }
}

private struct QRResult: Identifiable {
    let id = UUID()
    let raw: String
    var name = ""
    var endpoint = ""
    var local: Bool { !endpoint.isEmpty }
    var masked: String { local ? "vless://••••••@" + endpoint : SubscriptionQR.masked(raw) }
}

struct QRScanScreen: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.dismiss) private var dismiss
    @State private var granted = false
    @State private var requested = false
    @State private var unavailable = false
    @State private var light = false
    @State private var torch = false
    @State private var pick = false
    @State private var picked: QRPhotoResult = .cancelled
    @State private var invalid = false
    @State private var unreadable = false
    @State private var result: QRResult?
    @State private var validating = false
    @State private var imported = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var scanning: Bool {
        granted && !unavailable && scene == .active && !pick && !validating && !invalid && result == nil && !imported
    }
    private func authorize() async {
        guard AVCaptureDevice.default(for:.video) != nil else {
            unavailable = true; requested = true; return
        }
        if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for:.video)
        } else { granted = AVCaptureDevice.authorizationStatus(for:.video) == .authorized }
        requested = true
    }
    private func receive(_ raw: String?) {
        torch = false
        unreadable = false
        guard result == nil, !imported, !validating else { return }
        if let raw, raw.hasPrefix("vless://"), raw.utf8.count <= 16384 {
            validating = true
            Task { @MainActor in
                defer { validating = false }
                let output = try? await Engine.run(CoreRequest("nodeQR"), body:Data(raw.utf8))
                guard let link = output?.url, let host = output?.endpoint, !host.isEmpty else { invalid = true; return }
                invalid = false
                result = QRResult(raw:link,name:output?.name ?? "",endpoint:host)
            }
            return
        }
        guard let raw, let link = SubscriptionQR.parse(raw) else { invalid = true; return }
        invalid = false
        result = QRResult(raw:link)
    }
    @ViewBuilder private var finder: some View {
        if !requested {
            ProgressView().tint(.white)
        } else if result == nil && !imported && (invalid || !granted || unavailable) {
            ViewThatFits(in:.vertical) {
                unavailableView
                ScrollView { unavailableView }
            }
        } else {
            GeometryReader { geometry in
                let side = min(340,geometry.size.width*0.8,max(0,geometry.size.height-66))
                VStack(spacing:20) {
                    ZStack {
                        ForEach(0..<4, id:\.self) { n in
                            Path { path in
                                path.move(to:CGPoint(x:0,y:22))
                                path.addLine(to:CGPoint(x:0,y:6))
                                path.addQuadCurve(to:CGPoint(x:6,y:0),control:.zero)
                                path.addLine(to:CGPoint(x:22,y:0))
                            }
                            .stroke(.white,style:StrokeStyle(lineWidth:3,lineCap:.round))
                            .rotationEffect(.degrees(Double(n)*90))
                        }
                        if scanning {
                            TimelineView(.animation(minimumInterval:1/30, paused:reduce)) { time in
                                let phase = sin(time.date.timeIntervalSinceReferenceDate * 1.6)
                                Rectangle().fill(Color(hex:0x7098ff)).frame(height:2)
                                    .shadow(color:.blue,radius:6)
                                    .offset(y:reduce ? 0 : side*phase*0.33)
                            }
                        }
                    }.frame(width:side,height:side)
                    Text(tr("qr_frame")).multilineTextAlignment(.center).padding(.horizontal,18)
                        .opacity(scanning ? 1 : 0).accessibilityHidden(!scanning)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
    private var unavailableView: some View {
        VStack(spacing:20) {
            Image(systemName:"viewfinder").font(.system(size:54,weight:.light))
            Text(tr(invalid ? (unreadable ? "read_file_failed" : "qr_invalid") : "qr_camera")).multilineTextAlignment(.center)
                .accessibilityIdentifier("qr-hint")
            if invalid || granted {
                Button { invalid = false; unavailable = false } label: { Text(tr("qr_rescan")).foregroundStyle(.white) }
                    .padding(.horizontal,20).padding(.vertical,12)
                    .background(Color(hex:0x4356db),in:Capsule())
            } else if AVCaptureDevice.authorizationStatus(for:.video) == .denied { QRSettingsButton() }
        }.padding(24)
    }
    private func control(_ key: String, _ icon: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            VStack(spacing:8) {
                Image(systemName:icon).font(.title2)
                    .frame(width:58,height:58).background(isOn ? Color.blue : Color.white.opacity(0.15),in:Circle())
                    .overlay(Circle().stroke(.white.opacity(0.25),lineWidth:0.6))
                Text(tr(key)).font(.subheadline).multilineTextAlignment(.center).lineLimit(3)
            }.frame(maxWidth:.infinity).foregroundStyle(.white)
        }.accessibilityIdentifier(key)
    }
    var body: some View {
        ZStack {
            Color(hex:0x10172b).ignoresSafeArea()
            if scanning {
                QRScanner(torch:torch, available:{ light = $0 }, failed:{ unavailable = true; torch = false },
                    found:{ code in if scanning { receive(code) } })
                    .ignoresSafeArea()
            }
            LinearGradient(colors:[.black.opacity(0.54),.clear,.clear,.black.opacity(0.64)],
                           startPoint:.top,endPoint:.bottom).ignoresSafeArea()
            VStack {
                QRHeader(key:"qr_scan")
                finder.frame(maxWidth:.infinity,maxHeight:.infinity)
                HStack(alignment:.top) {
                    control("qr_light",torch ? "flashlight.on.fill" : "flashlight.off.fill",isOn:torch) { torch.toggle() }
                        .disabled(!scanning || !light).opacity(scanning && light ? 1 : 0.43)
                    control("qr_album","photo") { torch = false; picked = .cancelled; pick = true }
                }.frame(maxWidth:390).padding(.bottom,24)
            }.foregroundStyle(.white)
        }
        .buttonStyle(FlowButtonStyle())
        .task { await authorize() }
        .onChange(of:scene) { _,phase in
            if phase != .active { torch = false }
            else if requested { granted = AVCaptureDevice.authorizationStatus(for:.video) == .authorized }
        }
        .sheet(isPresented:$pick, onDismiss:{
            // Present confirmation only after the picker is off screen.
            unreadable = false
            switch picked {
            case .cancelled: break
            case .unreadable: unreadable = true; invalid = true
            case .scanned(let raw): receive(raw)
            }
            picked = .cancelled
        }) {
            QRPhotoPicker { selection in
                picked = selection
                pick = false
            }.ignoresSafeArea()
        }
        .sheet(item:$result, onDismiss:{ if imported { dismiss() } }) { value in
            QRConfirmation(value:value, close:{ result = nil }, imported:{
                imported = true
                result = nil
            }).presentationDetents([.height(465),.large]).presentationDragIndicator(.visible)
        }
    }
}

private struct QRConfirmation: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scene
    let value: QRResult
    private var link: String { value.raw }
    let close: () -> Void
    let imported: () -> Void
    @State private var name = ""
    @State private var show = false
    @State private var issue: Notice?
    @FocusState private var editing: Bool

    private func confirm() {
        guard store.busy.isEmpty else { return }
        let url = value.local ? "" : link
        guard value.local || SubscriptionQR.parse(link) == link else { return }
        show = false
        editing = false
        issue = nil
        let title = name
        store.perform(value.local ? "checking" : "downloading") {
            do {
                try await store.store(name:title,url:url,data:value.local ? Data(link.utf8) : nil)
                store.page = 2
                imported()
            } catch {
                let safe = safeNotice(error)
                store.record(safe)
                issue = safe
            }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(tr(value.local ? "node_add" : "qr_confirm_title")).titleText(21)
                    Spacer()
                    Button(action:close) {
                        Image(systemName:"xmark").font(.subheadline).foregroundStyle(Color.muted)
                            .frame(width:32,height:32).background(Color.flowBase,in:Circle())
                    }.accessibilityLabel(tr("close"))
                }
                Label(value.local ? "VLESS  ·  " + tr("local") : tr("qr_found"),systemImage:"checkmark.circle").font(.subheadline).foregroundStyle(Color.okay)
                VStack(alignment:.leading,spacing:6) {
                    Text(tr(value.local ? "node_link" : "address")).titleText(14)
                    HStack(spacing:9) {
                        Image(systemName:"lock").foregroundStyle(Color.muted)
                        Text(verbatim:show ? link : value.masked).font(.subheadline).foregroundStyle(Color.ink)
                            .frame(maxWidth:.infinity,alignment:.leading).environment(\.layoutDirection,.leftToRight)
                            .privacySensitive().accessibilityIdentifier("qr-address")
                        Button { show.toggle() } label: {
                            Image(systemName:show ? "eye.slash" : "eye").foregroundStyle(Color.flow).frame(width:38,height:44)
                        }.accessibilityLabel(tr(show ? "hide" : "show")).accessibilityIdentifier("qr-reveal")
                    }.padding(.leading,14).padding(.trailing,6).padding(.vertical,3)
                        .background(Color.flowBase,in:RoundedRectangle(cornerRadius:14))
                }
                VStack(alignment:.leading,spacing:6) {
                    Text(tr("optional_name")).titleText(14)
                    TextField(tr("optional_name"),text:$name).focused($editing).submitLabel(.done)
                        .autocorrectionDisabled().padding(14).background(Color.flowBase,in:RoundedRectangle(cornerRadius:14))
                        .onChange(of:name) { old,new in name = new.contains("://") ? old : String(new.prefix(60)) }
                        .accessibilityIdentifier("qr-name")
                        .onAppear {
                            if value.local && !value.name.contains("://") { name = String(value.name.prefix(60)) }
                        }
                }
                Text(tr(value.local ? "node_review" : "qr_review")).caption(13)
                if let issue { Text(issue.text).font(.subheadline).foregroundStyle(.red) }
                Button(action:confirm) {
                    Text(store.busy.isEmpty ? tr("qr_confirm") : store.busy).filledButton()
                }.accessibilityIdentifier("qr-confirm")
                Button(action:close) {
                    Label(tr("qr_rescan"),systemImage:"viewfinder").font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.flow).frame(maxWidth:.infinity,minHeight:30)
                }.accessibilityIdentifier("qr-rescan")
            }.padding(.horizontal,22).padding(.vertical,24)
        }
        .background(Color.flowPanel.ignoresSafeArea())
        .buttonStyle(FlowButtonStyle()).disabled(!store.busy.isEmpty)
        .interactiveDismissDisabled(!store.busy.isEmpty)
        .onChange(of:scene) { _,phase in if phase != .active { show = false } }
    }
}
