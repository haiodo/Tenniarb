package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

// appProcess is the process name System Events targets on macOS.
var appProcess string

// startApp runs the app on the run's config and UI log.
func startApp(path, outDir string) (*exec.Cmd, error) {
	appProcess = strings.TrimSuffix(filepath.Base(path), filepath.Ext(path))
	log, err := os.Create(filepath.Join(outDir, "logs", "app.log"))
	if err != nil {
		return nil, err
	}
	app := exec.Command(path, filepath.Join(outDir, "board.tenn"))
	app.Env = append(os.Environ(),
		"TENNIARB_CONFIG_DIR="+filepath.Join(outDir, "config"),
		"TENNIARB_UI_LOG="+filepath.Join(outDir, "logs", "ui.log"))
	app.Stdout, app.Stderr = log, log
	if err := app.Start(); err != nil {
		log.Close()
		return nil, fmt.Errorf("start %s: %w", path, err)
	}
	return app, nil
}

// stopApp lets the app save and shut down, and kills it when it does not.
func stopApp(app *exec.Cmd) {
	if app == nil || app.Process == nil {
		return
	}
	app.Process.Signal(os.Interrupt)
	done := make(chan struct{})
	go func() { app.Wait(); close(done) }()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		app.Process.Kill()
		<-done
	}
}

// waitWindow polls for the app window: the title starts with the document name.
func waitWindow(title string, limit time.Duration) (*window, error) {
	deadline := time.Now().Add(limit)
	var last error
	for time.Now().Before(deadline) {
		w, err := findWindow(title)
		if err == nil {
			return w, nil
		}
		last = err
		time.Sleep(300 * time.Millisecond)
	}
	return nil, fmt.Errorf("no %q window in %s: %v", title, limit, last)
}

// startRecorder films the window's client area into out.mp4.
func startRecorder(outDir string, at rect) (*exec.Cmd, error) {
	log, err := os.Create(filepath.Join(outDir, "logs", "ffmpeg.log"))
	if err != nil {
		return nil, err
	}
	args := captureArgs(at)
	args = append(args, "-c:v", "libx264", "-preset", "veryfast", "-crf", "23", "-pix_fmt", "yuv420p",
		"-y", filepath.Join(outDir, "out.mp4"))
	rec := exec.Command("ffmpeg", args...)
	rec.Stderr = log
	if err := rec.Start(); err != nil {
		log.Close()
		return nil, fmt.Errorf("start ffmpeg: %w", err)
	}
	return rec, nil
}

// captureFrame writes one PNG of the client area.
func captureFrame(path string, at rect) error {
	args := captureArgs(at)
	args = append(args, "-frames:v", "1", "-update", "1", "-y", path)
	out, err := exec.Command("ffmpeg", args...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("screenshot %s: %v: %s", path, err, out)
	}
	return nil
}
