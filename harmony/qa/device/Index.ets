// SPDX-License-Identifier: GPL-3.0-only
// Test-only entry point, separate bundle. This never creates a system VPN.
import { common } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'
import pair from 'libflowprobe.so'
import { Engine } from '../core/Engine'
import { Request, Policy, Prefs, Profile, FlowError } from '../core/Models'
import { configuration, validList, appLimit, appList } from '../core/Routing'
import { refreshDue, BUNDLE } from '../core/Models'
import { Words, encode, decode } from '../core/Strings'

const sample: string = 'proxies: []\nhosts:\n  flow.test: 192.0.2.25\ndns:\n  enable: true\n  use-hosts: true\n  nameserver: [127.0.0.1:9]\n  default-nameserver: [127.0.0.1]\nproxy-groups:\n  - { name: LocalLab, type: select, proxies: [DIRECT, REJECT] }\nrules:\n  - MATCH,LocalLab\n'

@Entry
@Component
struct Index {
  @State output: string = 'Verge Flow   /   ARM64 lab'
  private engine: Engine = new Engine()
  private phase: string = 'init'
  private useLocalServer: boolean = false
  private ok(s: string): void {
    this.output += '\n✓  ' + s
  }
  private check(pass: boolean): void {
    if (!pass) { throw new Error(this.phase) }
  }
  private async packet(): Promise<void> {
    this.check(pair.sendDns() === 1)
    for (let n=0;n<140;n++) {
      await new Promise<void>((resolve) => {setTimeout(() => {resolve()},50)})
      const result=pair.readDns()
      if (result !== 0) { this.check(result === 1); return }
    }
    throw new Error('timed out')
  }
  private async http(expected: number): Promise<void> {
    this.check(pair.startHttp()===1)
    for (let i=0;i<200;i++) {
      await new Promise<void>((resolve) => {setTimeout(() => {resolve()},50)})
      const result=pair.readHttp()
      if (result!==0) {
        this.phase+=' / result '+result
        this.check(result===expected)
        return
      }
    }
    throw new Error('HTTP timed out')
  }
  private async localService(): Promise<void> {
    this.phase='local subscription'
    const q=new Request('download')
    q.url='http://127.0.0.1:45831/denied'
    let denied=false
    try { await this.engine.call(q) }
    catch(e) { denied = e instanceof FlowError && e.status===403 && e.cache && e.message==='token_rejected' }
    this.check(denied)
    q.url='http://127.0.0.1:45831/lab'
    const response=await this.engine.call(q)
    const bytes=this.engine.raw(response)
    const inspect=new Request('inspect')
    inspect.url=q.url
    inspect.usage=response.usage ?? ''
    inspect.disposition=response.disposition ?? ''
    const info=await this.engine.call(inspect,bytes)
    this.check(info.nodes===2 && info.total===10737418240 && info.ruleCount===5)
    this.ok('HTTP 403 / valid feed / offline rules')
    this.phase='activate HTTP fixture'
    await this.engine.call(new Request('activate'),bytes)
    const fd=pair.openPair()
    try {
      await this.engine.call(new Request('attach'),new Uint8Array(0),fd)
      const policy=(info.groups ?? [])[0]
      this.phase='local benchmark'
      const measure=new Request('test',true)
      measure.group=policy.name
      measure.testURL='http://192.0.2.1:8080/delay'
      const delays=(await this.engine.call(measure)).delays ?? {}
      this.check(policy.items.length===2 && policy.items.every((n)=>delays[n.name]>0))
      this.ok('Both local latency checks')
      for(let i=0;i<2;i++) {
        this.phase='TCP #'+(i+1)
        const change=new Request('select',true)
        change.group=policy.name
        change.node=policy.items[i].name
        await this.engine.call(change)
        await this.http(i+1)
        this.ok('TCP '+(i+1)+'  →  '+(i===0?'vf-blue':'vf-mint'))
      }
      this.phase='traffic totals'
      const state=await this.engine.call(new Request('status',true))
      this.check((state.download??0)>0 && (state.upload??0)>0)
      this.ok('Nonzero upload + download')
    } finally {
      await this.engine.call(new Request('stop'))
      pair.closePair()
    }
  }
  private async round(n: number): Promise<void> {
    this.phase = 'activate'
    await this.engine.call(new Request('activate'),encode(sample))
    this.phase = 'socketpair'
    const fd = pair.openPair()
    this.check(fd>=0)
    try {
      this.phase = 'attach'
      const attached = await this.engine.call(new Request('attach'),new Uint8Array(0),fd)
      this.check(attached.running === true)
      this.phase = 'status'
      this.check((await this.engine.call(new Request('status',true))).running === true)
      this.phase = 'select'
      const q = new Request('select',true)
      q.group='LocalLab'
      q.node='REJECT'
      const lists = (await this.engine.call(q)).groups ?? []
      this.check(lists.some((g:Policy)=> g.name==='LocalLab' && g.now==='REJECT'))
      this.phase = 'raw DNS'
      await this.packet()
      this.phase = 'read rules'
      const rules=(await this.engine.call(new Request('rules',true))).rules ?? []
      this.check(rules.includes('MATCH,LocalLab'))
      this.phase = 'disconnect'
      await this.engine.call(new Request('stop'))
      this.check((await this.engine.call(new Request('status'))).running === false)
      this.ok('Cycle '+n+'   ·   IPC / select / DNS / stop')
    } finally {
      try { await this.engine.call(new Request('stop')) } catch (_) {}
      pair.closePair()
    }
  }
  private async test(): Promise<void> {
    const ctx=this.getUIContext().getHostContext() as common.UIAbilityContext
    const words=new Words()
    try {
      this.phase='assets'
      await this.engine.bootstrap(ctx)
      this.ok('ArkTS → N-API / rules')
      this.phase='languages'
      words.init(ctx.resourceManager)
      const languages=Object.keys(words.languages)
      this.check(languages.length === 45)
      languages.forEach((lang:string)=>{
        words.set(lang)
        this.check(words.lang === lang && words.t('home') !== 'home')
      })
      words.set('ar')
      this.check(words.rtl && !/[\u3400-\u9fff]/.test(words.label('A-新加坡-01')))
      this.ok('45 languages / RTL')
      this.phase='routing'
      const p=new Prefs()
      const dual=configuration(p)
      this.check(dual.blockedApplications?.join()===BUNDLE && dual.trustedApplications===undefined &&
        dual.addresses.length===2 && dual.routes?.length===2)
      p.ipv6=false
      p.bundles=appList('  com.example.a\ncom.example.a\ncom.example.b  ')
      p.appScope='only_selected'
      const allowed=configuration(p)
      this.check(allowed.blockedApplications===undefined && allowed.trustedApplications?.length===2 &&
        allowed.addresses.length===1 && allowed.routes?.length===1)
      p.appScope='bypass_selected'
      const excluded=configuration(p)
      this.check(excluded.trustedApplications===undefined && excluded.blockedApplications?.length===3)
      this.check(!validList(p.appScope,[BUNDLE]) && !validList(p.appScope,['com.example/name']) &&
        !validList('only_selected',[]) && appLimit('bypass_selected',12)===63 && appLimit('only_selected',23)===256)
      const feed=new Profile()
      feed.updated=Date.now()
      feed.interval=480
      feed.url='https://example.invalid/qa'
      this.check(!refreshDue(feed,feed.updated+3600000) && refreshDue(feed,feed.updated+28800000))
      this.ok('IPv4 / IPv6 / app lists / schedule')
      this.phase='vault'
      const item=new Profile()
      item.id=util.generateRandomUUID(true)
      item.name='LocalLab'
      p.profiles=[item]
      p.selected=item.id
      await this.engine.write(item.id,encode(sample))
      await this.engine.save(p)
      const other=new Engine()
      other.init(ctx)
      this.check((await other.load()).selected===item.id)
      this.check(decode(await other.read(item.id))===sample)
      await other.save(new Prefs())
      await other.remove(item.id)
      this.ok('Asset store / encrypted profile')
      this.phase='inspect'
      const inspect=new Request('inspect')
      inspect.url='https://example.invalid/lab'
      inspect.usage='upload=1; download=2; total=123456'
      const info=await this.engine.call(inspect,encode(sample))
      this.check(info.total===123456 && info.ruleCount===1)
      this.ok('Rust parser / subscription metadata')
      for(let n=1;n<=3;n++){await this.round(n)}
      if (this.useLocalServer) {await this.localService()}
      this.output+='\nPASS   ·   192.0.2.25'
    } catch(e) {
      const detail=e instanceof FlowError ? (e as FlowError).message : this.phase
      this.output+='\nFAIL   ·   '+this.phase+'   '+detail
    }
  }
  aboutToAppear(): void { this.test() }
  build() {
    Column() {
      Text(this.output).fontSize(16).fontColor('#192344').width('100%').lineHeight(32)
    }.padding(20).width('100%').height('100%').backgroundColor('#EFF3FF')
  }
}
