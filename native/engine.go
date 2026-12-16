// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"context"
	"errors"
	"io"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	MC "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

var (
	lock     sync.Mutex
	home     string
	current  *profile
	listener io.Closer
	session  time.Time
	sm       = statistic.DefaultManager
)

type group interface {
	Now() string
	GetProxies(bool) []MC.Proxy
}
type selectable interface{ Set(string) error }

func (p *profile) close() {
	for _, v := range p.config.Providers {
		if c, ok := v.(io.Closer); ok {
			c.Close()
		}
	}
	for _, v := range p.config.RuleProviders {
		if c, ok := v.(io.Closer); ok {
			c.Close()
		}
	}
}
func (p *profile) choose(g, n string) error {
	a := p.config.Proxies[g]
	if a != nil && a.Type() == MC.Selector {
		if s, ok := a.Adapter().(selectable); ok && s.Set(n) == nil {
			return nil
		}
	}
	return errors.New("该节点已不可用或该策略组不支持手动切换")
}
func (p *profile) restore(sel map[string]string) {
	if len(p.groups) > 0 {
		_ = p.choose("GLOBAL", p.groups[0])
	}
	for k, v := range sel {
		_ = p.choose(k, v)
	}
}
func (p *profile) summary() obj {
	groups := []obj{}
	seen := map[string]bool{}
	for _, name := range append(append([]string{}, p.groups...), "GLOBAL") {
		if seen[name] {
			continue
		}
		seen[name] = true
		a := p.config.Proxies[name]
		if a == nil {
			continue
		}
		g, ok := a.Adapter().(group)
		if !ok {
			continue
		}
		manual := a.Type() == MC.Selector
		items := []obj{}
		candidates := g.GetProxies(false)
		// A not-yet-fetched provider has a sentinel, not a selectable server.
		if p != current && len(candidates) == 1 && candidates[0].Type() == MC.Compatible && len(p.raw.ProxyProvider) > 0 {
			candidates = nil
		}
		for _, v := range candidates {
			d := uint16(0)
			if h := v.DelayHistory(); len(h) > 0 {
				d = h[len(h)-1].Delay
			}
			items = append(items, obj{"name": v.Name(), "type": v.Type().String(), "delay": d, "generated": v.Name() == p.generated})
		}
		now := ""
		if len(items) > 0 {
			now = g.Now()
		}
		groups = append(groups, obj{"name": name, "type": a.Type().String(), "now": now, "manual": manual, "items": items, "generated": name == p.generated})
	}
	n := len(p.raw.Proxy)
	for k := range p.raw.ProxyProvider {
		if v := p.config.Providers[k]; v != nil {
			n += v.Count()
		}
	}
	out := obj{"groups": groups, "nodes": n, "providers": len(p.raw.ProxyProvider), "ruleCount": len(p.raw.Rule)}
	for k, v := range p.meta {
		out[k] = v
	}
	return out
}

func disconnect(id string) {
	sm.Range(func(t statistic.Tracker) bool {
		if id == "" || id == t.ID() {
			_ = t.Close()
		}
		return true
	})
}
func stop() {
	if listener != nil {
		listener.Close()
		listener = nil
	}
	if current != nil {
		tunnel.OnSuspend()
		disconnect("")
		current.close()
		current = nil
		tunnel.UpdateProxies(nil, nil)
		tunnel.UpdateRules(nil, nil, nil)
		executor.Shutdown()
		resolver.ResetConnection()
	}
	session = time.Time{}
}
func status(details bool) obj {
	up, down := sm.Now()
	tu, td := sm.Total()
	count := 0
	connections := []obj{}
	sm.Range(func(t statistic.Tracker) bool {
		count++
		if details && len(connections) < 300 {
			i := t.Info()
			if i.Metadata == nil {
				return true
			}
			connections = append(connections, obj{"id": t.ID(), "host": i.Metadata.RemoteAddress(), "network": i.Metadata.NetWork.String(),
				"app": i.Metadata.Process, "rule": strings.TrimSpace(i.Rule + " " + i.RulePayload), "chain": strings.Join(i.Chain, " ‹ "), "started": i.Start.Unix(),
				"upload": i.UploadTotal.Load(), "download": i.DownloadTotal.Load()})
		}
		return true
	})
	sort.Slice(connections, func(i, j int) bool { return connections[i]["started"].(int64) > connections[j]["started"].(int64) })
	seconds := int64(0)
	if !session.IsZero() {
		seconds = int64(time.Since(session) / time.Second)
	}
	return obj{"running": listener != nil, "up": up, "down": down, "upload": tu, "download": td, "count": count, "seconds": seconds, "connections": connections,
		"mode": tunnel.Mode().String(), "protected": protectedCount()}
}
func activate(r request, body []byte) (reply obj, err error) {
	if current != nil {
		return nil, errors.New("内核已在运行")
	}
	p, e := parse(r, body)
	if e != nil {
		return nil, e
	}
	current = p
	success := false
	defer func() {
		if !success {
			stop()
		}
	}()
	executor.ApplyConfig(p.config, true)
	// Refuse a silent DIRECT fallback if a required remote provider is missing.
	for key := range p.raw.ProxyProvider {
		pd := p.config.Providers[key]
		if pd == nil || pd.Count() == 0 {
			return nil, errors.New("远程节点集为空，请检查网络和订阅资源")
		}
	}
	for key := range p.raw.RuleProvider {
		pd := p.config.RuleProviders[key]
		if pd == nil || pd.Count() == 0 {
			return nil, errors.New("远程规则集为空，请检查网络和规则资源")
		}
	}
	p.restore(r.Selected)
	sm.ResetStatistic()
	reply = p.summary()
	success = true
	return reply, nil
}
func handle(r request, body []byte, fd int) (obj, error) {
	if r.Op == "nodeShare" {
		return nodeShare(r, body), nil
	}
	if r.Op == "nodeQR" {
		return nodeQR(body), nil
	}
	if r.Op == "link" {
		return metadata(r, nil)
	}
	if r.Op == "dns" {
		if !qualifiedDNS(r.DNS) {
			return nil, errors.New("请输入有效的 DNS 地址")
		}
		return obj{}, nil
	}
	if r.Op == "test" {
		return benchmark(r, body)
	}
	lock.Lock()
	defer lock.Unlock()
	if err := ensureHome(r.Home); err != nil {
		return nil, err
	}
	switch r.Op {
	case "bundledRules":
		if current != nil || r.Home == "" {
			return nil, errors.New("规则库不完整")
		}
		return obj{}, installRules(home, r.ID, body)
	case "inspect", "preview":
		p, err := parse(r, body)
		if err != nil {
			return nil, err
		}
		defer p.close()
		p.restore(r.Selected)
		return p.summary(), nil
	case "rules":
		if len(body) == 0 && current != nil {
			return obj{"rules": current.raw.Rule}, nil
		}
		p, err := decode(r, body)
		if err != nil {
			return nil, err
		}
		return obj{"rules": p.raw.Rule}, nil
	case "activate":
		return activate(r, body)
	case "stop":
		stop()
		return obj{}, nil
	case "status", "connections":
		return status(r.Op == "connections"), nil
	}
	if current == nil {
		return nil, errors.New("尚未连接")
	}
	switch r.Op {
	case "attach":
		if listener != nil {
			return nil, errors.New("隧道已在运行")
		}
		l, e := attach(fd, current.raw.IPv6)
		if e != nil {
			stop()
			return nil, e
		}
		listener = l
		session = time.Now()
		return status(false), nil
	case "groups":
		return current.summary(), nil
	case "select":
		if err := current.choose(r.Group, r.Node); err != nil {
			return nil, err
		}
		// Existing TCP connections retain their original route unless explicitly closed.
		return current.summary(), nil
	case "mode":
		tunnel.SetMode(mode(r.Mode))
		return status(false), nil
	case "reset":
		resolver.ResetConnection()
		return obj{}, nil
	case "close":
		disconnect(r.ID)
		return status(true), nil
	}
	return nil, errors.New("未知的内核请求")
}
func ensureHome(path string) error {
	if path != "" && home == "" {
		if os.MkdirAll(path, 0700) != nil {
			return errors.New("无法创建内核数据目录")
		}
		home = path
		MC.SetHomeDir(path)
	}
	if path != "" && path != home {
		return errors.New("内核目录发生变化，请重启应用")
	}
	return nil
}
func testSet(r request, body []byte) ([]MC.Proxy, func(), error) {
	lock.Lock()
	defer lock.Unlock()
	if err := ensureHome(r.Home); err != nil {
		return nil, nil, err
	}
	p := current
	closeSet := func() {}
	if len(body) > 0 || p == nil {
		var err error
		p, err = parse(r, body)
		if err != nil {
			return nil, nil, err
		}
		p.restore(r.Selected)
		closeSet = p.close
	}
	a := p.config.Proxies[r.Group]
	if a != nil {
		if g, ok := a.Adapter().(group); ok {
			list := []MC.Proxy{}
			for _, v := range g.GetProxies(false) {
				if r.Node == "" || v.Name() == r.Node {
					list = append(list, v)
				}
			}
			if len(list) > 0 {
				return list, closeSet, nil
			}
		}
	}
	closeSet()
	return nil, nil, errors.New("没有可测速的节点，请先连接以加载远程节点集")
}
func benchmark(r request, body []byte) (obj, error) {
	target := r.TestURL
	if target == "" {
		target = "https://www.gstatic.com/generate_204"
	}
	if !validWeb(target) {
		return nil, errors.New("测速地址无效")
	}
	list, finish, err := testSet(r, body)
	if err != nil {
		return nil, err
	}
	defer finish()
	if len(list) > 1024 {
		return nil, errors.New("节点超过 1024 个，请分组或单独测速")
	}
	results := map[string]int{}
	var mu sync.Mutex
	var wg sync.WaitGroup
	jobs := make(chan MC.Proxy)
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	for i := 0; i < min(8, len(list)); i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for v := range jobs {
				if ctx.Err() != nil {
					continue
				}
				test, done := context.WithTimeout(ctx, 5*time.Second)
				delay := -1
				func() {
					defer func() { _ = recover() }()
					if d, e := v.URLTest(test, target, nil); e == nil {
						delay = max(1, int(d))
					}
				}()
				done()
				mu.Lock()
				results[v.Name()] = delay
				mu.Unlock()
			}
		}()
	}
	for _, v := range list {
		jobs <- v
	}
	close(jobs)
	wg.Wait()
	return obj{"delays": results, "partial": len(results) < len(list)}, nil
}
