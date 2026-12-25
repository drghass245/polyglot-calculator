//go:build !windows

package main

import (
	"syscall"
	"unsafe"
)

func ioctl(req uintptr, t *syscall.Termios) syscall.Errno {
	_, _, e := syscall.Syscall(syscall.SYS_IOCTL, 0, req, uintptr(unsafe.Pointer(t)))
	return e
}

func isTerminal() bool {
	var t syscall.Termios
	return ioctl(syscall.TCGETS, &t) == 0
}

// makeRaw turns off line buffering, echo and Ctrl+C signals; returns a restore function.
func makeRaw() func() {
	var saved syscall.Termios
	ioctl(syscall.TCGETS, &saved)
	raw := saved
	raw.Lflag &^= syscall.ICANON | syscall.ECHO | syscall.ISIG
	ioctl(syscall.TCSETS, &raw)
	return func() { ioctl(syscall.TCSETS, &saved) }
}
