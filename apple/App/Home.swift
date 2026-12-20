// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var store: Store
    func add() { store.editorError = nil; store.draft = Draft() }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Header(title: "Verge Flow", logo: true) {
                    NavigationLink(value: FlowDestination.events) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.ink).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(tr("events")).accessibilityIdentifier("flow-home-events")
                    HeaderButton(icon: "plus", label: tr("add_profile"), tint: .flow, action: add)
                        .accessibilityIdentifier("flow-home-add")
                }
                Hero()
                if let failure = store.lastFailure { Text(failure.text).font(.subheadline).foregroundStyle(.red).panel() }
                if store.connected, !store.runningRevision.isEmpty, let current = store.current,
                   store.runningRevision != current.revision {
                    Text(tr("new_profile_reconnect")).font(.subheadline).foregroundStyle(.orange).panel()
                }
                if store.current == nil {
                    VStack(spacing: 17) {
                        HStack(spacing: 12) {
                            SymbolTile(symbol: "folder")
                            VStack(alignment: .leading,spacing: 5) {
                                Text(tr("first_add")).titleText(17)
                                Text(tr("import_hint")).caption(13)
                            }
                            Spacer(minLength: 0)
                        }
                        Button(action: add) { Label(tr("add_profile"), systemImage: "plus").filledButton() }
                    }.panel(19)
                }
                ModeBar()
                if let p = store.current { CurrentRoutes(profile: p) }
                NavigationLink(value: FlowDestination.connections) { Traffic() }.buttonStyle(FlowButtonStyle())
                if store.current != nil {
                    HStack(spacing: 12) {
                        NavigationLink(value: FlowDestination.rules) {
                            Label(tr("routing"), systemImage: "list.bullet").titleText(15)
                                .lineLimit(2).minimumScaleFactor(0.72).multilineTextAlignment(.leading)
                                .frame(maxWidth:.infinity, minHeight:38, alignment:.leading).panel(14)
                        }.buttonStyle(FlowButtonStyle())
                        NavigationLink(value: FlowDestination.events) {
                            Label(tr("events"), systemImage: "clock.arrow.circlepath").titleText(15)
                                .lineLimit(2).minimumScaleFactor(0.72).multilineTextAlignment(.leading)
                                .frame(maxWidth:.infinity, minHeight:38, alignment:.leading).panel(14)
                        }.buttonStyle(FlowButtonStyle())
                    }
                }
            }.padding(.horizontal,18).padding(.bottom,24).frame(maxWidth: 680)
        }.tabScreen()
    }
}
private struct PowerControl: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let spinning: Bool
    let connected: Bool

    // The same glass surface stays mounted while the symbol changes.
    private var icon: some View {
        ZStack {
            Image(systemName:"power").font(.system(size:35,weight:.semibold))
                .opacity(spinning ? 0 : 1)
            if spinning { ProgressView().controlSize(.large).transition(.identity) }
        }
        .frame(width:82,height:82)
        .contentShape(Circle())
    }
    var body: some View {
        if #available(iOS 26.0, *), !opaque {
            icon.foregroundStyle(.white).tint(.white)
                .glassEffect(.clear.tint(.black.opacity(0.17)).interactive(), in: Circle())
        } else {
            icon.foregroundStyle(connected ? Color(hex:0x007766) : Color(hex:0x4356db))
                .background(Color.white,in:Circle())
        }
    }
}
private struct Hero: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var onlineColor: Bool { store.connected || store.phase == .stopping }
    var title: String {
        switch store.phase { case .off: tr("disconnected"); case .on: tr("connected"); case .starting: tr("connecting"); case .stopping: tr("stopping") }
    }
    var description: String {
        if store.current == nil { return tr("first_profile") }
        #if targetEnvironment(simulator)
        return tr("sim_button")
        #else
        switch store.phase {
        case .off: return tr("tap_power")
        case .on: return tr("duration", duration(store.stats.seconds ?? 0))
        case .starting: return tr("loading_profile")
        case .stopping: return tr("closing")
        }
        #endif
    }
    var action: String {
        if store.current == nil { return tr("import_profile") }
        #if targetEnvironment(simulator)
        return tr("self_test")
        #else
        if store.switching && !store.switchingTo.isEmpty { return tr("cancel_connection") }
        return store.connected ? tr("vpn_off") : tr("vpn_on")
        #endif
    }
    // Prefer an unbroken status, with a readable, untruncated fallback
    // on small displays and for translations that need more room.
    private var connectionTitle: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([33, 31, 29, 27, 25, 23, 21, 19], id: \.self) { points in
                Text(verbatim: title).font(.system(size: CGFloat(points), weight: .bold))
                    .fixedSize(horizontal: true, vertical: true)
            }
            Text(verbatim: title).font(.system(size: 17, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .accessibilityIdentifier("connection-state")
    }
    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Circle().fill(onlineColor ? Color.mintMark : Color.white.opacity(0.75)).frame(width:7,height:7)
                    Text(tr("system_vpn")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                }
                connectionTitle
                Text(description).font(.system(size: 13)).foregroundStyle(.white.opacity(0.9)).lineLimit(3).minimumScaleFactor(0.9).monospacedDigit()
            }
            Spacer(minLength: 1)
            Button {
                #if targetEnvironment(simulator)
                if store.current == nil { store.startOrStop() } else { store.validateOnSimulator() }
                #else
                store.startOrStop()
                #endif
            } label: {
                PowerControl(spinning:store.switching,connected:onlineColor)
            }
            .buttonStyle(FlowButtonStyle(dimWhenDisabled:false))
            .disabled(store.switching && store.switchingTo.isEmpty)
            .accessibilityLabel(action)
            .accessibilityIdentifier("flow-power")
        }
        .padding(.leading, 23).padding(.trailing, 28).padding(.vertical,20)
        .frame(maxWidth: .infinity,minHeight: 163)
        .background {
            Canvas { context, size in
                let x = Translations.current.rtl ? CGFloat(69) : size.width - 69, y = size.height * 0.5
                for n in 0...6 {
                    let r = CGFloat(45 + n * 15)
                    let p = Path(ellipseIn: .init(x: x-r,y: y-r,width: r*2,height:r*2))
                    context.stroke(p, with: .color(.white.opacity(n == 0 ? 0.30 : 0.14 - Double(n)*0.016)), lineWidth: 1)
                }
                context.fill(Path(ellipseIn: .init(x: x-50,y: y-50,width: 100,height: 100)), with: .color(.white.opacity(0.12)))
                for n in 0...8 {
                    let bottom = size.height * 0.92 + CGFloat(n * 3)
                    var line = Path()
                    line.move(to: .init(x: -10,y: bottom))
                    line.addCurve(to: .init(x: size.width + 24,y: bottom - 8),
                                  control1: .init(x: size.width * 0.19,y: bottom + 15),
                                  control2: .init(x: size.width * 0.48,y: bottom - 48))
                    context.stroke(line, with: .color(.white.opacity(0.08)), lineWidth: 0.7)
                }
            }
        }
        .background {
            // Animate only the connection tint. Keep an opaque base under it
            // throughout the transition, including during a rapid reversal.
            LinearGradient(colors:Color.flowHero, startPoint:.topLeading, endPoint:.bottomTrailing)
                .overlay {
                    LinearGradient(colors:Color.flowOnline, startPoint:.topLeading, endPoint:.bottomTrailing)
                        .opacity(onlineColor ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeInOut(duration:0.24), value:onlineColor)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
private struct CurrentRoutes: View {
    @EnvironmentObject private var store: Store
    let profile: Profile
    var group: Policy? {
        store.groups.first(where: { store.settings.mode == .global ? $0.name == "GLOBAL" : $0.name != "GLOBAL" })
    }
    var body: some View {
        let direct = store.settings.mode == .direct
        VStack(spacing: 0) {
            Button { store.page = 1 } label: {
                HStack(spacing: 12) {
                    SymbolTile(symbol: direct ? "arrow.up.right" : "point.3.connected.trianglepath.dotted")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(direct ? tr("all_traffic") : group?.label ?? tr("policy")).caption()
                        Text(direct ? tr("direct") : group?.activeLabel.nonEmpty ??
                             (profile.providers > 0 && !store.connected ? tr("on_connect") : tr("see_groups"))).titleText()
                            .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer(); Chev()
                }.padding(.vertical,15).contentShape(Rectangle())
            }.buttonStyle(FlowButtonStyle())
            Divider()
            Button { store.page = 2 } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder").foregroundStyle(Color.muted)
                    Text(profile.label).lineLimit(1).font(.system(size: 14)).foregroundStyle(Color.ink)
                    Spacer()
                    if profile.expired || profile.refreshError != nil { Badge(value: profile.expired ? tr("expired") : tr("update_failed"), tint: .red) }
                    else if profile.total > 0 { Text(metric("\(bytes(profile.usage)) / \(bytes(profile.total))")).caption(12) }
                    else { Text(profile.remote ? tr("remote") : tr("local")).caption(12) }
                    Chev()
                }.padding(.vertical,13).contentShape(Rectangle())
            }.buttonStyle(FlowButtonStyle())
        }.padding(.horizontal,16).panel(0)
    }
}
extension String { var nonEmpty: String? { isEmpty ? nil : self } }

private struct Traffic: View {
    @EnvironmentObject private var store: Store
    func rate(_ isDown: Bool) -> some View {
        let amount = isDown ? store.stats.down : store.stats.up
        let total = isDown ? store.stats.download : store.stats.upload
        return VStack(alignment: .leading,spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: isDown ? "arrow.down" : "arrow.up").font(.system(size: 16,weight: .semibold))
                    .foregroundStyle(isDown ? Color.flow : Color.okay)
                Text(metric(bytes(amount ?? 0) + "/s")).titleText(18).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(tr(isDown ? "down" : "up", bytes(total ?? 0))).caption(12)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        VStack(spacing: 14) {
            HStack { Text(tr("traffic")).titleText(); Spacer(); Text(tr("connection_count", store.stats.count ?? 0)).caption(); Chev() }
            HStack(spacing: 8) { rate(true); rate(false) }
            Sparkline(values: store.history).frame(height: 56)
        }.panel(17)
    }
}
private struct Sparkline: View {
    var values: [Sample]
    var body: some View {
        Canvas { context, size in
            for i in 0...2 {
                let y = CGFloat(i) * size.height / 2
                var p = Path(); p.move(to: .init(x: 0,y: y)); p.addLine(to: .init(x: size.width,y: y))
                context.stroke(p, with: .color(.rule), lineWidth: 0.65)
            }
            let scale = CGFloat(max(1024, values.map { max($0.down,$0.up) }.max() ?? 0))
            for down in [false,true] {
                let tint = down ? Color.flow : Color.okay
                var path = Path()
                var previous = size.height
                let step = size.width / 47
                for n in 0..<48 {
                    let i = n + values.count - 48
                    let v = i < 0 ? 0 : down ? values[i].down : values[i].up
                    let x = CGFloat(n)*step
                    let y = size.height * (1 - 0.94 * CGFloat(v)/scale)
                    if n == 0 { path.move(to: .init(x: x,y: y)) }
                    else { path.addCurve(to: .init(x: x,y: y), control1:.init(x:x-step/2,y:previous), control2:.init(x:x-step/2,y:y)) }
                    previous = y
                }
                context.stroke(path, with: .color(tint.opacity(values.isEmpty ? 0.32 : 0.95)), lineWidth: 1.7)
                path.addLine(to: .init(x: size.width,y:size.height)); path.addLine(to:.init(x:0,y:size.height)); path.closeSubpath()
                context.fill(path, with: .linearGradient(Gradient(colors: [tint.opacity(0.21),tint.opacity(0.02)]),
                    startPoint: .zero, endPoint: .init(x:0,y:size.height)))
            }
        }
    }
}
