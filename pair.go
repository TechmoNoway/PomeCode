package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"github.com/danieljoos/wincred"
	"golang.org/x/crypto/ssh"
)

var (
	errHostChanged    = errors.New("The SSH host key has changed. Verify the VM before pairing again.")
	errPairKey        = errors.New("The paired key is unavailable. Pair this VM again.")
	errCredential     = errors.New("Cannot access Windows Credential Manager.")
	errAuthentication = errors.New("SSH authentication failed. Check the account or pair again.")
	errSSH            = errors.New("Cannot reach SSH. Check the port and enable Remote Login in macOS.")
)

func loginRequired(err error) bool {
	var local *exec.ExitError
	var remote *ssh.ExitError
	return errors.As(err, &local) && local.ExitCode() == 42 ||
		errors.As(err, &remote) && remote.ExitStatus() == 42
}

func (app cli) localAccount() (string, error) {
	user, host, ok := strings.Cut(app.SSH, "@")
	if app.VM == "" || !ok || !sshDestination.MatchString(app.SSH) || host != "127.0.0.1" ||
		app.Port < 1 || app.Port > 65535 || user == "root" || user == "." || user == ".." {
		return "", errors.New("Choose a local VM, a non-root account and a valid forwarded port.")
	}
	return user, nil
}

func (app cli) credentialName() string {
	id := sha256.Sum256([]byte(fmt.Sprintf("%s\x00%s\x00%d\x00%s", app.VM, app.SSH, app.Port, app.PairFingerprint)))
	return fmt.Sprintf("PomeCode/SSH/%x", id)
}

func (app cli) pairedSigner() (ssh.Signer, error) {
	if _, err := app.localAccount(); err != nil {
		return nil, err
	}
	c, err := wincred.GetGenericCredential(app.credentialName())
	if errors.Is(err, wincred.ErrElementNotFound) {
		return nil, errPairKey
	}
	if err != nil {
		return nil, errCredential
	}
	if len(c.CredentialBlob) != ed25519.SeedSize {
		return nil, errPairKey
	}
	return ssh.NewSignerFromKey(ed25519.NewKeyFromSeed(c.CredentialBlob))
}

func (app cli) ensureSigner() (ssh.Signer, error) {
	signer, err := app.pairedSigner()
	if !errors.Is(err, errPairKey) {
		return signer, err
	}
	_, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	c := wincred.NewGenericCredential(app.credentialName())
	c.UserName = app.SSH
	c.Comment = "PomeCode SSH • " + app.VM
	c.CredentialBlob = key.Seed()
	if c.Write() != nil {
		return nil, errCredential
	}
	return app.pairedSigner()
}

func (app cli) forgetSigner() error {
	c, err := wincred.GetGenericCredential(app.credentialName())
	if errors.Is(err, wincred.ErrElementNotFound) {
		return nil
	}
	if err != nil || c.Delete() != nil {
		return errCredential
	}
	return nil
}

// The pin is checked during key exchange, before any authentication method runs.
// Inspection deliberately ends the handshake without providing credentials.
func (app cli) dialPair(ctx context.Context, auth ssh.AuthMethod, inspect *string) (*ssh.Client, error) {
	user, err := app.localAccount()
	if err != nil {
		return nil, err
	}
	addr := net.JoinHostPort("127.0.0.1", strconv.Itoa(app.Port))
	dialer := net.Dialer{Timeout: 5 * time.Second}
	socket, err := dialer.DialContext(ctx, "tcp", addr)
	if err != nil {
		return nil, errSSH
	}
	stop := context.AfterFunc(ctx, func() { socket.Close() })
	defer stop()
	socket.SetDeadline(time.Now().Add(10 * time.Second))
	cfg := &ssh.ClientConfig{User: user, HostKeyAlgorithms: []string{ssh.KeyAlgoED25519},
		HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			fp := ssh.FingerprintSHA256(key)
			if inspect != nil {
				*inspect = fp
				return errors.New("inspection complete")
			}
			if subtle.ConstantTimeCompare([]byte(app.PairFingerprint), []byte(fp)) != 1 {
				return errHostChanged
			}
			return nil
		}}
	if auth != nil {
		cfg.Auth = []ssh.AuthMethod{auth}
	}
	conn, channels, requests, err := ssh.NewClientConn(socket, addr, cfg)
	if err != nil {
		socket.Close()
		if errors.Is(err, errHostChanged) {
			return nil, errHostChanged
		}
		if strings.Contains(err.Error(), "unable to authenticate") {
			return nil, errAuthentication
		}
		return nil, errSSH
	}
	socket.SetDeadline(time.Time{})
	return ssh.NewClient(conn, channels, requests), nil
}

func runSession(ctx context.Context, client *ssh.Client, input io.Reader, out, log io.Writer, command ...string) error {
	defer client.Close()
	stop := context.AfterFunc(ctx, func() { client.Close() })
	defer stop()
	session, err := client.NewSession()
	if err != nil {
		return err
	}
	defer session.Close()
	session.Stdin, session.Stdout, session.Stderr = input, out, log
	return session.Run(shellCommand(command...))
}

func (app cli) pairedSSH(ctx context.Context, input io.Reader, out, log io.Writer, command ...string) error {
	signer, err := app.pairedSigner()
	if err != nil {
		return err
	}
	client, err := app.dialPair(ctx, ssh.PublicKeys(signer), nil)
	if err != nil {
		return err
	}
	return runSession(ctx, client, input, out, log, command...)
}

// The only data supplied to this script is a PomeCode-generated public key.
const authorizeKey = `set -eu
test "$(/usr/bin/uname -s)" = Darwin
test "$(/usr/bin/id -u)" -ne 0
umask 077
cd "$HOME"
test ! -L .ssh && test ! -L .ssh/authorized_keys || exit 1
mkdir -p .ssh
chmod 700 .ssh
touch .ssh/authorized_keys
chmod 600 .ssh/authorized_keys
IFS= read -r key
if ! grep -Fqx "$key" .ssh/authorized_keys; then
  printf '\n%s\n' "$key" >> .ssh/authorized_keys
fi`

func (app cli) pair(ctx context.Context, in io.Reader) error {
	var req struct {
		Action, VM, SSH, Fingerprint, Password string
		Port                                   int
	}
	if err := json.NewDecoder(io.LimitReader(in, 16384)).Decode(&req); err != nil {
		return errors.New("Invalid pairing request.")
	}
	app.config = config{VM: req.VM, SSH: req.SSH, Port: req.Port, PairFingerprint: req.Fingerprint, SSHConfig: "none"}
	if _, err := app.localAccount(); err != nil {
		return err
	}
	if req.Action == "forget" && req.Fingerprint != "" {
		return app.forgetSigner()
	}
	if req.Action != "inspect" && req.Action != "connect" && req.Action != "connectSaved" && req.Action != "check" {
		return errors.New("Invalid pairing request.")
	}
	timeout := app.readyTimeout
	if timeout <= 0 {
		timeout = 3 * time.Minute
	}
	if req.Action == "connect" || req.Action == "connectSaved" {
		timeout = 35 * time.Second
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	if err := app.verifyLocalVM(ctx); err != nil {
		return err
	}
	if req.Action == "check" {
		return app.checkPair(ctx)
	}
	if req.Action == "inspect" {
		var fp string
		_, err := waitSession(ctx, 2*time.Second, 0, func(ctx context.Context) (sessionState, error) {
			_, e := app.dialPair(ctx, nil, &fp)
			if fp != "" {
				return sessionState{}, nil
			}
			return sessionState{}, e
		})
		if err != nil {
			return err
		}
		app.PairFingerprint = fp
		_, savedErr := app.loginPassword()
		return json.NewEncoder(app.out).Encode(map[string]any{"fingerprint": fp, "hasPassword": savedErr == nil})
	}
	if req.Action == "connectSaved" {
		password, err := app.loginPassword()
		if err != nil {
			return err
		}
		req.Password = password
	}
	if req.Password == "" || req.Fingerprint == "" {
		return errors.New("Confirm the fingerprint and enter your macOS password.")
	}
	return app.installPair(ctx, req.Password)
}

func (app cli) verifyLocalVM(ctx context.Context) error {
	vm, err := app.vm(ctx)
	if err != nil || vm.State != "running" || vm.PID == nil || *vm.PID <= 0 {
		return errors.New("Start the selected VM and try again.")
	}
	listeners, err := exec.CommandContext(ctx, "netstat.exe", "-ano", "-p", "tcp").Output()
	if err != nil || !ownsLoopbackListener(string(listeners), app.Port, *vm.PID) {
		return errors.New("The selected VM does not own this SSH port.")
	}
	return nil
}

func (app cli) installPair(ctx context.Context, password string) error {
	client, err := app.dialPair(ctx, ssh.Password(password), nil)
	if err != nil {
		return err
	}
	defer client.Close()
	signer, err := app.ensureSigner()
	if err != nil {
		return err
	}
	line := bytes.TrimSpace(ssh.MarshalAuthorizedKey(signer.PublicKey()))
	public := string(line) + " PomeCode\n"
	if err := runSession(ctx, client, strings.NewReader(public), io.Discard, io.Discard, "/bin/sh", "-c", authorizeKey); err != nil {
		return errors.New("Could not add the public key to the macOS account.")
	}
	return app.checkPair(ctx)
}

func (app cli) checkPair(ctx context.Context) error {
	state, err := app.startup(ctx)
	if err != nil {
		return err
	}
	return json.NewEncoder(app.out).Encode(state)
}
