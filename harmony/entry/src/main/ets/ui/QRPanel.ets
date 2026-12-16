// SPDX-License-Identifier: GPL-3.0-only
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { image } from '@kit.ImageKit'
import { BusinessError, deviceInfo, pasteboard } from '@kit.BasicServicesKit'
import { scanCore, scanBarcode, customScan } from '@kit.ScanKit'
import { Profile, site, Request } from '../core/Models'
import { Store } from '../core/Store'
import { encode } from '../core/Strings'
import { createCode, exportCode, photoCode, readResult, shortAddress } from '../core/SubscriptionQR'
import { COLORS, ICONS } from './Design'

// ScanKit uses a process-wide camera. Serialize release and subsequent starts,
// including rapid back / reopen and the transitions to and from the picker.
let cameraTasks: Promise<void> = Promise.resolve()

@Component
export struct QRPanel {
  @ObjectLink app: Store
  @Link @Watch('changed') link: string
  @Link @Watch('selectionChanged') selected: string
  @State private choices: string[] = []
  @State private filter: string = ''
  @State private nodeLabel: string = ''
  @State private nodeURI: string = ''
  @State private endpoint: string = ''
  private incomingName: string = ''
  private shareEpoch: number = 0
  @Prop @Watch('onForeground') foreground: boolean
  profile?: Profile
  close: () => void = () => {}
  @State private bitmap: image.PixelMap | undefined = undefined
  @State private status: string = ''
  @State private writing: boolean = false
  @State private permitted: boolean = false
  @State private unavailable: boolean = false
  @State private invalid: boolean = false
  @State private reading: boolean = false
  @State private torch: boolean = false
  @State private name: string = ''
  @State private revealed: boolean = false
  @State private issue: string = ''
  private controller: XComponentController = new XComponentController()
  private loaded: boolean = false
  private alive: boolean = false
  private started: boolean = false
  private generation: number = 0
  private previewWidth: number = 0
  private previewHeight: number = 0

  private t(key: string): string { return this.app.t(key) }
  private order(): Direction { return this.app.words.rtl ? Direction.Rtl : Direction.Ltr }
  private ctx(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext }
  aboutToAppear(): void {
    this.alive=true
    if (this.profile) {
      if (this.profile.url) { this.generate(this.profile.url) }
      else { this.listNodes(this.profile) }
    } else { this.permit() }
  }
  aboutToDisappear(): void {
    this.alive=false
    this.shareEpoch++
    this.nodeURI=''
    this.end()
    if (!this.writing) { this.disposeImage() }
  }
  private disposeImage(): void {
    const pic=this.bitmap
    this.bitmap=undefined
    if (pic) { pic.release().catch(() => {}) }
  }
  private async listNodes(p: Profile): Promise<void> {
    try {
      const choices = (await this.app.nodeInfo(p)).shareNodes ?? []
      if (!this.alive) { return }
      this.choices = choices
      if (choices.length === 1) { await this.openNode(choices[0]) }
      else if (choices.length === 0) { this.status='bad_node' }
    } catch (_) { if (this.alive) { this.status='bad_node' } }
  }
  private filtered(): string[] {
    const query=this.filter.trim().toLowerCase()
    return (!query || 'vless'.includes(query)) ? this.choices :
      this.choices.filter((name:string)=>name.toLowerCase().includes(query))
  }
  private selectionChanged(): void {
    if (this.selected) { this.openNode(this.selected); return }
    this.shareEpoch++
    this.status=''
    this.nodeLabel=''
    this.nodeURI=''
    this.disposeImage()
  }
  private async openNode(name: string): Promise<void> {
    const profile = this.profile
    if (!profile || profile.url || !name) { return }
    const epoch=++this.shareEpoch
    this.status=''
    this.nodeLabel=name
    this.nodeURI=''
    this.disposeImage()
    try {
      const raw=(await this.app.nodeInfo(profile,name)).url ?? ''
      if (!this.alive || epoch!==this.shareEpoch) { return }
      if (!raw.startsWith('vless://')) { this.status='bad_node';return }
      this.nodeURI=raw
      await this.generate(raw,true,epoch)
    } catch (_) { if (this.alive && epoch===this.shareEpoch) { this.status='bad_node' } }
  }
  private async copyLink(): Promise<void> {
    if (!this.nodeURI || !this.nodeURI.startsWith('vless://')) { return }
    const epoch=this.shareEpoch
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,this.nodeURI)
      const props=data.getProperty()
      props.shareOption=pasteboard.ShareOption.LOCALDEVICE
      data.setProperty(props)
      await pasteboard.getSystemPasteboard().setData(data)
      if (this.alive && epoch===this.shareEpoch) { this.status='node_copied' }
    } catch (_) { if (this.alive && epoch===this.shareEpoch) { this.status='failed' } }
  }
  private goBack(): void {
    if (this.writing) { return }
    if (this.selected) { this.selected='';return }
    this.close()
  }
  private protocolLabel(): string {
    const security = /[?&]security=([^&#]+)/.exec(this.nodeURI)
    const type = /[?&]type=([^&#]+)/.exec(this.nodeURI)
    return 'VLESS'+(security && security[1]!=='none'?'  ·  '+security[1].toUpperCase():'')+
      (type?'  ·  '+type[1].toUpperCase():'')
  }
  private async generate(url: string, node: boolean = false, epoch: number = 0): Promise<void> {
    if (encode(url).length>2900) { this.status='qr_long';return }
    try {
      const map=await createCode(url,node)
      if (!this.alive || epoch!==this.shareEpoch) { await map.release();return }
      this.bitmap=map
    } catch (_) { if (this.alive && epoch===this.shareEpoch) { this.status='qr_invalid' } }
  }
  private async exportImage(save: boolean): Promise<void> {
    if (this.writing || !this.bitmap) { return }
    this.writing=true
    this.status=''
    try {
      const done=await exportCode(this.ctx(),this.bitmap,save)
      if (done && save) { this.status='qr_saved' }
    } catch (_) { this.status='failed' }
    finally {
      this.writing=false
      if (!this.alive) { this.disposeImage() }
    }
  }
  private async permit(): Promise<void> {
    this.unavailable=false
    try {
      if (deviceInfo.sdkApiVersion>=26 && !scanCore.isCustomScanSupported()) {
        this.unavailable=true
        return
      }
      const permission=await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(this.ctx(),['ohos.permission.CAMERA'])
      if (!this.alive) { return }
      this.permitted=permission.authResults[0]===0
      this.unavailable=!this.permitted
      this.begin()
    } catch (_) { this.unavailable=true }
  }
  private onForeground(): void {
    if (!this.foreground) { this.end(); this.revealed=false }
    else { this.begin() }
  }
  private changed(): void {
    this.revealed=false
    this.issue=''
    this.name=this.link && this.endpoint && !this.incomingName.includes('://')?this.incomingName.slice(0,60):''
    if (this.link) { this.end() } else { this.endpoint=''; this.incomingName=''; this.begin() }
  }
  private end(): void {
    this.generation++
    this.torch=false
    if (!this.started) { return }
    this.started=false
    cameraTasks=cameraTasks.then(async () => {
      try { customScan.closeFlashLight() } catch (_) {}
      try { await customScan.stop() } catch (_) {}
      try { await customScan.release() } catch (_) {}
    })
  }
  private canScan(): boolean {
    return this.alive && this.foreground && !this.profile && !this.reading && !this.link && !this.invalid &&
      this.permitted && !this.unavailable
  }
  private begin(): void {
    if (!this.canScan() || !this.loaded || !this.previewWidth || !this.previewHeight || this.started) { return }
    const ticket=++this.generation
    cameraTasks=cameraTasks.then(() => {
      if (ticket!==this.generation || !this.canScan() || !this.loaded) { return }
      try {
        const surface=this.controller.getXComponentSurfaceId()
        if (!surface) { this.unavailable=true; return }
        customScan.init({scanTypes:[scanCore.ScanType.QR_CODE], enableMultiMode:false})
        this.started=true
        const config: customScan.ViewControl={surfaceId:surface,width:this.previewWidth,height:this.previewHeight}
        customScan.start(config,(error:BusinessError,codes:scanBarcode.ScanResult[]) => {
          if (ticket!==this.generation || !this.canScan()) { return }
          if (error) { this.unavailable=true; this.end();return }
          if (codes.length) { this.receive(readResult(codes)) }
        })
      } catch (_) { this.unavailable=true;this.end() }
    })
  }
  private flip(): void {
    if (!this.started || !this.canScan()) { return }
    try {
      if (this.torch) { customScan.closeFlashLight() } else { customScan.openFlashLight() }
      this.torch=customScan.getFlashLightStatus()
    } catch (_) { this.torch=false }
  }
  private async receive(address: string): Promise<void> {
    if (this.link || !this.alive) { return }
    this.end()
    this.invalid=!address
    if (address.startsWith('vless://')) {
      this.reading=true
      try {
        const node=await this.app.engine.call(new Request('nodeQR'),encode(address))
        if (!this.alive) { return }
        if (!node.url || !node.endpoint) { this.invalid=true;return }
        this.endpoint=node.endpoint
        this.incomingName=node.name ?? ''
        this.link=node.url
      } catch (_) { this.invalid=true }
      finally { this.reading=false }
    } else if (address) {
      this.endpoint=''
      this.incomingName=''
      this.link=address
    }
  }
  private async album(): Promise<void> {
    if (this.reading || this.link) { return }
    this.reading=true
    this.end()
    try {
      const raw=await photoCode()
      if (this.alive && raw!==undefined) { await this.receive(raw) }
    } catch (_) { this.invalid=true }
    finally { this.reading=false;this.begin() }
  }
  private retry(): void {
    this.invalid=false
    this.issue=''
    this.link=''
    if (!this.permitted || this.unavailable) { this.permit() } else { this.begin() }
  }
  private async confirm(): Promise<void> {
    if (!this.link || this.app.busy) { return }
    const name=this.name.trim()
    const address=this.link
    this.issue=''
    this.revealed=false
    const node=!!this.endpoint
    const saved=await this.app.perform(async () => {
      if (node) { await this.app.store(name,'',encode(address)) }
      else { await this.app.store(name,address) }
    })
    if (!this.alive) { return }
    if (saved) { this.close() } else { this.issue=this.app.notice || this.t('failed') }
  }

  @Builder
  icon(key:string,size:number) {
    Image(ICONS[key]).width(size).height(size).draggable(false).objectFit(ImageFit.Contain)
  }
  @Builder
  top(title:string) {
    Row() {
      Row() {
        this.icon(this.app.words.rtl?'w_next':'w_back',23)
      }.width(44).height(48).justifyContent(FlexAlign.Center).focusable(true)
        .accessibilityText(this.t('back')).onClick(()=>{this.goBack()})
      Text(title).layoutWeight(1).textAlign(TextAlign.Center).fontSize(20).fontColor(Color.White).fontWeight(FontWeight.Bold)
      Blank().width(44)
    }.direction(this.order()).width('100%').constraintSize({minHeight:62}).padding({left:7,right:7})
  }
  @Builder
  option(save:boolean) {
    Row({space:7}) {
      this.icon(save?'b_download':'w_share',19)
      Text(this.t(save?'qr_save':'qr_send')).fontSize(15).minFontSize(12).maxFontSize(15).maxLines(3)
        .fontColor(save?COLORS.accent:Color.White).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
        .flexShrink(1)
    }.direction(this.order()).constraintSize({minHeight:53}).padding(10).layoutWeight(save?1:1.16)
      .borderRadius(16).backgroundColor(save?COLORS.paper:'#4356DB').justifyContent(FlexAlign.Center)
      .enabled(!this.writing && !!this.bitmap).focusable(true).opacity(!this.writing && this.bitmap?1:0.58)
      .onClick(() => { this.exportImage(save) })
  }
  @Builder
  chooseNode(p:Profile) {
    Column({space:12}) {
      Row() {
        Row() { this.icon(this.app.words.rtl?'m_next':'m_back',22) }
          .width(44).height(48).justifyContent(FlexAlign.Center).focusable(true)
          .accessibilityText(this.t('back')).onClick(()=>{this.close()})
        Text(this.t('node_choose')).layoutWeight(1).fontSize(20).fontColor(COLORS.fg).fontWeight(FontWeight.Bold)
      }.direction(this.order()).width('100%').constraintSize({minHeight:56})
      Text(this.app.words.profile(p.name,p.demo)+'  ·  '+this.app.t('nodes_count',String(this.choices.length)))
        .width('100%').fontSize(14).fontColor(COLORS.muted)
      if (this.choices.length>6) {
        TextInput({text:this.filter,placeholder:this.t('search_proxy')}).fontColor(COLORS.fg).height(48)
          .backgroundColor(COLORS.paper).borderRadius(16).onChange((text:string)=>{this.filter=text})
      }
      if (this.filtered().length===0) {
        Text(this.t('retry_search')).fontColor(COLORS.muted).fontSize(14)
      }
      List({space:10}) {
        ForEach(this.filtered(),(name:string)=>{
          ListItem() {
            Row({space:12}) {
              Row() { this.icon('b_link',19) }.width(40).height(40).borderRadius(13)
                .backgroundColor(COLORS.soft).justifyContent(FlexAlign.Center)
              Column({space:4}) {
                Text(name).fontSize(16).fontWeight(FontWeight.Medium).fontColor(COLORS.fg).width('100%').maxLines(3)
                Text('VLESS').fontSize(12).fontColor(COLORS.muted).width('100%')
              }.layoutWeight(1)
              this.icon(this.app.words.rtl?'m_back':'m_next',17)
            }.direction(this.order()).width('100%').padding(15).backgroundColor(COLORS.paper)
              .borderRadius(20).focusable(true).onClick(()=>{this.selected=name})
          }
        },(name:string)=>name)
      }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
    }.padding({left:18,right:18,top:6,bottom:14}).width('100%').height('100%').backgroundColor(COLORS.tone)
  }
  @Builder
  share(p:Profile) {
    Stack({alignContent:Alignment.Top}) {
      Stack() {
        ForEach([0,1,2,3,4,5,6,7,8,9,10],(ring:number)=>{
          Circle().width(100+ring*39).height(100+ring*39).fill(Color.Transparent).stroke('#1BFFFFFF').strokeWidth(1)
            .translate({x:120,y:-48})
        })
      }.width('100%').height('44%').borderRadius({bottomLeft:35,bottomRight:35}).clip(true)
        .linearGradient({angle:135,colors:[['#3847C5',0],['#4B60E7',0.55],['#5381F5',1]]})
      Column() {
        this.top(this.t(p.url?'qr_share':'node_share'))
        Scroll() {
          Column({space:15}) {
            Column({space:10}) {
              Text(p.url?this.app.words.profile(p.name,p.demo):this.nodeLabel).fontSize(22).fontWeight(FontWeight.Bold).fontColor(COLORS.fg)
                .maxLines(2).textAlign(TextAlign.Center)
              Row({space:5}) {
                this.icon(p.url?'m_globe':'b_link',15)
                Text(p.url?site(p.url):this.protocolLabel()).fontColor(COLORS.muted).fontSize(14).direction(Direction.Ltr).flexShrink(1)
              }.justifyContent(FlexAlign.Center).width('100%')
              if (this.bitmap) {
                Stack() {
                  Image(this.bitmap).width('100%').aspectRatio(1).objectFit(ImageFit.Contain).interpolation(ImageInterpolation.None)
                    .draggable(false).accessibilityText(this.t(p.url?'qr_share':'node_share'))
                  if (p.url && encode(p.url).length<=130) {
                    Image($r('app.media.flow')).width('13%').aspectRatio(1).borderRadius(11).draggable(false)
                      .border({width:3,color:Color.White,radius:11})
                  }
                }.width('100%').constraintSize({maxWidth:326}).aspectRatio(1).backgroundColor(Color.White).borderRadius(13)
                Text(this.t(p.url?'qr_caption':'node_caption')).fontColor(COLORS.fg).fontSize(14).textAlign(TextAlign.Center)
              } else if (this.status) { this.icon('b_qr',72) }
              else { LoadingProgress().width(48).height(48).color(COLORS.accent) }
              if (this.nodeURI) {
                Row({space:6}) {
                  this.icon('b_link',18)
                  Text(this.t('node_copy')).fontColor(COLORS.accent).fontSize(14).fontWeight(FontWeight.Medium)
                }.direction(this.order()).constraintSize({minHeight:42}).justifyContent(FlexAlign.Center)
                  .accessibilityText(this.t('node_copy')).focusable(true).onClick(()=>{this.copyLink()})
              }
            }.width('100%').padding({left:18,right:18,top:24,bottom:22}).borderRadius(26).backgroundColor(COLORS.paper)
            Row({space:6}) {
              this.icon('m_shield',16)
              Text(this.t(p.url?'qr_private':'node_private')).fontSize(13).fontColor(COLORS.muted).flexShrink(1).lineHeight(19)
            }.direction(this.order()).alignItems(VerticalAlign.Top).padding({left:10,right:10})
            if (this.status) {
              Text(this.t(this.status)).fontSize(14).fontColor((this.status==='qr_saved'||this.status==='node_copied')?COLORS.positive:COLORS.danger)
            }
          }.width('100%').padding({top:13,bottom:12,left:21,right:21})
        }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
        Row({space:12}) { this.option(true);this.option(false) }
          .direction(this.order()).width('100%').padding({left:21,right:21,top:9,bottom:24})
      }.width('100%').constraintSize({maxWidth:500}).height('100%')
    }.width('100%').height('100%').backgroundColor(COLORS.canvas)
  }

  @Builder
  control(album:boolean) {
    Column({space:7}) {
      Row() { this.icon(album?'w_photo':'w_light',26) }
        .width(57).height(57).borderRadius(30).justifyContent(FlexAlign.Center)
        .backgroundColor(!album&&this.torch?'#4356DB':'#2DFFFFFF')
        .border({width:0.6,color:'#40FFFFFF',radius:30})
      Text(this.t(album?'qr_album':'qr_light')).fontSize(14).fontColor(Color.White).textAlign(TextAlign.Center)
    }.layoutWeight(1).opacity(album||this.canScan()?1:0.45).enabled(album?!this.reading:this.canScan())
      .focusable(true).onClick(() => { if (album) { this.album() } else { this.flip() } })
  }
  @Builder
  finder() {
    Column({space:20}) {
      if (this.reading) { LoadingProgress().color(Color.White).width(40).height(40) }
      else if (!this.link && (this.invalid || this.unavailable)) {
        this.icon('w_scan',56)
        Text(this.t(this.invalid?'qr_invalid':'qr_camera')).fontSize(16).lineHeight(24).fontColor(Color.White)
          .textAlign(TextAlign.Center).padding({left:22,right:22})
        Text(this.t('qr_rescan')).fontSize(15).fontColor(Color.White).padding({left:20,right:20,top:13,bottom:13})
          .backgroundColor('#4356DB').borderRadius(24).focusable(true).onClick(() => { this.retry() })
      } else {
        Stack() {
          ForEach([0,1,2,3],(i:number)=>{
            Column().width(23).height(23).border({width:{left:3,top:3},color:Color.White,radius:{topLeft:6}})
              .rotate({angle:i*90})
              .position({x:i===0||i===3 ? 0:'calc(100% - 23vp)', y:i<=1 ? 0:'calc(100% - 23vp)'})
          })
          if (!this.link) {
            Column().width('100%').height(2).backgroundColor('#7098FF').shadow({radius:9,color:'#738CFF'})
          }
        }.width('78%').constraintSize({maxWidth:340}).aspectRatio(1)
        Text(this.t('qr_frame')).fontSize(16).fontColor(Color.White).textAlign(TextAlign.Center)
          .padding({left:18,right:18}).visibility(this.link?Visibility.Hidden:Visibility.Visible)
      }
    }.width('100%').justifyContent(FlexAlign.Center)
  }
  @Builder
  confirmSheet() {
    Stack({alignContent:Alignment.Bottom}) {
      Column().width('100%').height('100%').backgroundColor('#80000000')
        .onClick(() => { if (!this.app.busy) { this.retry() } })
      Scroll() {
        Column({space:13}) {
          Row() { Column().width(40).height(4).borderRadius(2).backgroundColor(COLORS.line) }
            .width('100%').justifyContent(FlexAlign.Center)
          Row() {
            Text(this.t(this.endpoint?'node_add':'qr_confirm_title')).fontWeight(FontWeight.Bold).fontSize(21).fontColor(COLORS.fg).layoutWeight(1)
            Row() { this.icon('m_close',18) }.width(34).height(34).justifyContent(FlexAlign.Center).backgroundColor(COLORS.tone)
              .borderRadius(17).accessibilityText(this.t('close')).focusable(true).onClick(()=>{this.retry()})
          }.direction(this.order()).width('100%')
          Row({space:6}) {
            this.icon('b_check',17)
            Text(this.endpoint?'VLESS  ·  '+this.t('local'):this.t('qr_found')).fontSize(14).fontColor(COLORS.positive).layoutWeight(1)
          }.direction(this.order()).width('100%')
          Text(this.t(this.endpoint?'node_link':'address')).fontColor(COLORS.fg).fontSize(14).width('100%')
          Row({space:7}) {
            this.icon('m_lock',16)
            Text(this.revealed?this.link:this.endpoint?'vless://••••••@'+this.endpoint:shortAddress(this.link)).fontColor(COLORS.fg).fontSize(14)
              .wordBreak(WordBreak.BREAK_ALL).layoutWeight(1).direction(Direction.Ltr).padding({top:12,bottom:12})
            Row() { this.icon('b_eye',20) }.width(38).height(46).justifyContent(FlexAlign.Center).focusable(true)
              .accessibilityText(this.t(this.revealed?'hide':'show')).onClick(()=>{this.revealed=!this.revealed})
          }.direction(this.order()).backgroundColor(COLORS.tone).width('100%').borderRadius(14)
            .padding({left:12,right:7})
          TextInput({text:this.name,placeholder:this.t('optional_name')}).backgroundColor(COLORS.tone)
            .height(51).fontColor(COLORS.fg).placeholderColor(COLORS.muted).borderRadius(14).maxLength(60)
            .onChange((value:string)=>{this.name=value.includes('://')?'':value})
          Text(this.t(this.endpoint?'node_review':'qr_review')).fontSize(13).lineHeight(19).fontColor(COLORS.muted).width('100%')
          if (this.issue) { Text(this.issue).fontColor(COLORS.danger).fontSize(14).width('100%') }
          Text(this.t(this.app.busy?(this.endpoint?'checking':'downloading'):'qr_confirm')).fontSize(16).fontWeight(FontWeight.Bold)
            .width('100%').fontColor(Color.White).textAlign(TextAlign.Center).backgroundColor('#4356DB')
            .padding(14).borderRadius(16).focusable(true).onClick(()=>{this.confirm()})
          Row({space:7}) {
            this.icon('b_scan',18)
            Text(this.t('qr_rescan')).fontSize(15).fontColor(COLORS.accent)
          }.direction(this.order()).width('100%').constraintSize({minHeight:42}).justifyContent(FlexAlign.Center)
            .focusable(true).onClick(()=>{this.retry()})
        }.direction(this.order()).width('100%').padding({left:22,right:22,top:12,bottom:15}).enabled(!this.app.busy)
      }.width('100%').constraintSize({maxHeight:'96%',maxWidth:540}).borderRadius({topLeft:26,topRight:26})
        .backgroundColor(COLORS.paper).scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }
  @Builder
  scanner() {
    Stack() {
      if (this.canScan()) {
        XComponent({id:'qr-preview',type:XComponentType.SURFACE,controller:this.controller})
          .width('100%').height('100%')
          .onLoad(() => { this.loaded=true; this.begin() })
          .onAreaChange((_before:Area,area:Area) => {
            this.previewWidth=Math.round(Number(area.width))
            this.previewHeight=Math.round(Number(area.height))
            this.begin()
          })
          .onDestroy(() => { this.loaded=false;this.end() })
      }
      Column() {
        this.top(this.t('qr_scan'))
        Scroll() { this.finder() }.layoutWeight(1).width('100%').scrollBar(BarState.Off)
        Row({space:14}) { this.control(false);this.control(true) }
          .direction(this.order()).width('100%').constraintSize({maxWidth:395}).padding({bottom:24,top:14})
      }.width('100%').height('100%')
        .linearGradient({angle:180,colors:[['#8A000000',0],['#00000000',0.32],['#00000000',0.6],['#A0000000',1]]})
        .enabled(!this.link)
      if (this.link) { this.confirmSheet() }
    }.width('100%').height('100%').backgroundColor('#10172B')
  }
  build() {
    Stack() {
      if (this.profile) {
        if (this.choices.length>1 && !this.selected) { this.chooseNode(this.profile) }
        else { this.share(this.profile) }
      } else { this.scanner() }
    }.width('100%').height('100%').direction(this.order())
  }
}
