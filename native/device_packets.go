//go:build !android && !ohos && !harmonytest

// SPDX-License-Identifier: GPL-3.0-only
package main

import "io"

// Apple's packetFlow delivers individual packets through VFPush and VFPull.
func attach(fd int, v6 bool) (io.Closer, error) {
	return attachPacketQueue(fd, v6)
}
