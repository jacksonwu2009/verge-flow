// SPDX-License-Identifier: GPL-3.0-only
import { resourceManager } from '@kit.LocalizationKit'
import { i18n } from '@kit.LocalizationKit'
import { util } from '@kit.ArkTS'
import { FlowError } from './Models'

export function encode(value: string): Uint8Array {
  return new util.TextEncoder().encodeInto(value)
}
export function decode(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(bytes)
}
function read(rm: resourceManager.ResourceManager, name: string): Record<string,string> {
  try {
    return JSON.parse(decode(rm.getRawFileContentSync('strings/' + name + '.json'))) as Record<string,string>
  } catch (_) { throw new FlowError('read_failure') }
}
export class Words {
  lang: string = 'en'
  rtl: boolean = false
  languages: Record<string,string> = {}
  private text: Record<string,string> = {}
  private display: Record<string,string> = {}
  private errors: Record<string,string> = {}
  private rm?: resourceManager.ResourceManager
  private regions: Record<string,string> = {}
  private search: Record<string,string> = {}
  matches(code: string, q: string): boolean {
    if (!q) { return true }
    if (!this.search[code]) {
      let names = code+' '+this.languages[code]
      try {
        names+=' '+i18n.System.getDisplayLanguage(code,this.lang)+' '+i18n.System.getDisplayLanguage(code,'en')
      } catch (_) {}
      this.search[code]=names.toLowerCase()
    }
    return this.search[code].includes(q)
  }
  init(rm: resourceManager.ResourceManager): void {
    this.rm = rm
    this.languages = read(rm, 'languages')
    this.display = read(rm, 'display')
    this.errors = read(rm, 'errors')
    this.set('')
  }
  set(language: string): void {
    if (!this.rm) { return }
    let code = language || i18n.System.getSystemLanguage()
    if (code.toLowerCase().startsWith('zh')) {
      code = /Hant|TW|HK|MO/i.test(code) ? 'zh-Hant' : 'zh-Hans'
    } else {
      code = code.split('-')[0]
    }
    this.lang = Object.keys(this.languages).includes(code) ? code : 'en'
    this.text = read(this.rm, this.lang)
    this.regions = {}
    this.search = {}
    this.rtl = ['ar','he','fa','ur'].includes(this.lang)
  }
  t(key: string, a: string = '', b: string = ''): string {
    const value = this.text[key] ?? key
    return value.replace(/\{[01]\}/g, (slot:string) => {
      const arg = slot === '{0}' ? a : b
      return this.rtl && arg ? '\u2068' + arg + '\u2069' : arg
    })
  }
  label(name: string, generated: boolean = false): string {
    if (generated) { return this.t('generated_group') }
    if (name === 'GLOBAL') { return this.t('global_proxy') }
    if (name === 'DIRECT') { return this.t('direct') }
    if (name === 'REJECT') { return this.t('reject') }
    const alias = this.display['group/' + name]
    if (alias && this.text[alias]) { return this.t(alias) }
    if (this.lang === 'zh-Hans' || !/[\u3400-\u9fff]/.test(name)) { return name }
    const mixed = this.rtl && /[a-zA-Z]/.test(name)
    const result = name.replace(/[\u3400-\u9fff]+/g,(word:string) => {
      const key = this.display['term/' + word]
      const country = this.display['region/' + word]
      let translated = word
      if (key) { translated = this.t(key) }
      else if (country) {
        if (!this.regions[country]) {
          try { this.regions[country]=i18n.System.getDisplayCountry(country,this.lang) || country }
          catch (_) { this.regions[country]=country }
        }
        translated=this.regions[country]
      }
      return mixed && translated !== word ? '\u2068' + translated + '\u2069' : translated
    })
    return mixed && result !== name ? '\u2066' + result + '\u2069' : result
  }
  profile(name:string,demo:boolean): string {
    const key=this.display['profile/' + name]
    if (key === 'local' || (demo && key === 'direct_only')) { return this.t(key) }
    const tail = /([0-9]+)$/.exec(name)
    if (tail && this.display['profile/' + name.slice(0,tail.index) + '{0}'] === 'local_name') {
      return this.t('local_name', tail[1])
    }
    return name
  }
  errorKey(err: Error): string {
    const k = err?.message
    if (!k) { return 'failed' }
    return this.errors[k] ?? (Object.keys(this.text).includes(k) ? k : 'failed')
  }
  message(err: Error): string {
    const key = this.errorKey(err)
    const http = err instanceof FlowError && err.status > 0 ? String(err.status) : ''
    return this.t(key, http) + (err instanceof FlowError && err.cache ? ' ' + this.t('cache_reply') : '')
  }
}
