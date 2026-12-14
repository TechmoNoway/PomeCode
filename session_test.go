package main

import (
	"context"
	"errors"
	"testing"
	"time"
)

func TestWaitForSSHAndAutomaticLogin(t *testing.T) {
	for _, detail := range []string{"Connection timed out during banner exchange", "Connection refused", "Connection reset by peer"} {
		if !startupFailure(errors.New("exit status 255"), detail) {
			t.Fatal(detail)
		}
	}
	for _, detail := range []string{"Permission denied", "Host key verification failed"} {
		if startupFailure(errors.New("denied"), detail) {
			t.Fatal(detail)
		}
	}
	var attempts int
	state, err := waitSession(t.Context(), time.Millisecond, time.Second, func(context.Context) (sessionState, error) {
		attempts++
		switch attempts {
		case 1, 2:
			return sessionState{}, errSSH
		case 3:
			return parseSession("login\nautomatic\nunencrypted\n")
		default:
			return parseSession("ready\nautomatic\nadmin\nunencrypted\n")
		}
	})
	if err != nil || !state.SignedIn || !state.Automatic || !state.Admin || state.FileVault != "off" || attempts != 4 {
		t.Fatalf("%+v %v, tries=%d", state, err, attempts)
	}
}

func TestWaitStopsForManualLoginOrInvalidCredentials(t *testing.T) {
	for _, failure := range []error{errCredential, errHostChanged, errAuthentication, errPairKey} {
		attempts := 0
		_, err := waitSession(t.Context(), 0, time.Second, func(context.Context) (sessionState, error) {
			attempts++
			return sessionState{}, failure
		})
		if !errors.Is(err, failure) || attempts != 1 {
			t.Fatalf("retried permanent error %v", failure)
		}
	}
	for _, output := range []string{"login", "login\nautomatic\nencrypted"} {
		attempts := 0
		s, err := waitSession(t.Context(), 0, time.Second, func(context.Context) (sessionState, error) {
			attempts++
			return parseSession(output)
		})
		if err != nil || s.SignedIn || attempts != 1 {
			t.Fatalf("unexpected manual login state %+v", s)
		}
	}
	if _, err := parseSession("unexpected"); err == nil {
		t.Error("accepted unrecognized output")
	}
	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Millisecond)
	defer cancel()
	_, err := waitSession(ctx, time.Second, time.Second, func(context.Context) (sessionState, error) { return sessionState{}, errSSH })
	if !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("timeout: %v", err)
	}
}
