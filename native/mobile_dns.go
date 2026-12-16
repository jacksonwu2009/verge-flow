// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"runtime"
	"strings"
	"time"

	clashdns "github.com/metacubex/mihomo/dns"
	D "github.com/miekg/dns"
)

// Both mobile targets are built with cgo. Go delegates host lookups to
// getaddrinfo on Android and iOS. We only install this for an explicit
// "system" entry, never in place of the profile's other resolvers.
func init() {
	if runtime.GOOS == "android" || runtime.GOOS == "ios" {
		clashdns.MobileSystemAddress = mobileSystemAddress
	}
}

var addressSlots = make(chan struct{}, 12)
var noAddress = errors.New("system resolver returned no usable address")

type lookupIPFunc func(context.Context, string, string) ([]netip.Addr, error)

func mobileSystemAddress(ctx context.Context, m *D.Msg) (*D.Msg, error) {
	return answerSystem(ctx, m, net.DefaultResolver.LookupNetIP)
}
func answerSystem(ctx context.Context, m *D.Msg, lookup lookupIPFunc) (*D.Msg, error) {
	if m == nil || len(m.Question) != 1 || m.Response || m.Opcode != D.OpcodeQuery {
		return nil, noAddress
	}
	q := m.Question[0]
	if q.Qclass != D.ClassINET || (q.Qtype != D.TypeA && q.Qtype != D.TypeAAAA) {
		return nil, noAddress
	}
	host := strings.TrimSuffix(q.Name, ".")
	if len(host) == 0 || len(host) > 253 || strings.ContainsAny(host, "\x00\\%:/ \t\n\r") {
		return nil, noAddress
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	// Avoid accumulating work if the underlying network is down or a platform
	// sends a system query back through the VPN.
	select {
	case addressSlots <- struct{}{}:
		defer func() { <-addressSlots }()
	default:
		return nil, errors.New("system resolver busy")
	}
	ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	network := "ip4"
	if q.Qtype == D.TypeAAAA {
		network = "ip6"
	}
	addresses, err := lookup(ctx, network, host)
	if err != nil {
		return nil, err
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	answer := new(D.Msg).SetReply(m)
	answer.RecursionAvailable = true
	seen := make(map[netip.Addr]struct{})
	hdr := D.RR_Header{Name: q.Name, Rrtype: q.Qtype, Class: q.Qclass, Ttl: 30}
	for _, ip := range addresses {
		ip = ip.Unmap()
		if !ip.IsValid() || ip.Zone() != "" || ip.IsUnspecified() || ip.IsMulticast() {
			continue
		}
		if _, dup := seen[ip]; dup {
			continue
		}
		seen[ip] = struct{}{}
		switch {
		case q.Qtype == D.TypeA && ip.Is4():
			answer.Answer = append(answer.Answer, &D.A{Hdr: hdr, A: net.IP(ip.AsSlice())})
		case q.Qtype == D.TypeAAAA && ip.Is6():
			answer.Answer = append(answer.Answer, &D.AAAA{Hdr: hdr, AAAA: net.IP(ip.AsSlice())})
		}
		if len(answer.Answer) >= 16 {
			break
		}
	}
	// A miss must not win a race against an explicitly configured private DNS.
	if len(answer.Answer) == 0 {
		return nil, noAddress
	}
	return answer, nil
}
