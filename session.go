package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

const desktopGrace = 30 * time.Second

type sessionState struct {
	SignedIn  bool   `json:"signedIn"`
	Automatic bool   `json:"automatic"`
	Admin     bool   `json:"admin"`
	FileVault string `json:"fileVault"`
}

// A listening forwarded port does not mean that sshd or loginwindow is ready.
const sessionProbe = `user=$(/usr/bin/id -un)
if ` + consoleCheck + `; then echo ready; else echo login; fi
if [ "$(/usr/bin/defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null)" = "$user" ]; then echo automatic; fi
if /usr/bin/id -Gn | /usr/bin/grep -qw admin; then echo admin; fi
case "$(/usr/bin/fdesetup status 2>/dev/null)" in
  "FileVault is On"*) echo encrypted ;;
  "FileVault is Off"*) echo unencrypted ;;
esac`

func parseSession(raw string) (sessionState, error) {
	state := sessionState{FileVault: "unknown"}
	found := false
	for _, line := range strings.Split(strings.TrimSpace(raw), "\n") {
		switch strings.TrimSpace(line) {
		case "ready", "login":
			found = true
			state.SignedIn = strings.TrimSpace(line) == "ready"
		case "automatic":
			state.Automatic = true
		case "admin":
			state.Admin = true
		case "encrypted":
			state.FileVault = "on"
		case "unencrypted":
			state.FileVault = "off"
		}
	}
	if !found {
		return state, errors.New("macOS did not return its login state.")
	}
	return state, nil
}

func startupFailure(err error, detail string) bool {
	if errors.Is(err, errSSH) || errors.Is(err, context.DeadlineExceeded) {
		return true
	}
	for _, phrase := range []string{"connection refused", "connection timed out", "operation timed out", "banner exchange", "connection reset", "connection closed", "connection aborted", "no route to host", "kex_exchange_identification"} {
		if strings.Contains(strings.ToLower(detail), phrase) {
			return true
		}
	}
	return false
}

func (app cli) readSession(ctx context.Context) (sessionState, error) {
	probe, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	var output, diagnostics bytes.Buffer
	err := app.ssh(probe, nil, &output, &diagnostics, "/bin/sh", "-c", sessionProbe)
	if err != nil {
		if probe.Err() != nil || startupFailure(err, diagnostics.String()) {
			return sessionState{}, errSSH
		}
		if app.PairFingerprint == "" {
			return sessionState{}, errors.New("OpenSSH could not connect. Check Remote Login or pair with SSH.")
		}
		return sessionState{}, err
	}
	return parseSession(output.String())
}

func waitSession(ctx context.Context, interval, grace time.Duration, probe func(context.Context) (sessionState, error)) (sessionState, error) {
	var loginSince time.Time
	for {
		state, err := probe(ctx)
		if err == nil {
			if state.SignedIn || !state.Automatic || state.FileVault == "on" {
				return state, nil
			}
			if loginSince.IsZero() {
				loginSince = time.Now()
			}
			if time.Since(loginSince) >= grace {
				return state, nil
			}
		} else if !errors.Is(err, errSSH) {
			return state, err
		}
		select {
		case <-ctx.Done():
			if err == nil {
				return state, nil
			}
			return state, fmt.Errorf("Waiting for macOS SSH: %w", ctx.Err())
		case <-time.After(interval):
		}
	}
}

func (app cli) startup(ctx context.Context) (sessionState, error) {
	timeout := app.readyTimeout
	if timeout <= 0 {
		timeout = 3 * time.Minute
	}
	wait, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	return waitSession(wait, 2*time.Second, desktopGrace, app.readSession)
}

func (app cli) sessionCommand(ctx context.Context) error {
	vm, err := app.vm(ctx)
	if err != nil {
		return err
	}
	if vm.State != "running" {
		return errors.New("Start the selected VM and try again.")
	}
	if err := app.checkSSH(); err != nil {
		return err
	}
	state, err := app.startup(ctx)
	if err != nil {
		return err
	}
	return json.NewEncoder(app.out).Encode(state)
}
