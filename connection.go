package main

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"io"
	"strings"
	"time"
)

//go:embed connection-guest.sh
var connectionGuest string

func (app cli) requestScreenRecording(ctx context.Context) error {
	// Permission requests act only on a running guest with an interactive desktop.
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	if vm.State != "running" {
		return fmt.Errorf("open the macOS console first: VM %q is %s", vm.Name, vm.State)
	}
	if err := app.checkSSH(); err != nil {
		return err
	}
	probe, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()
	err = app.ssh(probe, nil, app.log, app.log, "/bin/sh", "-c", consoleCheck+` || {
    echo 'Sign in to macOS with the SSH account.' >&2
    exit 42
}
helper='/Applications/Pome Simulator Capture.app'
[ -d "$helper" ] || helper="$HOME/Applications/Pome Simulator Capture.app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$helper/Contents/Info.plist" 2>/dev/null) || version=
if ! [ "$version" -ge 5 ] 2>/dev/null; then
    echo 'Install Pome Simulator Capture version 5 or newer.' >&2
    exit 1
fi
/usr/bin/open -n -a "$helper" --args --request-permission`)
	if err != nil {
		return fmt.Errorf("request macOS screen recording: %w", err)
	}
	return nil
}

type connectionCheck struct {
	ID      string `json:"id"`
	Status  string `json:"status"`
	Message string `json:"message"`
	Detail  string `json:"detail,omitempty"`
}

func (app cli) connectionReport(ctx context.Context) error {
	checks := []connectionCheck{
		{ID: "vm"}, {ID: "ssh"}, {ID: "desktop"}, {ID: "xcode"},
		{ID: "runtime"}, {ID: "capture"},
	}
	for i := range checks {
		checks[i].Status, checks[i].Message = "pending", "Waiting for prerequisites."
	}
	var name string
	result := func() error {
		return json.NewEncoder(app.out).Encode(struct {
			VM     string            `json:"vm,omitempty"`
			Checks []connectionCheck `json:"checks"`
		}{VM: name, Checks: checks})
	}
	vm, err := app.vm(ctx)
	if err != nil {
		checks[0] = connectionCheck{"vm", "action", "Select an existing Reims VM.", err.Error()}
		return result()
	}
	name = vm.Name
	if vm.State == "running" {
		checks[0] = connectionCheck{"vm", "ready", "The VM is running.", ""}
	} else {
		checks[0] = connectionCheck{"vm", "action", "Open the macOS console to start the VM.", vm.State}
		return result()
	}
	if err := app.checkSSH(); err != nil {
		checks[1] = connectionCheck{"ssh", "action", "Configure the OpenSSH connection.", err.Error()}
		return result()
	}
	probe, cancel := context.WithTimeout(ctx, 8*time.Second)
	var diagnostics bytes.Buffer
	err = app.ssh(probe, nil, io.Discard, &diagnostics, "/usr/bin/true")
	cancel()
	if err != nil {
		detail := strings.TrimSpace(diagnostics.String())
		if detail == "" {
			detail = err.Error()
		}
		checks[1] = connectionCheck{"ssh", "action", "Check Remote Login, the host key, and SSH authentication.", detail}
		return result()
	}
	checks[1] = connectionCheck{"ssh", "ready", "SSH authentication succeeded.", ""}
	guest, cancel := context.WithTimeout(ctx, 55*time.Second)
	defer cancel()
	var output bytes.Buffer
	diagnostics.Reset()
	if err := app.ssh(guest, strings.NewReader(connectionGuest), &output, &diagnostics, "/bin/sh"); err != nil {
		fmt.Fprintf(app.log, "macOS connection check: %v: %s\n", err, strings.TrimSpace(diagnostics.String()))
	}
	readConnectionChecks(output.String(), checks[2:])
	return result()
}

func readConnectionChecks(output string, checks []connectionCheck) {
	status, runtimes, _ := strings.Cut(output, "\n@pome-runtimes\n")
	for _, line := range strings.Split(status, "\n") {
		id, value, _ := strings.Cut(line, "=")
		switch id + "=" + value {
		case "desktop=ready":
			checks[0] = connectionCheck{id, "ready", "The SSH account is signed in to macOS.", ""}
		case "desktop=login":
			checks[0] = connectionCheck{id, "action", "Sign in to macOS with the SSH account.", ""}
		case "xcode=ready":
			checks[1] = connectionCheck{id, "ready", "Xcode first-launch setup is complete.", ""}
		case "xcode=missing":
			checks[1] = connectionCheck{id, "action", "Install Xcode and select its developer directory.", ""}
		case "xcode=setup":
			checks[1] = connectionCheck{id, "action", "Open Xcode in macOS to finish first-launch setup.", ""}
		case "capture=ready":
			checks[3] = connectionCheck{id, "ready", "Screen recording is allowed for Pome Simulator Capture.", ""}
		case "capture=permission":
			checks[3] = connectionCheck{id, "action", "Allow Pome Simulator Capture in macOS Screen & System Audio Recording.", ""}
		case "capture=upgrade":
			checks[3] = connectionCheck{id, "action", "Update Pome Simulator Capture to check permission.", ""}
		case "capture=missing":
			checks[3] = connectionCheck{id, "action", "Install Pome Simulator Capture in macOS.", ""}
		case "capture=error":
			checks[3] = connectionCheck{id, "action", "The capture helper did not answer. Open it in macOS and check again.", ""}
		}
	}
	if checks[0].Status == "pending" {
		checks[0] = connectionCheck{"desktop", "action", "The guest did not return desktop status. Check again.", ""}
	}
	if checks[1].Status == "ready" {
		checks[2] = runtimeCheck(runtimes)
	}
}

func runtimeCheck(raw string) connectionCheck {
	var result struct {
		Runtimes []struct {
			Name        string `json:"name"`
			Identifier  string `json:"identifier"`
			IsAvailable bool   `json:"isAvailable"`
		} `json:"runtimes"`
	}
	if err := json.Unmarshal([]byte(raw), &result); err != nil {
		return connectionCheck{"runtime", "action", "Simulator did not return its runtimes. Check again.", ""}
	}
	var versions []string
	for _, runtime := range result.Runtimes {
		if runtime.IsAvailable && strings.HasPrefix(runtime.Identifier, "com.apple.CoreSimulator.SimRuntime.iOS-") {
			versions = append(versions, runtime.Name)
		}
	}
	if len(versions) == 0 {
		return connectionCheck{"runtime", "action", "Install an iOS Simulator runtime in Xcode.", ""}
	}
	return connectionCheck{"runtime", "ready", "An iOS Simulator runtime is installed.", strings.Join(versions, ", ")}
}
