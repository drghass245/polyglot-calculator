//go:build windows

package main

import (
	"os"
	"syscall"
)

var setConsoleMode = syscall.NewLazyDLL("kernel32.dll").NewProc("SetConsoleMode")

func isTerminal() bool {
	var mode uint32
	return syscall.GetConsoleMode(syscall.Handle(os.Stdin.Fd()), &mode) == nil
}

// makeRaw switches the console to raw VT input and enables ANSI output; returns a restore function.
func makeRaw() func() {
	in, out := syscall.Handle(os.Stdin.Fd()), syscall.Handle(os.Stdout.Fd())
	var inMode, outMode uint32
	syscall.GetConsoleMode(in, &inMode)
	syscall.GetConsoleMode(out, &outMode)
	const virtualTerminalInput, virtualTerminalProcessing = 0x0200, 0x0004
	setConsoleMode.Call(uintptr(in), virtualTerminalInput) // no line input, no echo, no Ctrl+C handling
	setConsoleMode.Call(uintptr(out), uintptr(outMode|virtualTerminalProcessing))
	return func() {
		setConsoleMode.Call(uintptr(in), uintptr(inMode))
		setConsoleMode.Call(uintptr(out), uintptr(outMode))
	}
}
