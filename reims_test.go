package main

import (
	"context"
	"io"
	"strings"
	"testing"
)

func TestForceStopRequiresExplicitVMAndPID(t *testing.T) {
	for _, test := range []struct {
		vm   string
		args []string
	}{
		{args: []string{"stop", "--force", "--pid", "20"}},
		{vm: "mac", args: []string{"stop", "--force"}},
		{vm: "mac", args: []string{"stop", "--force", "--pid", "0"}},
		{vm: "mac", args: []string{"stop", "--pid", "20"}},
	} {
		app := cli{config: config{VM: test.vm}, log: io.Discard}
		if err := app.vmCommand(context.Background(), test.args); err == nil || !strings.HasPrefix(err.Error(), "usage:") {
			t.Errorf("VM %q and args %v: expected usage error, got %v", test.vm, test.args, err)
		}
	}
}
