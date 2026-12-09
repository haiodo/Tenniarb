package main

import (
	"bufio"
	"fmt"
	"os"
	"runtime"
	"strconv"
	"strings"
)

// readScenario parses the step file: one step per line, blank lines and # comments skipped, and a
// linux:/darwin:/windows: prefix keeps a step for one OS only.
func readScenario(path string) ([]step, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	var steps []step
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	line := 0
	for sc.Scan() {
		line++
		text := strings.TrimSpace(strings.TrimSuffix(sc.Text(), "\r"))
		if text == "" || strings.HasPrefix(text, "#") {
			continue
		}
		for _, os := range []string{"linux", "darwin", "windows"} {
			if strings.HasPrefix(text, os+":") {
				if os != runtime.GOOS {
					text = ""
				} else {
					text = strings.TrimSpace(text[len(os)+1:])
				}
				break
			}
		}
		if text == "" {
			continue
		}
		fields := strings.Fields(text)
		s := step{line: line, verb: fields[0], args: fields[1:]}
		s.text = strings.TrimSpace(strings.TrimPrefix(text, s.verb))
		steps = append(steps, s)
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	return steps, nil
}

// windowStep is the client size the scenario asks for. It has to come before the environment
// starts: the virtual screen is sized to hold the window.
func windowStep(steps []step) (rect, error) {
	for _, s := range steps {
		if s.verb != "window" {
			break
		}
		if len(s.args) != 2 {
			return rect{}, fmt.Errorf("window wants W H, got %q", strings.Join(s.args, " "))
		}
		w, okw := atoi(s.args[0])
		h, okh := atoi(s.args[1])
		if !okw || !okh || w <= 0 || h <= 0 {
			return rect{}, fmt.Errorf("window wants W H, got %q", strings.Join(s.args, " "))
		}
		return rect{W: w, H: h}, nil
	}
	return rect{}, fmt.Errorf("the first step must be window W H: the window size drives the environment")
}

func atoi(s string) (int, bool) {
	n, err := strconv.Atoi(s)
	return n, err == nil
}

func abs(n int) int {
	if n < 0 {
		return -n
	}
	return n
}

// rect is a screen rectangle in pixels.
type rect struct {
	X int `json:"x"`
	Y int `json:"y"`
	W int `json:"w"`
	H int `json:"h"`
}

// input performs pointer and keyboard steps at screen coordinates.
type input interface {
	Move(x, y int) error
	Click(x, y int) error
	ButtonPress() error
	ButtonRelease() error
	Type(text string) error
	Key(name string) error
}
