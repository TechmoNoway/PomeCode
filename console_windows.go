package main

import (
	"context"
	"fmt"
	"os/exec"
	"strings"
	"syscall"
	"unsafe"
)

func openReimsConsole(ctx context.Context, vm string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	path, err := exec.LookPath("reims-ctl")
	if err != nil {
		return err
	}
	args := []string{path, "view", "--protocol", "blocks", "--", vm}
	for i, arg := range args {
		args[i] = syscall.EscapeArg(arg)
	}
	application, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	command, err := syscall.UTF16PtrFromString(strings.Join(args, " "))
	if err != nil {
		return err
	}
	var process syscall.ProcessInformation
	// Let Windows attach the child's standard handles to the new console.
	startup := syscall.StartupInfo{Cb: uint32(unsafe.Sizeof(syscall.StartupInfo{}))}
	const createNewConsole = 0x00000010
	if err := syscall.CreateProcess(application, command, nil, nil, false, createNewConsole, nil, nil, &startup, &process); err != nil {
		return fmt.Errorf("open Reims console: %w", err)
	}
	defer syscall.CloseHandle(process.Process)
	defer syscall.CloseHandle(process.Thread)
	return nil
}
