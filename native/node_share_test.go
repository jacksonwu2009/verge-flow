//go:build !android && !ios

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"encoding/base64"
	"fmt"
	"net/url"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/common/convert"
)

// RFC 7748 test-vector public key. Documentation addresses and test IDs only.
const nodeSample = `proxies:
  - name: "测试中继 + / #1"
    type: vless
    server: 192.0.2.18
    port: 443
    uuid: 00000000-0000-4000-8000-000000000001
    cipher: auto
    tls: true
    flow: xtls-rprx-vision
    servername: edge.example
    network: tcp
    reality-opts:
      public-key: hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo
      short-id: "00001234"
    client-fingerprint: chrome
  - name: "Relay • IPv6"
    type: vless
    server: "2001:db8::7"
    port: "8443"
    uuid: 00000000-0000-4000-8000-000000000002
    tls: true
    servername: relay.example
    alpn: [h2, http/1.1]
    client-fingerprint: firefox
  - {name: Extra, type: http, server: other.example, port: 8888}
dns:
  enable: true
  nameserver: [192.0.2.10]
proxy-groups:
  - name: Routing
    type: select
    proxies: [DIRECT, "Relay • IPv6"]
rules:
  - DOMAIN-SUFFIX,dont-share.example,DIRECT
  - MATCH,Routing
`

func TestNodeShare(t *testing.T) {
	b := nodeSample
	preview := run(t, request{Op: "inspect"}, b)
	if preview["nodes"] != float64(3) || preview["url"] != nil || preview["shareNodes"] != nil {
		t.Fatal("node links in metadata")
	}
	choices := run(t, request{Op: "nodeShare"}, b)
	if fmt.Sprint(choices["shareNodes"]) != "[测试中继 + / #1 Relay • IPv6]" || len(choices) != 1 {
		t.Fatalf("node enumeration %+v", choices)
	}
	for i, name := range []string{"测试中继 + / #1", "Relay • IPv6"} {
		reply := run(t, request{Op: "nodeShare", Node: name}, b)
		raw, ok := reply["url"].(string)
		if !ok || !strings.HasPrefix(raw, "vless://") || len(reply) != 1 {
			t.Fatal("no link")
		}
		if strings.Contains(raw, "Routing") || strings.Contains(raw, "192.0.2.10") || strings.Contains(raw, "dont-share") || strings.Contains(raw, "other.example") {
			t.Fatal("shared profile data")
		}
		u, err := url.Parse(raw)
		if err != nil || u.Fragment != name {
			t.Fatal("fragment")
		}
		decoded, err := convert.ConvertsV2Ray([]byte(raw))
		if err != nil || len(decoded) != 1 || decoded[0]["name"] != name {
			t.Fatal("not a single portable node")
		}
		v := decoded[0]
		if i == 0 {
			if u.Host != "192.0.2.18:443" || u.Query().Get("security") != "reality" || strings.Contains(raw, "000000000002") || strings.ContainsAny(raw, "+ ") {
				t.Fatal("wrong node")
			}
			for k, want := range map[string]string{"network": "tcp", "flow": "xtls-rprx-vision", "servername": "edge.example", "client-fingerprint": "chrome", "tls": "true", "encryption": "none", "type": "vless", "uuid": "00000000-0000-4000-8000-000000000001"} {
				if fmt.Sprint(v[k]) != want {
					t.Fatal("roundtrip mismatch: " + k)
				}
			}
			r := v["reality-opts"].(obj)
			if r["short-id"] != "00001234" || r["public-key"] != "hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo" {
				t.Fatal("REALITY")
			}
		} else if u.Host != "[2001:db8::7]:8443" || u.Query().Get("security") != "tls" || u.Query().Get("alpn") != "h2,http/1.1" || u.Query().Get("fp") != "firefox" || strings.Contains(raw, "000000000001") || strings.Contains(raw, "pbk=") {
			t.Fatal("TLS IPv6")
		}
		scan := run(t, request{Op: "nodeQR"}, raw)
		if scan["url"] != raw || scan["name"] != name || scan["endpoint"] != u.Host {
			t.Fatal("scan did not match")
		}
		again := run(t, request{Op: "inspect"}, raw)
		if again["nodes"] != float64(1) || again["ruleCount"] != float64(1) {
			t.Fatal("import")
		}
		for _, body := range []string{raw, base64.StdEncoding.EncodeToString([]byte(raw))} {
			if run(t, request{Op: "nodeShare", Node: name}, body)["url"] != raw {
				t.Fatal("local text re-export")
			}
		}
	}
	if len(run(t, request{Op: "nodeShare", URL: "https://example.invalid/", Node: "Relay • IPv6"}, b)) != 0 {
		t.Fatal("remote subscription")
	}
	for _, other := range []string{"Routing", "Extra", "Nonexistent"} {
		if len(run(t, request{Op: "nodeShare", Node: other}, b)) != 0 {
			t.Fatal("wrong target")
		}
	}
}

func TestNodeShareInputs(t *testing.T) {
	label := "测试中继 + / #1"
	r := request{Op: "nodeShare", Node: label}
	if link := run(t, r, strings.Replace(nodeSample, `"00001234"`, "00001234", 1))["url"]; !strings.Contains(fmt.Sprint(link), "sid=00001234") {
		t.Fatal("numeric-looking short ID")
	}
	for _, pair := range [][2]string{
		{"network: tcp", "network: xhttp"}, {"00001234", "12345"}, {"tls: true", "tls: false"},
		{"server: 192.0.2.18", "server: bad.example@evil.example"}, {"flow: xtls-rprx-vision", "flow: invalid"},
		{"hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo", "invalid"}, {"port: 443", "port: 65536"},
		{"cipher: auto", "skip-cert-verify: true"}, {"cipher: auto", "private-key: DO_NOT_EXPORT"},
		{"cipher: auto", "dialer-proxy: Secret"}, {"00000000-0000-4000-8000-000000000001", "bad-uuid"},
		{"Relay • IPv6", label},
	} {
		if len(run(t, r, strings.Replace(nodeSample, pair[0], pair[1], 1))) != 0 {
			t.Fatal("accepted unsupported", pair[0])
		}
	}
	for _, b := range []string{"", "rules: [MATCH,DIRECT]", "proxies: []", "http://example.invalid/", "proxies: [", "proxy-providers:\n  outside: {type: http, url: https://example.invalid/test}"} {
		if len(run(t, r, b)) != 0 {
			t.Fatal("unexpected export")
		}
	}
}

func TestNodeScanBoundary(t *testing.T) {
	const base = "vless://00000000-0000-4000-8000-000000000009@node.example:443"
	for _, q := range []string{"", "?type=tcp&security=none#NoTLS", "?type=grpc&serviceName=api%2Fone&security=tls#RPC", "?type=ws&host=www.example&path=%2Fchat%3Fx%3D%2523&security=tls#Socket"} {
		info := run(t, request{Op: "nodeQR"}, base+q)
		if info["name"] == nil || info["endpoint"] != "node.example:443" {
			t.Fatal("valid URI", q)
		}
		link := info["url"].(string)
		if run(t, request{Op: "inspect"}, link)["nodes"] != float64(1) {
			t.Fatal("not importable")
		}
		out := run(t, request{Op: "nodeShare", Node: info["name"].(string)}, link)
		if out["url"] == nil {
			t.Fatal("not exportable")
		}
		u, _ := url.Parse(link)
		v, _ := url.Parse(out["url"].(string))
		for k := range u.Query() {
			if u.Query().Get(k) != v.Query().Get(k) {
				t.Fatal("changed", k)
			}
		}
	}
	for _, bad := range []string{"", "https://example.invalid", "vmess://foo", "vless://bad@host:443#A", base + "\n" + base, base + "#%0Aevil", base + "#%E2%80%AEevil", base + "#%zz", base + "?type=ws&type=tcp", base + "?security=reality", base + "?security=tls&allowInsecure=1", base + "?encryption=unknown", base + "?type=kcp", base + "/path", base + "?sni=%0D%0A", base + "#" + strings.Repeat("x", 16385), strings.Replace(base, "443", "0", 1), strings.Replace(base, "@", "%3Abad@", 1)} {
		if len(run(t, request{Op: "nodeQR"}, bad)) != 0 {
			t.Fatal("accepted invalid payload")
		}
	}
}
