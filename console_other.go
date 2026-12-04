//go:build !windows

package main

import (
	"context"
	"os"
	"os/exec"
)

func openReimsConsole(ctx context.Context, vm string) error {
	cmd := exec.CommandContext(ctx, "reims-ctl", "view", "--", vm)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = os.Stdin, os.Stdout, os.Stderr
	return cmd.Run()
}
