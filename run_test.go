package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"reflect"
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

func TestGuestLogForwardsProgressAndBuildErrors(t *testing.T) {
	var output bytes.Buffer
	log := guestLog{app: cli{log: &output, events: true}, stage: "upload"}
	for _, chunk := range []string{
		"archive output\nPOME_STA",
		"GE build\ncompiler error\nPOME_STAGE boot\nlast",
		" message",
	} {
		if _, err := io.WriteString(&log, chunk); err != nil {
			t.Fatal(err)
		}
	}
	if err := log.flush(); err != nil {
		t.Fatal(err)
	}
	expected := "archive output\n" +
		"@pome {\"stage\":\"build\",\"message\":\"Building the iOS app\"}\n" +
		"compiler error\n" +
		"@pome {\"stage\":\"boot\",\"message\":\"Waiting for the iPhone Simulator to boot\"}\n" +
		"last message"
	if log.stage != "boot" || output.String() != expected {
		t.Fatalf("stage = %q, output = %q", log.stage, output.String())
	}
}
