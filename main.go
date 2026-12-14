package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"strings"
	"time"
)

const usage = `PomeCode

Usage: pome [global options] <command>

  doctor [--json]                   Check the VM and guest toolchain
  vm list | status | start | stop | console | eject  Manage existing Reims VMs
  provision                         Plan or create a new Reims VM from JSON on stdin
  pair                              Read a local VM pairing request on stdin
  session                           Wait for SSH and report macOS sign-in as JSON
  account                           Manage a local VM account via a JSON stdin request
  screen-recording                  Ask macOS for capture permission
  xcode                             Open Xcode in macOS
  xcode --source <dir> --project <name.xcodeproj>  Open a project copy on macOS
  schemes [options]                 List native Xcode schemes as JSON
  preview --file <swift> [--device UDID]   Run a standalone SwiftUI preview
  terminate <UDID> <bundle-id>      Stop an app on its simulator
  devices                           List available iPhone simulators as JSON
  stream [--device UDID] [--input]  Stream a booted Simulator as framed JPEG
  build [options]                   Build an iOS app for Simulator
  run [options]                     Sync, build and run an iOS app
  debug [options] [--breakpoint file:line]  Debug a simulator app with LLDB

Global options go before the command. Run 'pome build --help' or 'pome run --help' for project options.
`

type config struct {
	VM              string `json:"vm"`
	SSH             string `json:"ssh"`
	SSHConfig       string `json:"sshConfig"`
	PairFingerprint string `json:"pairFingerprint,omitempty"`
	Port            int    `json:"port"`
	Flutter         string `json:"flutter"`
}

type cli struct {
	config
	readyTimeout time.Duration
	events       bool
	out          io.Writer
	log          io.Writer
}

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	if err := execute(ctx, os.Args[1:], os.Stdout, os.Stderr); err != nil && !errors.Is(err, flag.ErrHelp) {
		fmt.Fprintln(os.Stderr, "pome:", err)
		if errors.Is(err, errShutdownTimeout) {
			os.Exit(2)
		}
		os.Exit(1)
	}
}

func execute(ctx context.Context, args []string, out, log io.Writer) error {
	app := cli{out: out, log: log}
	flags := flag.NewFlagSet("pome", flag.ContinueOnError)
	flags.SetOutput(log)
	configFile := flags.String("config", "pome.json", "path to local configuration")
	vm := flags.String("vm", "", "existing Reims VM name")
	ssh := flags.String("ssh", "", "OpenSSH destination, such as user@127.0.0.1")
	sshConfig := flags.String("ssh-config", "", "OpenSSH config path, or none to skip OpenSSH config files")
	port := flags.Int("port", 0, "SSH port (0 uses OpenSSH defaults)")
	flags.DurationVar(&app.readyTimeout, "ready-timeout", 3*time.Minute, "time to wait for the macOS desktop and SSH")
	flags.BoolVar(&app.events, "events", false, "write machine-readable progress and build log records to stderr")
	flags.Usage = func() {
		fmt.Fprint(log, usage, "\n")
		flags.PrintDefaults()
	}
	if err := flags.Parse(args); err != nil {
		return err
	}
	args = flags.Args()
	if len(args) == 1 && args[0] == "provision" {
		return app.provision(ctx, os.Stdin)
	}
	if len(args) == 1 && args[0] == "pair" {
		return app.pair(ctx, os.Stdin)
	}
	if len(args) == 0 || args[0] == "help" {
		flags.Usage()
		return nil
	}
	explicit := make(map[string]bool)
	flags.Visit(func(f *flag.Flag) { explicit[f.Name] = true })
	content, err := os.ReadFile(*configFile)
	switch {
	case err == nil:
		if err := json.Unmarshal(content, &app.config); err != nil {
			return fmt.Errorf("read %s: %w", *configFile, err)
		}
	case !errors.Is(err, os.ErrNotExist) || explicit["config"]:
		return err
	}
	if (explicit["vm"] && *vm != app.VM) || (explicit["ssh"] && *ssh != app.SSH) ||
		(explicit["port"] && *port != app.Port) || explicit["ssh-config"] {
		app.PairFingerprint = ""
	}
	if explicit["vm"] {
		app.VM = *vm
	}
	if explicit["ssh"] {
		app.SSH = *ssh
	}
	if explicit["ssh-config"] {
		app.SSHConfig = *sshConfig
	}
	if explicit["port"] {
		app.Port = *port
	}
	if app.Port < 0 || app.Port > 65535 || app.readyTimeout <= 0 {
		return errors.New("SSH port must be 0–65535 and ready timeout must be positive")
	}

	if args[0] == "build" || args[0] == "run" || args[0] == "debug" {
		return app.build(ctx, args[0], args[1:])
	}
	if args[0] == "schemes" {
		return app.schemes(ctx, args[1:])
	}
	if args[0] == "xcode" && len(args) > 1 {
		return app.xcodeProject(ctx, args[1:])
	}
	if args[0] == "stream" {
		return app.stream(ctx, args[1:])
	}
	if args[0] == "doctor" && len(args) == 2 && args[1] == "--json" {
		return app.connectionReport(ctx)
	}
	if args[0] == "preview" {
		return app.preview(ctx, args[1:])
	}
	if args[0] == "terminate" {
		if len(args) != 3 || !deviceID.MatchString(args[1]) || args[2] == "" || strings.HasPrefix(args[2], "-") {
			return errors.New("supply the simulator UDID and the running app bundle ID")
		}
		if err := app.checkSSH(); err != nil {
			return err
		}
		return app.ssh(ctx, nil, out, log, "/usr/bin/xcrun", "simctl", "terminate", args[1], args[2])
	}
	if len(args) != 1 && args[0] != "vm" {
		return fmt.Errorf("unexpected arguments for %q", args[0])
	}
	switch args[0] {
	case "account":
		return app.account(ctx, os.Stdin)
	case "session":
		return app.sessionCommand(ctx)
	case "doctor":
		return app.doctor(ctx)
	case "vm":
		return app.vmCommand(ctx, args[1:])
	case "screen-recording":
		return app.requestScreenRecording(ctx)
	case "xcode":
		if err := app.ready(ctx, false); err != nil {
			return err
		}
		app.progress("xcode", "Opening Xcode in macOS")
		return app.ssh(ctx, nil, log, log, "/bin/sh", "-c", `
			developer=$(/usr/bin/xcode-select -p 2>/dev/null) || developer=
			case "$developer" in
			    */Contents/Developer) /usr/bin/open -a "${developer%/Contents/Developer}" ;;
			    *) /usr/bin/open -a Xcode ;;
			esac`)
	case "devices":
		if err := app.ready(ctx, true); err != nil {
			return err
		}
		devices, err := app.devices(ctx)
		if err != nil {
			return err
		}
		return json.NewEncoder(out).Encode(devices)
	default:
		return fmt.Errorf("unknown command %q (see 'pome --help')", args[0])
	}
}
