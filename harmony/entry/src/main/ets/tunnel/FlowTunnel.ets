// SPDX-License-Identifier: GPL-3.0-only
import { Want } from '@kit.AbilityKit'
import { VpnExtensionAbility, vpnExtension } from '@kit.NetworkKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { Engine } from '../core/Engine'
import { BUNDLE, TUNNEL, FlowError, Request, currentProfile, request } from '../core/Models'
import { Words } from '../core/Strings'

import { configuration } from '../core/Routing'

// Only the extension owns a VPN descriptor. Its outbound sockets must stay
// on the physical network even if the UI process is suspended or replaced.
export default class FlowTunnel extends VpnExtensionAbility {
  private vpn?: vpnExtension.VpnConnection
  private core: Engine = new Engine()
  private words: Words = new Words()
  private generation: number = 0
  private watcher: number = -1
  private stopped: boolean = true
  private epoch: number = 0
  private checking: boolean = false

  onCreate(want: Want): void {
    this.stopped = false
    this.epoch = Date.now()
    this.core.init(this.context)
    this.start(++this.generation)
  }
  private valid(token: number): boolean {
    return !this.stopped && token === this.generation
  }
  private async start(token: number): Promise<void> {
    try {
      this.words.init(this.context.resourceManager)
      try { await this.core.signal('',this.epoch) } catch (_) {}
      if (!this.valid(token)) { return }
      const c = vpnExtension.createVpnConnection(this.context)
      this.vpn = c
      if (deviceInfo.sdkApiVersion >= 22) { await c.protectProcessNet() }
      if (!this.valid(token)) { return }
      await this.core.bootstrap(this.context)
      const prefs = await this.core.load()
      const p = currentProfile(prefs)
      if (!p) { throw new FlowError('need_profile') }
      const vpnConfig = configuration(prefs)
      const body = await this.core.read(p.id)
      if (!this.valid(token)) { return }
      await this.core.call(request('activate',prefs,p),body)
      if (!this.valid(token)) { await this.core.call(new Request('stop')); return }
      const fd = await c.create(vpnConfig)
      if (!this.valid(token)) { await c.destroy(); return }
      if (fd < 0) { throw new FlowError('blocked_vpn') }
      const reply = await this.core.call(new Request('attach'),new Uint8Array(0),fd)
      if (!this.valid(token)) { await this.core.call(new Request('stop')); return }
      if (!reply.running) { throw new FlowError('bad_device') }
      this.watcher = setInterval(() => { this.health(token) }, 2500)
    } catch (err) {
      const code = err instanceof FlowError ? this.words.errorKey(err as Error) : 'vpn_start_failed'
      if (this.valid(token)) { await this.finish(code) }
    }
  }
  private async health(token: number): Promise<void> {
    if (!this.valid(token) || this.checking) { return }
    this.checking = true
    try {
      const s = await this.core.call(new Request('status'))
      if (this.valid(token) && !s.running) { await this.finish('revoked') }
    } catch (_) {
      if (this.valid(token)) { await this.finish('stopped') }
    } finally { this.checking = false }
  }
  private async finish(key: string = ''): Promise<void> {
    if (this.stopped) { return }
    this.stopped = true
    this.generation++
    if (this.watcher !== -1) { clearInterval(this.watcher); this.watcher = -1 }
    const connection = this.vpn
    this.vpn = undefined
    if (key.length) { try { await this.core.signal(key,this.epoch) } catch (_) {} }
    try { await this.core.call(new Request('stop')) } catch (_) {}
    if (connection) { try { await connection.destroy() } catch (_) {} }
    if (key.length) {
      try {
        await vpnExtension.stopVpnExtensionAbility({bundleName:BUNDLE,abilityName:TUNNEL})
      } catch (_) {}
    }
  }
  onDestroy(): void {
    this.finish()
  }
}
