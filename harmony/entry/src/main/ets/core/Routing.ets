// SPDX-License-Identifier: GPL-3.0-only
import { vpnExtension } from '@kit.NetworkKit'
import { deviceInfo } from '@kit.BasicServicesKit'
import { BUNDLE, FlowError, Prefs } from './Models'

export const SCOPES: string[] = ['all_apps','only_selected','bypass_selected']

export function appLimit(scope: string, api: number = deviceInfo.sdkApiVersion): number {
  const limit = api >= 23 ? 256 : 64
  return scope === 'only_selected' ? limit : limit-1
}

export function appList(text: string): string[] {
  const rows=text.split(/\r?\n/).map((s:string)=>s.trim()).filter((s:string)=>s.length>0)
  return Array.from(new Set<string>(rows))
}

export function validList(scope: string, input: string[], api: number = deviceInfo.sdkApiVersion): boolean {
  if (scope==='all_apps') { return true }
  if (!SCOPES.includes(scope) || !input.length || input.length > appLimit(scope,api)) {return false}
  return input.every((s:string)=>s.length<=128 && s!==BUNDLE && /^[a-zA-Z][a-zA-Z_0-9]*(\.[a-zA-Z_0-9]+)*$/.test(s))
}

function link(address: string, family: number, prefix: number): vpnExtension.LinkAddress {
  return { address: { address: address, family: family, port: 0 }, prefixLength: prefix }
}
function defaultRoute(zero: string, family: number): vpnExtension.RouteInfo {
  return {
    interface: 'vpn0', destination: link(zero, family, 0), gateway: { address: zero, family: family, port: 0 },
    isDefaultRoute: true, hasGateway: false
  }
}
export function configuration(prefs: Prefs): vpnExtension.VpnConfig {
  const scope=prefs.appScope ?? 'all_apps'
  const bundles=prefs.bundles ?? []
  if (!validList(scope,bundles)) { throw new FlowError('no_selected_apps') }
  const addresses: vpnExtension.LinkAddress[] = [link('172.29.18.1',1,30)]
  const routes: vpnExtension.RouteInfo[] = [defaultRoute('0.0.0.0',1)]
  const dns: string[] = ['172.29.18.2']
  if (prefs.ipv6) {
    addresses.push(link('fd51:46:4c::1',2,126))
    routes.push(defaultRoute('::',2))
    dns.push('fd51:46:4c::2')
  }
  const result: vpnExtension.VpnConfig = {
    addresses: addresses, routes: routes, dnsAddresses: dns, mtu: 1400,
    isIPv4Accepted: true, isIPv6Accepted: prefs.ipv6, isBlocking: false
  }
  // An allow-list and a block-list must never coexist. In either mode the
  // extension's own outbound sockets must not return to the TUN.
  if (scope === 'only_selected') {
    result.trustedApplications = bundles.slice()
  } else {
    result.blockedApplications = scope==='bypass_selected' ? [BUNDLE].concat(bundles) : [BUNDLE]
  }
  return result
}
