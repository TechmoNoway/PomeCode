package main

import (
	"crypto/rand"
	"github.com/danieljoos/wincred"
	"runtime"
	"testing"
)

func TestAccountPolicy(t *testing.T) {
	admin := sessionState{SignedIn: true, Admin: true, FileVault: "off"}
	create := accountRequest{Action: "create", Name: "pome", Password: "Example12345!", Automatic: true}
	if err := create.validate("owner", admin); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"owner", "root", "guest", "../account", "x y", "x\n", "--admin", ""} {
		bad := create
		bad.Name = name
		if bad.validate("owner", admin) == nil {
			t.Errorf("accepted %q", name)
		}
	}
	for _, password := range []string{"", "short", "Example1234!\nnext", "Example1234!\x00"} {
		bad := create
		bad.Password = password
		if bad.validate("owner", admin) == nil {
			t.Error("accepted invalid password")
		}
	}
	standard := admin
	standard.Admin = false
	if create.validate("owner", standard) == nil {
		t.Fatal("standard account allowed to create user")
	}
	enable := accountRequest{Action: "enable", Password: "sample"}
	if enable.validate("owner", admin) == nil {
		t.Fatal("enabled administrator auto login")
	}
	if err := enable.validate("pome", standard); err != nil {
		t.Fatal(err)
	}
	for _, vault := range []string{"unknown", "on"} {
		standard.FileVault = vault
		if enable.validate("pome", standard) == nil {
			t.Fatalf("accepted FileVault %q", vault)
		}
	}
	if enable.validate("pome", sessionState{FileVault: "off"}) == nil {
		t.Fatal("missing desktop")
	}
}

func TestLoginCredentialScope(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("Windows credentials")
	}
	app := cli{config: config{VM: "Pome-test-" + rand.Text(), SSH: "pome@127.0.0.1", Port: 2222, PairFingerprint: rand.Text()}}
	const password = "Temporary-test-123!"
	if err := app.saveLoginPassword("pome", password); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		cred, err := wincred.GetGenericCredential(app.loginCredentialName("pome"))
		if err != nil || cred.Delete() != nil {
			t.Error("remove temporary credential")
		}
	})
	if got, err := app.loginPassword(); err != nil || got != password {
		t.Fatal("read saved credential")
	}
	for i := 0; i < 4; i++ {
		other := app
		switch i {
		case 0:
			other.VM += "other"
		case 1:
			other.SSH = "other@127.0.0.1"
		case 2:
			other.Port++
		case 3:
			other.PairFingerprint += "other"
		}
		if _, err := other.loginPassword(); err == nil {
			t.Fatal("reused credential outside its target")
		}
	}
}
