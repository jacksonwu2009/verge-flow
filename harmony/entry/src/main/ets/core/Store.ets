// SPDX-License-Identifier: GPL-3.0-only
import { common, Want } from '@kit.AbilityKit'
import { vpnExtension } from '@kit.NetworkKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { util } from '@kit.ArkTS'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { Words, encode } from './Strings'
import { Engine } from './Engine'
import { BUNDLE,TUNNEL,LIMIT,Profile,Policy,Prefs,Reply,Request,TrafficEntry,FlowError,copyPrefs,currentProfile,request,site,refreshDue,cardId } from './Models'

export class Note {
  key: string = ''
  at: number = Date.now()
  status: string = ''
  constructor(key: string, arg: string = '') { this.key = key; this.status = arg }
}
const extension: Want = { bundleName: BUNDLE, abilityName: TUNNEL }

export const EXAMPLE: string = 'proxies: []\nproxy-groups:\n  - name: Local Direct\n    type: select\n    proxies: [DIRECT]\nrules:\n  - MATCH,Local Direct\n'

@Observed
export class Store {
  words: Words = new Words()
  engine: Engine = new Engine()
  // Only profile IDs are cached. The link never goes into preferences or the VPN process.
  shareable: string[] = []
  private async checkLocal(p: Profile): Promise<void> {
    if (p.url || !p.nodes) { return }
    try {
      const names = (await this.nodeInfo(p)).shareNodes ?? []
      if (names.length && this.prefs.profiles.some((item:Profile)=>!item.url && item.id===p.id) &&
        !this.shareable.includes(p.id)) { this.shareable = this.shareable.concat([p.id]) }
    } catch (_) {}
  }
  private async checkExisting(): Promise<void> {
    for (const item of this.prefs.profiles) { await this.checkLocal(item) }
  }
  async nodeInfo(p: Profile, name: string = ''): Promise<Reply> {
    if (p.url || !this.prefs.profiles.some((item:Profile)=>item.id===p.id && !item.url)) {
      throw new FlowError('changed')
    }
    const q=new Request('nodeShare')
    q.node=name
    const bytes=await this.engine.read(p.id)
    try { return await this.engine.call(q,bytes) }
    finally { bytes.fill(0) }
  }
  prefs: Prefs = new Prefs()
  ready: boolean = false
  busy: boolean = false
  testing: boolean = false
  switchingTo: string = ''
  private cancelSwitch: boolean = false
  private replacing: boolean = false
  phase: string = 'disconnected'
  stats: Reply = new Reply()
  groups: Policy[] = []
  delays: Record<string,number> = {}
  traffic: number[] = []
  connections: TrafficEntry[] = []
  rules: string[] = []
  events: Note[] = []
  notice: string = ''
  private activity?: common.UIAbilityContext
  private noticeTimer: number = -1
  private refreshTimer: number = -1
  editing: boolean = false
  private checking: boolean = false
  private refreshing: boolean = false
  private refreshEpoch: number = 0
  refreshProgress: string = ''
  private scheduled: number = 0
  private retryAfter: Map<string,number> = new Map()
  private processing: boolean = false
  private ticks: number = 0
  private waiting: number = 0
  private monitorConnections: boolean = false
  private shown: boolean = false
  private polls: number = 0
  private attempt: number = 0
  private loadSequence: number = 0
  private auth?: vpnExtension.VpnObserver

  private removeObserver(): void {
    if (this.auth && deviceInfo.sdkApiVersion >= 26) {
      try { this.auth.offAuthorizationResult() } catch (_) {}
    }
    this.auth = undefined
  }
  private watchAuthorization(epoch: number): void {
    this.removeObserver()
    if (deviceInfo.sdkApiVersion >= 26) {
      try {
        const observer = vpnExtension.createVpnObserver()
        this.auth = observer
        observer.onAuthorizationResult((allowed: boolean) => {
          if (this.attempt !== epoch || this.phase !== 'connecting') { return }
          this.removeObserver()
          if (allowed) {
            this.processing = true
            return
          }
          this.attempt++
          this.phase = 'disconnected'
          this.inform('grant')
        })
      } catch (_) { this.removeObserver() }
    }
  }

  t(k: string, a: string = '', b: string = ''): string { return this.words.t(k,a,b) }
  get current(): Profile | undefined { return currentProfile(this.prefs) }
  get connected(): boolean { return this.phase === 'connected' }
  get off(): boolean { return this.phase === 'disconnected' }

  async open(ctx: common.UIAbilityContext): Promise<void> {
    if (this.busy) { return }
    this.activity = ctx
    this.busy = true
    try {
      this.words.init(ctx.resourceManager)
      await this.engine.bootstrap(ctx)
      this.prefs = await this.engine.load()
      this.words.set(this.prefs.lang)
      this.ready = true
      this.checkExisting()
      await this.tick()
      if (!this.connected) { await this.preview() }
    } catch (e) { this.report(e as Error) }
    finally { this.busy = false }
  }
  visible(value: boolean): void {
    this.shown = value
    if (this.refreshTimer !== -1) { clearInterval(this.refreshTimer); this.refreshTimer = -1 }
    if (!value) { return }
    if (this.ready) {
      if (this.prefs.lang === '') {
        this.words.set('')
        this.prefs = copyPrefs(this.prefs)
      }
      this.tick()
    }
    this.refreshTimer = setInterval(() => {
      if (!this.off || ++this.polls % 15 === 0) { this.tick() }
      if (this.prefs.autoRefresh && Date.now() >= this.scheduled) { this.refreshDueProfile() }
    },1000)
  }
  close(): void {
    this.removeObserver()
    this.visible(false)
    if (this.noticeTimer !== -1) { clearTimeout(this.noticeTimer); this.noticeTimer = -1 }
  }
  // Download without locking the UI. Re-check the record and selection before
  // committing so an edit, deletion or change of VPN state always wins.
  private canUpdate(p: Profile): boolean {
    return this.ready && this.shown && !this.editing && !this.busy && this.prefs.autoRefresh &&
      (this.off || (this.connected && this.current?.id!==p.id))
  }
  private async refreshDueProfile(): Promise<void> {
    if (this.refreshing || this.busy || !this.ready || !this.shown || this.editing) {return}
    const now=Date.now()
    const p=this.prefs.profiles.find((item:Profile)=>this.canUpdate(item) && refreshDue(item,now) &&
      (this.retryAfter.get(item.id) ?? 0) <= now)
    this.scheduled = now + (p ? 15000 : 60000)
    if (!p) { return }
    this.refreshing = true
    const epoch = this.refreshEpoch
    try {
      const q=new Request('download')
      q.url=p.url
      const source=await this.engine.call(q)
      const latest=this.prefs.profiles.find((item:Profile)=>item.id===p.id)
      if (epoch !== this.refreshEpoch || !latest || !this.canUpdate(latest)) { return }
      this.busy=true
      try { await this.store(latest.name,latest.url,undefined,latest,false,undefined,source,true) }
      finally { this.busy=false }
    } catch (err) {
      if (epoch !== this.refreshEpoch || !this.canUpdate(p) ||
        !this.prefs.profiles.some((v: Profile) => v.id === p.id)) { return }
      this.retryAfter.set(p.id,Date.now()+3600000)
      this.busy = true
      try { await this.markFailure(p,err as Error) }
      catch (failure) { this.record(this.words.errorKey(failure as Error)) }
      finally { this.busy = false }
    } finally { this.refreshing=false }
  }
  private record(k: string, arg: string = ''): void {
    const notes = this.events.slice(0,79)
    notes.unshift(new Note(k,arg))
    this.events = notes
  }
  private say(text: string): void {
    if (this.noticeTimer !== -1) { clearTimeout(this.noticeTimer) }
    this.notice = text
    this.noticeTimer = setTimeout(() => { this.notice = ''; this.noticeTimer = -1 },4300)
  }
  inform(k: string): void { this.record(k); this.say(this.t(k)) }
  report(err: Error): void {
    this.record(this.words.errorKey(err),err instanceof FlowError ? String(err.status) : '')
    this.say(this.words.message(err))
  }
  async perform(action: () => Promise<void>): Promise<boolean> {
    if (this.busy || !this.ready) { return false }
    this.busy = true
    this.notice = ''
    try {
      await action()
      return true
    } catch (err) { this.report(err as Error); return false }
    finally { this.busy = false }
  }
  async save(next: Prefs): Promise<void> {
    await this.engine.save(next)
    if (next.lang !== this.prefs.lang && this.activity) {
      const words=new Words()
      words.init(this.activity.resourceManager)
      words.set(next.lang)
      this.words=words
    }
    this.prefs = next
    this.shareable=this.shareable.filter((id:string)=>next.profiles.some((item:Profile)=>item.id===id && !item.url))
  }
  async preview(): Promise<void> {
    const seq = ++this.loadSequence
    const profile = this.current
    this.delays = {}
    if (!profile) { this.groups = []; return }
    const result = await this.engine.call(request('preview',this.prefs,profile),await this.engine.read(profile.id))
    if (seq === this.loadSequence && !this.connected && this.current?.id === profile.id) { this.groups = result.groups ?? [] }
  }
  private async tick(): Promise<void> {
    if (!this.ready || this.checking || !this.shown || this.replacing) { return }
    this.checking = true
    const epoch = this.attempt
    try {
      const q = new Request(this.monitorConnections ? 'connections' : 'status',true)
      const info = await this.engine.call(q)
      if (epoch !== this.attempt || !info.running) { return }
      this.waiting = 0
      if (this.auth) { this.removeObserver() }
      if (this.phase === 'stopping') {
        if (Date.now() - this.stopTime < 15000) { return }
        this.phase = 'connected'
        this.inform('failed')
      }
      const first = !this.connected
      this.phase = 'connected'
      this.stats = info
      if (info.connections) { this.connections = info.connections }
      const history = this.traffic.slice(-29)
      history.push((info.down ?? 0)+(info.up ?? 0))
      this.traffic = history
      if (first) { this.record('vpn_connected'); this.delays = {} }
      if (first || this.groups.length === 0 || ++this.ticks % 12 === 0) {
        const seq = this.loadSequence
        const reply = await this.engine.call(new Request('groups',true))
        if (epoch === this.attempt && seq === this.loadSequence && this.connected) { this.groups = reply.groups ?? [] }
      }
    } catch (err) {
      if (epoch !== this.attempt || this.off) { return }
      if (this.phase === 'connecting') {
        let issue = ''
        try {
          const state = await this.engine.call(new Request('state'))
          if ((state.start ?? 0) >= this.startedAt) {
            this.processing = true
            issue = state.issue ?? ''
          }
        } catch (_) {}
        if (epoch !== this.attempt) { return }
        // Some simulator images omit the system's VPN consent dialog. Never
        // display a live connection without receiving the extension's status.
        const wait = this.processing ? 90000 : deviceInfo.productModel.toLowerCase()==='emulator' ? 10000 : 60000
        if (issue || Date.now() - this.startedAt > wait) {
          this.phase = 'disconnected'
          this.removeObserver()
          this.inform(issue || (this.processing ? 'vpn_start_failed' : 'grant'))
          try { await vpnExtension.stopVpnExtensionAbility(extension) } catch (_) {}
        }
      } else if (this.phase === 'stopping' || ++this.waiting >= 3) {
        this.phase = 'disconnected'
        this.stats = new Reply()
        this.connections = []
        this.traffic = []
        this.record('vpn_disconnected')
        try { await this.preview() } catch (_) { this.groups = [] }
      }
    } finally { this.checking = false }
  }
  private startedAt: number = 0
  private stopTime: number = 0
  async power(): Promise<void> {
    if (!this.ready) { return }
    if (this.replacing) {
      if (!this.off) { this.cancelSwitch = true }
      return
    }
    if (this.busy || this.phase === 'stopping') { return }
    await this.changePower()
  }
  private async changePower(): Promise<void> {
    const epoch = ++this.attempt
    this.processing = false
    this.removeObserver()
    if (!this.off) {
      const previous = this.phase
      this.phase = 'stopping'
      this.stopTime = Date.now()
      try { await vpnExtension.stopVpnExtensionAbility(extension) } catch (_) {
        if (epoch === this.attempt && previous === 'connected') { this.phase = previous; this.inform('failed') }
      }
      await this.tick()
      return
    }
    if (!this.current) { this.inform('need_profile'); return }
    this.phase = 'connecting'
    this.startedAt = Date.now()
    this.record('preparing')
    this.watchAuthorization(epoch)
    try {
      await vpnExtension.startVpnExtensionAbility(extension)
      if (this.attempt === epoch) { await this.tick() }
    } catch (_) {
      if (epoch === this.attempt) { this.removeObserver(); this.phase = 'disconnected'; this.inform('grant') }
    }
  }
  async importFile(): Promise<Uint8Array | undefined> {
    if (!this.activity) { throw new FlowError('read_file_failed') }
    try {
      const doc = new picker.DocumentViewPicker(this.activity)
      const options = new picker.DocumentSelectOptions()
      options.maxSelectNumber = 1
      const uris = await doc.select(options)
      if (uris.length === 0) { return undefined }
      const file = await fs.open(uris[0],fs.OpenMode.READ_ONLY)
      try {
        const size = (await fs.stat(file.fd)).size
        if (size > LIMIT) { throw new FlowError('too_large') }
        if (size <= 0) { throw new FlowError('empty_profile') }
        const bytes = new Uint8Array(size)
        let offset = 0
        while (offset < size) {
          const buf = new ArrayBuffer(Math.min(size-offset,128*1024))
          const n = await fs.read(file.fd,buf,{offset:offset,length:buf.byteLength})
          if (!n) { throw new FlowError('read_file_failed') }
          bytes.set(new Uint8Array(buf,0,n),offset)
          offset += n
        }
        return bytes
      } finally { await fs.close(file) }
    } catch (err) {
      if (err instanceof FlowError) { throw err }
      throw new FlowError('read_file_failed')
    }
  }
  async resolveURL(value: string): Promise<string> {
    let raw = value.trim()
    if (/^(clash(-verge)?|vergeflow):\/\//i.test(raw)) {
      const q = new Request('link')
      q.url = raw
      raw = (await this.engine.call(q)).url ?? ''
    }
    if (!site(raw) || raw.length>16384 || /[\s\u0000-\u001f]/.test(raw)) { throw new FlowError('invalid_url') }
    return raw
  }
  async store(name: string, address: string, local?: Uint8Array, old?: Profile, demo: boolean = false, extra?: string,
    downloaded?: Reply, quiet: boolean = false): Promise<void> {
    const url = local ? '' : await this.resolveURL(address)
    const q = request('inspect',this.prefs,old)
    let bytes = local ?? new Uint8Array(0)
    q.url = url
    q.extra = extra ?? old?.extra ?? ''
    if (!local) {
      const download = new Request('download')
      download.url = url
      const source = downloaded ?? await this.engine.call(download)
      bytes = this.engine.raw(source)
      q.usage = source.usage ?? ''
      q.disposition = source.disposition ?? ''
      q.interval = source.intervalText ?? ''
    }
    if (!bytes.byteLength) { throw new FlowError('empty_profile') }
    const info = await this.engine.call(q,bytes)
    const profile = new Profile()
    profile.name = (name.trim() || old?.name || info.name || site(url) || this.t('local_name',String(this.prefs.profiles.length+1))).slice(0,120)
    profile.id = util.generateRandomUUID(true)
    profile.cardId = old ? cardId(old) : profile.id
    profile.url = url
    profile.updated = Date.now()
    profile.nodes = info.nodes ?? 0
    profile.providers = info.providers ?? 0
    profile.rules = info.ruleCount ?? 0
    profile.used = (info.upload ?? 0)+(info.download ?? 0)
    profile.total = info.total ?? 0
    profile.expires = info.expire ?? 0
    profile.interval = info.interval ?? 0
    profile.selected = q.selected
    profile.extra = q.extra
    profile.demo = demo
    const next = copyPrefs(this.prefs)
    if (old) {
      const pos = next.profiles.findIndex((x: Profile) => x.id === old.id)
      if (pos === -1) { throw new FlowError('changed') }
      next.profiles[pos] = profile
    } else { next.profiles.unshift(profile) }
    if (!next.selected || old?.id === next.selected) { next.selected = profile.id }
    await this.engine.write(profile.id,bytes)
    try { await this.save(next) }
    catch (err) { try { await this.engine.remove(profile.id) } catch (_) {}; throw err as Error }
    if (old) { try { await this.engine.remove(old.id) } catch (_) {} }
    this.checkLocal(profile)
    if (next.selected === profile.id && this.off) {
      this.groups = info.groups ?? []
      this.delays = {}
      this.loadSequence++
    }
    const result = old ? (this.connected && next.selected === profile.id ? 'new_profile_reconnect' : 'updated_profile') : 'added'
    if (old) { this.retryAfter.delete(old.id) }
    if (quiet) { this.record(result) } else { this.inform(result) }
  }
  private async markFailure(p: Profile, err: Error): Promise<void> {
    // A discarded revision must never put an error on its replacement.
    const next = copyPrefs(this.prefs)
    const item = next.profiles.find((v:Profile) => v.id === p.id && v.url === p.url)
    if (!item) { return }
    const key = this.words.errorKey(err)
    const status = err instanceof FlowError ? err.status : 0
    const cached = err instanceof FlowError && err.cache
    this.record(key,status > 0 ? String(status) : '')
    if (item.failureKey === key && item.failureStatus === status && item.failureCached === cached) { return }
    item.failureKey = key
    item.failureStatus = status
    item.failureCached = cached
    await this.save(next)
  }
  showFailure(p: Profile): void {
    if (!p.failureKey) { return }
    const status = p.failureStatus > 0 ? String(p.failureStatus) : ''
    this.say(this.t(p.failureKey,status) + (p.failureCached ? ' ' + this.t('cache_reply') : ''))
  }
  async refreshSubscriptions(single?: Profile): Promise<void> {
    if (!this.ready || this.busy) { return }
    const list = this.prefs.profiles.filter((p: Profile) => !!p.url && (!single || p.id === single.id))
    if (list.length === 0) { this.inform('changed'); return }
    if (!this.off && !this.connected) { this.inform('wait'); return }
    this.refreshEpoch++
    const timer = setTimeout(() => { this.refreshProgress = single ? cardId(single) : 'all' },160)
    try {
      await this.perform(async () => {
        let saved = 0
        let failure = ''
        let reconnect = false
        for (const p of list) {
          const active = this.connected && p.id === this.prefs.selected
          try {
            // The running extension already has its own copy. Only replace
            // the next launch input, leaving the current session untouched.
            await this.store(p.name,p.url,undefined,p,false,undefined,undefined,true)
            saved++
            if (active) { reconnect = true }
          } catch (err) {
            if (!failure) { failure = this.words.message(err as Error) }
            await this.markFailure(p,err as Error)
          }
        }
        if (!saved) { this.say(this.t('kept_profile') + ' ' + failure); return }
        if (list.length === 1) {
          this.say(this.t(reconnect ? 'new_profile_reconnect' : 'updated_profile'))
          return
        }
        let result = this.t('updated_count',String(saved),String(list.length))
        if (saved < list.length) { result += ' · ' + this.t('update_failed') + ' × ' + String(list.length - saved) }
        if (reconnect) { result += ' · ' + this.t('reconnect') }
        this.say(result)
      })
    } finally {
      clearTimeout(timer)
      this.refreshProgress = ''
    }
  }
  // A resolved stop request can precede destruction of the extension.
  // Confirm release of its local control socket before replacing its input.
  private async stopForSwitch(): Promise<void> {
    const status = await this.engine.call(new Request('status',true))
    if (!status.running) { throw new FlowError('offline') }
    this.attempt++
    this.removeObserver()
    this.phase = 'stopping'
    this.stopTime = Date.now()
    try { await vpnExtension.stopVpnExtensionAbility(extension) }
    catch (_) { this.phase = 'connected'; throw new FlowError('failed') }
    let offline = 0
    while (Date.now() - this.stopTime < 15000) {
      await new Promise<void>((resolve) => { setTimeout(resolve,120) })
      try {
        const info = await this.engine.call(new Request('status',true))
        if (!info.running) { break }
        offline = 0
      } catch (err) {
        if (!(err instanceof FlowError) || (err as Error).message !== 'offline') { throw err as Error }
        if (++offline >= 3) { break }
      }
    }
    if (Date.now() - this.stopTime >= 15000) { throw new FlowError('timed_out') }
    this.phase = 'disconnected'
    this.waiting = 0
    this.stats = new Reply()
    this.connections = []
    this.traffic = []
    this.record('vpn_disconnected')
  }
  async selectProfile(p: Profile): Promise<void> {
    if (this.replacing || this.current?.id === p.id) { return }
    if (!this.off && !this.connected) { throw new FlowError('wait') }
    const target = this.prefs.profiles.find((v: Profile) => v.id === p.id)
    if (!target) { throw new FlowError('changed') }
    const reconnect = this.connected
    this.replacing = true
    this.cancelSwitch = false
    const timer = setTimeout(() => { this.switchingTo = target.id },160)
    try {
      const next = copyPrefs(this.prefs)
      next.selected = target.id
      const info = await this.engine.call(request('preview',next,target),await this.engine.read(target.id))
      if (this.connected !== reconnect) { throw new FlowError('wait') }
      if (reconnect) { await this.stopForSwitch() }
      if (this.cancelSwitch) { return }
      await this.save(next)
      this.loadSequence++
      this.groups = info.groups ?? []
      this.delays = {}
      this.record('switched')
      if (reconnect && !this.cancelSwitch) {
        this.replacing = false
        await this.changePower()
      }
    } finally {
      clearTimeout(timer)
      this.switchingTo = ''
      this.replacing = false
      this.cancelSwitch = false
    }
  }
  async deleteProfile(p: Profile): Promise<void> {
    if (!this.off && this.current?.id === p.id) { throw new FlowError('disconnect_first') }
    const next = copyPrefs(this.prefs)
    next.profiles = next.profiles.filter((v: Profile) => v.id !== p.id)
    if (next.selected === p.id) { next.selected = next.profiles[0]?.id ?? '' }
    await this.save(next)
    await this.engine.remove(p.id)
    this.retryAfter.delete(p.id)
    if (this.off) { await this.preview() }
    this.inform('removed')
  }
  async setMode(mode: string): Promise<void> {
    if (!this.connected && !this.off) { throw new FlowError('wait') }
    const next = copyPrefs(this.prefs)
    if (next.mode === mode) { return }
    const before = next.mode
    next.mode = mode
    if (this.connected) {
      const q = new Request('mode',true)
      q.mode = mode
      await this.engine.call(q)
      try { await this.save(next) } catch (err) { q.mode=before; await this.engine.call(q); throw err as Error }
      if (next.closeOld) { await this.engine.call(new Request('close',true)) }
    } else { await this.save(next) }
    this.record(mode)
  }
  async select(group: Policy, node: string): Promise<void> {
    if (!group.manual) { throw new FlowError('auto_note') }
    if (!this.connected && !this.off) { throw new FlowError('wait') }
    const next = copyPrefs(this.prefs)
    const profile = currentProfile(next)
    if (!profile) { throw new FlowError('need_profile') }
    profile.selected[group.name] = node
    const q = request(this.connected ? 'select' : 'preview',next,profile)
    q.group = group.name
    q.node = node
    q.remote = this.connected
    const r = await this.engine.call(q,q.remote ? new Uint8Array(0) : await this.engine.read(profile.id))
    if (!r.groups?.some((g: Policy) => g.name === group.name && g.now === node)) { throw new FlowError('cannot_select') }
    try { await this.save(next) }
    catch (err) {
      if (q.remote && group.now) { q.node = group.now; await this.engine.call(q) }
      throw err as Error
    }
    this.loadSequence++
    this.groups = r.groups ?? []
    if (this.connected && next.closeOld) { await this.engine.call(new Request('close',true)) }
    this.inform('switched_proxy')
  }
  async test(group: Policy, name: string = ''): Promise<void> {
    const p = this.current
    if (!p) { throw new FlowError('need_profile') }
    const q = request('test',this.prefs,p)
    q.group = group.name
    q.node = name
    q.remote = this.connected
    this.testing = true
    let result: Reply
    try {
      result = await this.engine.call(q,q.remote ? new Uint8Array(0) : await this.engine.read(p.id))
    } finally { this.testing = false }
    const tested = result.delays ?? {}
    const d: Record<string,number> = {}
    const previous = this.delays
    Object.keys(previous).forEach((k: string) => { d[k] = previous[k] })
    let available = 0
    Object.keys(tested).forEach((k: string) => { d[k] = tested[k]; if (d[k] > 0) { available++ } })
    this.delays = d
    this.say(result.partial ? this.t('test_timeout') : this.t('test_result',String(Object.keys(tested).length),String(available)))
  }
  async loadRules(): Promise<void> {
    const p = this.current
    if (!p) { throw new FlowError('need_profile') }
    const q = request('rules',this.prefs,p)
    q.remote = this.connected
    this.rules = (await this.engine.call(q, q.remote ? new Uint8Array(0) : await this.engine.read(p.id))).rules ?? []
  }
  async editRules(p: Profile, extra: string): Promise<void> {
    if (!this.off) { throw new FlowError('disconnect_first') }
    const next = copyPrefs(this.prefs)
    const item = next.profiles.find((x: Profile) => x.id === p.id)
    if (!item) { throw new FlowError('changed') }
    item.extra = extra
    const reply = await this.engine.call(request('preview',next,item),await this.engine.read(p.id))
    item.rules = reply.ruleCount ?? 0
    await this.save(next)
    this.inform('saved')
  }
  async closeConnections(id: string): Promise<void> {
    const q = new Request('close',true)
    q.id = id
    this.connections = (await this.engine.call(q)).connections ?? []
  }
  monitor(visible: boolean): void {
    this.monitorConnections = visible
    if (!visible) { this.connections = [] }
    else { this.tick() }
  }
}
