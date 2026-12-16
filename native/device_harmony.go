//go:build (ohos && linux && !android) || harmonytest

// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"errors"
	"io"
	"os"
	"sync"
	"syscall"

	clashdns "github.com/metacubex/mihomo/dns"
	"golang.org/x/sys/unix"
)

// The platform owns routing, addresses, descriptor creation and protection of
// the extension's outbound traffic. No Linux network configuration is needed.
func init() { clashdns.MobileSystemAddress = mobileSystemAddress }

type harmonyVPN struct {
	service io.Closer
	tun     *os.File
	stack   io.Closer
	workers sync.WaitGroup
	done    chan struct{}
}

func attach(fd int, v6 bool) (io.Closer, error) {
	if fd < 0 {
		return nil, errors.New("无效 VPN 文件描述符")
	}
	dup, err := unix.FcntlInt(uintptr(fd), unix.F_DUPFD_CLOEXEC, 3)
	if err != nil {
		return nil, errors.New("无法打开 VPN 接口")
	}
	if syscall.SetNonblock(dup, true) != nil {
		syscall.Close(dup)
		return nil, errors.New("无效的隧道接口")
	}
	dev := os.NewFile(uintptr(dup), "vpn")
	stack, err := attachPacketQueue(-1, v6)
	if err != nil {
		dev.Close()
		return nil, err
	}
	service, err := hListen(home)
	if err != nil {
		stack.Close()
		dev.Close()
		return nil, err
	}
	v := &harmonyVPN{service: service, tun: dev, stack: stack, done: make(chan struct{})}
	v.workers.Add(2)
	go v.fromDevice()
	go v.toDevice()
	return v, nil
}

// The IP stack takes ownership of each input buffer. Do not reuse it.
func (v *harmonyVPN) fromDevice() {
	defer v.exit()
	for {
		packet := make([]byte, 2048)
		n, err := v.tun.Read(packet)
		if err != nil || n == 0 {
			return
		}
		pushPacket(packet[:n])
	}
}
func (v *harmonyVPN) toDevice() {
	defer v.exit()
	packet := make([]byte, 65536)
	for {
		n := pullPacket(packet, true)
		if n < 0 {
			return
		}
		if n == 0 {
			continue
		}
		count, err := v.tun.Write(packet[:n])
		if err == syscall.ENOBUFS {
			continue
		}
		if err != nil || count != n {
			return
		}
	}
}
func (v *harmonyVPN) exit() {
	v.workers.Done()
	select {
	case <-v.done:
		return
	default:
	}
	// If the OS revoked the descriptor, also cease reporting a live tunnel.
	lock.Lock()
	defer lock.Unlock()
	if listener == v {
		stop()
	}
}
func (v *harmonyVPN) Close() error {
	close(v.done)
	v.service.Close()
	v.tun.Close()
	err := v.stack.Close()
	v.workers.Wait()
	return err
}
