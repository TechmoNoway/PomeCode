package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"
)

//go:embed guest-preview.sh
var guestPreview string

// Standalone previews support the default macro and its optional display name.
var previewMacro = regexp.MustCompile(`(?m)^[ \t]*#Preview[ \t]*(?:\([ \t]*"(?:[^"\\]|\\.)*"[ \t]*\)[ \t]*)?\s*\{`)

func previewEntry(source string) (string, error) {
	loc := previewMacro.FindStringIndex(source)
	if loc == nil {
		return "", errors.New("add a standalone #Preview { ... } block to this SwiftUI file")
	}
	return source[:loc[0]] + "@MainActor @ViewBuilder private func pomeCanvasContent() -> some View {" + source[loc[1]:] + `

@main struct PomeCanvasApp: App {
    var body: some Scene { WindowGroup { pomeCanvasContent() } }
}
`, nil
}

func (app cli) preview(ctx context.Context, args []string) error {
	flags := flag.NewFlagSet("preview", flag.ContinueOnError)
	flags.SetOutput(app.log)
	file := flags.String("file", "", "SwiftUI source file")
	device := flags.String("device", "", "simulator UDID or name")
	buffer := flags.Bool("stdin", false, "read unsaved editor text from stdin")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || !strings.EqualFold(filepath.Ext(*file), ".swift") {
		return errors.New("supply --file with a SwiftUI source file")
	}
	var input io.Reader = os.Stdin
	if !*buffer {
		f, err := os.Open(*file)
		if err != nil {
			return err
		}
		defer f.Close()
		input = f
	}
	const limit = 512 * 1024
	body, err := io.ReadAll(io.LimitReader(input, limit+1))
	if err != nil {
		return err
	}
	if len(body) > limit || !utf8.Valid(body) {
		return errors.New("preview requires a UTF-8 Swift file up to 512 KiB")
	}
	source, err := previewEntry(strings.TrimPrefix(string(body), "\uFEFF"))
	if err != nil {
		return err
	}
	if err := app.ready(ctx, true); err != nil {
		return err
	}
	devices, err := app.devices(ctx)
	if err != nil {
		return err
	}
	selected, err := selectDevice(devices, *device)
	if err != nil {
		return err
	}
	path, err := filepath.Abs(*file)
	if err != nil {
		return err
	}
	digest := sha256.Sum256([]byte(path))
	bundle := fmt.Sprintf("dev.pomecode.preview.p%x", digest[:8])
	var output bytes.Buffer
	build, cancel := context.WithTimeout(ctx, 15*time.Minute)
	defer cancel()
	if err := app.ssh(build, strings.NewReader(source), &output, app.log, "/bin/sh", "-c", guestPreview, "pome-preview", selected.UDID, bundle); err != nil {
		if build.Err() != nil {
			return fmt.Errorf("build and launch preview: %w", build.Err())
		}
		return err
	}
	if strings.TrimSpace(output.String()) != bundle {
		return errors.New("preview did not launch")
	}
	selected.State = "Booted"
	return json.NewEncoder(app.out).Encode(struct {
		Device simulator `json:"device"`
		Bundle string    `json:"bundleId"`
	}{selected, bundle})
}
