// SPDX-License-Identifier: GPL-3.0-only
import { asset } from '@kit.AssetStoreKit'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { util } from '@kit.ArkTS'
import { fileIo as fs } from '@kit.CoreFileKit'
import nativeCore from 'libvergeflow.so'
import { FlowError, LIMIT, Prefs, Reply, Request } from './Models'
import { encode, decode } from './Strings'

async function applicationKey(allowCreate: boolean): Promise<string> {
  const query: asset.AssetMap = new Map()
  const alias = encode('vergeflow.storage.v1')
  query.set(asset.Tag.ALIAS,alias)
  query.set(asset.Tag.RETURN_TYPE,asset.ReturnType.ALL)
  const base64 = new util.Base64Helper()
  try {
    const found = await asset.query(query)
    if (found.length > 0) {
      const key = found[0].get(asset.Tag.SECRET) as Uint8Array
      const result = base64.encodeToStringSync(key)
      key.fill(0)
      return result
    }
  } catch (e) {
    if ((e as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { throw new FlowError('locked') }
  }
  if (!allowCreate) { throw new FlowError('locked') }
  let secret = new Uint8Array(0)
  try {
    if (!canIUse('SystemCapability.Security.CryptoFramework.Rand')) { throw new FlowError('locked') }
    secret = (await cryptoFramework.createRandom().generateRandom(32)).data
    const item: asset.AssetMap = new Map()
    item.set(asset.Tag.SECRET,secret)
    item.set(asset.Tag.ALIAS,alias)
    item.set(asset.Tag.ACCESSIBILITY,asset.Accessibility.DEVICE_FIRST_UNLOCKED)
    item.set(asset.Tag.SYNC_TYPE,asset.SyncType.NEVER)
    await asset.add(item)
    return base64.encodeToStringSync(secret)
  } catch (e) {
    if ((e as BusinessError).code === asset.ErrorCode.DUPLICATED) { return applicationKey(false) }
    throw new FlowError('locked')
  } finally { secret.fill(0) }
}

export class Engine {
  private home: string = ''
  private key: string = ''
  private codec: util.Base64Helper = new util.Base64Helper()

  init(context: common.Context): void {
    this.home = context.filesDir + '/vergeflow'
  }
  async unlock(): Promise<void> {
    if (this.key.length === 0) {
      try { this.key = await applicationKey(!fs.accessSync(this.home + '/vault/index')) }
      catch (_) { throw new FlowError('locked') }
    }
  }
  async bootstrap(context: common.Context): Promise<void> {
    this.init(context)
    await this.unlock()
    for (const name of ['geoip.metadb','GeoSite.dat']) {
      const path = this.home + '/' + name
      try {
        if (fs.accessSync(path) && fs.statSync(path).size === (name === 'geoip.metadb' ? 8518834 : 4375397)) { continue }
        const q = new Request('bundledRules')
        q.id = name
        const content = await context.resourceManager.getRawFileContent(name + '.lzma')
        await this.call(q,content)
      } catch (err) {
        if (err instanceof FlowError) {throw err}
        throw new FlowError('read_failure')
      }
    }
  }
  async call(q: Request, body: Uint8Array = new Uint8Array(0), fd: number = -1): Promise<Reply> {
    if (body.byteLength > LIMIT) { throw new FlowError('too_large') }
    q.home = this.home
    const input = body.byteOffset === 0 && body.byteLength === body.buffer.byteLength ? body.buffer : body.slice().buffer
    const value = await nativeCore.run(JSON.stringify(q), input as ArrayBuffer, fd)
    const output = JSON.parse(value) as Reply
    if (output.error) { throw new FlowError(output.error,output.http ?? 0,output.cached ?? false) }
    return output
  }
  private async vault(op: string, id: string, bytes: Uint8Array = new Uint8Array(0)): Promise<Reply> {
    await this.unlock()
    const q = new Request(op)
    q.id = id
    q.key = this.key
    return this.call(q,bytes)
  }
  async load(): Promise<Prefs> {
    const reply = await this.vault('read','index')
    if (reply.missing) { return new Prefs() }
    const p = JSON.parse(decode(this.raw(reply))) as Prefs
    if (!Array.isArray(p.profiles)) { throw new FlowError('decrypt_failed') }
    p.appScope=p.appScope ?? 'all_apps'
    p.bundles=p.bundles ?? []
    p.autoRefresh=p.autoRefresh ?? false
    return p
  }
  async save(prefs: Prefs): Promise<void> {
    await this.vault('save','index',encode(JSON.stringify(prefs)))
  }
  raw(reply: Reply): Uint8Array {
    if (!reply.data) { throw new FlowError('empty_profile') }
    return this.codec.decodeSync(reply.data)
  }
  async read(id: string): Promise<Uint8Array> {
    return this.raw(await this.vault('read',id))
  }
  async write(id: string, data: Uint8Array): Promise<void> {
    await this.vault('save',id,data)
  }
  async remove(id: string): Promise<void> {
    await this.vault('discard',id)
  }
  async signal(key: string, start: number): Promise<void> {
    const req = new Request('signal')
    req.id = key
    req.start = start
    await this.call(req)
  }
}
