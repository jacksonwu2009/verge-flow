// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
    static func adaptive(_ day: UInt32, _ night: UInt32) -> Self {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(c >> 16)/255, green: CGFloat((c >> 8) & 255)/255, blue: CGFloat(c & 255)/255, alpha: 1)
        })
    }
    static let flow = adaptive(0x4356db,0xadbaff)
    static let flowPanel = adaptive(0xffffff,0x191f32)
    static let flowBase = adaptive(0xf4f6fb,0x0e1321)
    static let ink = adaptive(0x161f37,0xedf0ff)
    static let muted = adaptive(0x65718c,0xa4afc9)
    static let okay = adaptive(0x00846a,0x61dfb8)
    static let mintMark = Color(hex: 0x75ffe0)
    static let flowTint = adaptive(0xe8edff,0x293662)
    static let rule = adaptive(0xe4e8f2,0x2c354b)
    static let flowHero = [Color(hex: 0x3847c5), Color(hex: 0x4b60e7), Color(hex: 0x5381f5)]
    static let flowOnline = [Color(hex: 0x164d94),Color(hex: 0x086674),Color(hex: 0x0c827a)]
}
struct Logo: View {
    let size: CGFloat
    var body: some View {
        Canvas { context, bounds in
            context.scaleBy(x: bounds.width / 108, y: bounds.height / 108)
            var p = Path()
            p.move(to: CGPoint(x: 22,y: 31)); p.addLine(to: CGPoint(x: 34,y: 31))
            p.addQuadCurve(to: CGPoint(x: 43,y: 37), control: CGPoint(x: 40,y: 31))
            p.addLine(to: CGPoint(x: 52,y: 55)); p.addLine(to: CGPoint(x: 44,y: 71)); p.closeSubpath()
            context.fill(p, with: .color(.white))
            p = Path()
            p.move(to: CGPoint(x: 46,y: 78)); p.addLine(to: CGPoint(x: 66.5,y: 36))
            p.addQuadCurve(to: CGPoint(x: 74.5,y: 31), control: CGPoint(x: 69,y: 31))
            p.addLine(to: CGPoint(x: 86,y: 31)); p.addLine(to: CGPoint(x: 65.5,y: 73))
            p.addQuadCurve(to: CGPoint(x: 57,y: 78), control: CGPoint(x: 63,y: 78)); p.closeSubpath()
            context.fill(p, with: .color(.mintMark))
        }.frame(width: size, height: size)
            .background(LinearGradient(colors: Color.flowHero, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: size * 0.29))
    }
}
struct SymbolTile: View {
    var symbol: String
    var tint: Color = .flow
    var size: CGFloat = 42
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.45,weight: .medium))
            .frame(width: size,height: size).foregroundStyle(tint)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: size * 0.32))
    }
}
struct Badge: View {
    let value: String
    var tint: Color = .flow
    var body: some View {
        Text(value).font(.caption.weight(.medium)).foregroundStyle(tint).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 5).background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
    }
}

extension View {
    func panel(_ pad: CGFloat = 16, radius: CGFloat = 22) -> some View {
        self.padding(pad).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.flowPanel, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
    func caption(_ size: CGFloat = 13) -> some View { self.font(.system(size: size)).foregroundStyle(Color.muted) }
    func titleText(_ size: CGFloat = 16) -> some View { self.font(.system(size:size,weight:.semibold)).foregroundStyle(Color.ink) }
    func filledButton() -> some View {
        self.font(.body.weight(.semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color(hex: 0x4356db), in: RoundedRectangle(cornerRadius: 16))
    }
    func formField() -> some View {
        self.padding(14).background(Color.flowPanel, in: RoundedRectangle(cornerRadius: 15))
    }
    func tabScreen() -> some View {
        self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.flowBase.ignoresSafeArea())
    }
    func screen(_ title: String) -> some View {
        tabScreen()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
    }
}
// Glass is reserved for controls over the content. Keep the native
// refraction, but do not opt into the pressed layer of interactive glass.
private struct FlowGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    func body(content: Content) -> some View {
        if opaque {
            content.background(Color.flowPanel, in: Capsule())
                .overlay(Capsule().stroke(Color.rule, lineWidth:1).allowsHitTesting(false))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.rule.opacity(0.75), lineWidth:0.6).allowsHitTesting(false))
                .shadow(color:.black.opacity(0.09), radius:8, y:3)
        }
    }
}

extension View {
    func flowGlass() -> some View { modifier(FlowGlass()) }
}

struct Header<Actions: View>: View {
    var title: String
    var logo = false
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack(spacing: 10) {
            if logo { Logo(size: 33) }
            Text(title).font(.system(size: logo ? 24 : 27, weight: .bold)).kerning(logo ? -0.8 : 0).foregroundStyle(Color.ink)
                .lineLimit(2).minimumScaleFactor(0.80)
            Spacer()
            HStack(spacing:0) { actions() }
                .flowGlass()
        }.frame(minHeight: 48).padding(.top, 3)
    }
}
struct HeaderButton: View {
    let icon: String
    let label: String
    var tint: Color = .ink
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20,weight:.medium)).foregroundStyle(tint)
                .frame(width: 44,height: 44).contentShape(Rectangle())
        }.accessibilityLabel(label)
    }
}
struct Blank: View {
    var symbol: String, title: String, hint: String
    var label = ""
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            SymbolTile(symbol: symbol, size: 54)
            Text(title).titleText(18)
            Text(hint).caption(14).multilineTextAlignment(.center)
            if let action { Button(action: action) { Text(label).filledButton() }.padding(.top, 6) }
        }.frame(maxWidth: .infinity).panel(26)
    }
}
struct SearchBox: View {
    var prompt: String
    @Binding var query: String
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField(prompt, text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.search).font(.system(size: 15))
            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted) } }
        }.formField()
    }
}
struct Chev: View {
    var body: some View { Image(systemName: "chevron.forward").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted) }
}
struct ModeBar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack(spacing: 3) {
            ForEach(RouteMode.allCases) { mode in
                let active = store.settings.mode == mode
                Button { store.setMode(mode) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: mode.image).font(.system(size: 14, weight: .semibold))
                        Text(mode.title).font(.system(size: 15, weight: .semibold))
                            .lineLimit(2).minimumScaleFactor(0.78).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(active ? Color.flow : Color.muted)
                    .frame(maxWidth: .infinity, minHeight: 41)
                    .background(active ? Color.flowPanel : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                    .contentShape(Rectangle())
                }.buttonStyle(FlowButtonStyle()).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(4).background(Color.muted.opacity(0.075), in: RoundedRectangle(cornerRadius: 17))
    }
}

// Keep the label unchanged while touching it. Use Button rather than a tap
// gesture so focus, VoiceOver, the disabled state and cancellation still work.
struct FlowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var tinted = false
    var dimWhenDisabled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.flow)
            .padding(.horizontal, tinted ? 12 : 0)
            .padding(.vertical, tinted ? 9 : 0)
            .background(tinted ? Color.flowTint : Color.clear, in: RoundedRectangle(cornerRadius:12))
            .contentShape(Rectangle())
            .opacity(enabled || !dimWhenDisabled ? 1 : 0.55)
    }
}

struct FlowTabs: View {
    @Binding var selection: Int
    @Environment(\.layoutDirection) private var direction
    @GestureState private var preview: Int?
    @State private var barWidth: CGFloat = 0
    private let symbols = ["house","point.3.connected.trianglepath.dotted","folder","gearshape"]
    private let keys = ["home","proxies","profiles","settings"]

    // Scrub directly to a visible button. The selected page changes only
    // on release. An interrupted gesture resets the preview automatically.
    private func target(_ value: DragGesture.Value) -> Int? {
        let delta = value.translation
        guard barWidth > 0, abs(delta.width) > abs(delta.height),
              abs(delta.height) < 68 else { return nil }
        let column = max(0,min(keys.count - 1,Int(value.location.x / barWidth * CGFloat(keys.count))))
        return direction == .rightToLeft ? keys.count - 1 - column : column
    }
    private var scrub: some Gesture {
        DragGesture(minimumDistance:12, coordinateSpace:.local)
            .updating($preview) { value, state, _ in state = target(value) }
            .onEnded { value in
                if let index = target(value), index != selection { selection = index }
            }
    }

    var body: some View {
        let current = preview ?? selection
        HStack(spacing:0) {
            ForEach(keys.indices,id:\.self) { index in
                let active = current == index
                let text = tr(keys[index])
                Button {
                    if selection != index { selection = index }
                } label: {
                    VStack(spacing:3) {
                        Image(systemName:symbols[index])
                            .font(.system(size:20,weight:active ? .semibold : .regular))
                            .frame(height:24)
                        Text(verbatim:text)
                            .font(.system(size:12,weight:active ? .semibold : .medium))
                            .lineLimit(2).minimumScaleFactor(0.78)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal,3)
                    }
                    .foregroundStyle(active ? Color.flow : Color.ink)
                    .frame(maxWidth:.infinity,minHeight:52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(FlowButtonStyle())
                .accessibilityLabel(text)
                .accessibilityIdentifier("flow-tab-" + keys[index])
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
        .onGeometryChange(for:CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .contentShape(Rectangle())
        .highPriorityGesture(scrub)
        .padding(5)
        .frame(maxWidth:600)
        .flowGlass()
        .padding(.horizontal,14)
        .padding(.vertical,5)
        .frame(maxWidth:.infinity)
        .accessibilityElement(children:.contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

struct SourceSelector: View {
    @Binding var selection: String
    private let sources = ["url", "file", "text"]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(sources, id:\.self) { key in
                let selected = selection == key
                Button { selection = key } label: {
                    Text(tr(key == "url" ? "subscription" : key))
                        .font(.system(size:15,weight:.semibold))
                        .lineLimit(2).minimumScaleFactor(0.77)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(selected ? Color.flow : Color.muted)
                        .frame(maxWidth:.infinity, minHeight:42)
                        .background(selected ? Color.flowPanel : Color.clear, in:RoundedRectangle(cornerRadius:13))
                        .contentShape(Rectangle())
                }.buttonStyle(FlowButtonStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(4).background(Color.muted.opacity(0.075), in:RoundedRectangle(cornerRadius:17))
        .accessibilityElement(children:.contain)
        .accessibilityLabel(tr("source"))
    }
}
