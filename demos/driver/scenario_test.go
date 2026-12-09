package main

import (
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

func writeScenario(t *testing.T, text string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "scenario.txt")
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestReadScenarioKeepsVerbsAndText(t *testing.T) {
	path := writeScenario(t, "window 800 600\n\r\n# a comment\nclick 10 20\ntype Board room\nkey Return\n")
	steps, err := readScenario(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(steps) != 4 {
		t.Fatalf("got %d steps, want 4: %+v", len(steps), steps)
	}
	if steps[1].verb != "click" || steps[1].args[0] != "10" || steps[1].args[1] != "20" {
		t.Errorf("click step %+v", steps[1])
	}
	if steps[2].text != "Board room" {
		t.Errorf("type text %q, want %q", steps[2].text, "Board room")
	}
	if steps[3].line != 6 {
		t.Errorf("line number %d, want 6", steps[3].line)
	}
}

func TestReadScenarioSkipsOtherOS(t *testing.T) {
	other := "linux"
	if runtime.GOOS == "linux" {
		other = "darwin"
	}
	path := writeScenario(t, "window 800 600\n"+other+":key super+s\nclick 1 2\n")
	steps, err := readScenario(path)
	if err != nil {
		t.Fatal(err)
	}
	if len(steps) != 2 || steps[1].verb != "click" {
		t.Fatalf("the %s step must be dropped: %+v", other, steps)
	}
}

func TestWindowStepMustComeFirst(t *testing.T) {
	for _, text := range []string{"click 1 2\nwindow 800 600\n", "window 800\n"} {
		path := writeScenario(t, text)
		if _, err := readScenario(path); err != nil {
			t.Fatal(err)
		}
		steps, _ := readScenario(path)
		if _, err := windowStep(steps); err == nil {
			t.Errorf("windowStep accepted scenario %q", text)
		}
	}
	path := writeScenario(t, "window 800 600\n")
	steps, err := readScenario(path)
	if err != nil {
		t.Fatal(err)
	}
	size, err := windowStep(steps)
	if err != nil {
		t.Fatal(err)
	}
	if size.W != 800 || size.H != 600 {
		t.Errorf("size %dx%d, want 800x600", size.W, size.H)
	}
}
