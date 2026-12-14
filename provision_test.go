package main

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"strings"
	"testing"
)

func TestProvisionInputs(t *testing.T) {
	for _, body := range []string{
		`{"Action":"create","name":"..","macos":"sequoia","disk":128}`,
		`{"action":"create","name":"NUL","macos":"sequoia","disk":128}`,
		`{"action":"create","name":"--start","macos":"sequoia","disk":128}`,
		`{"action":"create","name":"demo","macos":"sequoia","disk":128,"password":"invalid"}`,
		`{"action":"create","name":"demo","macos":"--disk","disk":128}`,
		`{"action":"create","name":"demo","macos":"sequoia","disk":-1}`,
		`{"action":"delete","name":"demo","macos":"sequoia","disk":128}`,
		`{"action":"create","name":"demo","macos":"sequoia","disk":128} {}`,
	} {
		if err := (cli{}).provision(context.Background(), strings.NewReader(body)); err == nil ||
			(!strings.Contains(err.Error(), "Invalid") && !strings.Contains(err.Error(), "valid VM name")) {
			t.Fatalf("request %q passed input validation: %v", body, err)
		}
	}
}

func TestProvisionPlan(t *testing.T) {
	req := provisionRequest{Action: "create", Name: "dev", MacOS: "tahoe", Disk: 256}
	vms := []vmInfo{{Name: "old", State: "stopped", SSHPort: 2222}}
	vm, err := req.plan(vms, func(port int) bool { return port != 2223 })
	if err != nil || vm.SSHPort != 2224 {
		t.Fatal(vm, err)
	}
	want := []string{"create", "--name", "dev", "--macos", "tahoe", "--memory", "8G", "--disk-size", "256G", "--network", "true", "--ssh-port", "2224"}
	if !reflect.DeepEqual(req.createArgs(vm), want) {
		t.Fatal(req.createArgs(vm))
	}
	if _, err := req.plan(vms, func(int) bool { return false }); err == nil {
		t.Fatal("all ports occupied")
	}
	req.Name = "OLD"
	if _, err := req.plan(vms, func(int) bool { return true }); err == nil {
		t.Fatal("would reuse existing VM")
	}
}

// Run a copy of this test binary as a disposable Reims CLI. No real VM registry
// or network download is needed to exercise the process boundary.
func TestMain(m *testing.M) {
	if os.Getenv("POME_REIMS_FIXTURE") != "" && strings.TrimSuffix(filepath.Base(os.Args[0]), ".exe") == "reims-ctl" {
		switch strings.Join(os.Args[1:], " ") {
		case "create --help":
			os.Stdout.WriteString("--macos --ssh-port")
		case "list --json":
			os.Stdout.WriteString(`[{"name":"old","state":"stopped"}]`)
		case "show -- old":
			os.Stdout.WriteString("network  NAT, ssh on 127.0.0.1:2222")
		default:
			if os.WriteFile(os.Getenv("POME_REIMS_FIXTURE"), []byte(strings.Join(os.Args[1:], " ")), 0600) != nil {
				os.Exit(1)
			}
			if os.Getenv("POME_FAIL_CREATE") == "yes" {
				os.Exit(2)
			}
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func exeSuffix() string {
	if runtime.GOOS == "windows" {
		return ".exe"
	}
	return ""
}

func TestProvisionSubprocess(t *testing.T) {
	dir := t.TempDir()
	fixture := filepath.Join(dir, "reims-ctl"+exeSuffix())
	data, err := os.ReadFile(os.Args[0])
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(fixture, data, 0700); err != nil {
		t.Fatal(err)
	}
	logPath := filepath.Join(dir, "command")
	t.Setenv("PATH", dir)
	t.Setenv("POME_REIMS_FIXTURE", logPath)
	t.Setenv("POME_FAIL_CREATE", "")
	var buf bytes.Buffer
	app := cli{out: &buf, log: io.Discard}
	run := func(action string) error {
		buf.Reset()
		return app.provision(context.Background(), strings.NewReader(`{"action":"`+action+`","name":"test_vm","macos":"sequoia","disk":128}`))
	}
	if err := run("plan"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(logPath); !os.IsNotExist(err) {
		t.Fatal("plan changed VM")
	}
	if err := run("create"); err != nil {
		t.Fatal(err)
	}
	var vm vmInfo
	if json.Unmarshal(buf.Bytes(), &vm) != nil || vm.State != "stopped" || vm.SSHPort <= 2222 || vm.Name != "test_vm" {
		t.Fatal(buf.String())
	}
	cmd, err := os.ReadFile(logPath)
	if err != nil || !strings.HasPrefix(string(cmd), "create --name test_vm --macos sequoia ") || strings.Contains(string(cmd), "--start") {
		t.Fatal(string(cmd), err)
	}
	t.Setenv("POME_FAIL_CREATE", "yes")
	if err := run("create"); err == nil || buf.Len() != 0 {
		t.Fatal("failed create reported success")
	}
}
