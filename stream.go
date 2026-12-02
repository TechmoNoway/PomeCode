package main

import (
	"context"
	_ "embed"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
)

//go:embed stream-guest.sh
var streamGuest string

func (app cli) stream(ctx context.Context, args []string) error {
	flags := flag.NewFlagSet("stream", flag.ContinueOnError)
	flags.SetOutput(app.log)
	device := flags.String("device", "", "booted iPhone simulator UDID or unique name")
	watchStdin := flags.Bool("watch-stdin", false, "stop the stream when the viewer closes stdin")
	control := flags.Bool("input", false, "forward simulator input events from stdin")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 {
		return errors.New("usage: pome stream [--device UDID] [--input]")
	}
	var input io.Reader
	mode := "view"
	if *control || *watchStdin {
		watch, cancel := context.WithCancel(ctx)
		defer cancel()
		var destination io.Writer = io.Discard
		if *control {
			reader, writer, err := os.Pipe()
			if err != nil {
				return fmt.Errorf("create simulator input pipe: %w", err)
			}
			defer reader.Close()
			defer writer.Close()
			input, destination = reader, writer
			mode = "input"
		}
		go func() {
			_, _ = io.Copy(destination, os.Stdin)
			cancel()
		}()
		ctx = watch
	}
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
	if chosen.State != "Booted" {
		return fmt.Errorf("%s is not booted; use Run on iPhone first", chosen.Name)
	}
	err = app.ssh(ctx, input, app.out, app.log, "/bin/sh", "-c", streamGuest, "pome", chosen.Name, mode, chosen.UDID)
	if ctx.Err() != nil {
		return nil
	}
	if err != nil {
		return fmt.Errorf("stream %s: %w", chosen.Name, err)
	}
	return nil
}
