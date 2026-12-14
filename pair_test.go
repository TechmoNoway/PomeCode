package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"errors"
	"io"
	"net"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
)

func TestReimsPort(t *testing.T) {
	for line, want := range map[string]int{
		"  network       user, mac xx, ssh on 127.0.0.1:2222\r\n": 2222,
		"network ssh on 0.0.0.0:2222":                             0,
		"network ssh on 127.0.0.1:65536":                          0,
		"network disabled":                                        0,
	} {
		if got := reimsPort(line); got != want {
			t.Errorf("%q: got %d, want %d", line, got, want)
		}
	}
}

func TestPairRequiresLocalAccount(t *testing.T) {
	for _, target := range []string{"me@remote", "invalid name@127.0.0.1", "root@127.0.0.1", "127.0.0.1", "-x@127.0.0.1"} {
		app := cli{config: config{VM: "test", SSH: target, Port: 2222}}
		if _, err := app.localAccount(); err == nil {
			t.Errorf("accepted %q", target)
		}
	}
}

// The loopback fixture never runs shell commands. It accepts exactly the
// public key uploaded by PomeCode and returns a simulated macOS login state.
func TestPairTransport(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	_, hostKey, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	host, err := ssh.NewSignerFromKey(hostKey)
	if err != nil {
		t.Fatal(err)
	}
	fingerprint := ssh.FingerprintSHA256(host.PublicKey())
	var authorized atomic.Value
	var passwords atomic.Int32
	const testPassword = "fixture-only"
	server := &ssh.ServerConfig{
		PasswordCallback: func(_ ssh.ConnMetadata, p []byte) (*ssh.Permissions, error) {
			passwords.Add(1)
			if string(p) == testPassword {
				return nil, nil
			}
			return nil, errors.New("wrong fixture password")
		},
		PublicKeyCallback: func(_ ssh.ConnMetadata, k ssh.PublicKey) (*ssh.Permissions, error) {
			if string(k.Marshal()) == authorized.Load() {
				return nil, nil
			}
			return nil, errors.New("unexpected public key")
		},
	}
	server.AddHostKey(host)
	go func() {
		for {
			socket, err := listener.Accept()
			if err != nil {
				return
			}
			go func() {
				defer socket.Close()
				socket.SetDeadline(time.Now().Add(10 * time.Second))
				conn, chans, reqs, err := ssh.NewServerConn(socket, server)
				if err != nil {
					return
				}
				defer conn.Close()
				go ssh.DiscardRequests(reqs)
				for ch := range chans {
					channel, requests, err := ch.Accept()
					if err != nil {
						return
					}
					req := <-requests
					if req == nil || req.Type != "exec" {
						return
					}
					req.Reply(true, nil)
					input, err := io.ReadAll(channel)
					if err != nil {
						return
					}
					if len(input) > 0 {
						key, comment, _, _, err := ssh.ParseAuthorizedKey(input)
						if err != nil || comment != "PomeCode" || !bytes.Contains(req.Payload, []byte("authorized_keys")) {
							return
						}
						authorized.Store(string(key.Marshal()))
					} else {
						channel.Write([]byte("ready"))
					}
					channel.SendRequest("exit-status", false, []byte{0, 0, 0, 0})
					channel.Close()
				}
			}()
		}
	}()
	var result bytes.Buffer
	app := cli{config: config{VM: "pome-test", SSH: "fixture@127.0.0.1", Port: listener.Addr().(*net.TCPAddr).Port}, out: &result, log: io.Discard}
	var inspected string
	if client, _ := app.dialPair(ctx, nil, &inspected); client != nil || inspected != fingerprint {
		t.Fatal("fingerprint inspection failed")
	}
	app.PairFingerprint = "wrong"
	if err := app.installPair(ctx, testPassword); !errors.Is(err, errHostChanged) || passwords.Load() != 0 {
		t.Fatalf("host pin mismatch must stop before authentication: %v", err)
	}
	app.PairFingerprint = fingerprint
	if err := app.installPair(ctx, "invalid"); err == nil || strings.Contains(err.Error(), "invalid") {
		t.Fatal("password failure not sanitized")
	}
	if runtime.GOOS != "windows" {
		return
	}
	// Random host fingerprint isolates this temporary Windows credential.
	defer func() {
		if err := app.forgetSigner(); err != nil {
			t.Error(err)
		}
	}()
	if err := app.installPair(ctx, testPassword); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(result.String(), "\"signedIn\":true") || strings.Contains(result.String(), testPassword) {
		t.Fatal("invalid pairing response")
	}
	if err := app.checkPair(ctx); err != nil || passwords.Load() != 2 {
		t.Fatalf("key reconnect failed: %v", err)
	}
	if err := app.forgetSigner(); err != nil {
		t.Fatal(err)
	}
	if _, err := app.pairedSigner(); !errors.Is(err, errPairKey) {
		t.Fatal("credential still present")
	}
}
