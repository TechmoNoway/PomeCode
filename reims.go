package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"
)

type vmInfo struct {
	Name    string `json:"name"`
	State   string `json:"state"`
	PID     *int   `json:"pid"`
	SSHPort int    `json:"sshPort,omitempty"`
}

var errShutdownTimeout = errors.New("macOS did not finish shutting down")

func listVMs(ctx context.Context) ([]vmInfo, error) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	var vms []vmInfo
	raw, err := exec.CommandContext(ctx, "reims-ctl", "list", "--json").Output()
	if err != nil {
		if ctx.Err() != nil {
			return nil, fmt.Errorf("read Reims VM status: %w", ctx.Err())
		}
		var exit *exec.ExitError
		if errors.As(err, &exit) {
			return nil, fmt.Errorf("reims-ctl list --json: %w: %s", err, strings.TrimSpace(string(exit.Stderr)))
		}
		return nil, fmt.Errorf("reims-ctl list: %w", err)
	}
	if err := json.Unmarshal(raw, &vms); err != nil {
		return nil, fmt.Errorf("read Reims VM list: %w", err)
	}
	return vms, nil
}

var reimsSSH = regexp.MustCompile(`(?mi)^[ \t]*network[ \t]+[^\r\n]*\bssh on 127\.0\.0\.1:([0-9]{1,5})\b`)

func reimsPort(settings string) int {
	if match := reimsSSH.FindStringSubmatch(settings); match != nil {
		if port, _ := strconv.Atoi(match[1]); port > 0 && port <= 65535 {
			return port
		}
	}
	return 0
}

func vmInventory(ctx context.Context) ([]vmInfo, error) {
	vms, err := listVMs(ctx)
	if err != nil {
		return nil, err
	}
	if vms == nil {
		vms = []vmInfo{}
	}
	// Reims only exposes the forwarded port in its human-readable settings.
	show, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	for i, vm := range vms {
		if show.Err() != nil {
			break
		}
		if raw, err := exec.CommandContext(show, "reims-ctl", "show", "--", vm.Name).Output(); err == nil {
			vms[i].SSHPort = reimsPort(string(raw))
		}
	}
	return vms, nil
}

func (app cli) discoverVMs(ctx context.Context) error {
	vms, err := vmInventory(ctx)
	if err != nil {
		return err
	}
	return json.NewEncoder(app.out).Encode(vms)
}

func (app cli) vm(ctx context.Context) (vmInfo, error) {
	vms, err := listVMs(ctx)
	if err != nil {
		return vmInfo{}, err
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
	const usage = "usage: pome vm list | status | start | stop [--force --pid PID] | console | eject"
	if len(args) == 1 && args[0] == "list" {
		return app.discoverVMs(ctx)
	}
	if len(args) > 1 && args[0] == "stop" {
		options := flag.NewFlagSet("vm stop", flag.ContinueOnError)
		options.SetOutput(app.log)
		force := options.Bool("force", false, "power off the VM with possible loss of unsaved work")
		pid := options.Int("pid", 0, "require this VM process ID before forcing power off")
		if err := options.Parse(args[1:]); err != nil {
			return err
		}
		if !*force || *pid <= 0 || options.NArg() != 0 || app.VM == "" {
			return errors.New("usage: pome --vm NAME vm stop --force --pid PID")
		}
		return app.forceStop(ctx, *pid)
	}
	if len(args) != 1 {
		return errors.New(usage)
	}
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	switch args[0] {
	case "eject":
		if app.VM == "" || vm.Name != app.VM {
			return errors.New("Select a VM before ejecting the installer.")
		}
		return app.reims(ctx, "eject", "--", vm.Name)
	case "status":
		return json.NewEncoder(app.out).Encode(vm)
	case "start":
		return app.start(ctx, vm, false)
	case "stop":
		return app.stop(ctx, vm)
	case "console":
		switch vm.State {
		case "stopped":
			return app.start(ctx, vm, false)
		case "running", "paused":
			return openReimsConsole(ctx, vm.Name)
		default:
			return fmt.Errorf("VM %q is %s", vm.Name, vm.State)
		}
	default:
		return errors.New(usage)
	}
}

func (app cli) stop(ctx context.Context, vm vmInfo) error {
	switch vm.State {
	case "stopped":
		return nil
	case "running":
	default:
		return fmt.Errorf("VM %q is %s", vm.Name, vm.State)
	}

	app.VM = vm.Name
	const stopTimeout = 2 * time.Minute
	wait, cancel := context.WithTimeout(ctx, stopTimeout)
	defer cancel()

	if err := app.requestGuestShutdown(wait, vm); err != nil {
		fmt.Fprintf(app.log, "Shutdown via macOS SSH: %v\n", err)
	} else {
		app.progress("shutdown", "Waiting for macOS to shut down")
		// SSH can confirm dispatch before macOS finishes handling the request.
		observe, done := context.WithTimeout(wait, 20*time.Second)
		err := app.waitForVMStop(observe, vm)
		done()
		if !errors.Is(err, context.DeadlineExceeded) {
			return err
		}
	}

	stopped, err := app.vmStopped(wait, vm)
	if err != nil || stopped {
		return err
	}
	app.progress("shutdown", "Requesting graceful shutdown through Reims")
	// Reims interprets a positive timeout as permission to force power off.
	requestErr := app.reims(wait, "stop", "--timeout", "0", "--", vm.Name)
	if requestErr == nil {
		requestErr = app.waitForVMStop(wait, vm)
		if requestErr == nil {
			return nil
		}
	}
	if ctx.Err() != nil {
		return ctx.Err()
	}
	stopped, err = app.vmStopped(ctx, vm)
	if err != nil || stopped {
		return err
	}
	if wait.Err() == nil {
		return fmt.Errorf("could not shut down VM %q: %w", vm.Name, requestErr)
	}
	return fmt.Errorf("%w. VM %q is still running after %s. Check it with pome --vm %q vm console", errShutdownTimeout, vm.Name, stopTimeout, vm.Name)
}

func (app cli) waitForVMStop(ctx context.Context, vm vmInfo) error {
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		stopped, err := app.vmStopped(ctx, vm)
		if stopped || err != nil {
			return err
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
		}
	}
}

func (app cli) forceStop(ctx context.Context, pid int) error {
	vm, err := app.vm(ctx)
	if err != nil || vm.State == "stopped" {
		return err
	}
	if vm.PID == nil || *vm.PID != pid {
		return fmt.Errorf("VM %q changed since shutdown was requested", vm.Name)
	}
	wait, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	if err := app.reims(wait, "stop", "--force", "--", vm.Name); err != nil {
		return err
	}
	return app.waitForVMStop(wait, vm)
}

func (app cli) vmStopped(ctx context.Context, original vmInfo) (bool, error) {
	current, err := app.vm(ctx)
	if err != nil {
		return false, fmt.Errorf("confirm VM %q shutdown: %w", original.Name, err)
	}
	if current.State == "stopped" {
		return true, nil
	}
	if original.PID != nil && current.PID != nil && *original.PID != *current.PID {
		return false, fmt.Errorf("VM %q restarted during shutdown", original.Name)
	}
	return false, nil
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
