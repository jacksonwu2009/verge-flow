// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"encoding/base64"
	"encoding/hex"
	"net"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/gofrs/uuid/v5"
	"github.com/metacubex/mihomo/common/convert"
	"go.yaml.in/yaml/v3"
)

// Project a local profile onto the fields that have a portable VLESS link
// representation. Never marshal an entire proxy as URL parameters. In particular
// this path has no current profile, providers, home directory or network I/O.
type portableNode struct {
	Name        string   `yaml:"name"`
	Type        string   `yaml:"type"`
	Host        string   `yaml:"server"`
	Port        string   `yaml:"port"`
	User        string   `yaml:"uuid"`
	Transport   string   `yaml:"network"`
	Encryption  string   `yaml:"encryption"`
	Flow        string   `yaml:"flow"`
	TLS         bool     `yaml:"tls"`
	SNI         string   `yaml:"servername"`
	Fingerprint string   `yaml:"client-fingerprint"`
	ALPN        []string `yaml:"alpn"`
	Packet      string   `yaml:"packet-encoding"`
	PacketAddr  bool     `yaml:"packet-addr"`
	XUDP        bool     `yaml:"xudp"`
	Reality     *struct {
		Key string `yaml:"public-key"`
		// A scalar like 00001234 must be read as text, even if unquoted.
		ID     string `yaml:"short-id"`
		Hybrid *bool  `yaml:"support-x25519mlkem768"`
	} `yaml:"reality-opts"`
	WS struct {
		Path        string            `yaml:"path"`
		Headers     map[string]string `yaml:"headers"`
		Early       int               `yaml:"max-early-data"`
		EarlyHeader string            `yaml:"early-data-header-name"`
		Upgrade     bool              `yaml:"v2ray-http-upgrade"`
		FastOpen    bool              `yaml:"v2ray-http-upgrade-fast-open"`
	} `yaml:"ws-opts"`
	GRPC struct {
		Service string `yaml:"grpc-service-name"`
		Agent   string `yaml:"grpc-user-agent"`
	} `yaml:"grpc-opts"`
	// A link must not silently change certificate verification, expose private
	// material, or drop a required upstream transport.
	Insecure bool              `yaml:"skip-cert-verify"`
	Pin      string            `yaml:"fingerprint"`
	PeerName string            `yaml:"name-cert-verify"`
	Cert     string            `yaml:"certificate"`
	Key      string            `yaml:"private-key"`
	Upstream string            `yaml:"dialer-proxy"`
	ECH      map[string]any    `yaml:"ech-opts"`
	Shadow   map[string]any    `yaml:"shadow-tls-opts"`
	Restls   map[string]any    `yaml:"restls-opts"`
	JLS      map[string]any    `yaml:"jls-opts"`
	Headers  map[string]string `yaml:"ws-headers"`
}

func cleanNodeField(s string) bool {
	return utf8.ValidString(s) && !strings.ContainsFunc(s, func(r rune) bool {
		return r == utf8.RuneError || unicode.IsControl(r) || unicode.Is(unicode.Cf, r) && r != '\u200d' || r == '\u2028' || r == '\u2029'
	})
}

func nodeHost(host string) bool {
	if addr, err := netip.ParseAddr(host); err == nil {
		return addr.Zone() == ""
	}
	if host == "" || len(host) > 253 {
		return false
	}
	for _, label := range strings.Split(strings.TrimSuffix(host, "."), ".") {
		if len(label) == 0 || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, ch := range label {
			if !(ch >= '0' && ch <= '9' || ch >= 'A' && ch <= 'Z' || ch >= 'a' && ch <= 'z' || ch == '-' || ch == '_') {
				return false
			}
		}
	}
	return true
}

func (n *portableNode) link(fallbackFP string) string {
	if n.Type != "vless" || strings.TrimSpace(n.Name) == "" || !cleanNodeField(n.Name) || !nodeHost(n.Host) {
		return ""
	}
	port, err := strconv.ParseUint(n.Port, 10, 16)
	if err != nil || port == 0 || (len(n.User) != 36 && len(n.User) != 32) {
		return ""
	}
	id, err := uuid.FromString(n.User)
	if err != nil || id == uuid.Nil {
		return ""
	}
	if n.Insecure || n.Pin != "" || n.Cert != "" || n.Key != "" || n.Upstream != "" || n.PeerName != "" ||
		len(n.Shadow)+len(n.ECH)+len(n.JLS)+len(n.Restls)+len(n.Headers) != 0 {
		return ""
	}
	if n.Encryption != "" && n.Encryption != "none" {
		return ""
	}
	q := url.Values{"encryption": {"none"}, "security": {"none"}}
	put := func(key, value string) {
		if value != "" {
			q.Set(key, value)
		}
	}
	transport := n.Transport
	if transport == "" {
		transport = "tcp"
	}
	switch transport {
	case "tcp":
	case "ws":
		if n.WS.Early < 0 || n.WS.FastOpen || n.WS.Upgrade || len(n.WS.Headers) > 2 {
			return ""
		}
		for key, value := range n.WS.Headers {
			// The in-tree URI reader supplies a random User-Agent as a default.
			if strings.EqualFold(key, "User-Agent") {
				continue
			}
			if !strings.EqualFold(key, "Host") || q.Has("host") {
				return ""
			}
			put("host", value)
		}
		put("path", n.WS.Path)
		if n.WS.Early > 0 {
			q.Set("ed", strconv.Itoa(n.WS.Early))
		}
		put("eh", n.WS.EarlyHeader)
	case "grpc":
		if n.GRPC.Agent != "" {
			return ""
		}
		put("serviceName", n.GRPC.Service)
	default:
		return ""
	}
	q.Set("type", transport)
	packet := n.Packet
	if packet == "" && n.PacketAddr {
		packet = "packet"
	}
	switch packet {
	case "", "xudp":
	case "packet", "none":
		q.Set("packetEncoding", packet)
	default:
		return ""
	}
	if n.Flow != "" {
		if !n.TLS || transport != "tcp" || (n.Flow != "xtls-rprx-vision" && n.Flow != "xtls-rprx-vision-udp443") {
			return ""
		}
		q.Set("flow", n.Flow)
	}
	if n.TLS {
		q.Set("security", "tls")
		if n.SNI != "" && !nodeHost(n.SNI) {
			return ""
		}
		put("sni", n.SNI)
		fp := n.Fingerprint
		if fp == "" {
			fp = fallbackFP
		}
		if fp == "" && n.Reality != nil {
			fp = "chrome"
		}
		put("fp", fp)
		for _, a := range n.ALPN {
			if a == "" || strings.ContainsAny(a, ", \t") {
				return ""
			}
		}
		put("alpn", strings.Join(n.ALPN, ","))
		if opts := n.Reality; opts != nil {
			key, err := base64.RawURLEncoding.DecodeString(opts.Key)
			if err != nil || len(key) != 32 || len(opts.ID) > 16 {
				return ""
			}
			if _, err = hex.DecodeString(opts.ID); err != nil {
				return ""
			}
			q.Set("security", "reality")
			q.Set("pbk", opts.Key)
			put("sid", opts.ID)
			if opts.Hybrid != nil {
				q.Set("support-x25519mlkem768", strconv.FormatBool(*opts.Hybrid))
			}
		}
	} else if n.Reality != nil || n.SNI != "" || len(n.ALPN) > 0 {
		return ""
	}
	for _, values := range q {
		if !cleanNodeField(values[0]) {
			return ""
		}
	}
	// Encode '+' and '#' in names, and spaces as %20, not form-style '+'.
	authority := net.JoinHostPort(n.Host, strconv.FormatUint(port, 10))
	s := "vless://" + id.String() + "@" + authority + "?" + q.Encode() + "#" + url.QueryEscape(n.Name)
	if len(s) > 16384 {
		return ""
	}
	return strings.ReplaceAll(s, "+", "%20")
}

func localNodes(body []byte) ([]yaml.Node, string) {
	body = bytes.TrimSpace(bytes.TrimPrefix(body, []byte{0xef, 0xbb, 0xbf}))
	if len(body) == 0 || len(body) > maxSize || !utf8.Valid(body) || bytes.IndexByte(body, 0) >= 0 {
		return nil, ""
	}
	var doc struct {
		Nodes []yaml.Node `yaml:"proxies"`
		FP    string      `yaml:"global-client-fingerprint"`
	}
	if err := yaml.Unmarshal(body, &doc); err != nil {
		if fixed, ok := copiedClash(body); ok {
			if yaml.Unmarshal(fixed, &doc) != nil {
				return nil, ""
			}
		} else {
			// Text imports can also consist of node URIs or a base64 list.
			if bytes.Contains(body, []byte("proxies:")) || bytes.Contains(body, []byte("proxy-providers:")) {
				return nil, ""
			}
			nodes, err := convert.ConvertsV2Ray(body)
			if err != nil || len(nodes) == 0 || len(nodes) > 5000 {
				return nil, ""
			}
			normalized, err := yaml.Marshal(obj{"proxies": nodes})
			if err != nil || yaml.Unmarshal(normalized, &doc) != nil {
				return nil, ""
			}
		}
	}
	if len(doc.Nodes) > 5000 {
		return nil, ""
	}
	return doc.Nodes, doc.FP
}

// Enumeration returns only names. Credentials are materialized for the
// explicitly chosen node only and never added to status or profile metadata.
func nodeShare(r request, body []byte) obj {
	if r.URL != "" {
		return obj{}
	}
	nodes, fp := localNodes(body)
	names := []string{}
	selected := ""
	seen := map[string]bool{}
	for i := range nodes {
		var n portableNode
		if nodes[i].Decode(&n) != nil || n.Type != "vless" || r.Node != "" && n.Name != r.Node {
			continue
		}
		link := n.link(fp)
		if link == "" {
			continue
		}
		if seen[n.Name] {
			return obj{}
		}
		seen[n.Name] = true
		if r.Node == "" {
			names = append(names, n.Name)
		} else {
			selected = link
		}
	}
	if r.Node == "" {
		return obj{"shareNodes": names}
	}
	if selected == "" {
		return obj{}
	}
	return obj{"url": selected}
}

// Accept exactly one self-contained VLESS URI. An invalid code is never
// treated as a web subscription, an import wrapper, or a multi-node payload.
func nodeQR(body []byte) obj {
	if len(body) > 16384 || !bytes.HasPrefix(body, []byte("vless://")) {
		return obj{}
	}
	raw := string(body)
	if !cleanNodeField(raw) || strings.ContainsAny(raw, "\\<>\"") || strings.ContainsFunc(raw, unicode.IsSpace) {
		return obj{}
	}
	u, err := url.Parse(raw)
	if err != nil || u.User == nil || u.Path != "" || u.Port() == "" || !nodeHost(u.Hostname()) || !cleanNodeField(u.Fragment) {
		return obj{}
	}
	if _, pwd := u.User.Password(); pwd {
		return obj{}
	}
	query, err := url.ParseQuery(u.RawQuery)
	if err != nil {
		return obj{}
	}
	for key, v := range query {
		if len(v) != 1 || !cleanNodeField(v[0]) {
			return obj{}
		}
		switch key {
		case "type", "security", "encryption", "flow", "sni", "fp", "alpn", "pbk", "sid", "support-x25519mlkem768", "packetEncoding", "host", "path", "ed", "eh", "serviceName":
		case "headerType":
			if v[0] != "none" {
				return obj{}
			}
		case "spx":
			if v[0] != "" && v[0] != "/" {
				return obj{}
			}
		default:
			return obj{}
		}
	}
	switch query.Get("security") {
	case "", "none", "tls":
		if query.Has("pbk") || query.Has("sid") {
			return obj{}
		}
	case "reality":
		if query.Get("pbk") == "" {
			return obj{}
		}
	default:
		return obj{}
	}
	if strings.TrimSpace(u.Fragment) == "" {
		u.Fragment = u.Host
		raw = u.String()
	}
	nodes, err := convert.ConvertsV2Ray([]byte(raw))
	if err != nil || len(nodes) != 1 {
		return obj{}
	}
	n := nodes[0]
	if n["server"] != u.Hostname() || n["uuid"] != u.User.Username() || n["name"] != u.Fragment {
		return obj{}
	}
	b, err := yaml.Marshal(n)
	var projected portableNode
	if err != nil || yaml.Unmarshal(b, &projected) != nil || projected.link("") == "" {
		return obj{}
	}
	return obj{"name": u.Fragment, "endpoint": u.Host, "url": raw}
}
