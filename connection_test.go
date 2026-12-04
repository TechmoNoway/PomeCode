package main

import "testing"

func TestConnectionChecksReportPermissionSeparately(t *testing.T) {
	checks := []connectionCheck{{ID: "desktop"}, {ID: "xcode"}, {ID: "runtime"}, {ID: "capture"}}
	readConnectionChecks(`desktop=ready
capture=permission
xcode=ready
@pome-runtimes
{"runtimes":[
    {"name":"iOS 26.3","identifier":"com.apple.CoreSimulator.SimRuntime.iOS-26-3","isAvailable":true},
    {"name":"iOS 18.0","identifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-0","isAvailable":false},
    {"name":"watchOS 26.3","identifier":"com.apple.CoreSimulator.SimRuntime.watchOS-26-3","isAvailable":true}
]}`, checks)
	for _, check := range checks[:3] {
		if check.Status != "ready" {
			t.Errorf("%s status = %q, want ready", check.ID, check.Status)
		}
	}
	if checks[2].Detail != "iOS 26.3" || checks[3].Status != "action" {
		t.Fatalf("runtime and capture checks = %+v", checks[2:])
	}
}

func TestConnectionChecksReportInterruptedRuntimeProbe(t *testing.T) {
	checks := []connectionCheck{{ID: "desktop"}, {ID: "xcode"}, {ID: "runtime"}, {ID: "capture"}}
	readConnectionChecks("desktop=login\nxcode=ready\n@pome-runtimes\n", checks)
	if checks[0].Status != "action" || checks[1].Status != "ready" || checks[2].Status != "action" {
		t.Fatalf("connection checks = %+v", checks)
	}
}
