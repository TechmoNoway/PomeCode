package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestPackFlutterSource(t *testing.T) {
	root := t.TempDir()
	files := map[string]string{
		"pubspec.yaml":                      "name: sample\n",
		".git/config":                       "git data",
		"assets/café.png":                   "asset",
		"lib/main.dart":                     "source",
		"ios/Flutter/ephemeral/engine.file": "generated",
		"ios/Pods/cache":                    "generated",
		"build/output":                      "generated",
	}
	for name, contents := range files {
		path := filepath.Join(root, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(contents), 0644); err != nil {
			t.Fatal(err)
		}
	}

	var data bytes.Buffer
	if err := packSource(context.Background(), &data, root, true); err != nil {
		t.Fatal(err)
	}
	compressed, err := gzip.NewReader(&data)
	if err != nil {
		t.Fatal(err)
	}
	defer compressed.Close()
	archive := tar.NewReader(compressed)
	actual := make(map[string]string)
	for {
		entry, err := archive.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		if entry.Typeflag == tar.TypeReg {
			contents, err := io.ReadAll(archive)
			if err != nil {
				t.Fatal(err)
			}
			actual[entry.Name] = string(contents)
		}
	}
	expected := map[string]string{
		"pubspec.yaml":    files["pubspec.yaml"],
		"assets/café.png": files["assets/café.png"],
		"lib/main.dart":   files["lib/main.dart"],
	}
	if !reflect.DeepEqual(actual, expected) {
		t.Fatalf("archive entries = %v, want %v", actual, expected)
	}
}

func TestXcodeTargetStaysInSource(t *testing.T) {
	root := t.TempDir()
	project := filepath.Join("Folder With Spaces", "Sample.xcodeproj")
	if err := os.MkdirAll(filepath.Join(root, project), 0755); err != nil {
		t.Fatal(err)
	}
	if got, err := xcodeTarget(root, "-project", project); err != nil || got != filepath.ToSlash(project) {
		t.Fatalf("xcodeTarget = %q, %v", got, err)
	}
	for _, path := range []string{filepath.Join("..", project), filepath.Join(root, project)} {
		if _, err := xcodeTarget(root, "-project", path); err == nil {
			t.Fatalf("accepted target %q", path)
		}
	}
}

func TestXcodeTargetAllowsWorkspaceGeneratedByCocoaPods(t *testing.T) {
	root := t.TempDir()
	target := "App.xcworkspace"
	if _, err := xcodeTarget(root, "-workspace", target); err == nil {
		t.Fatal("accepted a missing workspace without a Podfile")
	}
	if err := os.WriteFile(filepath.Join(root, "Podfile"), []byte("target 'App' do\nend\n"), 0644); err != nil {
		t.Fatal(err)
	}
	if got, err := xcodeTarget(root, "-workspace", target); err != nil || got != target {
		t.Fatalf("xcodeTarget = %q, %v", got, err)
	}
}

func TestSelectDevice(t *testing.T) {
	first := simulator{Name: "iPhone 17", UDID: "9C8D6059-31E4-447D-8FFC-B1B41C7FAAD0", State: "Booted"}
	second := simulator{Name: "iPhone 17", UDID: "C97D9046-92E3-4CDF-AAD8-32F881E60672", State: "Shutdown"}
	devices := []simulator{second, first}
	if selected, err := selectDevice(devices, ""); err != nil || selected != first {
		t.Fatalf("default selection = %+v, %v", selected, err)
	}
	if selected, err := selectDevice(devices, second.UDID); err != nil || selected != second {
		t.Fatalf("selection by UDID = %+v, %v", selected, err)
	}
	if _, err := selectDevice(devices, first.Name); err == nil {
		t.Fatal("accepted an ambiguous device name")
	}
}

func TestShellCommandQuotesAllArguments(t *testing.T) {
	actual := shellCommand("tool", "Dev's Scheme", "$(echo surprise)", "")
	expected := `'tool' 'Dev'\''s Scheme' '$(echo surprise)' ''`
	if actual != expected {
		t.Fatalf("shellCommand = %q, want %q", actual, expected)
	}
}

func TestOwnsLoopbackListener(t *testing.T) {
	connections := "  TCP  127.0.0.1:2222  0.0.0.0:0       LISTENING    6320\r\n" +
		"  TCP  127.0.0.1:2222  127.0.0.1:9876  ESTABLISHED  30480\r\n" +
		"  TCP  0.0.0.0:2223    0.0.0.0:0       LISTENING    6320\r\n"
	if !ownsLoopbackListener(connections, 2222, 6320) {
		t.Fatal("did not recognize the selected VM's SSH listener")
	}
	if ownsLoopbackListener(connections, 2222, 30480) || ownsLoopbackListener(connections, 2223, 6320) {
		t.Fatal("accepted an established connection or a listener on another address")
	}
}

func TestGuestLogForwardsProgressAndBuildErrors(t *testing.T) {
	var output bytes.Buffer
	log := guestLog{app: cli{log: &output, events: true}, stage: "upload", buildKind: "xcode"}
	for _, chunk := range []string{
		"archive output\nPOME_STA",
		"GE build\nerror: compiler failed\nPOME_STAGE boot\nlast",
		" message",
	} {
		if _, err := io.WriteString(&log, chunk); err != nil {
			t.Fatal(err)
		}
	}
	if err := log.flush(); err != nil {
		t.Fatal(err)
	}
	expected := "@pome {\"type\":\"log\",\"source\":\"system\",\"severity\":\"info\",\"message\":\"archive output\"}\n" +
		"@pome {\"stage\":\"build\",\"message\":\"Building the iOS app\"}\n" +
		"@pome {\"type\":\"log\",\"source\":\"xcode\",\"severity\":\"error\",\"message\":\"error: compiler failed\"}\n" +
		"@pome {\"stage\":\"boot\",\"message\":\"Waiting for the iPhone Simulator to boot\"}\n" +
		"@pome {\"type\":\"log\",\"source\":\"system\",\"severity\":\"info\",\"message\":\"last message\"}\n"
	if log.stage != "boot" || output.String() != expected {
		t.Fatalf("stage = %q, output = %q", log.stage, output.String())
	}
}

func TestGuestLogKeepsPlainCLIOutput(t *testing.T) {
	var output bytes.Buffer
	log := guestLog{app: cli{log: &output}, stage: "upload", buildKind: "xcode"}
	if _, err := io.WriteString(&log, "POME_SOURCE_ROOT /tmp/pome-build.abc/source\t/private/tmp/pome-build.abc/source\n"+
		"POME_STAGE pods\n[!] pod installation warning\r\n"); err != nil {
		t.Fatal(err)
	}
	if want := "Installing CocoaPods dependencies\n[!] pod installation warning\r\n"; output.String() != want {
		t.Fatalf("output = %q, want %q", output.String(), want)
	}
}

func TestGuestLogLinksOnlyFilesInTheBuildSnapshot(t *testing.T) {
	root := t.TempDir()
	const appFile = "My App/Main.swift"
	const vendoredPodFile = "Vendor/Local Pod/main.m"
	const podsFile = "ios/Pods/AnotherPod/Source.m"
	const generatedFile = "ios/Pods/Target Support Files/Pods-Runner/Pods-Runner.debug.xcconfig"
	for _, file := range []string{appFile, vendoredPodFile, podsFile} {
		local := filepath.Join(root, filepath.FromSlash(file))
		if err := os.MkdirAll(filepath.Dir(local), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(local, []byte("source"), 0644); err != nil {
			t.Fatal(err)
		}
	}

	const logicalRoot = "/Volumes/Mac User/Snapshots/pome-build.abc/source"
	const physicalRoot = "/private/var/folders/abc/pome-build.abc/source"
	const varAlias = "/var/folders/abc/pome-build.abc/source"
	const unrelatedRoot = "/private/tmp/pome-build.xyz/source"
	for _, flavor := range []string{"native", "flutter"} {
		t.Run(flavor, func(t *testing.T) {
			sourceFiles := make(map[string]struct{})
			if err := packSourceFiles(context.Background(), io.Discard, root, flavor == "flutter", sourceFiles); err != nil {
				t.Fatal(err)
			}
			var output bytes.Buffer
			log := guestLog{app: cli{log: &output, events: true}, stage: "upload", buildKind: flavor, sourceFiles: sourceFiles}
			if _, err := io.WriteString(&log, "POME_SOURCE_ROOT "+logicalRoot+"\t"+physicalRoot+"\n"+
				"POME_SOURCE_ROOT "+unrelatedRoot+"\t"+unrelatedRoot+"\nPOME_STAGE build\n"); err != nil {
				t.Fatal(err)
			}
			if strings.Contains(output.String(), "POME_SOURCE_ROOT") || strings.Contains(output.String(), logicalRoot) {
				t.Fatalf("guest snapshot markers leaked: %q", output.String())
			}
			podsLink := podsFile
			if flavor == "flutter" {
				// The Windows file exists, but Flutter's generated Pods are excluded from upload.
				podsLink = ""
			}
			for _, tc := range []struct{ file, relative string }{
				{varAlias + "/" + appFile, appFile},
				{physicalRoot + "/" + appFile, appFile},
				{logicalRoot + "/./" + appFile, appFile},
				{physicalRoot + "/" + vendoredPodFile, vendoredPodFile},
				{physicalRoot + "/" + podsFile, podsLink},
				{physicalRoot + "/" + generatedFile, ""},
				{physicalRoot + "-other/" + appFile, ""},
				{physicalRoot + "/../source/" + appFile, ""},
				{unrelatedRoot + "/" + appFile, ""},
				{"/Applications/Xcode.app/SDKs/" + appFile, ""},
				{appFile, ""},
			} {
				output.Reset()
				message := tc.file + ":8:17: warning: deprecated"
				if _, err := io.WriteString(&log, message+"\n"); err != nil {
					t.Fatal(err)
				}
				var event buildLogEvent
				wire := output.String()
				if err := json.Unmarshal([]byte(strings.TrimPrefix(wire, "@pome ")), &event); err != nil {
					t.Fatal(err)
				}
				if event.Message != message || event.File != tc.file || event.RelativeFile != tc.relative || event.Line != 8 || event.Column != 17 {
					t.Errorf("event = %+v, want original %q and relative file %q", event, tc.file, tc.relative)
				}
				if tc.relative == "" && strings.Contains(wire, `"relativeFile"`) {
					t.Errorf("encoded optional relativeFile for %q: %s", tc.file, wire)
				}
			}
		})
	}
}

func TestGuestLogClassifiesNativeBuild(t *testing.T) {
	log := guestLog{stage: "build", buildKind: "xcode", project: "Sample", scheme: "Sample"}
	cases := []struct {
		message  string
		expected buildLogEvent
	}{
		{"/tmp/project/My App/main.swift:8:17: warning: deprecated (in target 'Sample' from project 'Sample')",
			buildLogEvent{Source: "xcode-app", Severity: "warning", Target: "Sample", File: "/tmp/project/My App/main.swift", Line: 8, Column: 17}},
		{`SwiftCompile normal x86_64 /tmp/source/My\ App/main.swift (in target 'Sample' from project 'Sample')`,
			buildLogEvent{Source: "xcode-app", Severity: "info", Target: "Sample"}},
		{"/tmp/source/My App/main.swift:8:17: warning: deprecated",
			buildLogEvent{Source: "xcode-app", Severity: "warning", Target: "Sample", File: "/tmp/source/My App/main.swift", Line: 8, Column: 17}},
		{"CompileC /tmp/files/Debug/main.o /tmp/source/Vendor/LocalPod/main.m normal x86_64 objective-c (in target 'LocalPod' from project 'Pods')",
			buildLogEvent{Source: "xcode-pods", Severity: "info", Target: "LocalPod"}},
		{"/tmp/source/Vendor/LocalPod/main.m:5:2: warning: test pod",
			buildLogEvent{Source: "xcode-pods", Severity: "warning", Target: "LocalPod", File: "/tmp/source/Vendor/LocalPod/main.m", Line: 5, Column: 2}},
		{"/tmp/source/App/unrelated.m:1:1: error: cannot attribute to previous target",
			buildLogEvent{Source: "xcode", Severity: "error", File: "/tmp/source/App/unrelated.m", Line: 1, Column: 1}},
		{"/tmp/project/Pods/LocalPod/file.m:3:2: warning: debug (in target 'LocalPod' from project 'Pods')",
			buildLogEvent{Source: "xcode-pods", Severity: "warning", Target: "LocalPod", File: "/tmp/project/Pods/LocalPod/file.m", Line: 3, Column: 2}},
		{"/tmp/project/Pods/LocalPod.xcodeproj: warning: deployment target",
			buildLogEvent{Source: "xcode-pods", Severity: "warning", File: "/tmp/project/Pods/LocalPod.xcodeproj"}},
		{"ld: warning: library search path missing",
			buildLogEvent{Source: "xcode", Severity: "warning"}},
		{"note: other dependency (in target 'Other' from project 'Other')",
			buildLogEvent{Source: "xcode", Severity: "note", Target: "Other"}},
		{"    printf 'warning: this log describes a command'",
			buildLogEvent{Source: "xcode", Severity: "info"}},
	}
	for _, tc := range cases {
		t.Run(tc.message, func(t *testing.T) {
			tc.expected.Type, tc.expected.Message = "log", tc.message
			if got := log.classify(tc.message); got != tc.expected {
				t.Fatalf("event = %+v, want %+v", got, tc.expected)
			}
		})
	}
}

func TestGuestLogClassifiesFlutterReports(t *testing.T) {
	var output bytes.Buffer
	log := guestLog{app: cli{log: &output, events: true}, stage: "build", buildKind: "flutter", project: "Runner"}
	cases := []struct {
		line     string
		source   string
		severity string
	}{
		{"[  +10 ms] Running pod install...", "cocoapods", "info"},
		{"[        ] CocoaPods' output:", "cocoapods", "info"},
		{"↳", "cocoapods", "info"},
		{"    Installing LocalPod", "cocoapods", "info"},
		{"[        ] Error output from CocoaPods:", "cocoapods", "info"},
		{"    [!] CocoaPods could not find compatible versions for pod \"LocalPod\"", "cocoapods", "error"},
		{"Error running pod install", "cocoapods", "error"},
		{"[        ] Running Xcode build...", "xcode", "info"},
		{"[   +1 ms] warning: build script (in target 'Runner' from project 'Runner')", "xcode-app", "warning"},
		{"\x1b[31m/tmp/source/ios/Pods/LocalPod/main.m:2:9: fatal error: missing header\x1b[0m", "xcode-pods", "error"},
		{"[        ] Xcode build done.                 1.2s", "xcode", "info"},
		{"[        ] Error output from Xcode build:", "xcode", "info"},
		{"    ** BUILD FAILED **", "xcode", "error"},
		{"[        ] exiting with code 1", "flutter", "info"},
	}
	for _, tc := range cases {
		if _, err := io.WriteString(&log, tc.line+"\n"); err != nil {
			t.Fatal(err)
		}
	}
	lines := strings.Split(strings.TrimSuffix(output.String(), "\n"), "\n")
	if len(lines) != len(cases) {
		t.Fatalf("got %d log records, want %d", len(lines), len(cases))
	}
	for i, line := range lines {
		payload, ok := strings.CutPrefix(line, "@pome ")
		if !ok {
			t.Fatalf("missing event prefix: %q", line)
		}
		var event buildLogEvent
		if err := json.Unmarshal([]byte(payload), &event); err != nil {
			t.Fatal(err)
		}
		tc := cases[i]
		if event.Message != tc.line || event.Source != tc.source || event.Severity != tc.severity {
			t.Errorf("event = %+v, want %q %q for %q", event, tc.source, tc.severity, tc.line)
		}
	}
}
