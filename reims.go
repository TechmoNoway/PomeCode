package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"strings"
)

type vmInfo struct {
	Name  string `json:"name"`
	State string `json:"state"`
	PID   *int   `json:"pid"`
}

func (app cli) vm(ctx context.Context) (vmInfo, error) {
	var vms []vmInfo
	raw, err := exec.CommandContext(ctx, "reims-ctl", "list", "--json").Output()
	if err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) {
			return vmInfo{}, fmt.Errorf("reims-ctl list --json: %w: %s", err, strings.TrimSpace(string(exit.Stderr)))
		}
		return vmInfo{}, fmt.Errorf("reims-ctl list: %w", err)
	}
	if err := json.Unmarshal(raw, &vms); err != nil {
		return vmInfo{}, fmt.Errorf("read Reims VM list: %w", err)
	}
	if app.VM == "" {
		if len(vms) == 1 {
			return vms[0], nil
		}
		return vmInfo{}, fmt.Errorf("found %d Reims VMs; select one with --vm NAME (see 'reims-ctl list')", len(vms))
	}
	for _, vm := range vms {
		if vm.Name == app.VM {
			return vm, nil
		}
	}
	return vmInfo{}, fmt.Errorf("Reims VM %q was not found", app.VM)
}

func (app cli) vmCommand(ctx context.Context, args []string) error {
	if len(args) != 1 {
		return errors.New("usage: pome vm status | start | stop")
	}
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	switch args[0] {
	case "status":
		return json.NewEncoder(app.out).Encode(vm)
	case "start":
		return app.start(ctx, vm, false)
	case "stop":
		switch vm.State {
		case "stopped":
			return nil
		case "running":
			return app.reims(ctx, "stop", "--timeout", "0", "--", vm.Name)
		default:
			return fmt.Errorf("VM %q is %s", vm.Name, vm.State)
		}
	default:
		return errors.New("usage: pome vm status | start | stop")
	}
}

func (app cli) start(ctx context.Context, vm vmInfo, headless bool) error {
	switch vm.State {
	case "running":
		return nil
	case "stopped":
		message := fmt.Sprintf("Starting VM %s", vm.Name)
		windowSetting := "REIMS_VGPU_WINDOW="
		if headless {
			message += " in the background"
			windowSetting += "0"
		}
		app.progress("vm", message)
		// Reims drops the inherited window override and reads the VM's own setting.
		if err := app.reims(ctx, "set", "--env", windowSetting, "--", vm.Name); err != nil {
			return fmt.Errorf("configure Reims VM display: %w", err)
		}
		err := app.reims(ctx, "start", "--", vm.Name)
		if err != nil {
			if current, statusErr := app.vm(ctx); statusErr == nil && current.Name == vm.Name && current.State == "running" {
				return nil
			}
		}
		return err
	default:
		return fmt.Errorf("VM %q is %s", vm.Name, vm.State)
	}
}

func (app cli) reims(ctx context.Context, args ...string) error {
	cmd := exec.CommandContext(ctx, "reims-ctl", args...)
	cmd.Stderr = app.log
	if args[0] != "set" {
		cmd.Stdout = app.log
	}
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("reims-ctl %s: %w", args[0], err)
	}
	return nil
}
