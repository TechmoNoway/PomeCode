package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/danieljoos/wincred"
)

var accountName = regexp.MustCompile(`^[a-z][a-z0-9_]{0,30}$`)

type accountRequest struct {
	VM, SSH   string
	Port      int
	Action    string `json:"action"`
	Name      string `json:"name"`
	Password  string `json:"password"`
	Save      bool   `json:"save"`
	Automatic bool   `json:"automatic"`
}

type accountResult struct {
	sessionState
	Created  bool `json:"created"`
	Saved    bool `json:"saved"`
	LoginSet bool `json:"loginSet"`
}

func (r accountRequest) validate(user string, state sessionState) error {
	if r.Action == "status" {
		return nil
	}
	if !state.SignedIn {
		return errors.New("Sign in to macOS with the SSH account.")
	}
	switch r.Action {
	case "settings":
		return nil
	case "create":
		if !state.Admin {
			return errors.New("Sign in with a macOS administrator to create an account.")
		}
		if !accountName.MatchString(r.Name) || r.Name == "root" || r.Name == "guest" || r.Name == user {
			return errors.New("Choose a new short name using lowercase letters, digits or underscores.")
		}
		if utf8.RuneCountInString(r.Password) < 12 {
			return errors.New("Use at least 12 characters for a new password.")
		}
	case "enable":
		if state.Admin {
			return errors.New("Choose a standard account for automatic login.")
		}
	case "disable":
		if !state.Automatic {
			return errors.New("Automatic login is not configured for this account.")
		}
		return nil
	default:
		return errors.New("Invalid account request.")
	}
	if (r.Automatic || r.Action == "enable") && state.FileVault != "off" {
		return errors.New("Automatic login requires FileVault to be off. Check Users & Groups.")
	}
	if len(r.Password) == 0 || len(r.Password) > 256 || strings.ContainsAny(r.Password, "\x00\r\n") {
		return errors.New("Enter a valid macOS password.")
	}
	return nil
}

// Keep optional login passwords separate from the SSH signing keys. The Windows
// credential is a generic password for this VM and username, visible to its owner.
func (app cli) loginCredentialName(user string) string {
	id := sha256.Sum256([]byte(fmt.Sprintf("%s\x00%d\x00%s", app.VM, app.Port, app.PairFingerprint)))
	return fmt.Sprintf("PomeCode/macOS/%s/%x", user, id[:16])
}

func (app cli) saveLoginPassword(user, password string) error {
	if app.PairFingerprint == "" {
		return errCredential
	}
	cred := wincred.NewGenericCredential(app.loginCredentialName(user))
	cred.UserName = user
	cred.Comment = "PomeCode macOS • " + app.VM
	cred.CredentialBlob = []byte(password)
	defer clear(cred.CredentialBlob)
	return cred.Write()
}

func (app cli) loginPassword() (string, error) {
	user, err := app.localAccount()
	if err != nil || app.PairFingerprint == "" {
		return "", errCredential
	}
	cred, err := wincred.GetGenericCredential(app.loginCredentialName(user))
	if err != nil {
		return "", errCredential
	}
	defer clear(cred.CredentialBlob)
	if cred.UserName != user || len(cred.CredentialBlob) == 0 {
		return "", errCredential
	}
	return string(cred.CredentialBlob), nil
}

// Only native macOS authorization can approve these operations. The new user's
// password is read from the SSH input stream, never interpolated in a command.
const createStandard = `set -eu
name=$1
if /usr/bin/id -u "$name" >/dev/null 2>&1 || [ -e "/Users/$name" ] || [ -L "/Users/$name" ]; then
  echo exists
  exit 0
fi
/usr/sbin/sysadminctl interactive -addUser "$name" -password - >/dev/null 2>&1 || :
/usr/bin/id -u "$name" >/dev/null 2>&1 || exit 1
if /usr/bin/id -Gn "$name" | /usr/bin/grep -qw admin; then exit 1; fi
echo created
/usr/bin/ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null | /usr/bin/awk '{print $2}'`

const configureLogin = `set -eu
name=$1
if [ "$2" = off ]; then
 /usr/sbin/sysadminctl interactive -autologin off >/dev/null 2>&1 || :
else
 /usr/bin/id -u "$name" >/dev/null
 if /usr/bin/id -Gn "$name" | /usr/bin/grep -qw admin; then exit 1; fi
 /usr/sbin/sysadminctl interactive -autologin set -userName "$name" -password - >/dev/null 2>&1 || :
fi
current=$(/usr/bin/defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || :)
if [ "$2" = off ]; then [ -z "$current" ]; else [ "$current" = "$name" ]; fi
echo confirmed`

func (app cli) account(ctx context.Context, in io.Reader) error {
	var r accountRequest
	if json.NewDecoder(io.LimitReader(in, 4096)).Decode(&r) != nil {
		return errors.New("Invalid account request.")
	}
	if r.Action != "status" && (r.VM != app.VM || r.SSH != app.SSH || r.Port != app.Port) {
		return errors.New("Connection changed. Reopen Account & login.")
	}
	user, err := app.localAccount()
	if err != nil {
		return err
	}
	app.SSHConfig = "none"
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()
	if err := app.verifyLocalVM(ctx); err != nil {
		return err
	}
	state, err := app.startup(ctx)
	if err != nil {
		return err
	}
	if err := r.validate(user, state); err != nil {
		return err
	}
	result := accountResult{sessionState: state}
	finish := func() error { return json.NewEncoder(app.out).Encode(result) }
	if r.Action == "status" {
		return finish()
	}
	if r.Action == "settings" {
		if err := app.ssh(ctx, nil, io.Discard, io.Discard, "/usr/bin/open", "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension"); err != nil {
			return errors.New("Open Users & Groups in macOS System Settings.")
		}
		return finish()
	}
	if r.Action == "create" {
		user = r.Name
		var out bytes.Buffer
		err := app.ssh(ctx, strings.NewReader(r.Password+"\n"), &out, io.Discard, "/bin/sh", "-c", createStandard, "pome-account", user)
		if strings.TrimSpace(out.String()) == "exists" {
			return errors.New("This name or home folder already exists. No changes made.")
		}
		created, hostKey, _ := strings.Cut(strings.TrimSpace(out.String()), "\n")
		if err != nil || created != "created" {
			return errors.New("Could not confirm account creation. Check Users & Groups before retrying.")
		}
		result.Created = true
		if r.Save && strings.HasPrefix(hostKey, "SHA256:") && (app.PairFingerprint == "" || app.PairFingerprint == hostKey) {
			store := app
			store.PairFingerprint = hostKey
			result.Saved = store.saveLoginPassword(user, r.Password) == nil
		}
		if !r.Automatic {
			return finish()
		}
	}
	mode := "on"
	var input io.Reader = strings.NewReader(r.Password + "\n")
	if r.Action == "disable" {
		mode = "off"
		input = nil
	}
	var out bytes.Buffer
	err = app.ssh(ctx, input, &out, io.Discard, "/bin/sh", "-c", configureLogin, "pome-account", user, mode)
	result.LoginSet = err == nil && strings.TrimSpace(out.String()) == "confirmed"
	if !result.LoginSet && !result.Created {
		return errors.New("Automatic login was not confirmed. Check Users & Groups.")
	}
	if result.LoginSet {
		result.Automatic = mode == "on" && !result.Created
	}
	return finish()
}
