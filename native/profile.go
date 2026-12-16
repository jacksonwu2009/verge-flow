// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"fmt"
	"net/netip"
	"net/url"
	"runtime"
	"sort"
	"strings"
	"unicode/utf8"

	"github.com/metacubex/mihomo/common/convert"
	"github.com/metacubex/mihomo/common/yaml"
	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
)

type profile struct {
	raw       *config.RawConfig
	config    *config.Config
	meta      obj
	groups    []string
	generated string
}

func mode(name string) tunnel.TunnelMode {
	switch name {
	case "global":
		return tunnel.Global
	case "direct":
		return tunnel.Direct
	}
	return tunnel.Rule
}
func validWeb(s string) bool {
	u, e := url.Parse(s)
	return e == nil && u.Hostname() != "" && (u.Scheme == "https" || u.Scheme == "http") && u.User == nil
}
func providerLimits(providers map[string]map[string]any, kind string) error {
	for name, entry := range providers {
		switch entry["type"] {
		case "http":
			link, _ := entry["url"].(string)
			if !validWeb(link) {
				return errors.New("订阅中的远程资源地址无效")
			}
			// User-provided paths may not point at app files, other providers, or Geo databases.
			entry["path"] = fmt.Sprintf("providers/%x", sha256.Sum256([]byte(kind+"\x00"+name+"\x00"+link)))
			entry["size-limit"] = maxSize
			// A provider cannot bootstrap over a policy whose nodes it supplies.
			// Preserve an explicit upstream proxy, otherwise use the protected DIRECT route.
			if value, _ := entry["proxy"].(string); value == "" {
				entry["proxy"] = "DIRECT"
			}
		case "inline":
			delete(entry, "path")
		default:
			return errors.New("不支持设备外部文件型 provider，请使用 http 或 inline")
		}
	}
	return nil
}
func qualifiedDNS(value string) bool {
	if value == "" {
		return true
	}
	if _, err := netip.ParseAddr(value); err == nil {
		return true
	}
	if _, err := netip.ParseAddrPort(value); err == nil {
		return true
	}
	u, err := url.Parse(value)
	if err != nil || u.Hostname() == "" || u.User != nil {
		return false
	}
	switch u.Scheme {
	case "https", "tls", "quic", "tcp", "udp", "h3":
		return true
	}
	return false
}

func decode(r request, body []byte) (*profile, error) {
	body = bytes.TrimSpace(bytes.TrimPrefix(body, []byte{0xef, 0xbb, 0xbf}))
	if len(body) == 0 || len(body) > maxSize || !utf8.Valid(body) || bytes.IndexByte(body, 0) >= 0 {
		return nil, errors.New("需要 8 MB 以内的 UTF-8 配置")
	}
	// Decode once into defaults. Only copy supported fields into the run configuration.
	// Ignore listener ports, controllers, commands, TUN, custom CA, NTP and desktop integration.
	doc := config.DefaultRawConfig()
	err := yaml.Unmarshal(body, doc)
	if err != nil {
		if repaired, ok := copiedClash(body); ok {
			clean := config.DefaultRawConfig()
			if yaml.Unmarshal(repaired, clean) == nil {
				body, doc, err = repaired, clean, nil
			}
		}
	}
	if err != nil || len(doc.Proxy)+len(doc.ProxyProvider)+len(doc.ProxyGroup)+len(doc.Rule) == 0 {
		if !bytes.Contains(body, []byte("proxies:")) && !bytes.Contains(body, []byte("proxy-providers:")) {
			nodes, e := convert.ConvertsV2Ray(body)
			if e == nil && len(nodes) > 0 {
				body, e = yaml.Marshal(obj{"proxies": nodes})
				if e != nil {
					return nil, errors.New("节点转换失败")
				}
				doc = config.DefaultRawConfig()
				if yaml.Unmarshal(body, doc) != nil {
					return nil, errors.New("节点链接格式有误")
				}
			} else {
				return nil, errors.New("未识别到 Clash YAML 或可用节点链接")
			}
		} else if err != nil {
			return nil, errors.New("YAML 格式有误，请检查缩进和字段类型")
		}
	}
	if len(doc.Proxy)+len(doc.ProxyProvider)+len(doc.ProxyGroup)+len(doc.Rule) == 0 {
		return nil, errors.New("配置中没有节点、代理组或规则")
	}
	if len(doc.Proxy) > 5000 || len(doc.ProxyGroup) > 256 || len(doc.ProxyProvider)+len(doc.RuleProvider) > 256 || len(doc.Rule) > 150000 {
		return nil, errors.New("此配置过大，请使用精简版订阅")
	}
	p := &profile{meta: obj{}}
	// A local, rules-only profile has no subscription headers or node list.
	// Keep the stricter subscription validation for downloaded profiles.
	rulesOnly := r.URL == "" && len(doc.Proxy)+len(doc.ProxyProvider) == 0 && len(doc.Rule) > 0
	if r.Op == "inspect" && !rulesOnly {
		var err error
		p.meta, err = metadata(r, body)
		if err != nil {
			return nil, err
		}
	}
	if err := providerLimits(doc.ProxyProvider, "proxy"); err != nil {
		return nil, err
	}
	if err := providerLimits(doc.RuleProvider, "rule"); err != nil {
		return nil, err
	}
	raw := config.DefaultRawConfig()
	raw.Proxy, raw.ProxyGroup, raw.ProxyProvider = doc.Proxy, doc.ProxyGroup, doc.ProxyProvider
	raw.Rule, raw.SubRules, raw.RuleProvider = doc.Rule, doc.SubRules, doc.RuleProvider
	raw.Hosts, raw.Sniffer, raw.DNS = doc.Hosts, doc.Sniffer, doc.DNS
	raw.TCPConcurrent, raw.UnifiedDelay = doc.TCPConcurrent, doc.UnifiedDelay
	raw.GlobalClientFingerprint = doc.GlobalClientFingerprint
	raw.GeodataMode = doc.GeodataMode
	raw.Mode, raw.LogLevel, raw.IPv6 = mode(r.Mode), log.SILENT, r.IPv6
	raw.Profile = config.RawProfile{}
	raw.FindProcessMode = process.FindProcessOff
	if runtime.GOOS == "android" {
		raw.FindProcessMode = process.FindProcessStrict
	}
	raw.DNS.Enable = true
	raw.DNS.IPv6 = r.IPv6
	raw.DNS.Listen = ""
	raw.DNS.ListenRoutingMark = 0
	raw.DNS.UseSystemHosts = false
	if len(raw.DNS.NameServer) == 0 {
		raw.DNS.NameServer = config.DefaultRawConfig().DNS.NameServer
	}
	if r.DNS != "" {
		if !qualifiedDNS(r.DNS) {
			return nil, errors.New("DNS 地址无效，请使用 IP 地址或 DoH、DoT 地址")
		}
		raw.DNS.NameServer = []string{r.DNS}
		raw.DNS.NameServerPolicy = nil
		raw.DNS.ProxyServerNameserverPolicy = nil
		raw.DNS.Fallback = nil
		raw.DNS.RespectRules = false
		raw.DNS.ProxyServerNameserver = []string{r.DNS}
		raw.DNS.DirectNameServer = nil
		if _, err := netip.ParseAddr(r.DNS); err == nil {
			raw.DNS.DefaultNameserver = []string{r.DNS}
		}
	}
	if len(raw.ProxyGroup) == 0 && (len(raw.Proxy) > 0 || len(raw.ProxyProvider) > 0) {
		names := []string{}
		label := "节点选择"
		for _, v := range raw.Proxy {
			name, _ := v["name"].(string)
			if name == "" {
				return nil, errors.New("节点缺少名称")
			}
			if label == name {
				label += " · Flow"
			}
			names = append(names, name)
		}
		providers := []string{}
		for name := range raw.ProxyProvider {
			providers = append(providers, name)
		}
		sort.Strings(providers)
		g := obj{"name": label, "type": "select"}
		if len(names) > 0 {
			g["proxies"] = names
		}
		if len(providers) > 0 {
			g["use"] = providers
		}
		p.generated = label // Keep the stable identifier separate from its translated UI label.
		raw.ProxyGroup = []map[string]any{g}
	}
	for _, v := range raw.ProxyGroup {
		n, _ := v["name"].(string)
		if n == "" {
			return nil, errors.New("代理组缺少名称")
		}
		// An empty group (e.g. all provider nodes filtered out) otherwise
		// maps to COMPATIBLE, a direct outbound. Do not bypass the user's
		// routes unless the profile sets an explicit fallback.
		if r.Op == "activate" || r.Op == "test" {
			if fallback, _ := v["empty-fallback"].(string); fallback == "" {
				v["empty-fallback"] = "REJECT"
			}
		}
		p.groups = append(p.groups, n)
	}
	if len(raw.Rule) == 0 {
		if len(p.groups) == 0 {
			return nil, errors.New("请添加代理组或路由规则")
		}
		raw.Rule = []string{"MATCH," + p.groups[0]}
	}
	if r.Extra != "" {
		var extra []string
		for _, s := range strings.Split(r.Extra, "\n") {
			if s = strings.TrimSpace(s); s != "" && !strings.HasPrefix(s, "#") {
				extra = append(extra, s)
			}
		}
		raw.Rule = append(extra, raw.Rule...)
	}
	p.raw = raw
	return p, nil
}
func parse(r request, body []byte) (*profile, error) {
	p, err := decode(r, body)
	if err != nil {
		return nil, err
	}
	cfg, err := config.ParseRawConfig(p.raw)
	if err != nil {
		msg := strings.ToLower(err.Error())
		switch {
		case strings.Contains(msg, "geo") || strings.Contains(msg, "mmdb"):
			return nil, errors.New("地理规则库加载失败，请联网重试或检查规则名称")
		case strings.Contains(msg, "group"):
			return nil, errors.New("代理组无效，请检查组名、引用和循环依赖")
		case strings.Contains(msg, "rule"):
			return nil, errors.New("规则无效，请检查策略名称和规则格式")
		case strings.Contains(msg, "proxy"):
			return nil, errors.New("节点配置无效，请检查协议、名称、端口和认证字段")
		case strings.Contains(msg, "dns"):
			return nil, errors.New("DNS 配置无效，请检查服务器和解析策略")
		}
		return nil, errors.New("Mihomo 无法加载配置，请检查格式及依赖")
	}
	p.config = cfg
	return p, nil
}
