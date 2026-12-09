//go:build linux

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// window is the app's X11 toplevel: its id names the client window, so the geometry is the client area.
type window struct{ id string }

func findWindow(title string) (*window, error) {
	out, err := exec.Command("xdotool", "search", "--name", "^"+title).Output()
	if err != nil {
		return nil, fmt.Errorf("xdotool search: %w", err)
	}
	ids := strings.Fields(string(out))
	if len(ids) == 0 {
		return nil, fmt.Errorf("no window named %q", title)
	}
	return &window{id: ids[len(ids)-1]}, nil
}

// rect reads the root coordinates: xdotool reports the window inside the WM frame, and x11grab
// films the screen.
func (w *window) rect() (rect, error) {
	out, err := exec.Command("xwininfo", "-id", w.id).Output()
	if err != nil {
		return rect{}, fmt.Errorf("xwininfo -id %s: %w", w.id, err)
	}
	var at rect
	for _, line := range strings.Split(string(out), "\n") {
		key, value, ok := strings.Cut(strings.TrimSpace(line), ":")
		if !ok {
			continue
		}
		n, err := strconv.Atoi(strings.TrimSpace(value))
		if err != nil {
			continue
		}
		switch key {
		case "Absolute upper-left X":
			at.X = n
		case "Absolute upper-left Y":
			at.Y = n
		case "Width":
			at.W = n
		case "Height":
			at.H = n
		}
	}
	if at.W == 0 || at.H == 0 {
		return rect{}, fmt.Errorf("xwininfo -id %s gave no size: %s", w.id, out)
	}
	return at, nil
}

func (w *window) place(width, height int) error {
	for _, args := range [][]string{
		{"windowsize", "--sync", w.id, strconv.Itoa(width), strconv.Itoa(height)},
		{"windowmove", w.id, "0", "0"},
		{"windowactivate", "--sync", w.id},
	} {
		if out, err := exec.Command("xdotool", args...).CombinedOutput(); err != nil {
			return fmt.Errorf("xdotool %s: %v: %s", strings.Join(args, " "), err, out)
		}
	}
	time.Sleep(600 * time.Millisecond)
	return nil
}

// startEnvironment brings up a virtual screen and a window manager when no display is set, and
// leaves the caller's own session alone otherwise.
func startEnvironment(outDir string, width, height int) (func(), error) {
	var procs []*exec.Cmd
	stop := func() {
		for i := len(procs) - 1; i >= 0; i-- {
			procs[i].Process.Kill()
			procs[i].Wait()
		}
	}
	if os.Getenv("DISPLAY") != "" {
		return stop, nil
	}

	display := ":99"
	// The frame and the titlebar sit outside the client area, so the screen is larger than the window.
	log, err := os.Create(filepath.Join(outDir, "logs", "xvfb.log"))
	if err != nil {
		return nil, err
	}
	xvfb := exec.Command("Xvfb", display, "-screen", "0",
		fmt.Sprintf("%dx%dx24", width+160, height+160), "-nolisten", "tcp")
	xvfb.Stdout, xvfb.Stderr = log, log
	if err := xvfb.Start(); err != nil {
		log.Close()
		return nil, fmt.Errorf("start Xvfb: %w", err)
	}
	procs = append(procs, xvfb)
	os.Setenv("DISPLAY", display)

	socket := filepath.Join("/tmp/.X11-unix", "X"+strings.TrimPrefix(display, ":"))
	for i := 0; i < 50; i++ {
		if _, err := os.Stat(socket); err == nil {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}

	wmLog, err := os.Create(filepath.Join(outDir, "logs", "openbox.log"))
	if err != nil {
		stop()
		return nil, err
	}
	wm := exec.Command("openbox")
	wm.Stdout, wm.Stderr = wmLog, wmLog
	if err := wm.Start(); err != nil {
		stop()
		return nil, fmt.Errorf("start openbox: %w", err)
	}
	procs = append(procs, wm)
	time.Sleep(1000 * time.Millisecond)
	return stop, nil
}

// captureArgs films the client area: the offset is the window's own origin, not the screen's.
func captureArgs(at rect) []string {
	display := os.Getenv("DISPLAY")
	if display == "" {
		display = ":99"
	}
	if !strings.Contains(display, ".") {
		display += ".0"
	}
	return []string{
		"-f", "x11grab", "-draw_mouse", "1",
		"-video_size", fmt.Sprintf("%dx%d", at.W, at.H),
		"-framerate", "25", "-thread_queue_size", "64",
		"-i", fmt.Sprintf("%s+%d,%d", display, at.X, at.Y),
	}
}

type xdotool struct{}

func newInput() (input, error) {
	if _, err := exec.LookPath("xdotool"); err != nil {
		return nil, fmt.Errorf("xdotool is not in PATH: %w", err)
	}
	return xdotool{}, nil
}

func xdo(args ...string) error {
	if out, err := exec.Command("xdotool", args...).CombinedOutput(); err != nil {
		return fmt.Errorf("xdotool %s: %v: %s", strings.Join(args, " "), err, out)
	}
	return nil
}

func str(n int) string { return strconv.Itoa(n) }

func (xdotool) Move(x, y int) error    { return xdo("mousemove", str(x), str(y)) }
func (xdotool) ButtonPress() error     { return xdo("mousedown", "1") }
func (xdotool) ButtonRelease() error   { return xdo("mouseup", "1") }
func (xdotool) Type(text string) error { return xdo("type", "--delay", "70", "--", text) }
func (xdotool) Key(name string) error  { return xdo("key", "--clearmodifiers", name) }
func (xdotool) Click(x, y int) error {
	if err := xdo("mousemove", str(x), str(y)); err != nil {
		return err
	}
	time.Sleep(120 * time.Millisecond)
	return xdo("click", "1")
}
