//go:build !android && !ios

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"context"
	"encoding/binary"
	"errors"
	"net/netip"
	"os"
	"strings"
	"testing"

	clashdns "github.com/metacubex/mihomo/dns"
	D "github.com/miekg/dns"
	"golang.org/x/net/dns/dnsmessage"
)

func init() {
	// The desktop tests exercise exactly the explicit mobile system hook.
	clashdns.MobileSystemAddress = mobileSystemAddress
}

func TestMobileDNSAddresses(t *testing.T) {
	for _, qt := range []uint16{D.TypeA, D.TypeAAAA} {
		q := new(D.Msg).SetQuestion("host.test.", qt)
		q.Id = 1234
		lookup := func(ctx context.Context, network, host string) ([]netip.Addr, error) {
			if host != "host.test" || (qt == D.TypeA && network != "ip4") || (qt == D.TypeAAAA && network != "ip6") {
				t.Fatal("wrong query")
			}
			if _, ok := ctx.Deadline(); !ok {
				t.Fatal("need bounded lookup")
			}
			return []netip.Addr{
				netip.MustParseAddr("192.0.2.25"), netip.MustParseAddr("::ffff:192.0.2.25"),
				netip.MustParseAddr("2001:db8::25"), netip.MustParseAddr("::"),
				netip.MustParseAddr("fe80::1%lo0"), netip.MustParseAddr("224.0.0.1"),
			}, nil
		}
		reply, err := answerSystem(context.Background(), q, lookup)
		if err != nil || !reply.Response || reply.Id != 1234 || len(reply.Answer) != 1 || reply.Answer[0].Header().Rrtype != qt || reply.Answer[0].Header().Ttl != 30 {
			t.Fatal("invalid mobile DNS answer", err)
		}
		if _, err := reply.Pack(); err != nil {
			t.Fatal(err)
		}
		if qt == D.TypeA && reply.Answer[0].(*D.A).A.String() != "192.0.2.25" {
			t.Fatal("bad A")
		}
		if qt == D.TypeAAAA && reply.Answer[0].(*D.AAAA).AAAA.String() != "2001:db8::25" {
			t.Fatal("bad AAAA")
		}
	}
}
func TestMobileDNSRejectInvalidAndEmpty(t *testing.T) {
	q := new(D.Msg).SetQuestion("host.test.", D.TypeA)
	empty := func(ctx context.Context, network, host string) ([]netip.Addr, error) { return nil, nil }
	if r, e := answerSystem(context.Background(), q, empty); r != nil || e == nil {
		t.Fatal("an empty system reply must not override other nameservers")
	}
	ctx, stop := context.WithCancel(context.Background())
	stop()
	if r, e := answerSystem(ctx, q, empty); r != nil || !errors.Is(e, context.Canceled) {
		t.Fatal("cancellation lost")
	}
	never := func(ctx context.Context, network, host string) ([]netip.Addr, error) {
		t.Fatal("unexpected lookup")
		return nil, nil
	}
	for _, msg := range []*D.Msg{nil, {}, new(D.Msg).SetQuestion(".", D.TypeA), new(D.Msg).SetQuestion("a.test.", D.TypeTXT), new(D.Msg).SetQuestion("a\x00b.", D.TypeA), new(D.Msg).SetReply(q)} {
		if r, e := answerSystem(context.Background(), msg, never); r != nil || e == nil {
			t.Fatal("invalid input accepted")
		}
	}
}
func TestSystemPacketFlow(t *testing.T) {
	defer stop()
	fixture, err := os.ReadFile("../qa/system.yaml")
	if err != nil {
		t.Fatal(err)
	}
	run(t, request{Op: "inspect"}, string(fixture))
	run(t, request{Op: "activate"}, string(fixture))
	run(t, request{Op: "attach"}, "")
	host, _ := dnsmessage.NewName("localhost.")
	query := dnsmessage.Message{Header: dnsmessage.Header{ID: 0x2d44, RecursionDesired: true}, Questions: []dnsmessage.Question{{Name: host, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}}}
	q, _ := query.Pack()
	udp := make([]byte, 8+len(q))
	binary.BigEndian.PutUint16(udp, 55124)
	binary.BigEndian.PutUint16(udp[2:], 53)
	binary.BigEndian.PutUint16(udp[4:], uint16(len(udp)))
	copy(udp[8:], q)
	if pushPacket(ipv4(17, []byte{172, 29, 18, 2}, udp)) != 1 {
		t.Fatal("injection")
	}
	frame := readFrame(t, 17)
	var answer dnsmessage.Message
	if err := answer.Unpack(frame[28:]); err != nil || answer.ID != query.ID || len(answer.Answers) < 1 {
		t.Fatal("missing system response", err)
	}
	if a, ok := answer.Answers[0].Body.(*dnsmessage.AResource); !ok || a.A != [4]byte{127, 0, 0, 1} {
		t.Fatal("wrong system IP")
	}
}
func TestCopiedClash(t *testing.T) {
	const copied = `mode: rule\
mixed-port: 7890\
dns:\
&#x20; enable: true\
&#x20; nameserver:\
&#x20; \- https\://qa\.invalid/dns-query\
&#x20; fake-ip-filter:\
&#x20; \- '\*.lan'\
proxies:\
\- name: loopback\
&#x20; type: http\
&#x20; server: localhost\
&#x20; port: 3128\
proxy-groups:\
\- name: 🚀 选择\
&#x20; type: select\
&#x20; proxies:\
&#x20; \- loopback\
rules:\
\- DOMAIN-REGEX,^.*\.example$,DIRECT\
\- MATCH,🚀 选择`
	for _, body := range []string{copied, strings.ReplaceAll(copied, "\n", "\r\n")} {
		p, e := parse(request{Op: "inspect"}, []byte(body))
		if e != nil {
			t.Fatal(e)
		}
		if len(p.raw.Rule) != 2 || p.raw.MixedPort != 0 || len(p.raw.Proxy) != 1 || p.raw.DNS.NameServer[0] != "https://qa.invalid/dns-query" || !strings.Contains(p.raw.Rule[0], `\.example`) {
			t.Fatal("copy conversion error")
		}
		p.close()
		v := run(t, request{Op: "inspect"}, body)
		if v["nodes"] != float64(1) || v["ruleCount"] != float64(2) {
			t.Fatal("incorrect imported counts")
		}
	}
	if _, ok := copiedClash([]byte("rules:\n  - MATCH,REJECT\n")); ok {
		t.Fatal("valid plain input matched")
	}
	for _, s := range []string{"rules:\n  - MATCH,DIRECT", "rules:\n  - MATCH,REJECT"} {
		if run(t, request{Op: "inspect"}, s)["ruleCount"] != float64(1) {
			t.Fatal("local rules only")
		}
		if _, err := parse(request{Op: "inspect", URL: "https://qa.invalid/sub"}, []byte(s)); err == nil {
			t.Fatal("untrusted replacement without node list")
		}
	}
}
