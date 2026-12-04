package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"slices"
	"strconv"
	"strings"
)

func (app cli) schemes(ctx context.Context, args []string) error {
	flags := flag.NewFlagSet("schemes", flag.ContinueOnError)
	flags.SetOutput(app.log)
	source := flags.String("source", ".", "local project root to upload")
	project := flags.String("project", "", ".xcodeproj path relative to --source")
	workspace := flags.String("workspace", "", ".xcworkspace path relative to --source")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || (*project == "") == (*workspace == "") {
		return errors.New("supply exactly one of --project or --workspace (see 'pome schemes --help')")
	}
	root, err := projectSourceRoot(*source)
	if err != nil {
		return err
	}
	targetFlag, targetPath, err := selectXcodeTarget(root, *project, *workspace)
	if err != nil {
		return err
	}
	if err := app.checkSSH(); err != nil {
		return err
	}
	archive, err := app.sourceArchive(ctx, root, false, nil)
	if err != nil {
		return err
	}
	defer removeSourceArchive(archive)
	if err := app.ready(ctx, true); err != nil {
		return err
	}

	var result bytes.Buffer
	log := guestLog{app: app, stage: "upload"}
	app.progress("upload", guestStages["upload"])
	err = app.ssh(ctx, archive, &result, &log, "/bin/sh", "-c", guestRun, "pome",
		"schemes", targetFlag, targetPath, strconv.FormatBool(app.events))
	if err := errors.Join(err, log.flush()); err != nil {
		return fmt.Errorf("%s: %w (see guest log above)", guestStages[log.stage], err)
	}
	names, err := parseXcodeSchemes(result.Bytes())
	if err != nil {
		return err
	}
	return json.NewEncoder(app.out).Encode(names)
}

func parseXcodeSchemes(output []byte) ([]string, error) {
	type container struct {
		Schemes []string `json:"schemes"`
	}
	// Xcode can print package-resolution messages ahead of the JSON object.
	for len(output) != 0 {
		output = bytes.TrimLeft(output, " \t\n\r")
		if len(output) != 0 && output[0] == '{' {
			var result struct {
				Project   *container `json:"project"`
				Workspace *container `json:"workspace"`
			}
			if err := json.NewDecoder(bytes.NewReader(output)).Decode(&result); err == nil {
				listed := result.Workspace
				if listed == nil {
					listed = result.Project
				}
				if listed != nil {
					names := make([]string, 0, len(listed.Schemes))
					for _, name := range listed.Schemes {
						if strings.TrimSpace(name) != "" {
							names = append(names, name)
						}
					}
					slices.Sort(names)
					return slices.Compact(names), nil
				}
			}
		}
		_, output, _ = bytes.Cut(output, []byte{'\n'})
	}
	return nil, errors.New("Xcode did not return a valid project or workspace scheme list")
}
