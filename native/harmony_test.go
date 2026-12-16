//go:build harmonytest && !android && !ios

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
	"golang.org/x/sys/unix"
)

func hr(t *testing.T, req obj, body []byte, fd int) obj {
	t.Helper()
	data, _ := json.Marshal(req)
	b := hCall(data, body, fd)
	var out obj
	if json.Unmarshal(b, &out) != nil {
		t.Fatal("invalid JSON response")
	}
	return out
}
func okH(t *testing.T, req obj, body []byte, fd int) obj {
	t.Helper()
	out := hr(t, req, body, fd)
	if out["error"] != nil {
		t.Fatalf("%s: %s", req["op"], out["error"])
	}
	return out
}

func TestHarmonyKeyAndAtomicFiles(t *testing.T) {
	dir := t.TempDir()
	key := base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{7}, 32))
	id := "4a7b321c-115d-48b7-912a-94ce8d3abfc1"
	msg := []byte("订阅配置 demo-very-private")
	q := obj{"op": "save", "id": id, "key": key, "home": dir}
	okH(t, q, msg, -1)
	path := filepath.Join(dir, "vault", id)
	a, _ := os.ReadFile(path)
	if len(a) < len(msg)+28 || bytes.Contains(a, msg) {
		t.Fatal("plaintext or invalid size")
	}
	okH(t, q, msg, -1)
	b, _ := os.ReadFile(path)
	if bytes.Equal(a, b) {
		t.Fatal("nonce reuse")
	}
	q["op"] = "read"
	if okH(t, q, nil, -1)["data"] != base64.StdEncoding.EncodeToString(msg) {
		t.Fatal("read")
	}
	b[len(b)-1] ^= 1
	os.WriteFile(path, b, 0600)
	if hr(t, q, nil, -1)["error"] != "decrypt_failed" {
		t.Fatal("tamper")
	}
	q["id"] = "../test"
	if hr(t, q, nil, -1)["error"] != "locked" {
		t.Fatal("name validation")
	}
	q["id"] = id
	q["op"] = "discard"
	okH(t, q, nil, -1)
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatal("discard")
	}
}

func TestHarmonyImport(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/ok", func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Cache-Control") != "no-cache" || !strings.Contains(r.UserAgent(), "HarmonyOS") {
			t.Error("request metadata")
		}
		w.Header().Set("Profile-Update-Interval", "12")
		w.Header().Set("Content-Disposition", "attachment; filename=Lab.yaml")
		w.Header().Set("Subscription-Userinfo", "upload=12; download=34; total=987654; expire=1980000000")
		fmt.Fprintf(w, fixture, 1001, 2002)
	})
	mux.HandleFunc("/denied", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("CF-Cache-Status", "HIT")
		http.Error(w, "invalid token example-private", 403)
	})
	mux.HandleFunc("/html", func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "<!DOCTYPE html><html>") })
	mux.HandleFunc("/huge", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", fmt.Sprint(maxSize+1))
		w.WriteHeader(200)
	})
	mux.HandleFunc("/loop", func(w http.ResponseWriter, r *http.Request) { http.Redirect(w, r, "/loop", 307) })
	server := httptest.NewServer(mux)
	defer server.Close()
	address := server.URL + "/ok?flag=example-private"
	source := okH(t, obj{"op": "download", "url": address}, nil, -1)
	body, err := base64.StdEncoding.DecodeString(source["data"].(string))
	if err != nil {
		t.Fatal(err)
	}
	info := okH(t, obj{"op": "inspect", "url": address, "usage": source["usage"], "interval": source["intervalText"], "disposition": source["disposition"]}, body, -1)
	if info["nodes"] != float64(2) || info["total"] != float64(987654) || info["upload"] != float64(12) || info["name"] != "Lab.yaml" {
		t.Fatal(info)
	}
	for path, code := range map[string]string{"/html": "web_page", "/denied": "token_rejected", "/huge": "too_large", "/absent": "not_found", "/loop": "redirect"} {
		result := hr(t, obj{"op": "download", "url": server.URL + path + "?flag=example-private"}, nil, -1)
		if result["error"] != code || strings.Contains(fmt.Sprint(result), "example-private") {
			t.Fatalf("%s: %v", path, result)
		}
		if path == "/denied" && (result["http"] != float64(403) || result["cached"] != true) {
			t.Fatal("403")
		}
	}
}

func TestHarmonyTunnel(t *testing.T) {
	for i := 0; i < 3; i++ {
		func() {
			defer stop()
			fd, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_DGRAM, 0)
			if err != nil {
				t.Fatal(err)
			}
			f := os.NewFile(uintptr(fd[0]), "datagrams")
			conn, err := net.FileConn(f)
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			defer f.Close()
			run(t, request{Op: "activate", IPv6: i%2 == 1}, fmt.Sprintf(fixture, 12001, 12002))
			result := okH(t, obj{"op": "attach"}, nil, fd[1])
			unix.Close(fd[1])
			if result["running"] != true {
				t.Fatal("not running")
			}
			remote := obj{"home": home, "op": "status", "remote": true}
			if okH(t, remote, nil, -1)["running"] != true {
				t.Fatal("remote status")
			}
			remote["op"] = "select"
			remote["group"] = "出口"
			remote["node"] = "绿线 🌿"
			group := okH(t, remote, nil, -1)["groups"].([]any)[0].(map[string]any)
			if group["now"] != "绿线 🌿" {
				t.Fatal("switch")
			}
			remote["op"] = "stop"
			if hr(t, remote, nil, -1)["error"] != "unsupported" {
				t.Fatal("disallowed command")
			}
			host, _ := dnsmessage.NewName("flow.test.")
			query := dnsmessage.Message{Header: dnsmessage.Header{ID: 0x1234, RecursionDesired: true}, Questions: []dnsmessage.Question{{Name: host, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}}}
			q, _ := query.Pack()
			udp := make([]byte, len(q)+8)
			binary.BigEndian.PutUint16(udp, 54491)
			binary.BigEndian.PutUint16(udp[2:], 53)
			binary.BigEndian.PutUint16(udp[4:], uint16(len(udp)))
			copy(udp[8:], q)
			conn.SetDeadline(time.Now().Add(8 * time.Second))
			if _, e := conn.Write(ipv4(17, []byte{172, 29, 18, 2}, udp)); e != nil {
				t.Fatal(e)
			}
			frame := make([]byte, 2048)
			n, e := conn.Read(frame)
			if e != nil || n < 28 {
				t.Fatal("TUN read", e)
			}
			var answer dnsmessage.Message
			if answer.Unpack(frame[28:n]) != nil || answer.ID != query.ID || len(answer.Answers) == 0 {
				t.Fatal("bad DNS")
			}
			a, ok := answer.Answers[0].Body.(*dnsmessage.AResource)
			if !ok || a.A != [4]byte{192, 0, 2, 25} {
				t.Fatal("unexpected DNS answer")
			}
			okH(t, obj{"op": "stop"}, nil, -1)
			if hr(t, obj{"home": home, "op": "status", "remote": true}, nil, -1)["error"] != "offline" {
				t.Fatal("stale listener")
			}
		}()
	}
}

func TestHarmonyVLESSShare(t *testing.T) {
	body := []byte(nodeSample)
	choices := okH(t, obj{"op": "nodeShare"}, body, -1)
	names, ok := choices["shareNodes"].([]any)
	if !ok || len(names) != 2 || names[0] != "测试中继 + / #1" || names[1] != "Relay • IPv6" || choices["url"] != nil {
		t.Fatal("expected two local VLESS names only")
	}
	for i, name := range names {
		share := okH(t, obj{"op": "nodeShare", "node": name}, body, -1)
		raw, _ := share["url"].(string)
		if !strings.HasPrefix(raw, "vless://") || strings.Contains(raw, "dont-share") || strings.Contains(raw, "Routing") || strings.Contains(raw, "192.0.2.10") {
			t.Fatal("invalid or excessive export data")
		}
		parsed := okH(t, obj{"op": "nodeQR"}, []byte(raw), -1)
		if parsed["url"] != raw || parsed["name"] != name || parsed["endpoint"] != []string{"192.0.2.18:443", "[2001:db8::7]:8443"}[i] {
			t.Fatal("link mismatch after QR validation")
		}
	}
	if okH(t, obj{"op": "nodeShare", "url": "https://example.invalid", "node": names[0]}, body, -1)["url"] != nil {
		t.Fatal("remote subscriptions must not be shared as nodes")
	}
}
