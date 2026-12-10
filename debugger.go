package main

import (
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path"
	"strings"
	"time"
)

//go:embed guest-debugger.py
var guestDebugger string

type debugPoint struct {
	Path string `json:"path"`
	Line int    `json:"line"`
}

func (app cli) debugSession(ctx context.Context, device, prepared string, points []debugPoint) error {
	work, bundle, ok := strings.Cut(strings.TrimSpace(prepared), "\n")
	work = path.Clean(work)
	if !ok || !path.IsAbs(work) || path.Clean(work) != work ||
		!strings.HasPrefix(path.Base(work), "pome-build.") || strings.ContainsAny(bundle, " \t\r\n") || bundle == "" {
		return errors.New("invalid debugger session returned by build")
	}
	// Also clean up if a disconnect prevents the remote shell's exit trap running.
	cleanup := `base=${TMPDIR:-/tmp}; case "$1" in "${base%/}"/pome-build.*) test ! -d "$1" || /bin/rm -rf -- "$1";; esac`
	defer func() {
		c, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		_ = app.ssh(c, nil, io.Discard, app.log, "/bin/sh", "-c", cleanup, "cleanup", work)
	}()
	data, err := json.Marshal(points)
	if err != nil {
		return err
	}
	return app.ssh(ctx, os.Stdin, app.out, app.log, "/bin/sh", "-c", `
set -eu
trap '/bin/rm -rf -- "$1"' EXIT
export PYTHONPATH="$(/usr/bin/xcrun lldb -P)"
/usr/bin/xcrun python3 -u -c "$5" "$1/source" "$2" "$3" "$4"
`, "pome-debug", work, device, bundle, string(data), guestDebugger)
}
