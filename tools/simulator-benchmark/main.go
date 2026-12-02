// simulator-benchmark measures the SSH stream on a portrait iPhone in Settings.
package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"image"
	"image/jpeg"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"time"
)

type frame struct {
	at     time.Time
	pixels [16 * 20]uint8
}

type point struct{ X, Y float64 }

func readPackets(stream io.Reader, handle func([]byte) error) error {
	reader := bufio.NewReader(stream)
	for {
		var size uint32
		if err := binary.Read(reader, binary.BigEndian, &size); err != nil {
			return err
		}
		if size > 4*1024*1024 {
			return fmt.Errorf("frame exceeds size limit")
		}
		if size == 0 {
			continue
		}
		packet := make([]byte, size)
		if _, err := io.ReadFull(reader, packet); err != nil {
			return err
		}
		if err := handle(packet); err != nil {
			return err
		}
	}
}

func receive(ctx context.Context, stream io.Reader, output chan<- frame, decoder string) {
	defer close(output)
	emit := func(img image.Image) error {
		decoded := frame{at: time.Now()}
		bounds := img.Bounds()
		for i := range decoded.pixels {
			x := bounds.Min.X + int(float64(bounds.Dx())*(.16+float64(i%16)*.038))
			y := bounds.Min.Y + int(float64(bounds.Dy())*(.15+float64(i/16)*.033))
			switch img := img.(type) {
			case *image.YCbCr:
				decoded.pixels[i] = img.Y[img.YOffset(x, y)]
			case *image.Gray:
				decoded.pixels[i] = img.Pix[img.PixOffset(x, y)]
			default:
				r, g, b, _ := img.At(x, y).RGBA()
				decoded.pixels[i] = uint8((r + 2*g + b) >> 10)
			}
		}
		select {
		case output <- decoded:
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	if decoder != "" {
		if err := decodeH264(ctx, decoder, stream, emit); err != nil && ctx.Err() == nil {
			fmt.Fprintln(os.Stderr, "H.264 decoder:", err)
		}
		return
	}
	_ = readPackets(stream, func(packet []byte) error {
		img, err := jpeg.Decode(bytes.NewReader(packet))
		if err != nil {
			return err
		}
		return emit(img)
	})
}

func decodeH264(ctx context.Context, decoder string, stream io.Reader, emit func(image.Image) error) error {
	command := exec.CommandContext(ctx, decoder, "-hide_banner", "-loglevel", "error",
		"-flags", "low_delay", "-probesize", "32", "-analyzeduration", "0", "-threads", "1",
		"-f", "h264", "-i", "pipe:0", "-vf", "scale=160:340:flags=fast_bilinear",
		"-fps_mode", "passthrough", "-pix_fmt", "gray", "-f", "rawvideo", "-flush_packets", "1", "pipe:1")
	command.Stderr = os.Stderr
	input, err := command.StdinPipe()
	if err != nil {
		return err
	}
	decoded, err := command.StdoutPipe()
	if err != nil {
		return err
	}
	if err := command.Start(); err != nil {
		return err
	}
	defer command.Wait()
	go func() {
		defer input.Close()
		_ = readPackets(stream, func(packet []byte) error {
			_, err := input.Write(packet)
			return err
		})
	}()
	decodedImage := image.NewGray(image.Rect(0, 0, 160, 340))
	for {
		if _, err := io.ReadFull(decoded, decodedImage.Pix); err != nil {
			return err
		}
		if err := emit(decodedImage); err != nil {
			return err
		}
	}
}

func difference(before, after frame) int {
	sum := 0
	for i, pixel := range before.pixels {
		delta := int(pixel) - int(after.pixels[i])
		if delta < 0 {
			delta = -delta
		}
		sum += delta
	}
	return sum / len(before.pixels)
}

func run() error {
	cli := flag.String("cli", "pome.exe", "path to PomeCode CLI")
	device := flag.String("device", "iPhone 17", "booted iPhone name or UDID")
	taps := flag.Int("taps", 30, "number of alternating General and Back taps")
	swipes := flag.Int("swipes", 12, "number of alternating swipes")
	ffmpeg := flag.String("ffmpeg", "", "path to FFmpeg to benchmark experimental H.264")
	frameRate := flag.Int("fps", 30, "maximum capture frame rate (30 or 60)")
	flag.Parse()
	if *taps < 0 || *taps%2 != 0 || *swipes < 1 {
		return fmt.Errorf("choose an even tap count and at least one swipe")
	}
	if *frameRate != 30 && *frameRate != 60 {
		return fmt.Errorf("choose a capture limit of 30 or 60 FPS")
	}
	path, err := filepath.Abs(*cli)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	codec := "jpeg"
	if *ffmpeg != "" {
		codec = "h264"
	}
	cmd := exec.CommandContext(ctx, path, "stream", "--input", "--device", *device,
		"--codec", codec, "--fps", strconv.Itoa(*frameRate))
	cmd.Dir = filepath.Dir(path)
	input, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	log, err := cmd.StderrPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	defer cmd.Wait()
	defer input.Close()
	frames := make(chan frame)
	go receive(ctx, out, frames, *ffmpeg)
	ready := make(chan struct{}, 1)
	go func() {
		scanner := bufio.NewScanner(log)
		scanner.Buffer(make([]byte, 4096), 512*1024)
		for scanner.Scan() {
			line := scanner.Text()
			if line == "@pome-input Input ready" {
				select {
				case ready <- struct{}{}:
				default:
				}
			} else if !bytes.HasPrefix(scanner.Bytes(), []byte("@pome-input-reference ")) {
				fmt.Fprintln(os.Stderr, line)
			}
		}
	}()
	send := func(kind string, p point) error {
		return json.NewEncoder(input).Encode(struct {
			Type string  `json:"type"`
			X    float64 `json:"x"`
			Y    float64 `json:"y"`
		}{kind, p.X, p.Y})
	}
	var latest frame
	poll := func(duration time.Duration) (int, error) {
		timer := time.NewTimer(duration)
		defer timer.Stop()
		count := 0
		for {
			select {
			case f, ok := <-frames:
				if !ok {
					return count, fmt.Errorf("stream ended")
				}
				latest = f
				count++
			case <-timer.C:
				return count, nil
			case <-ctx.Done():
				return count, ctx.Err()
			}
		}
	}
	select {
	case <-ready:
	case <-time.After(35 * time.Second):
		return fmt.Errorf("input helper was not ready")
	}
	if _, err := poll(2 * time.Second); err != nil {
		return err
	}
	if latest.at.IsZero() && codec == "h264" {
		// Raw H.264 probing and parsing can wait for more frames on an idle screen.
		// Pull down at the top of Settings so it returns to the same starting position.
		fmt.Fprintln(os.Stderr, "Warming up the H.264 decoder")
		p := point{.55, .37}
		if err := send("press", p); err != nil {
			return err
		}
		if _, err := poll(40 * time.Millisecond); err != nil {
			return err
		}
		for i := 0; i < 24; i++ {
			p.Y += .015
			if err := send("move", p); err != nil {
				return err
			}
			if _, err := poll(24 * time.Millisecond); err != nil {
				return err
			}
		}
		if err := send("release", p); err != nil {
			return err
		}
		if _, err := poll(900 * time.Millisecond); err != nil {
			return err
		}
	}
	if latest.at.IsZero() {
		return fmt.Errorf("no video frames decoded")
	}
	var delays []float64
	var firstChanges []float64
	failures := 0
	for i := 0; i < *taps; i++ {
		target := point{.27, .374}
		if i%2 == 1 {
			target = point{.08, .105}
		}
		before := latest
		start := time.Now()
		if err := send("press", target); err != nil {
			return err
		}
		if _, err := poll(12 * time.Millisecond); err != nil {
			return err
		}
		if err := send("release", target); err != nil {
			return err
		}
		first := time.Time{}
		for time.Since(start) < time.Second {
			change := difference(before, latest)
			if first.IsZero() && latest.at.After(start) && change >= 1 {
				first = latest.at
			}
			if latest.at.After(start) && change >= 6 {
				break
			}
			if _, err := poll(8 * time.Millisecond); err != nil {
				return err
			}
		}
		if difference(before, latest) < 6 {
			failures++
			fmt.Fprintf(os.Stderr, "Tap %d had no visual response\n", i+1)
		} else {
			delays = append(delays, float64(latest.at.Sub(start))/float64(time.Millisecond))
			if !first.IsZero() {
				firstChanges = append(firstChanges, float64(first.Sub(start))/float64(time.Millisecond))
			}
		}
		if _, err := poll(450 * time.Millisecond); err != nil {
			return err
		}
	}
	fmt.Fprintln(os.Stderr, "Measuring scroll")
	const movePeriod = 16 * time.Millisecond
	count := 0
	var elapsed time.Duration
	for i := 0; i < *swipes; i++ {
		from, to := .81, .29
		if i%2 == 1 {
			from, to = .29, .81
		}
		if err := send("press", point{.55, from}); err != nil {
			return err
		}
		if _, err := poll(40 * time.Millisecond); err != nil {
			return err
		}
		start := time.Now()
		for step := 1; step <= 40; step++ {
			y := from + (to-from)*float64(step)/40
			if err := send("move", point{.55, y}); err != nil {
				return err
			}
			n, err := poll(movePeriod)
			if err != nil {
				return err
			}
			if step > 5 && step < 38 {
				count += n
			}
		}
		elapsed += time.Since(start) * 32 / 40
		if err := send("release", point{.55, to}); err != nil {
			return err
		}
		if _, err := poll(250 * time.Millisecond); err != nil {
			return err
		}
	}
	sort.Float64s(delays)
	sort.Float64s(firstChanges)
	result := map[string]any{
		"codec": codec, "requested_max_fps": *frameRate,
		"scroll_fps": float64(count) / elapsed.Seconds(), "scroll_frames": count,
		"taps_detected": len(delays), "taps_missed": failures,
	}
	if len(delays) > 0 {
		result["tap_decode_p95_ms"] = delays[int(math.Ceil(.95*float64(len(delays))))-1]
	}
	if len(firstChanges) > 0 {
		result["first_change_decode_p95_ms"] = firstChanges[int(math.Ceil(.95*float64(len(firstChanges))))-1]
	}
	return json.NewEncoder(os.Stdout).Encode(result)
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
