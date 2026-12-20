// SPDX-License-Identifier: GPL-3.0-only
export const BUNDLE: string = 'app.vergeflow.mobile'
export const LIMIT: number = 8 * 1024 * 1024
export const TUNNEL: string = 'FlowTunnel'

export class Request {
  op: string = ''
  home: string = ''
  remote: boolean = false
  mode: string = 'rule'
  group: string = ''
  node: string = ''
  id: string = ''
  url: string = ''
  key: string = ''
  dns: string = ''
  testURL: string = ''
  extra: string = ''
  ipv6: boolean = true
  usage: string = ''
  disposition: string = ''
  interval: string = ''
  selected: Record<string,string> = {}
  start: number = 0
  constructor(op: string, remote: boolean = false) {
    this.op = op
    this.remote = remote
  }
}
export class NodeInfo {
  name: string = ''
  type: string = ''
  delay: number = 0
  generated: boolean = false
}
export class Policy {
  name: string = ''
  type: string = ''
  now: string = ''
  manual: boolean = false
  generated: boolean = false
  items: NodeInfo[] = []
}
export class TrafficEntry {
  id: string = ''
  host: string = ''
  network: string = ''
  rule: string = ''
  chain: string = ''
  upload: number = 0
  download: number = 0
}
export class Reply {
  shareNodes?: string[]
  endpoint?: string
  error?: string
  data?: string
  missing?: boolean
  id?: string
  issue?: string
  start?: number
  http?: number
  cached?: boolean
  rules?: string[]
  name?: string
  url?: string
  usage?: string
  intervalText?: string
  disposition?: string
  groups?: Policy[]
  nodes?: number
  providers?: number
  ruleCount?: number
  running?: boolean
  seconds?: number
  up?: number
  down?: number
  upload?: number
  download?: number
  total?: number
  expire?: number
  interval?: number
  count?: number
  mode?: string
  connections?: TrafficEntry[]
  delays?: Record<string,number>
  partial?: boolean
}
export class Profile {
  // Each save gets a new encrypted file id. The card keeps its identity
  // across revisions, including upgrades from records without cardId.
  id: string = ''
  cardId: string = ''
  failureKey: string = ''
  failureStatus: number = 0
  failureCached: boolean = false
  name: string = ''
  url: string = ''
  updated: number = 0
  nodes: number = 0
  rules: number = 0
  providers: number = 0
  used: number = 0
  total: number = 0
  expires: number = 0
  interval: number = 0
  selected: Record<string,string> = {}
  extra: string = ''
  demo: boolean = false
}
export function cardId(p: Profile): string { return p.cardId || p.id }
export class Prefs {
  profiles: Profile[] = []
  selected: string = ''
  mode: string = 'rule'
  lang: string = ''
  appearance: string = 'system'
  closeOld: boolean = false
  appScope: string = 'all_apps'
  bundles: string[] = []
  autoRefresh: boolean = false
  ipv6: boolean = true
  dns: string = ''
  testURL: string = ''
}
// Subscription response intervals arrive in minutes. Clamp the lower bound
// to prevent a server from triggering constant refreshes.
export function refreshDue(p: Profile, now: number): boolean {
  if (!p.url || p.updated <= 0) {return false}
  const minutes = p.interval>0 ? Math.max(60,p.interval) : 1440
  return now - p.updated >= minutes * 60000
}
export function currentProfile(p: Prefs): Profile | undefined {
  return p.profiles.find((v: Profile) => v.id === p.selected)
}
export function request(op: string, p: Prefs, profile?: Profile): Request {
  const q = new Request(op)
  q.mode = p.mode
  q.ipv6 = p.ipv6
  q.dns = p.dns
  q.testURL = p.testURL
  if (profile) {
    q.extra = profile.extra
    q.selected = profile.selected
  }
  return q
}
export class FlowError extends Error {
  status: number = 0
  cache: boolean = false
  constructor(k: string, status: number = 0, cached: boolean = false) {
    super(k)
    this.status = status
    this.cache = cached
  }
}
export function copyPrefs(p: Prefs): Prefs {
  return JSON.parse(JSON.stringify(p)) as Prefs
}
export function formatSize(amount: number): string {
  let size = Math.max(0, amount)
  let units = ['B','KB','MB','GB','TB','PB']
  let i = 0
  while (size >= 1024 && i < units.length - 1) { size /= 1024; i++ }
  return size.toFixed(i > 0 && size < 100 ? 1 : 0) + ' ' + units[i]
}
export function pair(n: number): string {
  return n < 10 ? '0' + n.toString() : n.toString()
}
export function stamp(t: number): string {
  const date = new Date(t)
  return date.getFullYear() + '-' + pair(date.getMonth()+1) + '-' + pair(date.getDate())
}
export function clock(t: number): string {
  return pair(Math.floor(t/3600)) + ':' + pair(Math.floor(t/60)%60) + ':' + pair(Math.floor(t)%60)
}
export function site(url: string): string {
  const match = /^https?:\/\/([^\s\/\?#@]+)(?:[\/?#]|$)/i.exec(url)
  return match ? match[1] : ''
}
