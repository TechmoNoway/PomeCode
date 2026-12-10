package main

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

func (app cli) build(ctx context.Context, action string, args []string) error {
	flags := flag.NewFlagSet(action, flag.ContinueOnError)
	flags.SetOutput(app.log)
	source := flags.String("source", ".", "local project root to upload")
	project := flags.String("project", "", ".xcodeproj path relative to --source")
	workspace := flags.String("workspace", "", ".xcworkspace path relative to --source")
	scheme := flags.String("scheme", "", "shared Xcode scheme")
	device := flags.String("device", "", "iPhone simulator UDID or unique name")
	appBundle := flags.String("app", "", "built .app directory name, if the build produces multiple apps")
	flutter := flags.Bool("flutter", false, "build a Flutter iOS app using Flutter in macOS")
	flavor := flags.String("flavor", "", "Flutter iOS flavor, when using --flutter")
	bootTimeout := flags.Duration("boot-timeout", 8*time.Minute, "maximum time to wait for the iPhone Simulator")
	var breakpoints []debugPoint
	if action == "debug" {
		flags.Func("breakpoint", "project-relative source path and line (file:line, repeatable)", func(value string) error {
			index := strings.LastIndexByte(value, ':')
			if index <= 0 || !filepath.IsLocal(value[:index]) {
				return errors.New("breakpoint must be a project-relative path and line")
			}
			line, err := strconv.Atoi(value[index+1:])
			if err != nil || line < 1 {
				return errors.New("breakpoint line must be a positive integer")
			}
			breakpoints = append(breakpoints, debugPoint{filepath.ToSlash(filepath.Clean(value[:index])), line})
			return nil
		})
	}
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("usage: pome %s [options] (see 'pome %s --help')", action, action)
	}
	if *bootTimeout < time.Second || *bootTimeout%time.Second != 0 {
		return errors.New("--boot-timeout must be a positive whole number of seconds")
	}
	if *flavor != "" && !*flutter {
		return errors.New("--flavor requires --flutter")
	}
	if err := app.checkSSH(); err != nil {
		return err
	}
	root, err := projectSourceRoot(*source)
	if err != nil {
		return err
	}
	if *appBundle != "" && (strings.ContainsAny(*appBundle, "/\\") || !strings.HasSuffix(*appBundle, ".app") || *appBundle == ".app") {
		return errors.New("--app must be a .app directory name")
	}
	kind := "xcode"
	targetFlag, targetPath := "", ""
	if *flutter {
		kind = "flutter"
		if *project != "" || *workspace != "" || *scheme != "" {
			return errors.New("--flutter cannot be combined with --project, --workspace or --scheme")
		}
		if _, err := os.Stat(filepath.Join(root, "pubspec.yaml")); err != nil {
			return fmt.Errorf("find Flutter pubspec.yaml: %w", err)
		}
	} else {
		if (*project == "") == (*workspace == "") || strings.TrimSpace(*scheme) == "" {
			return errors.New("supply --scheme and exactly one of --project or --workspace (or use --flutter)")
		}
		targetFlag, targetPath, err = selectXcodeTarget(root, *project, *workspace)
		if err != nil {
			return err
		}
	}

	var sourceFiles map[string]struct{}
	if app.events {
		sourceFiles = make(map[string]struct{})
	}
	archive, err := app.sourceArchive(ctx, root, *flutter, sourceFiles)
	if err != nil {
		return err
	}
	defer removeSourceArchive(archive)
	if err := app.ready(ctx, true); err != nil {
		return err
	}
	devices, err := app.devices(ctx)
	if err != nil {
		return err
	}
	chosen, err := selectDevice(devices, *device)
	if err != nil {
		return err
	}
	flutterPath := app.Flutter
	if flutterPath == "" {
		flutterPath = "flutter"
	}
	var result bytes.Buffer
	projectName := strings.TrimSuffix(filepath.Base(targetPath), filepath.Ext(targetPath))
	if kind == "flutter" {
		projectName = "Runner"
	}
	log := guestLog{
		app: app, stage: "upload", buildKind: kind, project: projectName, scheme: *scheme,
		sourceFiles: sourceFiles,
	}
	app.progress("upload", fmt.Sprintf("Sending project source for %s (%s)", chosen.Name, chosen.UDID))
	err = app.ssh(ctx, archive, &result, &log, "/bin/sh", "-c", guestRun, "pome",
		kind, targetFlag, targetPath, *scheme, chosen.UDID, *appBundle, flutterPath,
		strconv.FormatInt(int64(*bootTimeout/time.Second), 10), action, strconv.FormatBool(app.events), *flavor)
	if err := errors.Join(err, log.flush()); err != nil {
		return fmt.Errorf("%s on %s: %w (see guest log above)", guestStages[log.stage], chosen.Name, err)
	}
	if action == "debug" {
		return app.debugSession(ctx, chosen.UDID, result.String(), breakpoints)
	}
	bundleID := strings.TrimSpace(result.String())
	if bundleID == "" || strings.ContainsAny(bundleID, " \r\n\t") {
		return errors.New("guest did not return a single app bundle identifier")
	}
	if action == "run" {
		chosen.State = "Booted"
	}
	return json.NewEncoder(app.out).Encode(struct {
		Device simulator `json:"device"`
		App    string    `json:"bundleId"`
	}{chosen, bundleID})
}

func projectSourceRoot(source string) (string, error) {
	root, err := filepath.Abs(source)
	if err != nil {
		return "", err
	}
	root, err = filepath.EvalSymlinks(root)
	if err != nil {
		return "", fmt.Errorf("open source root: %w", err)
	}
	return root, nil
}

func selectXcodeTarget(root, project, workspace string) (string, string, error) {
	flagName, target := "-project", project
	if workspace != "" {
		flagName, target = "-workspace", workspace
	}
	resolved, err := xcodeTarget(root, flagName, target)
	return flagName, resolved, err
}

func (app cli) sourceArchive(ctx context.Context, root string, flutter bool, sourceFiles map[string]struct{}) (*os.File, error) {
	app.progress("pack", "Packing project source")
	archive, err := os.CreateTemp("", "pome-source-*.tar.gz")
	if err != nil {
		return nil, err
	}
	if err := packSourceFiles(ctx, archive, root, flutter, sourceFiles); err != nil {
		removeSourceArchive(archive)
		return nil, fmt.Errorf("pack project: %w", err)
	}
	if _, err := archive.Seek(0, io.SeekStart); err != nil {
		removeSourceArchive(archive)
		return nil, err
	}
	return archive, nil
}

func removeSourceArchive(archive *os.File) {
	archive.Close()
	os.Remove(archive.Name())
}

func xcodeTarget(root, flagName, target string) (string, error) {
	target = filepath.Clean(target)
	extension := ".xcodeproj"
	if flagName == "-workspace" {
		extension = ".xcworkspace"
	}
	if !filepath.IsLocal(target) || !strings.HasSuffix(target, extension) {
		return "", fmt.Errorf("%s must be a relative %s path inside --source", flagName, extension)
	}
	full := filepath.Join(root, target)
	resolved, err := filepath.EvalSymlinks(full)
	if errors.Is(err, os.ErrNotExist) && flagName == "-workspace" {
		// CocoaPods can generate the workspace after the source snapshot is uploaded.
		parent, parentErr := filepath.EvalSymlinks(filepath.Dir(full))
		if parentErr == nil {
			relative, relativeErr := filepath.Rel(root, parent)
			podfile, podfileErr := os.Stat(filepath.Join(parent, "Podfile"))
			if relativeErr == nil && filepath.IsLocal(relative) && podfileErr == nil && podfile.Mode().IsRegular() {
				return filepath.ToSlash(target), nil
			}
		}
	}
	if err != nil {
		return "", fmt.Errorf("find Xcode target: %w", err)
	}
	if relative, err := filepath.Rel(root, resolved); err != nil || !filepath.IsLocal(relative) {
		return "", errors.New("Xcode target resolves outside --source")
	}
	info, err := os.Stat(full)
	if err != nil {
		return "", err
	}
	if !info.IsDir() {
		return "", errors.New("Xcode target must be a directory")
	}
	return filepath.ToSlash(target), nil
}

func packSource(ctx context.Context, destination io.Writer, root string, flutter bool) error {
	return packSourceFiles(ctx, destination, root, flutter, nil)
}

func packSourceFiles(ctx context.Context, destination io.Writer, root string, flutter bool, sourceFiles map[string]struct{}) error {
	compressed := gzip.NewWriter(destination)
	archive := tar.NewWriter(compressed)
	walkErr := filepath.WalkDir(root, func(path string, entry fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		if path == root {
			if !entry.IsDir() {
				return errors.New("--source must be a directory")
			}
			return nil
		}
		relative, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		name := filepath.ToSlash(relative)
		if entry.Name() == ".git" || entry.Name() == "xcuserdata" ||
			(flutter && (name == ".dart_tool" || name == "build" || name == "ios/Pods" ||
				name == "ios/.symlinks" || name == "ios/Flutter/ephemeral" || name == ".flutter-plugins-dependencies")) {
			if entry.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		info, err := entry.Info()
		if err != nil {
			return err
		}
		link := ""
		switch {
		case info.Mode()&os.ModeSymlink != 0:
			link, err = os.Readlink(path)
			if err != nil {
				return err
			}
			if filepath.IsAbs(link) || filepath.VolumeName(link) != "" {
				return fmt.Errorf("source symlink %q points outside --source", name)
			}
			resolved, err := filepath.EvalSymlinks(path)
			if err != nil {
				return fmt.Errorf("resolve source symlink %q: %w", name, err)
			}
			relativeTarget, err := filepath.Rel(root, resolved)
			if err != nil || !filepath.IsLocal(relativeTarget) {
				return fmt.Errorf("source symlink %q points outside --source", name)
			}
			link, err = filepath.Rel(filepath.Dir(path), resolved)
			if err != nil {
				return err
			}
			link = filepath.ToSlash(link)
		case !info.Mode().IsRegular() && !info.IsDir():
			return fmt.Errorf("unsupported source entry %q (%s)", name, info.Mode())
		}
		header, err := tar.FileInfoHeader(info, link)
		if err != nil {
			return err
		}
		header.Name = name
		if err := archive.WriteHeader(header); err != nil || !info.Mode().IsRegular() {
			return err
		}
		file, err := os.Open(path)
		if err != nil {
			return err
		}
		defer file.Close()
		_, err = io.Copy(archive, file)
		if err == nil && sourceFiles != nil {
			sourceFiles[name] = struct{}{}
		}
		return err
	})
	return errors.Join(walkErr, archive.Close(), compressed.Close())
}
