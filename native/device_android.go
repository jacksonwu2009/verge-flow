// SPDX-License-Identifier: GPL-3.0-only
package main

/*
#include <stdlib.h>
int protect_socket(int fd);
char *owner_package(int proto,const char* src,int sport,const char* dst,int dport);
*/
import "C"
import (
	"errors"
	"io"
	"net/netip"
	"sync/atomic"
	"syscall"
	"unsafe"

	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/process"
	MC "github.com/metacubex/mihomo/constant"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/tunnel"
)

var protected atomic.Int64

func protectedCount() int64 { return protected.Load() }
func init() {
	dialer.DefaultSocketHook = func(network, addr string, raw syscall.RawConn) error {
		rc := C.int(0)
		err := raw.Control(func(fd uintptr) { rc = C.protect_socket(C.int(fd)) })
		if err != nil {
			return err
		}
		switch rc {
		case 1:
			protected.Add(1)
		case 2: // Preview/latency checks when there is no VPN session.
		default:
			return errors.New("VpnService.protect failed")
		}
		return nil
	}
	process.DefaultPackageNameResolver = func(m *MC.Metadata) (string, error) {
		if !m.SrcIP.IsValid() || !m.DstIP.IsValid() {
			return "", process.ErrNotFound
		}
		proto := C.int(6)
		if m.NetWork == MC.UDP {
			proto = 17
		}
		a, b := C.CString(m.SrcIP.String()), C.CString(m.DstIP.String())
		defer C.free(unsafe.Pointer(a))
		defer C.free(unsafe.Pointer(b))
		pkg := C.owner_package(proto, a, C.int(m.SrcPort), b, C.int(m.DstPort))
		if pkg == nil {
			return "", process.ErrNotFound
		}
		defer C.free(unsafe.Pointer(pkg))
		return C.GoString(pkg), nil
	}
}
func attach(borrowed int, v6 bool) (io.Closer, error) {
	if borrowed < 0 {
		return nil, errors.New("无效 VPN 文件描述符")
	}
	fd, err := syscall.Dup(borrowed)
	if err != nil {
		return nil, errors.New("无法打开 VPN 接口")
	}
	if fd == 0 {
		syscall.Close(fd)
		return nil, errors.New("无效的隧道接口")
	}
	syscall.CloseOnExec(fd)
	options := LC.Tun{
		Enable: true, Device: "VergeFlow", Stack: MC.TunGvisor, MTU: 1400,
		FileDescriptor: fd, AutoRoute: false, AutoDetectInterface: false,
		Inet4Address: []netip.Prefix{netip.MustParsePrefix("172.29.18.1/30")},
		DNSHijack:    []string{"0.0.0.0:53"}, DisableICMPForwarding: true,
	}
	if v6 {
		options.Inet6Address = []netip.Prefix{netip.MustParsePrefix("fd51:46:4c::1/126")}
	}
	l, e := sing_tun.New(options, tunnel.Tunnel)
	if e != nil {
		return nil, errors.New("无法创建 Android 网络隧道")
	}
	return l, nil
}
