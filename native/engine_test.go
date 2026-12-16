//go:build !android && !ios

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

const fixture = `mixed-port: 7890
allow-lan: true
external-controller: 0.0.0.0:9898
external-ui: web
tun: { enable: true, auto-route: true }
ntp: { enable: true }
hosts:
  "flow.test": 192.0.2.25
dns:
  enable: true
  use-hosts: true
  listen: 0.0.0.0:1253
  nameserver: ["127.0.0.1:9"]
  default-nameserver: [127.0.0.1]
  enhanced-mode: redir-host
proxies:
  - {name: "蓝线 ✦", type: http, server: 127.0.0.1, port: %d}
  - {name: "绿线 🌿", type: http, server: 127.0.0.1, port: %d}
proxy-groups:
  - {name: 出口, type: select, proxies: ["蓝线 ✦", "绿线 🌿"]}
rules:
  - IP-CIDR,192.0.2.1/32,出口,no-resolve
  - MATCH,REJECT
`

func TestMain(m *testing.M) {
	dir, err := os.MkdirTemp("", "flowtest-")
	if err != nil {
		panic(err)
	}
	if err = ensureHome(dir); err != nil {
		panic(err)
	}
	code := m.Run()
	stop()
	os.RemoveAll(dir)
	os.Exit(code)
}
func run(t *testing.T, r request, b string) obj {
	t.Helper()
	data, _ := json.Marshal(r)
	var v obj
	reply := callWithFD(data, []byte(b), -1)
	if e := json.Unmarshal(reply, &v); e != nil {
		t.Fatal(e)
	}
	if err, ok := v["error"]; ok {
		t.Fatalf("%s: %v", r.Op, err)
	}
	return v
}
func TestDecode(t *testing.T) {
	r := request{Op: "inspect", URL: "https://example.invalid/private", Interval: "12", Usage: "upload=4; download=15; total=900; expire=200", Extra: "DOMAIN,flow.test,DIRECT"}
	b := fmt.Sprintf(fixture, 12001, 12002)
	p, err := decode(r, []byte(b))
	if err != nil {
		t.Fatal(err)
	}
	c := p.raw
	if c.MixedPort != 0 || c.AllowLan || c.ExternalController != "" || c.Tun.Enable || c.DNS.Listen != "" || c.NTP.Enable || c.Rule[0] != r.Extra {
		t.Fatal("desktop integration was not disabled")
	}
	got := run(t, r, b)
	if got["interval"] != float64(720) || got["download"] != float64(15) || got["name"] != "" || got["nodes"] != float64(2) {
		t.Fatalf("metadata %v", got)
	}
	if !strings.Contains(fmt.Sprint(got["groups"]), "绿线 🌿") {
		t.Fatal(got)
	}
	for _, bad := range []string{"", "proxies: [", "proxies: []", "proxies: [{name: v, type: NOPE}]", "proxy-providers:\n  a: {type: file, path: /etc/passwd}"} {
		if _, err := parse(r, []byte(bad)); err == nil {
			t.Fatalf("accepted %q", bad)
		}
	}
	if v := run(t, request{Op: "link", URL: "clash-verge://install-config?name=Flow&url=https%3A%2F%2Fexample.invalid%2Fprofile%3Ft%3D1"}, ""); v["url"] != "https://example.invalid/profile?t=1" || v["name"] != "Flow" {
		t.Fatal(v)
	}
	if _, err := metadata(request{URL: "clash://install-config?url=file:///tmp/bad"}, nil); err == nil {
		t.Fatal("file url")
	}
}
func TestAutoGroupAndShare(t *testing.T) {
	for _, s := range []string{"proxies:\n  - {name: A, type: http, server: 127.0.0.1, port: 1234}", "trojan://test-only@example.invalid:443#A"} {
		m := run(t, request{Op: "inspect"}, s)
		if m["nodes"] != float64(1) || !strings.Contains(fmt.Sprint(m["groups"]), "节点选择") || !strings.Contains(fmt.Sprint(m["groups"]), "generated:true") {
			t.Fatal(m)
		}
		if v := run(t, request{Op: "rules"}, s); fmt.Sprint(v["rules"]) != "[MATCH,节点选择]" {
			t.Fatal(v)
		}
	}
}
func startMock(t *testing.T, name string, hits *atomic.Int32) int {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.Method == "CONNECT" {
			c, b, e := w.(http.Hijacker).Hijack()
			if e != nil {
				return
			}
			defer c.Close()
			c.SetDeadline(time.Now().Add(4 * time.Second))
			io.WriteString(c, "HTTP/1.1 200 Connection Established\r\n\r\n")
			if _, err := http.ReadRequest(bufio.NewReader(b)); err != nil {
				return
			}
			fmt.Fprintf(c, "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s", len(name), name)
		} else {
			w.WriteHeader(204)
		}
	}))
	t.Cleanup(s.Close)
	return s.Listener.Addr().(*net.TCPAddr).Port
}
func TestLifecycle(t *testing.T) {
	var a, b atomic.Int32
	doc := fmt.Sprintf(fixture, startMock(t, "a", &a), startMock(t, "b", &b))
	defer stop()
	for i := 0; i < 5; i++ {
		run(t, request{Op: "activate"}, doc)
		run(t, request{Op: "attach"}, "")
		run(t, request{Op: "select", Group: "出口", Node: "绿线 🌿"}, "")
		if !strings.Contains(fmt.Sprint(run(t, request{Op: "groups"}, "")["groups"]), "now:绿线") {
			t.Fatal("selection lost")
		}
		for _, mode := range []string{"global", "direct", "rule"} {
			if got := run(t, request{Op: "mode", Mode: mode}, "")["mode"]; got != mode {
				t.Fatal(got)
			}
		}
		if i == 0 {
			v := run(t, request{Op: "test", Group: "出口", TestURL: "http://192.0.2.1:8080/test"}, "")
			if a.Load() == 0 || b.Load() == 0 || strings.Contains(fmt.Sprint(v["delays"]), ":-1") {
				t.Fatal(v)
			}
		}
		run(t, request{Op: "stop"}, "")
		if flow.Load() != nil || run(t, request{Op: "status"}, "")["running"] != false {
			t.Fatal("flow left running")
		}
	}
}
func checksum(b []byte) uint16 {
	var n uint32
	for len(b) > 1 {
		n += uint32(binary.BigEndian.Uint16(b))
		b = b[2:]
	}
	if len(b) > 0 {
		n += uint32(b[0]) << 8
	}
	for n>>16 > 0 {
		n = n>>16 + n&0xffff
	}
	return ^uint16(n)
}
func ipv4(proto byte, dst []byte, payload []byte) []byte {
	p := make([]byte, 20+len(payload))
	p[0] = 0x45
	p[8] = 64
	p[9] = proto
	binary.BigEndian.PutUint16(p[2:], uint16(len(p)))
	copy(p[12:16], []byte{172, 29, 18, 1})
	copy(p[16:20], dst)
	binary.BigEndian.PutUint16(p[10:], checksum(p[:20]))
	copy(p[20:], payload)
	return p
}
func readFrame(t *testing.T, proto byte) []byte {
	t.Helper()
	p := make([]byte, 65535)
	for end := time.Now().Add(4 * time.Second); time.Now().Before(end); {
		if n := pullPacket(p, false); n > 20 && p[9] == proto {
			return p[:n]
		}
		time.Sleep(time.Millisecond * 4)
	}
	t.Fatal("packet read timeout")
	return nil
}
func TestPacketFlowDNS(t *testing.T) {
	defer stop()
	run(t, request{Op: "activate"}, fmt.Sprintf(fixture, 12001, 12002))
	run(t, request{Op: "attach"}, "")
	host, _ := dnsmessage.NewName("flow.test.")
	query := dnsmessage.Message{Header: dnsmessage.Header{ID: 0x76f1, RecursionDesired: true}, Questions: []dnsmessage.Question{{Name: host, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}}}
	q, _ := query.Pack()
	udp := make([]byte, 8+len(q))
	binary.BigEndian.PutUint16(udp, 55121)
	binary.BigEndian.PutUint16(udp[2:], 53)
	binary.BigEndian.PutUint16(udp[4:], uint16(len(udp)))
	copy(udp[8:], q)
	if pushPacket(ipv4(17, []byte{172, 29, 18, 2}, udp)) != 1 {
		t.Fatal("inject")
	}
	p := readFrame(t, 17)
	var answer dnsmessage.Message
	if err := answer.Unpack(p[28:]); err != nil || len(answer.Answers) == 0 || answer.ID != query.ID {
		t.Fatalf("dns %v %+v", err, answer)
	}
	if a, ok := answer.Answers[0].Body.(*dnsmessage.AResource); !ok || a.A != [4]byte{192, 0, 2, 25} {
		t.Fatal("wrong DNS address")
	}
}

// Feed the same raw IP interface that the Network Extension uses on iOS.
// The two loopback peers never connect onward. A response can only come from the selected policy.
func TestPacketFlowTCP(t *testing.T) {
	var a, b atomic.Int32
	defer stop()
	doc := fmt.Sprintf(fixture, startMock(t, "violet", &a), startMock(t, "mint", &b))
	run(t, request{Op: "activate"}, doc)
	run(t, request{Op: "attach"}, "")
	for i, name := range []string{"violet", "mint"} {
		if i == 1 {
			run(t, request{Op: "select", Group: "出口", Node: "绿线 🌿"}, "")
		}
		src := uint16(48200 + i)
		seq, ack := uint32(123456), uint32(0)
		send := func(flags byte, data string) {
			tcp := make([]byte, 20+len(data))
			binary.BigEndian.PutUint16(tcp, src)
			binary.BigEndian.PutUint16(tcp[2:], 8080)
			binary.BigEndian.PutUint32(tcp[4:], seq)
			binary.BigEndian.PutUint32(tcp[8:], ack)
			tcp[12] = 5 << 4
			tcp[13] = flags
			tcp[14] = 0x77
			copy(tcp[20:], data)
			dst := []byte{192, 0, 2, 1}
			pseudo := []byte{172, 29, 18, 1, 192, 0, 2, 1, 0, 6, byte(len(tcp) >> 8), byte(len(tcp))}
			binary.BigEndian.PutUint16(tcp[16:], checksum(append(pseudo, tcp...)))
			if pushPacket(ipv4(6, dst, tcp)) != 1 {
				t.Fatal("TCP input was rejected")
			}
		}
		send(2, "")
		var p []byte
		for {
			p = readFrame(t, 6)
			if binary.BigEndian.Uint16(p[22:]) == src {
				break
			}
		}
		if p[33]&0x12 != 0x12 {
			t.Fatalf("expected SYN-ACK got %x", p[33])
		}
		ack = binary.BigEndian.Uint32(p[24:]) + 1
		seq++
		send(16, "")
		text := "GET /flow HTTP/1.1\r\nHost: flow.test\r\nConnection: close\r\n\r\n"
		send(24, text)
		seq += uint32(len(text))
		result := ""
		for tries := 0; tries < 12 && !strings.Contains(result, name); tries++ {
			p = readFrame(t, 6)
			if binary.BigEndian.Uint16(p[22:]) != src {
				continue
			}
			payload := p[20+int(p[32]>>4)*4:]
			if len(payload) > 0 {
				result += string(payload)
				ack = binary.BigEndian.Uint32(p[24:]) + uint32(len(payload))
				send(16, "")
			}
			if p[33]&5 != 0 {
				break
			}
		}
		if !strings.Contains(result, name) {
			t.Fatalf("did not receive %s, got %q", name, result)
		}
		send(20, "")
	}
	if a.Load() != 1 || b.Load() != 1 {
		t.Fatalf("A=%d B=%d", a.Load(), b.Load())
	}
	v := run(t, request{Op: "status"}, "")
	if v["upload"].(float64) == 0 || v["download"].(float64) == 0 {
		t.Fatal(v)
	}
}

func TestBundledGeoAndYAMLAnchors(t *testing.T) {
	for _, name := range []string{"geoip.metadb", "GeoSite.dat"} {
		b, e := os.ReadFile("../resources/" + name + ".lzma")
		if e != nil {
			t.Fatal(e)
		}
		if _, e = handle(request{Op: "bundledRules", Home: home, ID: name}, b, -1); e != nil {
			t.Fatal(e)
		}
	}
	doc := `base: &node
  type: http
  server: 127.0.0.1
  port: 1234
proxies:
  - <<: *node
    name: alpha
proxy-groups:
  - name: Routes
    type: select
    proxies: [alpha, DIRECT]
rules:
  - GEOSITE,cn,DIRECT
  - GEOIP,CN,DIRECT,no-resolve
  - MATCH,Routes
`
	m := run(t, request{Op: "inspect"}, doc)
	if m["ruleCount"] != float64(3) || m["nodes"] != float64(1) {
		t.Fatal(m)
	}
}
func TestRemoteProvider(t *testing.T) {
	var gets atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gets.Add(1)
		if r.URL.Path == "/rules" {
			fmt.Fprint(w, "payload:\n  - '+.example.com'\n")
		} else {
			fmt.Fprint(w, "proxies:\n  - { name: Remote01, server: 127.0.0.1, port: 1129, type: http }\n")
		}
	}))
	defer server.Close()
	doc := fmt.Sprintf(`proxy-providers:
  sub:
    type: http
    url: %s/proxies
    path: ../../user
    interval: 86400
rule-providers:
  domains:
    type: http
    behavior: domain
    format: yaml
    url: %s/rules
    interval: 86400
proxy-groups:
  - name: FromProvider
    type: select
    use: [sub]
rules:
  - RULE-SET,domains,FromProvider
  - MATCH,REJECT
`, server.URL, server.URL)
	defer stop()
	p, e := decode(request{Op: "inspect"}, []byte(doc))
	if e != nil {
		t.Fatal(e)
	}
	if strings.Contains(fmt.Sprint(p.raw.ProxyProvider["sub"]["path"]), "..") {
		t.Fatal("unsafe provider path")
	}
	preview := run(t, request{Op: "inspect"}, doc)
	first := preview["groups"].([]any)[0].(map[string]any)
	if len(first["items"].([]any)) > 0 || first["now"] != "" {
		t.Fatalf("unloaded provider exposed a fallback: %v", first)
	}
	if gets.Load() != 0 {
		t.Error("validation unexpectedly contacted provider")
	}
	m := run(t, request{Op: "activate"}, doc)
	if m["nodes"] != float64(1) || !strings.Contains(fmt.Sprint(m["groups"]), "Remote01") || gets.Load() != 2 {
		t.Fatalf("response=%v requests=%d", m, gets.Load())
	}
}
func TestEmptyGroupFallback(t *testing.T) {
	doc := `proxies:
  - {name: test, type: http, server: 127.0.0.1, port: 8080}
proxy-groups:
  - name: filtered
    type: select
    proxies: [test]
    exclude-filter: ".*"
rules:
  - MATCH,filtered
`
	for _, fallback := range []string{"REJECT", "DIRECT"} {
		input := doc
		if fallback == "DIRECT" {
			input = strings.Replace(doc, "    type: select", "    type: select\n    empty-fallback: DIRECT", 1)
		}
		p, err := parse(request{Op: "activate"}, []byte(input))
		if err != nil {
			t.Fatal(err)
		}
		want := p.config.Proxies["filtered"].Adapter().(group).Now()
		p.close()
		if want != fallback {
			t.Fatalf("empty fallback got %s, expected %s", want, fallback)
		}
	}
}
func TestMixedSubscriptionsAndPrivacy(t *testing.T) {
	doc := `proxies:
  - name: private1
    type: ss
    server: 127.0.0.1
    port: 2112
    cipher: aes-128-gcm
    password: LOCAL-TEST-ONLY
    udp: true
  - { name: private2, type: socks5, server: 127.0.0.1, port: 12055 }
proxy-groups:
  - name: Primary
    type: select
    proxies: [Auto, private1, private2, DIRECT]
  - name: Auto
    type: url-test
    proxies: [private1, private2]
    url: http://127.0.0.1:9
    interval: 600
rules:
  - MATCH,Primary
`
	req := request{Op: "inspect", Selected: map[string]string{"Primary": "private2"}}
	m := run(t, req, doc)
	if !strings.Contains(fmt.Sprint(m["groups"]), "now:private2") || strings.Contains(fmt.Sprint(m), "LOCAL-TEST-ONLY") {
		t.Fatal("selection/privacy")
	}
	data, _ := json.Marshal(req)
	bad := strings.ReplaceAll(doc, "aes-128-gcm", "bad-algorithm")
	output := string(callWithFD(data, []byte(bad), -1))
	if !strings.Contains(output, "error") || strings.Contains(output, "LOCAL-TEST-ONLY") {
		t.Fatal(output)
	}
	if qualifiedDNS("http://test.invalid/") || !qualifiedDNS("https://dns.example.org/dns-query") || !qualifiedDNS("2001:db8::1") {
		t.Fatal("dns validation")
	}
}

func TestConcurrentSelection(t *testing.T) {
	p, err := parse(request{Op: "preview"}, []byte(fmt.Sprintf(fixture, 12001, 12002)))
	if err != nil {
		t.Fatal(err)
	}
	defer p.close()
	g := p.config.Proxies["出口"].Adapter().(group)
	done := make(chan struct{})
	go func() {
		defer close(done)
		for i := 0; i < 500; i++ {
			name := "蓝线 ✦"
			if i%2 == 0 {
				name = "绿线 🌿"
			}
			if e := p.choose("出口", name); e != nil {
				t.Error(e)
				return
			}
		}
	}()
	for i := 0; i < 600; i++ {
		if n := g.Now(); n != "蓝线 ✦" && n != "绿线 🌿" {
			t.Errorf("unexpected node %q", n)
		}
	}
	<-done
}

func TestRuleSnapshotFailureIsAtomic(t *testing.T) {
	dir := t.TempDir()
	for name := range builtinRules {
		f := dir + "/" + name
		packed, err := os.ReadFile("../resources/" + name + ".lzma")
		if err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(f, []byte("keep"), 0600); err != nil {
			t.Fatal(err)
		}
		if installRules(dir, "../"+name, packed) == nil {
			t.Fatal("path traversal")
		}
		if installRules(dir, name, packed[:len(packed)/2]) == nil {
			t.Fatal("accepted partial asset")
		}
		if installRules(dir, name, make([]byte, 3<<20+1)) == nil {
			t.Fatal("accepted oversized asset")
		}
		if data, _ := os.ReadFile(f); string(data) != "keep" {
			t.Fatal("overwrote previous copy")
		}
	}
	if items, err := os.ReadDir(dir); err != nil || len(items) != len(builtinRules) {
		t.Fatal("leaked partial database")
	}
}

func TestExistingGroupNameIsNotTranslated(t *testing.T) {
	doc := "proxies: []\nproxy-groups:\n  - {name: 节点选择, type: select, proxies: [DIRECT]}\nrules:\n  - MATCH,节点选择"
	got := run(t, request{Op: "inspect"}, doc)
	if strings.Contains(fmt.Sprint(got["groups"]), "generated:true") {
		t.Fatal("user-defined group marked for translation")
	}
}
