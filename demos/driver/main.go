// Command driver runs a demo scenario: the app starts on a clean config, the steps are performed,
// the screen is recorded, and the artifacts named in run.json are written.
//
// The input, recording and window backends are per OS; scenario coordinates are relative to the
// client area of the app window.
package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

type step struct {
	line int
	verb string
	args []string
	text string
}

type stepRun struct {
	Line  int     `json:"line"`
	Step  string  `json:"step"`
	Milli float64 `json:"ms"`
}

type runInfo struct {
	Scenario  string    `json:"scenario"`
	OS        string    `json:"os"`
	Started   time.Time `json:"started"`
	Millis    float64   `json:"ms"`
	Record    bool      `json:"record"`
	Window    rect      `json:"window"`
	Steps     []stepRun `json:"steps"`
	Artifacts string    `json:"artifacts"`
}

func main() {
	scenario := flag.String("scenario", "scenario/smoke.txt", "scenario file")
	out := flag.String("out", ".work/demos", "artifact directory")
	app := flag.String("app", "", "application binary")
	record := flag.String("record", "on", "record the screen with ffmpeg: on or off")
	flag.Parse()

	switch *record {
	case "on", "off":
	default:
		fmt.Fprintln(os.Stderr, "-record wants on or off")
		os.Exit(2)
	}
	if err := run(*scenario, *out, *app, *record == "on"); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(scenarioPath, outDir, appPath string, record bool) error {
	steps, err := readScenario(scenarioPath)
	if err != nil {
		return err
	}
	size, err := windowStep(steps)
	if err != nil {
		return err
	}
	if appPath == "" {
		appPath = os.Getenv("TENNIARB_APP")
	}
	if appPath == "" {
		return errors.New("no application binary: pass -app")
	}

	for _, d := range []string{"steps", "logs", "config"} {
		if err := os.MkdirAll(filepath.Join(outDir, d), 0o755); err != nil {
			return err
		}
	}
	work := filepath.Join(outDir, "board.tenn")
	if err := os.WriteFile(work, []byte("element Board { }\n"), 0o644); err != nil {
		return err
	}
	// The update check would fold a banner into the picture.
	if err := os.WriteFile(filepath.Join(outDir, "config", "settings.json"),
		[]byte("{\"checkUpdates\": false}\n"), 0o644); err != nil {
		return err
	}

	stopEnv, err := startEnvironment(outDir, size.W, size.H)
	if err != nil {
		return err
	}
	defer stopEnv()

	app, err := startApp(appPath, outDir)
	if err != nil {
		return err
	}
	defer stopApp(app)

	win, err := waitWindow("board", 30*time.Second)
	if err != nil {
		return err
	}
	if err := win.place(size.W, size.H); err != nil {
		return err
	}
	at, err := win.rect()
	if err != nil {
		return err
	}
	if abs(at.W-size.W) > 1 || abs(at.H-size.H) > 1 {
		return fmt.Errorf("%s: the client area is %dx%d, the scenario expects %dx%d",
			scenarioPath, at.W, at.H, size.W, size.H)
	}

	info := runInfo{Scenario: scenarioPath, OS: runtime.GOOS, Started: time.Now(), Record: record, Window: at}
	started := time.Now()

	var rec *exec.Cmd
	if record {
		if rec, err = startRecorder(outDir, at); err != nil {
			return err
		}
		time.Sleep(1500 * time.Millisecond)
	}

	input, err := newInput()
	if err != nil {
		return err
	}

	shots := 0
	runErr := func() error {
		for _, s := range steps {
			if s.verb == "window" {
				continue
			}
			if s.verb == "shot" {
				shots++
			}
			begin := time.Now()
			if err := perform(s, input, win, outDir, &shots); err != nil {
				captureFrame(filepath.Join(outDir, "steps", fmt.Sprintf("failed-%02d.png", s.line)), at)
				return fmt.Errorf("%s:%d: %v", scenarioPath, s.line, err)
			}
			info.Steps = append(info.Steps, stepRun{Line: s.line, Step: s.verb, Milli: float64(time.Since(begin).Microseconds()) / 1000})
		}
		return nil
	}()
	if runErr != nil {
		closeSession(outDir, rec, app)
		return runErr
	}

	time.Sleep(1500 * time.Millisecond)
	closeSession(outDir, rec, app)

	info.Millis = float64(time.Since(started).Milliseconds())
	info.Artifacts = outDir
	if data, err := json.MarshalIndent(info, "", "  "); err == nil {
		os.WriteFile(filepath.Join(outDir, "run.json"), append(data, '\n'), 0o644)
	}
	fmt.Printf("scenario %s passed on %s in %.1fs: %s\n", scenarioPath, runtime.GOOS, info.Millis/1000, outDir)
	return nil
}

// closeSession stops the recorder and the app, and keeps the document the run produced.
func closeSession(outDir string, rec *exec.Cmd, app *exec.Cmd) {
	if rec != nil {
		rec.Process.Signal(os.Interrupt)
		rec.Wait()
	}
	stopApp(app)
	data, err := os.ReadFile(filepath.Join(outDir, "board.tenn"))
	if err == nil {
		os.WriteFile(filepath.Join(outDir, "out.tenn"), data, 0o644)
	}
}

func perform(s step, in input, win *window, outDir string, shots *int) error {
	at, err := win.rect()
	if err != nil {
		return err
	}
	point := func(n int) (int, int) {
		x, _ := atoi(s.args[n*2])
		y, _ := atoi(s.args[n*2+1])
		return at.X + x, at.Y + y
	}
	inside := func(n int) error {
		x, okx := atoi(s.args[n*2])
		y, oky := atoi(s.args[n*2+1])
		if !okx || !oky {
			return fmt.Errorf("%s: want two coordinates, got %q", s.verb, strings.Join(s.args, " "))
		}
		if x < 0 || y < 0 || x >= at.W || y >= at.H {
			return fmt.Errorf("%s %d %d is outside the %dx%d client area", s.verb, x, y, at.W, at.H)
		}
		return nil
	}
	switch s.verb {
	case "move":
		if err := inside(0); err != nil {
			return err
		}
		x, y := point(0)
		return in.Move(x, y)
	case "click":
		if err := inside(0); err != nil {
			return err
		}
		x, y := point(0)
		return in.Click(x, y)
	case "drag":
		if len(s.args) != 4 {
			return fmt.Errorf("drag wants X1 Y1 X2 Y2, got %q", strings.Join(s.args, " "))
		}
		if err := inside(0); err != nil {
			return err
		}
		if err := inside(1); err != nil {
			return err
		}
		x1, y1 := point(0)
		x2, y2 := point(1)
		return drag(in, x1, y1, x2, y2)
	case "type":
		return in.Type(s.text)
	case "key":
		return in.Key(s.text)
	case "wait":
		ms, ok := atoi(s.args[0])
		if !ok {
			return fmt.Errorf("wait wants milliseconds, got %q", strings.Join(s.args, " "))
		}
		time.Sleep(time.Duration(ms) * time.Millisecond)
		return nil
	case "shot":
		name := strings.TrimSpace(s.text)
		if name == "" {
			return errors.New("shot wants a name")
		}
		path := filepath.Join(outDir, "steps", fmt.Sprintf("%02d-%s.png", *shots, name))
		return captureFrame(path, at)
	case "open":
		return openFile(in, strings.TrimSpace(s.text))
	}
	return fmt.Errorf("unknown step %q", s.verb)
}

// drag travels in small steps with pauses: one jump reads as a click at the destination.
func drag(in input, x1, y1, x2, y2 int) error {
	if err := in.Move(x1, y1); err != nil {
		return err
	}
	time.Sleep(300 * time.Millisecond)
	if err := in.ButtonPress(); err != nil {
		return err
	}
	const steps = 14
	for i := 1; i <= steps; i++ {
		time.Sleep(60 * time.Millisecond)
		if err := in.Move(x1+(x2-x1)*i/steps, y1+(y2-y1)*i/steps); err != nil {
			in.ButtonRelease()
			return err
		}
	}
	time.Sleep(400 * time.Millisecond)
	return in.ButtonRelease()
}

// openFile opens a path through the app's file dialog.
func openFile(in input, path string) error {
	combo := "ctrl+o"
	if runtime.GOOS == "darwin" {
		combo = "super+o"
	}
	if err := in.Key(combo); err != nil {
		return err
	}
	time.Sleep(1200 * time.Millisecond)
	if runtime.GOOS == "linux" {
		// GTK's chooser keeps the path in a location bar behind Ctrl+L.
		in.Key("ctrl+l")
		time.Sleep(400 * time.Millisecond)
	}
	if err := in.Type(path); err != nil {
		return err
	}
	time.Sleep(400 * time.Millisecond)
	if err := in.Key("Return"); err != nil {
		return err
	}
	time.Sleep(1200 * time.Millisecond)
	return nil
}
