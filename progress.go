package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
)

const guestProgressPrefix = "POME_STAGE "

var guestStages = map[string]string{
	"upload":  "Uploading project source to macOS",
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
	app   cli
	stage string
	line  []byte
}

func (log *guestLog) Write(p []byte) (int, error) {
	log.line = append(log.line, p...)
	for {
		line, rest, ok := bytes.Cut(log.line, []byte{'\n'})
		if !ok {
			break
		}
		if stage, ok := bytes.CutPrefix(line, []byte(guestProgressPrefix)); ok {
			if message, ok := guestStages[string(stage)]; ok {
				log.stage = string(stage)
				log.app.progress(log.stage, message)
				log.line = rest
				continue
			}
		}
		if _, err := log.app.log.Write(log.line[:len(line)+1]); err != nil {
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
	_, err := io.WriteString(log.app.log, string(log.line))
	return err
}
