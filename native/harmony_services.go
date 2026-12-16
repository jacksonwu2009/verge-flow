//go:build ohos || harmonytest

// SPDX-License-Identifier: GPL-3.0-only
package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
	"unsafe"
)

// This API is local to the application. Only an explicit subset of commands
// is also available to the main ability over the sandboxed control socket.
type hRequest struct {
	request
	Remote bool
	Key    string
	Start  int64
}

var hNames = regexp.MustCompile("^(index|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$")
var prepareHarmony func(string) error
var hOffline = []byte(`{"error":"offline"}`)

func init() {
	// HarmonyOS supplies one PEM bundle. Never disable certificate checks.
	if _, err := os.Stat("/etc/ssl/certs/cacert.pem"); err == nil {
		os.Setenv("SSL_CERT_FILE", "/etc/ssl/certs/cacert.pem")
	}
}

func hJSON(o obj) []byte {
	b, err := json.Marshal(o)
	if err != nil {
		return []byte(`{"error":"failed"}`)
	}
	return b
}
func hErr(k string) []byte { return hJSON(obj{"error": k}) }

//export VFHarmony
func VFHarmony(data *C.char, size C.int, body *C.char, n C.int, fd C.int) (out *C.char) {
	defer func() {
		if recover() != nil {
			out = C.CString(`{"error":"failed"}`)
		}
	}()
	if data == nil || size < 1 || size > 2<<20 || n < 0 || n > maxSize || (n > 0 && body == nil) {
		return C.CString(`{"error":"too_large"}`)
	}
	req := C.GoBytes(unsafe.Pointer(data), size)
	var payload []byte
	if n > 0 {
		payload = C.GoBytes(unsafe.Pointer(body), n)
	}
	return C.CString(string(hCall(req, payload, int(fd))))
}

func hCall(req, body []byte, fd int) []byte {
	var r hRequest
	if json.Unmarshal(req, &r) != nil {
		return hErr("bad_profile")
	}
	if prepareHarmony != nil && r.Home != "" && prepareHarmony(r.Home) != nil {
		return hErr("no_folder")
	}
	if r.Remote {
		// No URLs, body, key or supplied filename are forwarded by this path.
		return hRemote(r.Home, r.request)
	}
	switch r.Op {
	case "read", "save", "discard":
		return hVault(r, body)
	case "download":
		return hDownload(r.URL)
	case "signal":
		if r.Home == "" {
			return hErr("no_folder")
		}
		if os.MkdirAll(r.Home, 0700) != nil {
			return hErr("no_folder")
		}
		// Only a short status code ever crosses the launch-error channel.
		k := r.ID
		if len(k) > 96 {
			k = "vpn_start_failed"
		}
		if !hWrite(r.Home, "state", hJSON(obj{"issue": k, "start": r.Start})) {
			return hErr("no_writes")
		}
		return hJSON(obj{})
	case "state":
		b, err := os.ReadFile(filepath.Join(r.Home, "state"))
		if err != nil || len(b) > 2048 || !json.Valid(b) {
			return hJSON(obj{})
		}
		return b
	}
	return callWithFD(req, body, fd)
}

// The asset store holds a random device-local key. The configuration and the
// index are authenticated independently and replaced atomically. Bind each
// blob to its record name to prevent a profile being read as the index.
func hVault(r hRequest, data []byte) []byte {
	if !hNames.MatchString(r.ID) || r.Home == "" {
		return hErr("locked")
	}
	dir := filepath.Join(r.Home, "vault")
	if os.MkdirAll(dir, 0700) != nil {
		return hErr("no_folder")
	}
	file := filepath.Join(dir, r.ID)
	key, err := base64.StdEncoding.DecodeString(r.Key)
	if err != nil || len(key) != 32 {
		return hErr("locked")
	}
	defer clear(key)
	cipherBlock, err := aes.NewCipher(key)
	if err != nil {
		return hErr("locked")
	}
	g, err := cipher.NewGCM(cipherBlock)
	if err != nil {
		return hErr("locked")
	}
	aad := []byte("VergeFlow/v1/" + r.ID)
	switch r.Op {
	case "discard":
		if r.ID == "index" {
			return hErr("no_writes")
		}
		if err := os.Remove(file); err != nil && !os.IsNotExist(err) {
			return hErr("no_writes")
		}
	case "save":
		if len(data) == 0 || len(data) > maxSize {
			return hErr("too_large")
		}
		iv := make([]byte, g.NonceSize())
		if _, err := rand.Read(iv); err != nil {
			return hErr("locked")
		}
		sealed := g.Seal(iv, iv, data, aad)
		if !hWrite(dir, r.ID, sealed) {
			return hErr("no_writes")
		}
	case "read":
		b, err := os.ReadFile(file)
		if os.IsNotExist(err) && r.ID == "index" {
			return hJSON(obj{"missing": true})
		}
		if err != nil {
			return hErr("read_failure")
		}
		k := g.NonceSize()
		if len(b) < k+g.Overhead() || len(b) > maxSize+k+g.Overhead() {
			return hErr("decrypt_failed")
		}
		plain, err := g.Open(nil, b[:k], b[k:], aad)
		if err != nil {
			return hErr("decrypt_failed")
		}
		defer clear(plain)
		return hJSON(obj{"data": plain})
	}
	return hJSON(obj{})
}
func hWrite(dir, name string, data []byte) bool {
	fd, err := os.CreateTemp(dir, ".pending-")
	if err != nil {
		return false
	}
	defer os.Remove(fd.Name())
	_, err = fd.Write(data)
	if err == nil {
		err = fd.Sync()
	}
	if fd.Close() != nil || err != nil {
		return false
	}
	return os.Rename(fd.Name(), filepath.Join(dir, name)) == nil
}
func hEndpoint(u *url.URL) bool {
	return u != nil && (u.Scheme == "https" || u.Scheme == "http") && u.Hostname() != "" && u.User == nil && len(u.String()) <= 16384
}
func hDownload(address string) []byte {
	endpoint, err := url.Parse(address)
	if err != nil || !hEndpoint(endpoint) {
		return hErr("invalid_url")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return hErr("invalid_url")
	}
	request.Header.Set("User-Agent", "clash.meta/v1.19.35 VergeFlow/1.0 HarmonyOS")
	request.Header.Set("Accept", "application/yaml, text/yaml, text/plain, */*")
	request.Header.Set("Cache-Control", "no-cache")
	redirect := false
	client := &http.Client{Transport: &http.Transport{
		DialContext:         (&net.Dialer{Timeout: 12 * time.Second}).DialContext,
		TLSHandshakeTimeout: 12 * time.Second, ResponseHeaderTimeout: 25 * time.Second,
		DisableKeepAlives: true, MaxResponseHeaderBytes: 128 << 10,
	}, CheckRedirect: func(next *http.Request, via []*http.Request) error {
		if len(via) > 5 || !hEndpoint(next.URL) || (via[len(via)-1].URL.Scheme == "https" && next.URL.Scheme != "https") {
			redirect = true
			return http.ErrUseLastResponse
		}
		return nil
	}}
	response, err := client.Do(request)
	if err != nil {
		var dns *net.DNSError
		var cert *tls.CertificateVerificationError
		if errors.As(err, &cert) {
			return hErr("tls_failure")
		}
		if errors.Is(err, context.DeadlineExceeded) {
			return hErr("timed_out")
		}
		if errors.As(err, &dns) {
			return hErr("resolve_failure")
		}
		return hErr("fetch_failed")
	}
	defer response.Body.Close()
	if redirect {
		return hErr("redirect")
	}
	s := response.StatusCode
	if s < 200 || s > 299 {
		k := "download_failed"
		switch s {
		case 401, 403:
			k = "access_denied"
			snippet, _ := io.ReadAll(io.LimitReader(response.Body, 16384))
			for _, v := range []string{"token is error", "invalid token", "token expired", "token is invalid"} {
				if bytes.Contains(bytes.ToLower(snippet), []byte(v)) {
					k = "token_rejected"
					break
				}
			}
		case 404:
			k = "not_found"
		case 429:
			k = "rate_limit"
		}
		return hJSON(obj{"error": k, "http": s, "cached": strings.EqualFold(response.Header.Get("CF-Cache-Status"), "hit")})
	}
	if response.ContentLength > maxSize {
		return hErr("too_large")
	}
	b, err := io.ReadAll(io.LimitReader(response.Body, maxSize+1))
	if err != nil {
		return hErr("read_failure")
	}
	if len(b) > maxSize {
		return hErr("too_large")
	}
	lead := strings.ToLower(strings.TrimSpace(string(b[:min(2048, len(b))])))
	if len(b) == 0 {
		return hErr("empty_profile")
	}
	if strings.HasPrefix(lead, "<!doctype html") || strings.HasPrefix(lead, "<html") {
		return hErr("web_page")
	}
	return hJSON(obj{"data": b, "disposition": response.Header.Get("Content-Disposition"), "intervalText": response.Header.Get("Profile-Update-Interval"), "usage": response.Header.Get("Subscription-Userinfo")})
}

// The extension owns this socket for the lifetime of the TUN. It is accessible
// only inside the bundle's private filesystem; never bind a TCP controller.
func hListen(dir string) (*net.UnixListener, error) {
	p := filepath.Join(dir, "vf.sock")
	old, err := net.DialTimeout("unix", p, time.Second)
	if err == nil {
		old.Close()
		return nil, errors.New("隧道已在运行")
	}
	if info, err := os.Lstat(p); err == nil && info.Mode()&os.ModeSocket != 0 {
		os.Remove(p)
	}
	ln, err := net.ListenUnix("unix", &net.UnixAddr{Name: p, Net: "unix"})
	if err != nil {
		return nil, errors.New("无法打开 VPN 接口")
	}
	if err := os.Chmod(p, 0600); err != nil {
		ln.Close()
		return nil, errors.New("无法打开 VPN 接口")
	}
	go func() {
		slots := make(chan struct{}, 8)
		for {
			c, err := ln.AcceptUnix()
			if err != nil {
				return
			}
			select {
			case slots <- struct{}{}:
				go func() {
					defer func() { <-slots }()
					defer c.Close()
					c.SetDeadline(time.Now().Add(60 * time.Second))
					hRespond(c)
				}()
			default:
				c.Close()
			}
		}
	}()
	return ln, nil
}
func hAllowed(op string) bool {
	switch op {
	case "status", "groups", "select", "mode", "close", "connections", "test", "rules", "reset":
		return true
	}
	return false
}
func hRespond(c net.Conn) {
	var r request
	if json.NewDecoder(io.LimitReader(c, 2<<20)).Decode(&r) != nil || !hAllowed(r.Op) {
		return
	}
	r.Home = ""
	data, err := json.Marshal(r)
	if err != nil {
		return
	}
	c.Write(callWithFD(data, nil, -1))
}
func hRemote(dir string, op request) []byte {
	if dir == "" || !hAllowed(op.Op) {
		return hErr("unsupported")
	}
	c, err := net.DialTimeout("unix", filepath.Join(dir, "vf.sock"), time.Second)
	if err != nil {
		return hOffline
	}
	defer c.Close()
	timeout := 10 * time.Second
	if op.Op == "test" {
		timeout = 55 * time.Second
	}
	c.SetDeadline(time.Now().Add(timeout))
	q := request{Op: op.Op, Group: op.Group, Node: op.Node, ID: op.ID, Mode: op.Mode, TestURL: op.TestURL}
	if json.NewEncoder(c).Encode(q) != nil {
		return hOffline
	}
	b, err := io.ReadAll(io.LimitReader(c, 24<<20))
	if err != nil || !json.Valid(b) {
		return hErr("timed_out")
	}
	return b
}
