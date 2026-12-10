package main

import (
	"context"
	"errors"
	"flag"
)

func (app cli) xcodeProject(ctx context.Context, args []string) error {
	flags := flag.NewFlagSet("xcode", flag.ContinueOnError)
	flags.SetOutput(app.log)
	source := flags.String("source", ".", "project root")
	project := flags.String("project", "", "relative Xcode project")
	workspace := flags.String("workspace", "", "relative Xcode workspace")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || (*project == "") == (*workspace == "") {
		return errors.New("select one --project or --workspace")
	}
	root, err := projectSourceRoot(*source)
	if err != nil {
		return err
	}
	_, target, err := selectXcodeTarget(root, *project, *workspace)
	if err != nil {
		return err
	}
	archive, err := app.sourceArchive(ctx, root, false, nil)
	if err != nil {
		return err
	}
	defer removeSourceArchive(archive)
	if err := app.ready(ctx, false); err != nil {
		return err
	}
	return app.ssh(ctx, archive, app.out, app.log, "/bin/sh", "-c", `
set -eu
parent="$HOME/Developer/PomeCode"
/bin/mkdir -p "$parent"
project=$(/usr/bin/mktemp -d "$parent/Workspace.XXXXXXXX")
trap '/bin/rm -rf -- "$project"' EXIT
/usr/bin/tar -xzf - -C "$project"
developer=$(/usr/bin/xcode-select -p)
/usr/bin/open -a "${developer%/Contents/Developer}" "$project/$1"
trap - EXIT
printf '%s\n' "$project/$1"
`, "pome-xcode", target)
}
