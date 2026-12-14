package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"
)

type provisionRequest struct {
	Action string
	Name   string
	MacOS  string
	Disk   int
}

var newVMName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$`)
var reservedVMName = regexp.MustCompile(`(?i)^(con|prn|aux|nul|com[0-9]|lpt[0-9])$`)

func (req provisionRequest) validate() error {
	if !newVMName.MatchString(req.Name) || reservedVMName.MatchString(req.Name) {
		return errors.New("Choose a valid VM name.")
	}
	if (req.MacOS != "sequoia" && req.MacOS != "tahoe") ||
		(req.Disk != 128 && req.Disk != 256) ||
		(req.Action != "plan" && req.Action != "create") {
		return errors.New("Invalid VM setup request.")
	}
	return nil
}

// A stopped VM does not own a listener yet. Exclude configured ports too.
func (req provisionRequest) plan(vms []vmInfo, available func(int) bool) (vmInfo, error) {
	used := map[int]bool{}
	for _, vm := range vms {
		if strings.EqualFold(vm.Name, req.Name) {
			return vmInfo{}, errors.New("This VM already exists. Choose another name or connect the existing VM.")
		}
		used[vm.SSHPort] = true
	}
	for port := 2222; port < 2322; port++ {
		if !used[port] && available(port) {
			return vmInfo{Name: req.Name, SSHPort: port, State: "planned"}, nil
		}
	}
	return vmInfo{}, errors.New("No free local SSH port was found.")
}

func loopbackFree(port int) bool {
	l, err := net.Listen("tcp4", "127.0.0.1:"+strconv.Itoa(port))
	if err != nil {
		return false
	}
	l.Close()
	return true
}

func (req provisionRequest) createArgs(vm vmInfo) []string {
	return []string{"create", "--name", vm.Name, "--macos", req.MacOS,
		"--memory", "8G", "--disk-size", strconv.Itoa(req.Disk) + "G",
		"--network", "true", "--ssh-port", strconv.Itoa(vm.SSHPort)}
}

func (app cli) provision(ctx context.Context, in io.Reader) error {
	var req provisionRequest
	d := json.NewDecoder(io.LimitReader(in, 4096))
	d.DisallowUnknownFields()
	if d.Decode(&req) != nil || d.Decode(new(any)) != io.EOF {
		return errors.New("Invalid VM setup request.")
	}
	if err := req.validate(); err != nil {
		return err
	}
	check, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	help, err := exec.CommandContext(check, "reims-ctl", "create", "--help").Output()
	if err != nil || !strings.Contains(string(help), "--macos") || !strings.Contains(string(help), "--ssh-port") {
		return errors.New("Install or update Reims and make sure reims-ctl is on PATH.")
	}
	vms, err := vmInventory(ctx)
	if err != nil {
		return errors.New("Cannot load Reims VMs. Check reims-ctl and connection settings.")
	}
	vm, err := req.plan(vms, loopbackFree)
	if err != nil {
		return err
	}
	if req.Action == "create" {
		// Only create a fresh disk. Opening the console is a separate, retryable
		// step so a display failure cannot cause another multi-GB download.
		job, stop := context.WithTimeout(ctx, 60*time.Minute)
		defer stop()
		cmd := exec.CommandContext(job, "reims-ctl", req.createArgs(vm)...)
		if err := cmd.Run(); err != nil {
			return errors.New("Reims could not create the VM. Check the network, free space and Reims installation before retrying.")
		}
		vm.State = "stopped"
	}
	return json.NewEncoder(app.out).Encode(vm)
}
