package main

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"
)

//go:embed guest-run.sh
var guestRun string

var sshDestination = regexp.MustCompile("^(?:[A-Za-z0-9_.][A-Za-z0-9_.-]*@)?[A-Za-z0-9_.][A-Za-z0-9_.-]*$")
var deviceID = regexp.MustCompile("^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$")

const consoleCheck = `[ "$(/usr/bin/stat -f %Su /dev/console)" = "$(/usr/bin/id -un)" ] && test "$(/usr/bin/id -u)" -ne 0`

func (app cli) checkSSH() error {
	if app.PairFingerprint != "" {
		_, err := app.pairedSigner()
		return err
	}
	if !sshDestination.MatchString(app.SSH) {
		return errors.New("configure an OpenSSH alias or user@host with --ssh or pome.json")
	}
	if _, err := exec.LookPath("ssh"); err != nil {
		return fmt.Errorf("find OpenSSH client: %w", err)
	}
	if app.SSHConfig != "" && app.SSHConfig != "none" {
		file, err := os.Stat(app.SSHConfig)
		if err != nil {
			return fmt.Errorf("open SSH config: %w", err)
		}
		if !file.Mode().IsRegular() {
			return fmt.Errorf("SSH config %q is not a regular file", app.SSHConfig)
		}
	}
	return nil
}

func (app cli) ssh(ctx context.Context, input io.Reader, out, log io.Writer, command ...string) error {
	if app.PairFingerprint != "" {
		return app.pairedSSH(ctx, input, out, log, command...)
	}
	args := []string{"-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=5",
		"-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2"}
	if app.SSHConfig != "" {
		args = append(args, "-F", app.SSHConfig)
	}
	if app.Port != 0 {
		args = append(args, "-p", strconv.Itoa(app.Port))
	}
	cmd := exec.CommandContext(ctx, "ssh", append(args, app.SSH, shellCommand(command...))...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = input, out, log
	return cmd.Run()
}

func (app cli) requestGuestShutdown(ctx context.Context, vm vmInfo) error {
	host := app.SSH[strings.LastIndex(app.SSH, "@")+1:]
	if runtime.GOOS != "windows" || host != "127.0.0.1" || app.Port == 0 || vm.PID == nil {
		return errors.New("no direct Windows loopback SSH connection to verify")
	}
	// For shutdown, use the verified loopback address without SSH configuration overrides.
	app.SSHConfig = "none"
	if err := app.checkSSH(); err != nil {
		return err
	}
	request, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	connections, err := exec.CommandContext(request, "netstat.exe", "-ano", "-p", "tcp").Output()
	if err != nil {
		return fmt.Errorf("check SSH port ownership: %w", err)
	}
	if !ownsLoopbackListener(string(connections), app.Port, *vm.PID) {
		return fmt.Errorf("VM %q does not own SSH listener 127.0.0.1:%d", vm.Name, app.Port)
	}

	script := consoleCheck + ` || {
    echo 'Sign in to the macOS desktop with the SSH account.' >&2
    exit 42
}
exec /usr/bin/osascript -e 'ignoring application responses' \
    -e 'tell application id "com.apple.systemevents" to shut down' -e 'end ignoring'
`
	var diagnostics bytes.Buffer
	if err := app.ssh(request, strings.NewReader(script), io.Discard, &diagnostics, "/bin/sh"); err != nil {
		if detail := strings.TrimSpace(diagnostics.String()); detail != "" {
			return fmt.Errorf("%w: %s", err, detail)
		}
		return err
	}
	return nil
}

func ownsLoopbackListener(connections string, port, pid int) bool {
	address := "127.0.0.1:" + strconv.Itoa(port)
	owner := strconv.Itoa(pid)
	for _, line := range strings.Split(connections, "\n") {
		fields := strings.Fields(line)
		if len(fields) == 5 && fields[0] == "TCP" && fields[1] == address && fields[2] == "0.0.0.0:0" && fields[4] == owner {
			return true
		}
	}
	return false
}

func shellCommand(args ...string) string {
	quoted := make([]string, len(args))
	for i, arg := range args {
		quoted[i] = "'" + strings.ReplaceAll(arg, "'", "'\\''") + "'"
	}
	return strings.Join(quoted, " ")
}

func (app cli) ready(ctx context.Context, headless bool) error {
	if err := app.checkSSH(); err != nil {
		return err
	}
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	if err := app.start(ctx, vm, headless); err != nil {
		return fmt.Errorf("start VM: %w", err)
	}
	app.progress("connect", fmt.Sprintf("Connecting to macOS via %s", app.SSH))
	wait, cancel := context.WithTimeout(ctx, app.readyTimeout)
	defer cancel()
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()
	waitingForLogin := false
	var autoDeadline time.Time
	for {
		probe, stop := context.WithTimeout(wait, 8*time.Second)
		var details bytes.Buffer
		err := app.ssh(probe, nil, io.Discard, &details, "/bin/sh", "-c", consoleCheck+" || exit 42")
		stop()
		if err == nil {
			return nil
		}
		message := strings.TrimSpace(details.String())
		if errors.Is(err, errHostChanged) || errors.Is(err, errPairKey) ||
			errors.Is(err, errCredential) || errors.Is(err, errAuthentication) {
			return err
		}
		if loginRequired(err) {
			if autoDeadline.IsZero() {
				state, probeErr := app.readSession(wait)
				if probeErr == nil && state.SignedIn {
					return nil
				}
				autoDeadline = time.Now()
				if state.Automatic && state.FileVault != "on" {
					autoDeadline = autoDeadline.Add(desktopGrace)
					app.progress("connect", "Waiting for automatic macOS login")
				}
			}
			message = "sign in to the macOS desktop using the same account as SSH"
			if headless {
				message += fmt.Sprintf(". Open the VM console with reims-ctl view -- %q", vm.Name)
			}
			if !waitingForLogin && !time.Now().Before(autoDeadline) {
				app.progress("login", "Waiting for the macOS desktop sign-in")
				waitingForLogin = true
			}
		}
		if strings.Contains(message, "Permission denied") || strings.Contains(message, "Host key verification failed") {
			return fmt.Errorf("SSH to %s: %s; check the guest host key and public-key authentication", app.SSH, message)
		}
		if strings.Contains(message, "Bad owner or permissions") {
			return fmt.Errorf("SSH to %s: %s; choose an alternate file with --ssh-config or use --ssh-config none with a direct host", app.SSH, message)
		}
		select {
		case <-wait.Done():
			if ctx.Err() != nil {
				return ctx.Err()
			}
			if message == "" {
				message = err.Error()
			}
			return fmt.Errorf("macOS did not become ready within %s: %s", app.readyTimeout, message)
		case <-ticker.C:
		}
	}
}

func (app cli) doctor(ctx context.Context) error {
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	fmt.Fprintf(app.out, "Reims VM %s (%s)\n", vm.Name, vm.State)
	if err := app.checkSSH(); err != nil {
		return err
	}
	if vm.State != "running" {
		return errors.New("start the VM with 'pome vm start' to check SSH and Xcode")
	}
	err = app.ssh(ctx, nil, app.out, app.log, "/bin/sh", "-c",
		`set -e
         sw_vers -productVersion
         uname -m
         xcodebuild -version
         xcrun simctl list runtimes
         `+consoleCheck+` || { echo "Sign in to the macOS desktop with the SSH account." >&2; exit 42; }`)
	if err != nil {
		return fmt.Errorf("check macOS guest: %w", err)
	}
	return nil
}

type simulator struct {
	Name      string `json:"name"`
	UDID      string `json:"udid"`
	State     string `json:"state"`
	Runtime   string `json:"runtime"`
	Available bool   `json:"isAvailable"`
	Type      string `json:"deviceTypeIdentifier"`
}

func (app cli) devices(ctx context.Context) ([]simulator, error) {
	app.progress("devices", "Finding available iPhone simulators")
	ctx, cancel := context.WithTimeout(ctx, 8*time.Minute)
	defer cancel()
	var raw bytes.Buffer
	if err := app.ssh(ctx, nil, &raw, app.log, "/usr/bin/xcrun", "simctl", "list", "devices", "available", "--json"); err != nil {
		if ctx.Err() != nil {
			return nil, fmt.Errorf("list iPhone simulators: %w", ctx.Err())
		}
		return nil, fmt.Errorf("list simulators: %w", err)
	}
	var payload struct{ Devices map[string][]simulator }
	if err := json.Unmarshal(raw.Bytes(), &payload); err != nil {
		return nil, fmt.Errorf("decode simulator list: %w", err)
	}
	devices := make([]simulator, 0)
	for runtime, entries := range payload.Devices {
		if !strings.HasPrefix(runtime, "com.apple.CoreSimulator.SimRuntime.iOS-") {
			continue
		}
		for _, device := range entries {
			if device.Available && strings.HasPrefix(device.Type, "com.apple.CoreSimulator.SimDeviceType.iPhone-") && deviceID.MatchString(device.UDID) {
				device.Runtime = runtime
				devices = append(devices, device)
			}
		}
	}
	sort.Slice(devices, func(i, j int) bool {
		if devices[i].Name != devices[j].Name {
			return devices[i].Name < devices[j].Name
		}
		return devices[i].UDID < devices[j].UDID
	})
	return devices, nil
}

func selectDevice(devices []simulator, selector string) (simulator, error) {
	var matches []simulator
	for _, device := range devices {
		if selector != "" && strings.EqualFold(device.UDID, selector) {
			return device, nil
		}
		if (selector == "" && device.State == "Booted") || (selector != "" && strings.EqualFold(device.Name, selector)) {
			matches = append(matches, device)
		}
	}
	if len(matches) == 1 {
		return matches[0], nil
	}
	if selector == "" && len(devices) == 1 {
		return devices[0], nil
	}
	if len(devices) == 0 {
		return simulator{}, errors.New("no available iPhone simulators; install an iOS runtime and create an iPhone in Xcode")
	}
	if len(matches) == 0 && selector != "" {
		return simulator{}, fmt.Errorf("iPhone %q was not found; see 'pome devices'", selector)
	}
	return simulator{}, errors.New("select one iPhone with --device UDID (see 'pome devices')")
}
