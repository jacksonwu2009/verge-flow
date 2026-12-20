// SPDX-License-Identifier: GPL-3.0-only
import { QRPanel } from '../ui/QRPanel'
import { clearShares } from '../core/SubscriptionQR'
import { Trend } from '../ui/Trend'
import { common, ConfigurationConstant } from '@kit.AbilityKit'
import { FrameCallback } from '@kit.ArkUI'
import { SCOPES, appLimit, appList, validList } from '../core/Routing'
import { i18n } from '@kit.LocalizationKit'
import { KeyboardAvoidMode, window } from '@kit.ArkUI'
import { pasteboard } from '@kit.BasicServicesKit'
import { Store, EXAMPLE, Note } from '../core/Store'
import { Profile, Policy, NodeInfo, Prefs, Request, TrafficEntry, FlowError, formatSize, site, stamp, clock, copyPrefs, cardId } from '../core/Models'
import { encode, decode } from '../core/Strings'
import { TOPICS, MODES, THEMES, METHODS, COLORS, ICONS } from '../ui/Design'

class AfterRender extends FrameCallback {
  private done: () => void
  constructor(done: () => void) {
    super()
    this.done = done
  }
  onIdle(): void { this.done() }
}

@Styles
function panel() {
  .width('100%').borderRadius(22).backgroundColor($r('app.color.paper')).padding(16)
}

@Entry
@Component
struct Index {
  @State private app: Store = new Store()
  @State private appScope: string = 'all_apps'
  @State private page: number = 0
  @State private screen: string = ''
  @State private groupName: string = ''
  @State private query: string = ''
  @State private sort: boolean = false
  @State private shown: number = 60
  @State private method: number = 0
  @State private title: string = ''
  @State private address: string = ''
  @State private text: string = ''
  @State private revealed: boolean = false
  @State private issue: string = ''
  @State private editing: Profile | undefined = undefined
  @State private confirming: string = ''
  @State private fileName: string = ''
  @State private qrOpen: boolean = false
  @State private qrLink: string = ''
  @State private qrSelected: string = ''
  @State private foreground: boolean = true
  @State private keyboardVisible: boolean = false
  private sharing?: Profile
  @State private privatePage: boolean = false
  @State private hoveredPage: number = -1
  @State private statusWidth: number = 0
  private navWidth: number = 0
  private selectedFile?: Uint8Array
  private swiper: SwiperController = new SwiperController()
  private subScroll: Scroller = new Scroller()
  private profilesScroll: Scroller = new Scroller()
  private profilesOffset: number = 0
  private settingsScroll: Scroller = new Scroller()
  private settingsOffset: number = 0
  private stage?: window.Window
  private privacyRevision: number = 0
  private readonly keyboardChange = (height: number): void => {
    this.keyboardVisible = height > 0
  }

  private hideTabsForSearch(): boolean {
    // Only Proxies has a root input. An editor's closing keyboard must not
    // briefly remove the tab bar and change the restored list's scroll limit.
    return this.keyboardVisible && TOPICS[this.page] === 'proxies'
  }

  private t(key: string,a: string = '',b: string = ''): string { return this.app.t(key,a,b) }
  private rtl(): boolean { return this.app.words.rtl }
  private ctx(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext }
  private order(): Direction { return this.rtl()?Direction.Rtl:Direction.Ltr }
  private localize(reset: boolean = false): void {
    const lang=this.app.prefs.lang
    if (!lang && !reset) {return}
    try {
      this.ctx().getApplicationContext().setLanguage(lang || i18n.System.getSystemLanguage())
    } catch (_) {}
  }
  private appearance(): void {
    const theme = this.app.prefs.appearance
    const setting = theme === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
      theme === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
    try { this.ctx().getApplicationContext().setColorMode(setting) } catch (_) {}
  }
  private async toggleSecret(): Promise<void> {
    if (this.revealed) { this.revealed=false;await this.protect(false);return }
    await this.protect(true)
    if (this.privatePage && this.method===0 && this.screen) { this.revealed=true }
  }
  private async initialize(): Promise<void> {
    await this.app.open(this.ctx())
    if (this.app.ready) { this.appearance(); this.localize() }
  }
  aboutToAppear(): void {
    // Keep the header stationary and let the existing Scroll bring the
    // caret into view, even when a multi-line editor grows above the IME.
    const ui = this.getUIContext()
    ui.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE)
    // Keep hardware keyboard navigation available. A docked IME already
    // resizes the window, so let the list use the whole remaining area.
    try {
      const name = ui.getWindowName()
      if (name) {
        this.stage = window.findWindow(name)
        this.stage.on('keyboardHeightChange', this.keyboardChange)
      }
    } catch (_) {}
    clearShares(this.ctx())
    this.initialize()
    this.app.visible(true)
  }
  onPageShow(): void { this.foreground=true; this.app.visible(true) }
  onPageHide(): void { this.foreground=false; this.app.visible(false) }
  aboutToDisappear(): void {
    try { this.stage?.off('keyboardHeightChange', this.keyboardChange) } catch (_) {}
    this.app.close()
    this.protect(false, true)
  }
  private async showQR(profile?: Profile): Promise<void> {
    if (!this.app.ready || this.app.busy || this.qrOpen) { return }
    this.app.notice = ''
    this.app.editing = true
    this.qrLink = ''
    this.qrSelected = ''
    this.sharing = profile
    await this.protect(true)
    this.qrOpen = true
  }
  private closeQR(): void {
    this.qrOpen = false
    this.qrLink = ''
    this.qrSelected = ''
    this.sharing = undefined
    this.app.editing = false
    this.protect(false)
  }
  onBackPress(): boolean {
    if (this.qrOpen) {
      if (this.app.busy) { return true }
      if (this.qrSelected) { this.qrSelected=''; return true }
      if (this.qrLink) { this.qrLink=''; this.app.notice='' } else { this.closeQR() }
      return true
    }
    if (this.confirming) { this.confirming = ''; return true }
    if (this.screen) { this.back(); return true }
    if (this.page !== 0) { this.go(0); return true }
    return false
  }
  private async protect(on: boolean, disposing: boolean = false): Promise<void> {
    if (!on && !this.privatePage && !disposing) { return }
    const revision = ++this.privacyRevision
    this.privatePage = on
    try {
      // Keep the outgoing frame private until the replacement is rendered.
      // A new editor or QR panel invalidates any pending release.
      if (!on && !disposing) {
        await new Promise<void>(resolve => this.getUIContext().postFrameCallback(new AfterRender(resolve)))
      }
      if (!this.stage) { this.stage = await window.getLastWindow(this.ctx()) }
      if (this.privacyRevision === revision) { await this.stage.setWindowPrivacyMode(on) }
    } catch (_) {
      if (this.privacyRevision === revision) { this.privatePage = false }
    }
  }
  private back(): void {
    this.confirming = ''
    this.screen = ''
    this.app.editing = false
    this.issue = ''
    this.title = ''
    this.address = ''
    this.text = ''
    this.fileName = ''
    this.selectedFile = undefined
    this.revealed = false
    this.editing = undefined
    this.query = ''
    this.shown = 60
    this.app.monitor(false)
    if (this.privatePage) { this.protect(false) }
  }
  private go(n: number): void {
    if (this.screen) { this.back() }
    this.page = n
    this.query = ''
    this.shown = 60
    this.swiper.changeIndex(n,false)
  }
  // Details replace the Swiper. Restore the offset on its first layout, before it paints.
  private rememberListPosition(): void {
    if (TOPICS[this.page] === 'profiles') {
      this.profilesOffset = Math.max(0, this.profilesScroll.currentOffset()?.yOffset ?? 0)
    } else if (TOPICS[this.page] === 'settings') {
      this.settingsOffset = Math.max(0, this.settingsScroll.currentOffset()?.yOffset ?? 0)
    }
  }
  private async open(screen: string, p?: Profile): Promise<void> {
    if (this.app.busy) { return }
    this.rememberListPosition()
    this.query = ''
    this.shown = 60
    this.confirming = ''
    this.issue = ''
    this.editing = p
    if (screen === 'see_rules') {
      if (!await this.app.perform(async () => { await this.app.loadRules() })) { return }
    }
    if (screen === 'connections') { this.app.monitor(true) }
    if (screen === 'dns_server') { this.text = this.app.prefs.dns }
    if (screen === 'test_address') { this.text = this.app.prefs.testURL }
    if (screen === 'edit_rules') { this.text = p?.extra ?? '' }
    if (screen === 'per_app') {
      this.appScope = this.app.prefs.appScope
      this.text = this.app.prefs.bundles.join('\n')
    }
    this.app.editing = true
    this.screen = screen
    try { this.subScroll.scrollTo({xOffset:0,yOffset:0}) } catch (_) {}
  }
  private add(method: number, p?: Profile): void {
    if (!this.app.ready || this.app.busy) { return }
    if (p && !this.app.off && p.id === this.app.current?.id) { this.app.inform('disconnect_first'); return }
    this.rememberListPosition()
    this.back()
    this.method = method
    if (method===2) { this.protect(true) }
    this.app.editing = true
    this.screen = p ? 'edit_profile' : 'add_profile'
    this.editing = p
    this.title = p?.name ?? ''
    this.address = p?.url ?? ''
    if (p && !p.url) {
      this.protect(true)
      this.app.perform(async () => {
        const body = await this.app.engine.read(p.id)
        if (this.editing?.id === p.id) { this.text = decode(body) }
      })
    }
  }
  private async chooseFile(): Promise<void> {
    if (!this.app.ready || this.app.busy) { return }
    this.issue = ''
    this.app.busy = true
    try {
      const bytes = await this.app.importFile()
      if (bytes && this.method === 1 && this.screen === 'add_profile') {
        this.selectedFile = bytes
        this.fileName = formatSize(bytes.byteLength)
      }
    } catch (e) { this.issue = this.app.words.message(e instanceof FlowError ? e as Error : new FlowError('read_file_failed')) }
    finally { this.app.busy = false }
  }
  private async paste(): Promise<void> {
    this.issue = ''
    try {
      const raw = (await pasteboard.getSystemPasteboard().getData()).getPrimaryText()?.trim() ?? ''
      if (!raw) { throw new FlowError(this.method===0?'one_url':'empty_profile') }
      if (this.method === 0) {
        if (raw.length > 16384) { throw new FlowError('one_url') }
        const url = await this.app.resolveURL(raw)
        this.address = url
        this.revealed = false
        this.protect(false)
      } else { this.text = raw }
    } catch (e) { this.issue = this.app.words.message(e as Error) }
  }
  private async submit(): Promise<void> {
    if (this.app.busy || !this.app.ready) { return }
    this.issue = ''
    this.app.busy = true
    try {
      let body: Uint8Array | undefined = undefined
      if (this.method === 1) {
        if (!this.selectedFile) { throw new FlowError('choose_file') }
        body = this.selectedFile
      } else if (this.method === 2) {
        if (!this.text.trim()) { throw new FlowError('empty_profile') }
        body = encode(this.text)
      } else if (!this.address.trim()) { throw new FlowError('url_required') }
      await this.app.store(this.title,this.address.trim(),body,this.editing,this.method === 2 && this.text.trim() === EXAMPLE.trim())
      if (!this.editing) { this.profilesOffset = 0 }
      this.back()
      this.page = 2
      this.groupName = ''
    } catch (e) { this.issue = this.app.words.message(e as Error) }
    finally { this.app.busy = false }
  }
  private async change(k: string, v: string = ''): Promise<void> {
    const next = copyPrefs(this.app.prefs)
    const ok = await this.app.perform(async () => {
      if (k === 'language') { next.lang = v }
      if (k === 'appearance') { next.appearance = v }
      if (k === 'close_old') { next.closeOld = !next.closeOld }
      if (k === 'auto_update') { next.autoRefresh=!next.autoRefresh }
      if (k === 'per_app') {
        if (!this.app.off) { throw new FlowError('disconnect_first') }
        const list=appList(this.text)
        if (!validList(this.appScope,list)) {throw new FlowError('no_selected_apps')}
        next.appScope=this.appScope
        if (this.appScope!=='all_apps') { next.bundles=list }
      }
      if (k === 'ipv6') {
        if (!this.app.off) { throw new FlowError('disconnect_first') }
        next.ipv6 = !next.ipv6
      }
      if (k === 'dns_server') {
        if (!this.app.off) { throw new FlowError('disconnect_first') }
        next.dns = v.trim()
        if (next.dns) {
          const q = new Request('dns')
          q.dns = next.dns
          await this.app.engine.call(q)
        }
      }
      if (k === 'test_address') {
        next.testURL = v.trim()
        if (next.testURL && (!site(next.testURL) || /\s/.test(next.testURL))) { throw new FlowError('invalid_test') }
      }
      await this.app.save(next)
      if (k === 'appearance') { this.appearance() }
      if (k === 'language') { this.localize(true) }
      if (k === 'per_app') {this.app.inform('saved')}
    })
    if (ok && this.screen) { this.back() }
  }
  private policy(): Policy | undefined {
    return this.app.groups.find((g: Policy) => g.name === this.groupName) ??
      (this.app.prefs.mode === 'global' ? this.app.groups.find((g: Policy) => g.name === 'GLOBAL') : undefined) ??
      this.app.groups[0]
  }
  private shownGroup(): Policy { return this.policy() ?? new Policy() }
  private policyLabel(group: Policy): string {
    if (this.app.current?.demo && group.name === 'Local Direct') { return this.t('demo_group') }
    return this.app.words.label(group.name,group.generated)
  }
  private activeNode(): string {
    if (this.app.prefs.mode === 'direct') { return this.t('direct') }
    const group = this.app.prefs.mode === 'global' ? this.app.groups.find((g: Policy) => g.name === 'GLOBAL') : this.app.groups[0]
    if (!group?.now) { return this.t('on_connect') }
    return this.app.words.label(group.now,group.items.find((x: NodeInfo) => x.name === group.now)?.generated ?? false)
  }
  private currentName(): string {
    const p = this.app.current
    return p ? this.app.words.profile(p.name,p.demo) : this.t('first_add')
  }
  private delay(n: NodeInfo): number { return this.app.delays[n.name] ?? n.delay ?? 0 }
  private ordered(group: Policy): NodeInfo[] {
    const query = this.query.toLowerCase().trim()
    const matches = group.items.filter((n: NodeInfo) =>
      (n.name + ' ' + n.type + ' ' + this.app.words.label(n.name,n.generated)).toLowerCase().includes(query))
    if (this.sort) {
      matches.sort((a: NodeInfo,b: NodeInfo) => (this.delay(a)>0 ? this.delay(a) : 999999) - (this.delay(b)>0 ? this.delay(b) : 999999))
    }
    return matches
  }
  private async deleteItem(p: Profile): Promise<void> {
    this.confirming = ''
    await this.app.perform(async () => { await this.app.deleteProfile(p) })
  }
  @Builder
  refreshTool(profile?: () => Profile) {
    Row() {
      if (this.app.refreshProgress === (profile ? cardId(profile()) : 'all')) {
        LoadingProgress().width(21).height(21).color(COLORS.accent)
      } else {
        this.ico('refresh',21,profile ? 'b' : 'm')
      }
    }.width(42).height(44).justifyContent(FlexAlign.Center)
      .accessibilityText(profile ? this.t('update_item',profile().name) : this.t('update_all'))
      .focusable(true).onClick(() => { this.app.refreshSubscriptions(profile ? profile() : undefined) })
  }
  @Builder
  ico(key: string, size: number = 21, kind: string = 'm') {
    Image(ICONS[kind + '_' + key]).width(size).height(size).objectFit(ImageFit.Contain).draggable(false)
  }
  @Builder
  tool(icon: string,label: string,action: () => void,kind: string = 'm') {
    Row() {
      Image(ICONS[(icon==='sort' ? (this.sort?'b':'m') : kind) + '_' + icon]).width(21).height(21).draggable(false)
    }.direction(this.order()).width(42).height(44).justifyContent(FlexAlign.Center)
      .accessibilityText(icon==='eye' ? this.t(this.revealed?'hide':'show') :
        icon==='sort' ? this.t(this.sort?'original_order':'sort_latency') : label).focusable(true).onClick(action)
  }
  @Builder
  badge(icon: string,positive: boolean = false) {
    Row() { this.ico(icon,19,positive ? 'p' : 'b') }.direction(this.order())
      .width(36).height(36).justifyContent(FlexAlign.Center).borderRadius(12)
      .backgroundColor(positive ? COLORS.mint : COLORS.soft)
  }
  @Builder
  headline(label: () => string) {
    Text(label()).fontSize(16).fontColor(COLORS.fg).fontWeight(FontWeight.Bold)
      .textAlign(TextAlign.Start).layoutWeight(1).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
  }
  @Builder
  hint(text: string) {
    Text(text).width('100%').fontSize(13).fontColor(COLORS.muted).lineHeight(20).textAlign(TextAlign.Start)
  }
  @Builder
  smallTitle(label: () => string) {
    Text(label()).fontWeight(FontWeight.Medium).fontColor(COLORS.muted).fontSize(13).width('100%')
      .padding({left:6,right:6,top:4}).textAlign(TextAlign.Start)
  }
  @Builder
  primary(label: string,action: () => void,destructive: boolean = false) {
    Row() {
      if (this.app.busy) { LoadingProgress().width(20).height(20).color('#FFFFFF').margin({right:9}) }
      Text(this.app.busy && (this.screen==='edit_profile'||this.screen==='add_profile') ?
        this.t(this.method===0?'downloading':'checking') : label).fontSize(16).fontWeight(FontWeight.Bold).fontColor('#FFFFFF').textAlign(TextAlign.Center)
    }.direction(this.order()).width('100%').constraintSize({minHeight:48}).padding({left:12,right:12,top:8,bottom:8}).borderRadius(15)
      .backgroundColor(destructive ? '#BE3E55' : '#4558DB').justifyContent(FlexAlign.Center)
      .enabled(!this.app.busy).opacity(this.app.busy ? 0.72 : 1).focusable(true).onClick(action)
  }
  @Builder
  empty(icon: string,title: string,note: string,label: string,action: () => void) {
    Column({space:13}) {
      this.badge(icon)
      Text(title).fontSize(19).fontColor(COLORS.fg).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center)
      Text(note).fontSize(14).fontColor(COLORS.muted).lineHeight(21).textAlign(TextAlign.Center)
      if (label) { this.primary(label,action) }
    }.direction(this.order()).panel().padding(24)
  }
  @Builder
  field(placeholder: string,value: ()=>string,update: (v:string) => void) {
    TextInput({text:value(),placeholder:placeholder}).height(50).borderRadius(15)
      .fontSize(15).fontColor(COLORS.fg).placeholderColor(COLORS.muted).backgroundColor(COLORS.tone)
      .caretColor(COLORS.accent).onChange(update)
  }
  @Builder
  lookup(placeholder: string) {
    Row({space:6}) {
      this.ico('search',18)
      TextInput({text:this.query,placeholder:placeholder}).height(44).padding({left:4,right:4})
        .fontSize(14).fontColor(COLORS.fg).placeholderColor(COLORS.muted).backgroundColor(Color.Transparent)
        .layoutWeight(1).onChange((s: string) => { this.query=s;this.shown=60 })
      if (this.query) { this.tool('close',this.t('clear'),() => {this.query='';this.shown=60}) }
    }.direction(this.order()).padding({left:13,right:8}).width('100%').backgroundColor(COLORS.paper).borderRadius(15)
  }
  @Builder
  segments(choices:string[], selected:()=>number, action:(i:number) => void) {
    Row({space:3}) {
      ForEach(choices,(k:string,i:number) => {
        Row({space:5}) {
          if (choices === MODES) { Image(ICONS[(i===selected()?'b_':'m_')+(i===0?'mode':i===1?'globe':'direct')]).width(15).height(15).draggable(false) }
          Text(this.t(k)).fontColor(selected()===i?COLORS.accent:COLORS.muted).fontSize(14).fontWeight(FontWeight.Medium)
            .textAlign(TextAlign.Center).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).flexShrink(1)
        }.direction(this.order()).layoutWeight(1).constraintSize({minHeight:39}).padding({left:4,right:4,top:5,bottom:5})
          .justifyContent(FlexAlign.Center).backgroundColor(selected()===i?COLORS.paper:Color.Transparent)
          .borderRadius(12).focusable(true).onClick(() => {action(i)})
      },(k:string) => k+'_'+selected()+'_'+this.app.words.lang)
    }.direction(this.order()).padding(4).width('100%').borderRadius(16).backgroundColor(COLORS.tone)
  }
  @Builder
  header() {
    Row({space:3}) {
      if (this.screen) {
        this.tool(this.rtl()?'next':'back',this.t('back'),() => { this.back() })
        Text(this.t(this.screen)).fontSize(22).fontWeight(FontWeight.Bold).fontColor(COLORS.fg)
          .maxLines(2).layoutWeight(1).textOverflow({overflow:TextOverflow.Ellipsis})
      } else {
        if (this.page===0) {
          Image($r('app.media.flow')).width(32).height(32).borderRadius(10).margin({right:5,left:2})
          Text('Verge Flow').fontSize(22).fontWeight(FontWeight.Bold).fontColor(COLORS.fg).letterSpacing(-0.5).layoutWeight(1)
          this.tool('history',this.t('events'),() => {this.open('events')})
        } else {
          Text(this.t(TOPICS[this.page])).fontSize(26).fontWeight(FontWeight.Bold).fontColor(COLORS.fg).layoutWeight(1)
            .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
        }
        if (this.page===2 && this.app.prefs.profiles.some((v:Profile)=>!!v.url)) {
          this.refreshTool()
        }
        if (this.page===0 || this.page===2) {
          this.tool('add',this.t('add_profile'),() => { this.add(0) },'b')
        }
        if (this.page===1 && this.app.groups.length>0) {
          this.tool('sort',this.t(this.sort?'original_order':'sort_latency'),() => {this.sort=!this.sort},this.sort?'b':'m')
        }
      }
    }.direction(this.order()).width('100%').padding({left:this.screen?6:18,right:10,top:10,bottom:9}).constraintSize({minHeight:66})
  }
  // Let ArkUI fit the title on one line, except when even 16 fp would overflow.
  private statusLines(value: string): number {
    if (this.statusWidth <= 0) { return 1 }
    const ctx = this.getUIContext()
    const minimum = ctx.getMeasureUtils().measureText({textContent:value,fontSize:16,fontWeight:FontWeight.Bold})
    return minimum <= ctx.vp2px(this.statusWidth) ? 1 : 3
  }
  @Builder
  powerCard() {
    Stack({alignContent:Alignment.Center}) {
      Row() {
        Blank()
        Stack() {
          ForEach([120,150,182,218,258],(n:number) => {
            Row().width(n).height(n).border({radius:n/2,width:1,color:'#20FFFFFF'})
          },(n:number) => String(n))
        }.width(134).height(138)
      }.direction(this.order()).width('100%')
      Row({space:8}) {
        Column({space:8}) {
          Row({space:7}) {
            Row().width(7).height(7).borderRadius(4).backgroundColor(this.app.connected?'#94FFCC':'#C8DAFF')
            Text(this.t('system_vpn')).fontColor('#EBF0FF').fontSize(13).fontWeight(FontWeight.Medium)
              .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
          }.direction(this.order()).width('100%')
          Text(this.t(this.app.phase)).fontSize(31).maxFontSize(31).minFontSize(16)
            .fontColor(Color.White).fontWeight(FontWeight.Bold).maxLines(this.statusLines(this.t(this.app.phase)))
            .textAlign(TextAlign.Start).width('100%')
            .onAreaChange((_old: Area, next: Area) => {
              const width = Number(next.width)
              if (width !== this.statusWidth) { this.statusWidth = width }
            })
          Text(this.app.connected ? this.t('duration',clock(this.app.stats.seconds ?? 0)) :
              this.t(this.app.off ? (this.app.current?'tap_power':'first_profile') :
              this.app.phase==='connecting'?'loading_profile':'closing'))
            .fontSize(13).fontColor('#E0E8FF').maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
        }.direction(this.order()).alignItems(HorizontalAlign.Start).layoutWeight(1)
        Stack() {
          Row().width(98).height(98).border({radius:49,color:'#52FFFFFF',width:1}).backgroundColor('#25FFFFFF')
          Row().width(82).height(82).borderRadius(41).backgroundColor(Color.White)
          if (this.app.phase==='connecting'||this.app.phase==='stopping') {
            LoadingProgress().width(40).height(40).color('#4D63E2')
          } else {
            Image(ICONS[this.app.connected?'p_power':'b_power']).width(38).height(38).draggable(false)
          }
        }.width(99).height(100).focusable(true).accessibilityText(this.t(this.app.off?'vpn_on':'vpn_off'))
          .onClick(() => {
            if (!this.app.current) { this.add(0) } else { this.app.power() }
          })
      }.direction(this.order()).padding({left:22,right:17,top:19,bottom:19}).width('100%')
    }.width('100%').constraintSize({minHeight:140}).borderRadius(25).clip(true)
      .linearGradient({angle:118,colors:this.app.connected?
        [['#125875',0],['#128F98',0.6],['#27AB9B',1]]:[['#3546C6',0],['#485DE1',0.5],['#5983FF',1]]})
  }
  @Builder
  divider() {
    Divider().strokeWidth(1).color(COLORS.line).width('100%')
  }
  @Builder
  focusCard() {
    Column({space:12}) {
      Row({space:11}) {
        this.badge('proxies')
        Column({space:2}) {
          Text(this.t('current_proxy')).fontColor(COLORS.muted).fontSize(12).width('100%')
          Text(this.activeNode()).fontColor(COLORS.fg).fontSize(16).fontWeight(FontWeight.Bold)
            .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
        }.direction(this.order()).layoutWeight(1)
        this.ico(this.rtl()?'back':'next',17)
      }.direction(this.order()).width('100%').onClick(() => {
        this.groupName=''
        this.go(1)
      })
      this.divider()
      Row({space:7}) {
        Image(ICONS[this.app.current?.url?'m_globe':'m_profiles']).width(16).height(16).draggable(false)
        Text(this.currentName()).fontSize(14).fontColor(COLORS.fg).layoutWeight(1)
          .maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        if ((this.app.current?.total ?? 0)>0) {
          Text(formatSize(this.app.current?.used??0)+' / '+formatSize(this.app.current?.total??0))
            .fontSize(11).fontColor(COLORS.muted).maxLines(1).direction(Direction.Ltr)
        }
        this.ico(this.rtl()?'back':'next',14)
      }.direction(this.order()).width('100%').onClick(() => {this.go(2)})
    }.direction(this.order()).panel()
  }
  @Builder
  rate(down:boolean) {
    Column({space:4}) {
      Row({space:4}) {
        this.ico(down?'down':'up',18,down?'b':'p')
        Text(formatSize(down ? this.app.stats.down??0 : this.app.stats.up??0)+'/s')
          .direction(Direction.Ltr).fontColor(COLORS.fg).fontSize(17).fontWeight(FontWeight.Bold)
      }.direction(this.order())
      Text(this.t(down?'down':'up',formatSize(down ? this.app.stats.download??0 : this.app.stats.upload??0)))
        .fontColor(COLORS.muted).fontSize(12).maxLines(2)
    }.direction(this.order()).layoutWeight(1).alignItems(HorizontalAlign.Start)
  }
  @Builder
  trafficCard() {
    Column({space:9}) {
      Row({space:4}) {
        this.headline(()=>this.t('traffic'))
        Text(this.t('connection_count',String(this.app.stats.count ?? 0))).fontSize(12).fontColor(COLORS.muted)
        this.ico(this.rtl()?'back':'next',14)
      }.direction(this.order()).width('100%')
      Row({space:8}) { this.rate(true); this.rate(false) }.direction(this.order()).width('100%')
      Trend({values:this.app.traffic})
    }.direction(this.order()).panel().onClick(() => {this.open('connections')})
  }
  @Builder
  shortcut(icon:string,name:string,action:()=>void,positive:boolean=false) {
    Row({space:7}) {
      this.badge(icon,positive)
      Text(name).layoutWeight(1).fontColor(COLORS.fg).fontSize(14).fontWeight(FontWeight.Medium)
        .maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
    }.direction(this.order()).layoutWeight(1).constraintSize({minHeight:58}).padding(11).borderRadius(21).backgroundColor(COLORS.paper)
      .focusable(true).onClick(action)
  }
  @Builder
  home() {
    Scroll() {
      Column({space:10}) {
        this.powerCard()
        this.segments(MODES,()=>MODES.indexOf(this.app.prefs.mode),(i:number) => {
          this.app.perform(async () => { await this.app.setMode(MODES[i]);this.groupName='' })
        })
        if (this.app.current) {
          this.focusCard()
          this.trafficCard()
          Row({space:11}) {
            this.shortcut('mode',this.t('routing'),() => {this.open('see_rules')})
            this.shortcut('apps',this.t('per_app'),() => {this.open('per_app')},true)
          }.direction(this.order()).width('100%')
        } else if (this.app.ready) {
          this.empty('profiles',this.t('first_add'),this.t('import_hint'),this.t('add_profile'),() => {this.add(0)})
          Row({space:11}) {
            this.shortcut('file',this.t('import_file'),() => {this.add(1);this.chooseFile()},true)
            this.shortcut('direct',this.t('direct_only'),() => {
              this.add(2);this.text=EXAMPLE;this.title=this.t('direct_only')
            })
          }.direction(this.order()).width('100%')
        }
      }.direction(this.order()).width('100%').padding({left:16,right:16,bottom:14,top:1})
    }.direction(this.order()).width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
  }
  private highlighted(index: number): boolean {
    return (this.hoveredPage < 0 ? this.page : this.hoveredPage) === index
  }
  private trackNav(event: GestureEvent): void {
    const finger = event.fingerList[0]
    if (!finger || this.navWidth <= 8) { return }
    const physical = Math.max(0,Math.min(TOPICS.length-1,
      Math.floor((finger.localX - 4) * TOPICS.length / (this.navWidth - 8))))
    this.hoveredPage = this.rtl() ? TOPICS.length - 1 - physical : physical
  }
  @Builder
  bottom() {
    Row() {
      ForEach(TOPICS,(item:string,index:number) => {
        Column({space:5}) {
          Image(ICONS[(this.highlighted(index)?'b_':'m_') + item]).width(23).height(23).draggable(false)
          Text(this.t(item)).fontSize(12).minFontSize(9).maxFontSize(12).maxLines(2).textAlign(TextAlign.Center)
            .fontColor(this.highlighted(index)?COLORS.accent:COLORS.muted)
            .fontWeight(this.highlighted(index)?FontWeight.Bold:FontWeight.Medium)
        }.direction(this.order()).layoutWeight(1).height(65).padding({left:3,right:3}).justifyContent(FlexAlign.Center)
          .focusable(true).accessibilityText(this.t(item)).onClick(() => {this.go(index)})
      },(key:string) => key)
    }.direction(this.order()).width('100%').padding({left:4,right:4,top:2,bottom:2}).backgroundColor(COLORS.nav)
      .visibility(this.hideTabsForSearch() ? Visibility.None : Visibility.Visible)
      .border({width:{top:0.5},color:COLORS.line})
      .onAreaChange((_old: Area, next: Area) => {this.navWidth = Number(next.width)})
      .gesture(PanGesture({direction: PanDirection.Horizontal, distance: 5})
        .onActionStart((e: GestureEvent) => { this.trackNav(e) })
        .onActionUpdate((e: GestureEvent) => { this.trackNav(e) })
        .onActionEnd(() => {
          const page = this.hoveredPage
          this.hoveredPage = -1
          if (page >= 0) { this.go(page) }
        })
        .onActionCancel(() => { this.hoveredPage = -1 }))
  }
  @Builder
  groupChip(g: Policy) {
    Column({space:3}) {
      Text(this.policyLabel(g)).fontSize(15).fontWeight(FontWeight.Bold).maxLines(1)
        .textOverflow({overflow:TextOverflow.Ellipsis}).fontColor(g.name===this.policy()?.name ? COLORS.accent : COLORS.fg)
      Text(this.t('options',this.t(g.manual?'manual':g.type==='URLTest'?'auto_test':g.type==='Fallback'?'fallback':'balance'),String(g.items.length)))
        .fontSize(11).fontColor(COLORS.muted).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
    }.direction(this.order()).alignItems(HorizontalAlign.Start).padding(14).constraintSize({minWidth:138,maxWidth:230,minHeight:66})
      .backgroundColor(g.name===this.policy()?.name ? COLORS.soft : COLORS.paper)
      .border({width:1.4,color:g.name===this.policy()?.name?COLORS.accent:Color.Transparent,radius:17})
      .onClick(() => {this.groupName=g.name; this.query='';this.shown=60})
  }
  @Builder
  nodeRow(group: Policy, n: NodeInfo) {
    Row({space:10}) {
      Row({space:11}) {
        Stack() {
          Row().width(19).height(19).border({width:1.8,radius:10,color:group.now===n.name?COLORS.accent:COLORS.line})
          if (group.now===n.name) { Row().width(11).height(11).borderRadius(6).backgroundColor(COLORS.accent) }
        }.width(21).height(26)
        Column({space:5}) {
          Text(this.app.words.label(n.name,n.generated)).width('100%').fontWeight(FontWeight.Medium)
            .fontColor(group.now===n.name?COLORS.accent:COLORS.fg).fontSize(15).maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
          Text(n.type).fontSize(12).fontColor(COLORS.muted).width('100%')
        }.direction(this.order()).layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.direction(this.order()).layoutWeight(1).onClick(() => { this.app.perform(async () => { await this.app.select(group,n.name) }) })
      Row({space:4}) {
        if (this.delay(n)===0) { this.ico('bolt',15,'b') }
        Text(this.delay(n)>0?this.delay(n)+' ms':this.t(this.delay(n)<0?'timeout':'test'))
          .fontSize(13).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
          .fontColor(this.delay(n)<0 ? COLORS.danger : this.delay(n)>0 ? COLORS.positive : COLORS.accent)
      }.direction(this.order()).constraintSize({minHeight:44,maxWidth:'34%'}).padding(4)
        .accessibilityText(this.t('test_node',n.name)).onClick(() => {
          this.app.perform(async () => { await this.app.test(group,n.name) })
        })
    }.direction(this.order()).width('100%').constraintSize({minHeight:69}).padding({top:9,bottom:9,left:14,right:12})
      .backgroundColor(COLORS.paper).border({width:1.3,radius:17,color:group.now===n.name?COLORS.accent:Color.Transparent})
  }
  @Builder
  more(count: () => number) {
    if (count()>this.shown) {
      Row({space:6}) {
        Text(String(this.shown)+' / '+String(count())).fontColor(COLORS.accent).fontSize(14)
        this.ico('down',17,'b')
      }.direction(this.order()).height(48).width('100%').justifyContent(FlexAlign.Center).onClick(() => {this.shown+=60})
    }
  }
  @Builder
  proxyList() {
    Row({space:4}) {
      this.headline(()=>this.policyLabel(this.shownGroup()))
      Row({space:6}) {
        if (this.app.testing) { LoadingProgress().width(17).height(17).color(COLORS.accent) }
        else { this.ico('bolt',16,'b') }
        Text(this.t(this.app.testing?'testing':'test')).fontSize(14).fontWeight(FontWeight.Medium).fontColor(COLORS.accent)
      }.direction(this.order()).padding({left:13,right:13,top:9,bottom:9}).borderRadius(14).backgroundColor(COLORS.soft)
        .onClick(() => { this.app.perform(async () => { await this.app.test(this.shownGroup()) }) })
    }.direction(this.order()).width('100%')
    if (this.app.prefs.mode === 'direct') { this.hint(this.t('direct_note')) }
    else if (!this.shownGroup().manual) { this.hint(this.t('auto_note')) }
    if (this.shownGroup().items.length) {
      this.lookup(this.t('search_proxy'))
      if (this.ordered(this.shownGroup()).length === 0) { this.hint(this.t('no_match_proxy')) }
      ForEach(this.ordered(this.shownGroup()).slice(0,this.shown),(n:NodeInfo) => {
        this.nodeRow(this.shownGroup(),n)
      },(n:NodeInfo) => this.app.prefs.selected+'@'+this.shownGroup().name+'@'+this.shownGroup().now+'@'+n.name+'@'+this.delay(n)+'@'+this.app.words.lang)
      this.more(()=>this.ordered(this.shownGroup()).length)
    } else { this.hint(this.t('fetch_proxies')) }
  }
  @Builder
  nodes() {
    Scroll() {
      Column({space:11}) {
        if (!this.app.current) {
          this.empty('proxies',this.t('no_proxies'),this.t('setup_proxies'),this.t('manage_profiles'),() => {this.go(2)})
        } else if (this.app.groups.length===0) {
          this.empty('proxies',this.t('no_groups'),this.t('check_groups'),this.t('manage_profiles'),() => {this.go(2)})
        } else {
          Scroll() {
            Row({space:10}) {
              ForEach(this.app.groups,(g:Policy) => {
                this.groupChip(g)
              },(g:Policy)=>g.name+'@'+g.now+'@'+g.items.length+'@'+this.policy()?.name+'@'+this.app.words.lang)
            }.direction(this.order())
          }.direction(this.order()).scrollable(ScrollDirection.Horizontal).width('100%').scrollBar(BarState.Off).align(Alignment.Start)
          if (this.policy()) { this.proxyList() }
        }
      }.direction(this.order()).padding({left:16,right:16,top:4,bottom:24}).width('100%')
    }.direction(this.order()).align(Alignment.Top).width('100%').height('100%').scrollBar(BarState.Off)
  }
  @Builder
  profileCard(p: () => Profile) {
    Column({space:8}) {
      Column({space:11}) {
        Row({space:10}) {
          if (this.app.switchingTo === p().id || (p().id === this.app.prefs.selected && this.app.phase === 'connecting')) {
            Row() {
              LoadingProgress().width(20).height(20).color(COLORS.accent)
            }.width(36).height(36).justifyContent(FlexAlign.Center).accessibilityText(this.t('switching'))
          } else {
            this.badge(p().url?'globe':'file')
          }
          Column({space:4}) {
            Text(this.app.words.profile(p().name,p().demo)).fontSize(17).fontWeight(FontWeight.Bold).fontColor(COLORS.fg)
              .maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
            Text(p().url?this.t('remote')+'  ·  '+this.t('updated')+' '+stamp(p().updated):
              this.app.shareable.includes(p().id)?this.t('local')+'  ·  '+this.t('imported')+' '+stamp(p().updated):this.t('local')).maxLines(2).fontSize(12).fontColor(COLORS.muted).width('100%')
          }.direction(this.order()).layoutWeight(1)
          Text(this.t('selected')).fontSize(11).fontColor(COLORS.accent).backgroundColor(COLORS.soft)
            .padding({top:5,bottom:5,left:9,right:9}).borderRadius(9).constraintSize({maxWidth:'34%'})
            .visibility(p().id === this.app.prefs.selected ? Visibility.Visible : Visibility.Hidden)
        }.direction(this.order()).width('100%')
        Row({space:6}) {
          Text(this.t('nodes_count',String(p().nodes))+'  ·  '+this.t('rule_count',String(p().rules))+
            (p().providers>0?'  ·  '+this.t('provider_count',String(p().providers)):'')).fontSize(13).fontColor(COLORS.fg).layoutWeight(1)
          if (p().url) {
            Text(this.t('update_failed')).fontSize(11).fontColor(COLORS.danger)
              .padding({top:5,bottom:5,left:9,right:9}).borderRadius(9).backgroundColor(COLORS.tone)
              .constraintSize({maxWidth:'38%'}).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis})
              .visibility(p().failureKey ? Visibility.Visible : Visibility.Hidden)
              .focusable(true).onClick(() => { this.app.showFailure(p()) })
          }
        }.direction(this.order()).width('100%')
        if (p().total > 0) {
          Progress({value:Math.min(100,100*p().used/p().total),total:100,type:ProgressType.Linear})
            .color(COLORS.accent).backgroundColor(COLORS.line).style({strokeWidth:5}).width('100%')
          Row() {
            Text(formatSize(p().used)+' / '+formatSize(p().total)).fontColor(COLORS.muted).fontSize(12).direction(Direction.Ltr)
            Blank()
            Text(Math.round(100*p().used/p().total)+'%').fontColor(COLORS.muted).fontSize(12)
          }.direction(this.order()).width('100%')
        }
        if (p().expires > 0) {
          Text(stamp(p().expires*1000)+'  '+this.t('expires')).fontSize(12).width('100%')
            .fontColor(p().expires*1000<Date.now()?COLORS.danger:COLORS.muted)
        }
      }.direction(this.order()).width('100%').onClick(() => { if (p().id!==this.app.prefs.selected) {
        this.app.perform(async () => { await this.app.selectProfile(p());this.groupName='' })
      }})
      this.divider()
      if (this.confirming===p().id) {
        this.hint(this.t('delete_warning',this.app.words.profile(p().name,p().demo)))
        Row({space:6}) {
          Text(this.t('cancel')).fontColor(COLORS.muted).fontSize(15).padding(12).onClick(() => {this.confirming=''})
          Text(this.t('delete')).fontColor(COLORS.danger).fontWeight(FontWeight.Bold).fontSize(15).padding(12)
            .onClick(() => { this.deleteItem(p()) })
        }.direction(this.order()).justifyContent(FlexAlign.End).width('100%')
      } else {
        Row() {
          if (p().url || this.app.shareable.includes(p().id)) {
            Row({space:5}) {
              this.ico('qr',18,'b')
              Text(this.t(p().url?'qr_share':'node_share')).fontColor(COLORS.accent).fontSize(14).fontWeight(FontWeight.Medium)
                .maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis}).layoutWeight(1)
            }.direction(this.order()).layoutWeight(1).constraintSize({minHeight:44}).focusable(true)
              .accessibilityText(this.t(p().url?'qr_share':'node_share')).onClick(() => { this.showQR(p()) })
          } else {
            Text(this.t('imported')+'  '+stamp(p().updated)).fontSize(12).fontColor(COLORS.muted).layoutWeight(1)
          }
          if (p().url) {
            this.refreshTool(p)
          }
          this.tool('mode',this.t('edit_rules'),() => {this.open('edit_rules',p())})
          this.tool('edit',this.t('edit_profile'),() => {this.add(p().url?0:2,p())})
          this.tool('trash',this.t('delete_profile'),() => {this.confirming=p().id})
        }.direction(this.order()).width('100%')
      }
    }.direction(this.order()).panel().padding({left:16,right:13,top:17,bottom:7})
      .border({width:1.4,radius:22,color:p().id===this.app.prefs.selected?COLORS.accent:Color.Transparent})
  }
  @Builder
  profileAction(icon:string,name:string,action:()=>void) {
    Column({space:8}) {
      this.badge(icon,icon==='file')
      Text(name).fontSize(14).minFontSize(11).maxFontSize(14).fontColor(COLORS.fg)
        .fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).maxLines(3).textOverflow({overflow:TextOverflow.Ellipsis})
    }.layoutWeight(1).constraintSize({minHeight:94}).padding({left:5,right:5,top:15,bottom:12}).borderRadius(20)
      .backgroundColor(COLORS.paper).focusable(true).accessibilityText(name).onClick(action)
  }
  @Builder
  profiles() {
    Scroll(this.profilesScroll) {
      Column({space:13}) {
        Row({space:11}) {
          this.profileAction('link',this.t('subscribe'),() => {this.add(0)})
          this.profileAction('scan',this.t('qr_scan'),() => {this.showQR()})
          this.profileAction('file',this.t('import_file'),() => {this.add(1);this.chooseFile()})
        }.direction(this.order()).width('100%')
        if (!this.app.prefs.profiles.length) {
          this.empty('profiles',this.t('no_profiles'),this.t('import_hint'),this.t('add_profile'),() => {this.add(2)})
        } else {
          this.smallTitle(()=>this.t('profiles_count',String(this.app.prefs.profiles.length)))
          // The builder must read the latest row on every update. Capturing the
          // original value would leave both the badges and the tap handlers stale.
          ForEach(this.app.prefs.profiles,(p: Profile,index:number) => {
            this.profileCard(() => this.app.prefs.profiles[index] ?? p)
          },(p: Profile,index:number) => cardId(p)+'@'+index+'@'+this.app.words.lang)
        }
      }.direction(this.order()).padding({left:16,right:16,top:4,bottom:28}).width('100%')
    }.direction(this.order()).width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .initialOffset({yOffset:this.profilesOffset})
  }
  @Builder
  setting(icon:string,name:string,detail:()=>string,action:()=>void) {
    Row({space:12}) {
      this.ico(icon,21,'b')
      Column({space:3}) {
        Text(name).fontWeight(FontWeight.Medium).fontSize(15).fontColor(COLORS.fg).width('100%')
        if (detail()) {
          Text(detail()).fontSize(12).fontColor(COLORS.muted).maxLines(2).textOverflow({overflow:TextOverflow.Ellipsis}).width('100%')
        }
      }.direction(this.order()).layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.ico(this.rtl()?'back':'next',17)
    }.direction(this.order()).width('100%').padding({top:13,bottom:13,left:1,right:1}).constraintSize({minHeight:57})
      .focusable(true).onClick(action)
  }
  private switchValue(key:string): boolean {
    return key==='ipv6' ? this.app.prefs.ipv6 : key==='auto_update' ? this.app.prefs.autoRefresh : this.app.prefs.closeOld
  }
  @Builder
  toggle(name:string,key:string) {
    Row({space:12}) {
      this.ico(key==='ipv6'?'globe':key==='auto_update'?'refresh':'link',21,'b')
      Column({space:3}) {
        Text(name).fontWeight(FontWeight.Medium).fontSize(15).fontColor(COLORS.fg).width('100%')
        Text(key==='ipv6' ? this.switchValue(key) ? this.t('dual_stack') : 'IPv4' : this.t(key==='auto_update'?'auto_foreground':'reconnect_hint'))
          .fontSize(12).fontColor(COLORS.muted).width('100%')
      }.direction(this.order()).layoutWeight(1)
      Stack({alignContent:Alignment.Center}) {
        Row().width(26).height(26).borderRadius(13).backgroundColor(Color.White).translate({x: (this.switchValue(key) ? 10 : -10)*(this.rtl()?-1:1)})
          .animation({duration:190,curve:Curve.EaseOut})
      }.width(52).height(32).backgroundColor(this.switchValue(key)?'#495EE2':'#ABB4C8').borderRadius(16)
        .animation({duration:190,curve:Curve.EaseOut})
        .priorityGesture(PanGesture({direction:PanDirection.Horizontal,distance:5})
          .onActionEnd((event:GestureEvent) => {
            const delta = event.offsetX * (this.rtl() ? -1 : 1)
            if (Math.abs(delta) > 6 && (delta > 0) !== this.switchValue(key)) {this.change(key)}
          }))
    }.direction(this.order()).width('100%').constraintSize({minHeight:58}).padding({top:13,bottom:13}).focusable(true)
      .accessibilityText(name+' '+(this.switchValue(key)?'✓':this.t('off'))).onClick(() => {this.change(key)})
  }
  @Builder
  settings() {
    Scroll(this.settingsScroll) {
      Column({space:10}) {
        this.smallTitle(()=>this.t('network'))
        Column() {
          this.setting('dns',this.t('dns_server'),()=>this.app.prefs.dns?this.t('custom'):this.t('profile_default'),() => {this.open('dns_server')})
          this.divider()
          this.toggle('IPv6','ipv6')
          this.divider()
          this.setting('bolt',this.t('test_address'),()=>site(this.app.prefs.testURL) || this.t('default_gstatic'),() => {this.open('test_address')})
          this.divider()
          this.toggle(this.t('close_old'),'close_old')
          this.divider()
          this.setting('apps',this.t('per_app'),()=>this.scopeSummary(),()=>{this.open('per_app')})
        }.direction(this.order()).panel().padding({left:17,right:17,top:4,bottom:4})
        this.smallTitle(()=>this.t('system_section'))
        Column() {
          this.toggle(this.t('auto_update'),'auto_update')
          this.divider()
          this.setting('language',this.t('language'),()=>this.app.words.languages[this.app.prefs.lang] ?? this.t('system_language'),() => {this.open('language')})
          this.divider()
          Row({space:12}) {
            this.ico('moon',21,'b')
            this.headline(()=>this.t('appearance'))
          }.direction(this.order()).width('100%').padding({top:14,bottom:12})
          this.segments(THEMES,()=>THEMES.indexOf(this.app.prefs.appearance),(i:number) => {this.change('appearance',THEMES[i])})
        }.direction(this.order()).panel().padding({left:17,right:17,top:4,bottom:16})
        this.smallTitle(()=>this.t('diagnostics'))
        Column() {
          this.setting('chart',this.t('connections'),()=>this.t('connection_count',String(this.app.stats.count??0)),() => {this.open('connections')})
          this.divider()
          this.setting('history',this.t('events'),()=>'',() => {this.open('events')})
          this.divider()
          this.setting('info',this.t('about'),()=>'Verge Flow 1.0.0-beta.8',() => {this.open('about')})
        }.direction(this.order()).panel().padding({left:17,right:17,top:3,bottom:3})
      }.direction(this.order()).width('100%').padding({left:16,right:16,bottom:24})
    }.direction(this.order()).width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
      .initialOffset({yOffset:this.settingsOffset})
  }
  @Builder
  editor(placeholder: string) {
    TextArea({text:this.text,placeholder:placeholder}).backgroundColor(COLORS.tone).borderRadius(15).fontFamily('monospace')
      // Reserve space for the import tabs without resizing the field on focus.
      .height(this.screen==='add_profile' ? 176 : 209)
      .fontSize(14).fontColor(COLORS.fg).placeholderColor(COLORS.muted).direction(Direction.Ltr)
      .caretColor(COLORS.accent).padding(15).onChange((s:string) => { this.text=s;this.issue='' })
  }
  @Builder
  actionText(text:string,action:()=>void) {
    Text(text).fontColor(COLORS.accent).fontSize(14).fontWeight(FontWeight.Medium)
      .constraintSize({minHeight:41}).padding({left:5,right:5,top:7,bottom:7}).focusable(true).onClick(action)
  }
  @Builder
  pasteActions() {
    Row({space:9}) {
      PasteButton({icon:PasteIconStyle.LINES,text:PasteDescription.PASTE,buttonType:ButtonType.Capsule})
        .height(40).fontSize(14).iconSize(16).fontColor(COLORS.accent).iconColor(COLORS.accent)
        .backgroundColor(COLORS.soft)
        .onClick((_event:ClickEvent,result:PasteButtonOnClickResult) => {
          if (result === PasteButtonOnClickResult.SUCCESS) { this.paste() }
          else { this.issue=this.t('invalid_address') }
        })
      this.actionText(this.t('clear'),() => {
        if (this.method===0) {this.address='';this.revealed=false;this.protect(false)} else {this.text=''}
        this.issue=''
      })
    }.direction(this.order()).width('100%')
  }
  @Builder
  urlInput() {
    this.smallTitle(()=>this.t('address'))
    Row({space:4}) {
      TextInput({text:this.address,placeholder:'https://…'}).type(this.revealed?InputType.Normal:InputType.Password)
        .showPasswordIcon(false).enableAutoFill(false).fontColor(COLORS.fg).placeholderColor(COLORS.muted)
        .direction(Direction.Ltr).fontSize(15).layoutWeight(1).height(52).backgroundColor(Color.Transparent)
        .caretColor(COLORS.accent).onChange((v:string) => {this.address=v;this.issue=''})
      this.tool('eye',this.t(this.revealed?'hide':'show'),() => {
        this.toggleSecret()
      },'b')
    }.direction(this.order()).width('100%').padding({right:4,left:3}).backgroundColor(COLORS.tone).borderRadius(15)
    if (this.address.trim().length>0) {
      Text(site(this.address.trim()) ? this.t('address_size',site(this.address.trim()),String(this.address.trim().length)) : this.t('invalid_address'))
        .fontSize(13).fontColor(site(this.address.trim()) ? COLORS.accent : COLORS.muted).lineHeight(20).width('100%')
    }
    this.pasteActions()
    if (this.address.trim().toLowerCase().startsWith('http://')) {
      Text(this.t('insecure')).fontColor(COLORS.danger).fontSize(13).width('100%')
    }
  }
  @Builder
  profileForm() {
    Column({space:11}) {
      if (!this.editing) {
        this.segments(METHODS,()=>this.method,(i:number) => {
          this.method=i;this.issue='';this.revealed=false;this.protect(i===2)
        })
      }
      if (this.method===0) {
        this.urlInput()
      } else if (this.method===1) {
        this.hint(this.t('file_hint'))
        Row({space:11}) {
          this.badge('file',true)
          this.headline(()=>this.fileName || this.t('choose_file'))
          this.ico(this.rtl()?'back':'next',18)
        }.direction(this.order()).padding(14).borderRadius(15).backgroundColor(COLORS.tone).width('100%').onClick(() => {this.chooseFile()})
      } else {
        this.smallTitle(()=>this.t('body'))
        this.editor(this.t('formats'))
        this.pasteActions()
        if (!this.text && !this.editing) {
          this.actionText(this.t('demo_profile'),() => {this.text=EXAMPLE;this.title=this.t('direct_only')})
        } else if (this.text.trim()===EXAMPLE.trim()) { this.hint(this.t('direct_info')) }
      }
      this.smallTitle(()=>this.t('optional_name'))
      this.field(this.t('optional_name'),()=>this.title,(s:string) => {this.title=s})
    }.direction(this.order()).panel()
  }
  private langs(): string[] {
    const q = this.query.toLowerCase().trim()
    return Object.keys(this.app.words.languages).filter((code:string) => this.app.words.matches(code,q))
  }
  @Builder
  languageItem(code:string) {
    Row({space:12}) {
      Text(code ? this.app.words.languages[code] : this.t('system_language')).fontColor(this.app.prefs.lang===code?COLORS.accent:COLORS.fg)
        .fontSize(16).layoutWeight(1).fontWeight(FontWeight.Medium)
      if (this.app.prefs.lang===code) { this.ico('check',20,'b') }
      else { Text(code).fontSize(12).fontColor(COLORS.muted) }
    }.direction(this.order()).width('100%').padding({top:14,bottom:14,left:4,right:4}).constraintSize({minHeight:52})
      .focusable(true).onClick(() => {this.change('language',code)})
  }
  @Builder
  languageList() {
    this.lookup(this.t('search_language'))
    Column() { this.languageItem('') }.direction(this.order()).panel().padding({left:15,right:15})
    Column() {
      if (!this.langs().length) { this.hint(this.t('no_language')) }
      ForEach(this.langs(),(code:string,i:number) => {
        if (i) { this.divider() }
        this.languageItem(code)
      },(code:string,i:number)=>code+'_'+i+'_'+this.app.prefs.lang)
    }.direction(this.order()).panel().padding({left:15,right:15,top:6,bottom:6})
  }
  private scopeSummary(): string {
    const mode=this.app.prefs.appScope
    return mode==='all_apps'?this.t('all_apps'):this.t(mode==='only_selected'?'include_count':'exclude_count',
      String(this.app.prefs.bundles.length))
  }
  @Builder
  appRouting() {
    Column({space:14}) {
      this.segments(SCOPES,()=>SCOPES.indexOf(this.appScope),(i:number)=>{this.appScope=SCOPES[i]})
      Text(this.t(this.appScope==='only_selected'?'include_note':
        this.appScope==='bypass_selected'?'exclude_note':'all_note'))
        .fontSize(15).fontColor(COLORS.fg).width('100%')
      this.hint(this.t('app_rules'))
      if (this.appScope!=='all_apps') {
        Text(this.t('bundle_hint',String(appLimit(this.appScope)))).fontSize(14).fontColor(COLORS.muted).width('100%')
        this.editor('com.example.app\ncom.example.reader')
        Text(this.t('apps_count',String(appList(this.text).length)))
          .fontSize(13).fontColor(COLORS.muted).width('100%')
        if (!validList(this.appScope,appList(this.text)) && this.text.trim()) {
          Text(this.t('no_selected_apps')).fontSize(14).fontColor(COLORS.danger).width('100%')
        }
      }
      if (!this.app.off) {
        Text(this.t('disconnect_first')).fontSize(14).fontColor(COLORS.danger).width('100%')
      }
    }.direction(this.order()).panel()
  }
  @Builder
  preferenceForm() {
    Column({space:12}) {
      if (this.screen==='edit_rules') {
        this.hint(this.t('priority_info'))
        this.editor('DOMAIN-SUFFIX,example.org,DIRECT')
      } else {
        this.hint(this.t(this.screen==='dns_server'?'dns_help':'test_help'))
        this.field(this.t('leave_empty'),()=>this.text,(v:string) => {this.text=v})
        this.actionText(this.t('reset'),() => {this.text=''})
      }
    }.direction(this.order()).panel()
  }
  private hasFormAction(): boolean {
    return this.screen==='add_profile' || this.screen==='edit_profile' || this.screen==='per_app' ||
      this.screen==='edit_rules' || this.screen==='dns_server' || this.screen==='test_address'
  }
  @Builder
  formAction() {
    Column({space:8}) {
      if (this.screen==='add_profile' || this.screen==='edit_profile') {
        if (this.issue) { Text(this.issue).fontColor(COLORS.danger).fontSize(14).width('100%').lineHeight(21) }
        this.primary(this.t(this.editing?'save':'import_profile'),() => {this.submit()})
      } else if (this.screen==='per_app') {
        this.primary(this.t('save_settings'),()=>{this.change('per_app')})
      } else if (this.screen==='edit_rules') {
        this.primary(this.t('save'),() => {
          if (this.editing) {
            const p = this.editing
            this.app.perform(async () => {await this.app.editRules(p,this.text);this.back()})
          }
        })
      } else {
        this.primary(this.t('save'),() => {this.change(this.screen,this.text)})
      }
    }.direction(this.order()).width('100%').padding({left:16,right:16,top:8,bottom:12})
  }
  private visibleRules(): string[] {
    const q=this.query.toLowerCase().trim()
    return this.app.rules.filter((s: string) => !q || s.toLowerCase().includes(q))
  }
  @Builder
  rulesList() {
    this.lookup(this.t('search_rules'))
    this.hint(this.t('rules_order',String(this.app.rules.length),this.t(this.app.prefs.mode)))
    Column() {
      ForEach(this.visibleRules().slice(0,this.shown),(rule:string,i:number) => {
        if (i) { this.divider() }
        Text(rule).fontSize(13).fontColor(COLORS.fg).fontFamily('monospace')
          .width('100%').direction(Direction.Ltr).padding({top:12,bottom:12}).wordBreak(WordBreak.BREAK_ALL)
      },(s:string,i:number)=>i+'/'+s)
      if (!this.visibleRules().length) { this.hint(this.t('no_match_proxy')) }
      this.more(()=>this.visibleRules().length)
    }.direction(this.order()).panel().padding({left:15,right:15,top:6,bottom:6})
  }
  @Builder
  eventList() {
    if (this.app.events.length===0) {
      this.empty('history',this.t('no_events'),this.t('log_hint'),'',() => {})
    } else {
      this.hint(this.t('log_hint'))
      Column() {
        ForEach(this.app.events,(e:Note,i:number) => {
          if (i) { this.divider() }
          Row({space:11}) {
            Text(this.t(e.key,e.status)).fontSize(14).lineHeight(20).fontColor(COLORS.fg).layoutWeight(1)
            Text(new Date(e.at).toTimeString().slice(0,8)).fontSize(12).fontColor(COLORS.muted).direction(Direction.Ltr)
          }.direction(this.order()).width('100%').padding({top:13,bottom:13})
        },(e:Note,i:number)=>i+'_'+e.key+'_'+e.at)
      }.direction(this.order()).panel().padding({left:15,right:15,top:4,bottom:4})
      this.actionText(this.t('clear_log'),() => {this.app.events=[]})
    }
  }
  @Builder
  connectionList() {
    if (!this.app.connected || !this.app.connections.length) {
      this.empty('chart',this.t(this.app.connected?'no_connections':'offline'),this.t('max_connections'),'',() => {})
    } else {
      this.lookup(this.t('search_hosts'))
      Row() {
        Text(this.t('connection_count',String(this.app.stats.count??0))).layoutWeight(1).fontColor(COLORS.muted).fontSize(13)
        this.actionText(this.t('close_all'),() => {this.confirming='all'})
      }.direction(this.order()).width('100%')
      if (this.confirming==='all') {
        Column({space:9}) {
          this.hint(this.t('close_note'))
          this.primary(this.t('close_all'),() => {
            this.confirming=''
            this.app.perform(async () => {await this.app.closeConnections('')})
          },true)
          this.actionText(this.t('cancel'),() => {this.confirming=''})
        }.direction(this.order()).panel()
      }
      ForEach(this.app.connections.filter((r:TrafficEntry) => !this.query || r.host.toLowerCase().includes(this.query.toLowerCase())),(r:TrafficEntry) => {
        Column({space:5}) {
          Row() {
            this.headline(()=>r.host)
            this.tool('close',this.t('close_connection'),() => {
              this.app.perform(async () => {await this.app.closeConnections(r.id)})
            },'r')
          }.direction(this.order()).width('100%')
          this.hint(r.network+'  ·  '+r.chain.split(' ‹ ').map((name:string) => this.app.words.label(name)).join(' ‹ '))
          this.hint(r.rule)
          this.hint('↓ '+formatSize(r.download)+'     ↑ '+formatSize(r.upload))
        }.direction(this.order()).panel()
      },(r:TrafficEntry)=>r.id+'_'+r.upload+'_'+r.download)
    }
  }
  @Builder
  about() {
    Column({space:13}) {
      Image($r('app.media.flow')).width(66).height(66).borderRadius(19)
      Text('Verge Flow').fontSize(23).fontColor(COLORS.fg).fontWeight(FontWeight.Bold)
      Text('1.0.0-beta.8  ·  107  ·  HarmonyOS').fontColor(COLORS.muted).fontSize(13)
      this.divider()
      this.hint(this.t('intro'))
      this.hint(this.t('core')+'  ·  Mihomo v1.19.35')
      this.hint(this.t('parser')+'  ·  Clash Verge Rev')
      this.hint('GPL-3.0-only  ·  '+this.t('source_code'))
    }.direction(this.order()).panel()
    this.smallTitle(()=>this.t('privacy'))
    Column({space:12}) {
      this.hint(this.t('privacy_android'))
      this.hint(this.t('privacy_network'))
      this.hint(this.t('remove_data'))
    }.direction(this.order()).panel()
  }
  @Builder
  details() {
    Scroll(this.subScroll) {
      Column({space:12}) {
        if (this.screen==='add_profile'||this.screen==='edit_profile') { this.profileForm() }
        else if (this.screen==='per_app') { this.appRouting() }
        else if (this.screen==='language') { this.languageList() }
        else if (this.screen==='see_rules') { this.rulesList() }
        else if (this.screen==='events') { this.eventList() }
        else if (this.screen==='connections') { this.connectionList() }
        else if (this.screen==='about') { this.about() }
        else { this.preferenceForm() }
      }.direction(this.order()).width('100%').padding({left:16,right:16,top:4,bottom:this.hasFormAction()?8:42})
    }.direction(this.order()).width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    // Only the fields scroll. Keep the action reachable as the IME resizes the page.
    if (this.hasFormAction()) { this.formAction() }
  }
  build() {
    Stack({alignContent:Alignment.Bottom}) {
      Column() {
        this.header()
        if (!this.app.ready) {
          Column({space:14}) {
            if (this.app.busy) {
              LoadingProgress().width(32).height(32).color(COLORS.accent)
              Text(this.t('loading')).fontColor(COLORS.muted).fontSize(15)
            } else {
              this.empty('shield',this.t('failed'),this.app.notice || this.t('locked'),this.t('ok'),() => {this.initialize()})
            }
          }.direction(this.order()).width('100%').layoutWeight(1).padding(20).justifyContent(FlexAlign.Center)
        } else if (this.screen) {
          this.details()
        } else {
          Swiper(this.swiper) {
            this.home()
            this.nodes()
            this.profiles()
            this.settings()
          }.direction(this.order()).index(this.page).width('100%').layoutWeight(1).loop(false).indicator(false).duration(245)
            .onChange((i:number) => {
              if (this.page!==i) { this.page=i;this.query='';this.shown=60;this.confirming='' }
            })
          this.bottom()
        }
      }.direction(this.order()).height('100%').width('100%').constraintSize({maxWidth:760})
        .visibility(this.qrOpen ? Visibility.Hidden : Visibility.Visible)
      if (this.qrOpen) {
        QRPanel({app:this.app,profile:this.sharing,foreground:this.foreground,link:$qrLink,selected:$qrSelected,close:()=>{this.closeQR()}})
      }
      if (this.app.notice && this.app.ready && !this.qrOpen) {
        Text(this.app.notice).fontSize(14).lineHeight(21).fontColor(Color.White).maxLines(5)
          .textOverflow({overflow:TextOverflow.Ellipsis}).padding({left:16,right:16,top:12,bottom:12})
          .backgroundColor('#EC1F2D4B').borderRadius(15)
          .margin({bottom:this.hasFormAction() || (!this.screen && !this.hideTabsForSearch()) ? 82 : 18})
          .constraintSize({maxWidth:'91%'}).onClick(() => {this.app.notice=''})
      }
    }.width('100%').height('100%').backgroundColor(COLORS.canvas).direction(this.rtl()?Direction.Rtl:Direction.Ltr)
  }
}
