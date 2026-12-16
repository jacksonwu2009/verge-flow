//go:build !android

// SPDX-License-Identifier: GPL-3.0-only
// Bounded IP packet queues for Apple packetFlow and HarmonyOS VPN descriptors.
package main

/*
#include <stdint.h>
*/
import "C"
import (
	"context"
	"errors"
	"io"
	"net/netip"
	"sync/atomic"
	"time"
	"unsafe"

	"github.com/metacubex/gvisor/pkg/buffer"
	"github.com/metacubex/gvisor/pkg/tcpip/header"
	"github.com/metacubex/gvisor/pkg/tcpip/link/channel"
	"github.com/metacubex/gvisor/pkg/tcpip/stack"
	MC "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener/sing"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
	tun "github.com/metacubex/sing-tun"
)

type packetFlow struct {
	endpoint *channel.Endpoint
	stack    tun.Stack
	ctx      context.Context
	cancel   context.CancelFunc
}

var flow atomic.Pointer[packetFlow]

func protectedCount() int { return 0 }
func (f *packetFlow) NewEndpoint() (stack.LinkEndpoint, stack.NICOptions, error) {
	return f.endpoint, stack.NICOptions{}, nil
}
func (f *packetFlow) Read([]byte) (int, error)  { return 0, io.ErrClosedPipe }
func (f *packetFlow) Write([]byte) (int, error) { return 0, io.ErrClosedPipe }

// Multicast/broadcast and non-unicast destinations are not forwarded onto a mobile VPN.
func (f *packetFlow) WritePacket(pkt *stack.PacketBuffer) (int, error) { return pkt.Size(), nil }
func (f *packetFlow) Close() error {
	flow.CompareAndSwap(f, nil)
	f.cancel()
	err := f.stack.Close()
	f.endpoint.Close()
	return err
}
func attachPacketQueue(_ int, v6 bool) (io.Closer, error) {
	h, err := sing.NewListenerHandler(sing.ListenerConfig{Tunnel: tunnel.Tunnel, Type: MC.TUN})
	if err != nil {
		return nil, errors.New("无法建立数据包处理器")
	}
	a4 := []netip.Prefix{netip.MustParsePrefix("172.29.18.1/30")}
	var a6 []netip.Prefix
	if v6 {
		a6 = []netip.Prefix{netip.MustParsePrefix("fd51:46:4c::1/126")}
	}
	handler := &sing_tun.ListenerHandler{ListenerHandler: h, DnsAddrPorts: []netip.AddrPort{netip.MustParseAddrPort("0.0.0.0:53")}, Inet4Address: a4, Inet6Address: a6, DisableICMPForwarding: true}
	ctx, cancel := context.WithCancel(context.Background())
	f := &packetFlow{endpoint: channel.New(256, 1400, ""), ctx: ctx, cancel: cancel}
	f.stack, err = tun.NewGVisor(tun.StackOptions{
		Context: ctx, Tun: f, TunOptions: tun.Options{MTU: 1400, Inet4Address: a4, Inet6Address: a6},
		UDPTimeout: 180 * time.Second, ICMPTimeout: 10 * time.Second,
		Handler: handler, Logger: log.SingLogger,
	})
	if err == nil {
		err = f.stack.Start()
	}
	if err != nil {
		cancel()
		f.endpoint.Close()
		return nil, errors.New("IP 协议栈启动失败")
	}
	flow.Store(f)
	return f, nil
}
func pushPacket(data []byte) int {
	f := flow.Load()
	if f == nil || len(data) < 20 || len(data) > 65535 {
		return 0
	}
	pkt := stack.NewPacketBuffer(stack.PacketBufferOptions{Payload: buffer.MakeWithData(data)})
	defer pkt.DecRef()
	switch data[0] >> 4 {
	case 4:
		f.endpoint.InjectInbound(header.IPv4ProtocolNumber, pkt)
	case 6:
		if len(data) < 40 {
			return 0
		}
		f.endpoint.InjectInbound(header.IPv6ProtocolNumber, pkt)
	default:
		return 0
	}
	return 1
}
func pullPacket(dst []byte, block bool) int {
	f := flow.Load()
	if f == nil {
		return -1
	}
	var pkt *stack.PacketBuffer
	if block {
		pkt = f.endpoint.ReadContext(f.ctx)
	} else {
		pkt = f.endpoint.Read()
	}
	if pkt == nil {
		if block {
			return -1
		}
		return 0
	}
	defer pkt.DecRef()
	if pkt.Size() > len(dst) {
		return 0
	}
	n := 0
	for _, s := range pkt.AsSlices() {
		n += copy(dst[n:], s)
	}
	return n
}

//export VFPush
func VFPush(source *C.uchar, n C.int) C.int {
	if n < 20 || n > 65535 || source == nil {
		return 0
	}
	return C.int(pushPacket(C.GoBytes(unsafe.Pointer(source), n)))
}

//export VFPull
func VFPull(dest *C.uchar, capacity, block C.int) C.int {
	if dest == nil || capacity < 1 || capacity > 65536 {
		return -1
	}
	return C.int(pullPacket(unsafe.Slice((*byte)(unsafe.Pointer(dest)), int(capacity)), block != 0))
}
