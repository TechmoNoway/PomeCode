package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"path"
	"regexp"
	"strconv"
	"strings"
)

const guestProgressPrefix = "POME_STAGE "
const guestSourceRootPrefix = "POME_SOURCE_ROOT "

var guestStages = map[string]string{
	"upload":  "Uploading project source to macOS",
	"pods":    "Installing CocoaPods dependencies",
	"schemes": "Finding Xcode schemes",
	"build":   "Building the iOS app",
	"boot":    "Waiting for the iPhone Simulator to boot",
	"install": "Installing the app on the iPhone Simulator",
	"launch":  "Launching the app on the iPhone Simulator",
}

func (app cli) progress(stage, message string) {
	if app.events {
		payload, _ := json.Marshal(struct {
			Stage   string `json:"stage"`
			Message string `json:"message"`
		}{stage, message})
		fmt.Fprintf(app.log, "@pome %s\n", payload)
		return
	}
	fmt.Fprintln(app.log, message)
}

// guestLog forwards build output and translates whole stage lines from the guest.
type guestLog struct {
	app           cli
	stage         string
	line          []byte
	buildKind     string
	project       string
	scheme        string
	flutterBlock  string
	flutterXcode  bool
	compileLine   string
	compileTarget string
	compileSource string
	sourceRoots   []string
	sourceFiles   map[string]struct{}
}

func (log *guestLog) Write(p []byte) (int, error) {
	log.line = append(log.line, p...)
	for {
		line, rest, ok := bytes.Cut(log.line, []byte{'\n'})
		if !ok {
			break
		}
		if err := log.writeLine(log.line[:len(line)+1]); err != nil {
			return 0, err
		}
		log.line = rest
	}
	return len(p), nil
}

func (log *guestLog) flush() error {
	if len(log.line) == 0 {
		return nil
	}
	err := log.writeLine(log.line)
	log.line = nil
	return err
}

func (log *guestLog) writeLine(raw []byte) error {
	line := string(bytes.TrimSuffix(bytes.TrimSuffix(raw, []byte{'\n'}), []byte{'\r'}))
	if roots, ok := strings.CutPrefix(line, guestSourceRootPrefix); ok && log.stage == "upload" {
		if log.app.events && log.sourceRoots == nil {
			log.sourceRoots = parseGuestSourceRoots(roots)
		}
		return nil
	}
	if stage, ok := strings.CutPrefix(line, guestProgressPrefix); ok {
		if message, ok := guestStages[stage]; ok {
			log.stage = stage
			log.app.progress(stage, message)
			return nil
		}
	}
	if !log.app.events {
		_, err := log.app.log.Write(raw)
		return err
	}
	payload, _ := json.Marshal(log.classify(line))
	_, err := fmt.Fprintf(log.app.log, "@pome %s\n", payload)
	return err
}

type buildLogEvent struct {
	Type         string `json:"type"`
	Source       string `json:"source"`
	Severity     string `json:"severity"`
	Message      string `json:"message"`
	Target       string `json:"target,omitempty"`
	File         string `json:"file,omitempty"`
	RelativeFile string `json:"relativeFile,omitempty"`
	Line         int    `json:"line,omitempty"`
	Column       int    `json:"column,omitempty"`
}

func parseGuestSourceRoots(payload string) []string {
	roots := make([]string, 0, 2)
	logical, physical, ok := strings.Cut(payload, "\t")
	if !ok || strings.Contains(physical, "\t") {
		return roots
	}
	for _, root := range []string{logical, physical} {
		if !path.IsAbs(root) {
			continue
		}
		root = canonicalGuestPath(root)
		if path.Base(root) == "source" && strings.HasPrefix(path.Base(path.Dir(root)), "pome-build.") {
			if len(roots) == 0 || roots[0] != root {
				roots = append(roots, root)
			}
		}
	}
	return roots
}

func canonicalGuestPath(file string) string {
	file = path.Clean(file)
	// macOS can report paths below /var and /tmp with or without /private.
	if strings.HasPrefix(file, "/private/var/") || strings.HasPrefix(file, "/private/tmp/") {
		return strings.TrimPrefix(file, "/private")
	}
	return file
}

func (log *guestLog) relativeFile(file string) string {
	if !path.IsAbs(file) || strings.HasSuffix(file, "/..") || strings.Contains(file, "/../") {
		return ""
	}
	file = canonicalGuestPath(file)
	for _, root := range log.sourceRoots {
		if relative, ok := strings.CutPrefix(file, root+"/"); ok {
			if _, included := log.sourceFiles[relative]; included {
				return relative
			}
		}
	}
	return ""
}

var (
	ansiEscape      = regexp.MustCompile(`\x1b\[[0-?]*[ -/]*[@-~]`)
	flutterTrace    = regexp.MustCompile(`^\[[ \t]*(?:[+-]?[0-9]+ ms)?[ \t]*\] ?`)
	xcodeTargetInfo = regexp.MustCompile(`\(in target '(.+?)' from project '(.+?)'\)\s*$`)
	compileCommand  = regexp.MustCompile(`^(?:CompileC|ScanDependencies|SwiftCompile|SwiftEmitModule|CompileSwift|SwiftDriver)[ \t]`)
	escapedPath     = strings.NewReplacer(`\ `, " ", `\(`, "(", `\)`, ")")
	fileDiagnostic  = regexp.MustCompile(`(?i)^(.+?):([0-9]+)(?::([0-9]+))?:[ \t]*(fatal error|error|warning|note):`)
	pathDiagnostic  = regexp.MustCompile(`(?i)^((?:[A-Z]:)?[\\/][^\r\n]*?|[^:\r\n]+?\.xcodeproj):[ \t]*(fatal error|error|warning|note):`)
	bareDiagnostic  = regexp.MustCompile(`(?i)^(?:(?:xcodebuild|ld|clang|swiftc|libtool|sh):[ \t]*)?(fatal error|error|warning|note):`)
)

func (log *guestLog) classify(raw string) buildLogEvent {
	line := ansiEscape.ReplaceAllString(raw, "")
	event := buildLogEvent{Type: "log", Source: "system", Severity: "info", Message: raw}
	switch log.stage {
	case "pods":
		event.Source = "cocoapods"
	case "build":
		if log.buildKind == "flutter" {
			line = flutterTrace.ReplaceAllString(line, "")
			event.Source = log.flutterSource(line)
		} else {
			event.Source = "xcode"
		}
	}
	line = strings.TrimSpace(line)
	switch {
	case event.Source == "cocoapods" && strings.HasPrefix(line, "[!]"):
		event.Severity = "warning"
		lower := strings.ToLower(line)
		if strings.Contains(lower, "could not find compatible versions") || strings.Contains(lower, "unable to find a specification") ||
			strings.Contains(lower, "invalid `podfile`") || strings.Contains(lower, "no podspec found") {
			event.Severity = "error"
		}
	case event.Source == "cocoapods" && strings.HasPrefix(line, "Error running pod install"):
		event.Severity = "error"
	case line == "** BUILD FAILED **":
		event.Severity = "error"
	default:
		event.readDiagnostic(line)
	}
	if event.Source == "xcode" || event.Source == "flutter" {
		log.classifyXcode(&event, line)
	}
	event.RelativeFile = log.relativeFile(event.File)
	return event
}

func (event *buildLogEvent) readDiagnostic(line string) {
	severity := ""
	if match := fileDiagnostic.FindStringSubmatch(line); match != nil {
		event.File = match[1]
		event.Line, _ = strconv.Atoi(match[2])
		event.Column, _ = strconv.Atoi(match[3])
		severity = match[4]
	} else if match := pathDiagnostic.FindStringSubmatch(line); match != nil {
		event.File = match[1]
		severity = match[2]
	} else if match := bareDiagnostic.FindStringSubmatch(line); match != nil {
		severity = match[1]
	}
	if severity != "" {
		event.Severity = strings.TrimPrefix(strings.ToLower(severity), "fatal ")
	}
}

func (log *guestLog) classifyXcode(event *buildLogEvent, line string) {
	if match := xcodeTargetInfo.FindStringSubmatch(line); match != nil {
		event.Target = match[1]
		project := match[2]
		switch {
		case project == "Pods" || strings.HasPrefix(event.Target, "Pods-"):
			event.Source = "xcode-pods"
		case project == log.project || event.Target == log.scheme:
			event.Source = "xcode-app"
		default:
			event.Source = "xcode"
		}
		if compileCommand.MatchString(line) {
			log.compileLine = " " + escapedPath.Replace(line[:strings.LastIndex(line, "(in target '")])
			log.compileTarget = event.Target
			log.compileSource = event.Source
		}
	} else if event.File != "" && strings.Contains(log.compileLine, " "+event.File+" ") {
		// Compiler diagnostics can omit the target. Match the file against
		// the preceding compile command before applying its target metadata.
		event.Target = log.compileTarget
		event.Source = log.compileSource
	}
	if event.Source != "xcode-app" && event.File != "" {
		file := strings.ReplaceAll(event.File, `\`, "/")
		if strings.Contains("/"+file, "/Pods/") {
			event.Source = "xcode-pods"
		}
	}
}

// Flutter can forward buffered output as an indented report or an Xcode trace.
func (log *guestLog) flutterSource(line string) string {
	trimmed := strings.TrimSpace(line)
	if log.flutterBlock != "" {
		if strings.HasPrefix(line, "    ") || trimmed == "↳" || trimmed == "" {
			return log.flutterBlock
		}
		log.flutterBlock = ""
	}
	switch trimmed {
	case "CocoaPods' output:", "Error output from CocoaPods:":
		log.flutterBlock = "cocoapods"
		return log.flutterBlock
	case "Xcode's output:", "Error output from Xcode build:":
		log.flutterBlock = "xcode"
		return log.flutterBlock
	}
	switch {
	case strings.HasPrefix(trimmed, "Running pod install") || strings.HasPrefix(trimmed, "Error running pod install"):
		return "cocoapods"
	case strings.HasPrefix(trimmed, "Xcode build done."), strings.HasPrefix(trimmed, "Xcode archive done."):
		log.flutterXcode = false
		return "xcode"
	case strings.HasPrefix(trimmed, "Running Xcode build"),
		strings.HasPrefix(trimmed, "executing: ") && strings.Contains(trimmed, "xcodebuild ") && strings.Contains(trimmed, "-resultBundlePath "):
		log.flutterXcode = true
	}
	if log.flutterXcode {
		return "xcode"
	}
	return "flutter"
}
