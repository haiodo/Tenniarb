package app

import (
	"os"
	"path/filepath"
	"testing"
)

func TestConfigDirEnv(t *testing.T) {
	t.Setenv(EnvConfigDir, "")
	t.Setenv(envQAData, "")
	if d := ConfigDir(); filepath.Base(d) != "Tenniarb" {
		t.Fatalf("default: %s", d)
	}
	t.Setenv(envQAData, "/qa")
	if ConfigDir() != "/qa" {
		t.Fatal("QA data dir")
	}
	t.Setenv(EnvConfigDir, "/mine")
	if ConfigDir() != "/mine" {
		t.Fatal("explicit dir wins")
	}
}

func TestPrefs(t *testing.T) {
	dir := t.TempDir()
	d := DefaultPrefs()
	if d.Background != "#ffffffff" || d.BackgroundDark != "#282a35ff" {
		t.Fatalf("canvas defaults: %+v", d)
	}
	if got := LoadPrefs(dir); got != d {
		t.Fatalf("defaults: %+v", got)
	}
	p := DefaultPrefs()
	p.ExpandLevel, p.QuickPanel, p.Background = 4, false, "#112233"
	p.CheckUpdates = false
	if err := p.Save(dir); err != nil {
		t.Fatal(err)
	}
	if got := LoadPrefs(dir); got != p {
		t.Fatalf("round trip: %+v", got)
	}

	// a partial file keeps the defaults of what it lacks; bad values fall back
	os.WriteFile(filepath.Join(dir, prefsFile), []byte(`{"expandLevel":99,"background":"nonsense","autoExpand":false}`), 0o644)
	got := LoadPrefs(dir)
	if got.AutoExpand || got.ExpandLevel != d.ExpandLevel || got.Background != d.Background || !got.ExportBackground {
		t.Fatalf("partial file: %+v", got)
	}
	if !got.CheckUpdates {
		t.Fatal("check updates is on unless the file turns it off")
	}
	os.WriteFile(filepath.Join(dir, prefsFile), []byte(`{"panesGlass":true}`), 0o644)
	if got := LoadPrefs(dir); got != d {
		t.Fatalf("legacy panesGlass: %+v", got)
	}
	os.WriteFile(filepath.Join(dir, prefsFile), []byte(`{"appearance":"purple"}`), 0o644)
	if LoadPrefs(dir).Appearance != AppearanceSystem {
		t.Fatal("unknown appearance")
	}
	p.Appearance = AppearanceDark
	p.Save(dir)
	if LoadPrefs(dir).Appearance != AppearanceDark {
		t.Fatal("appearance round trip")
	}
	os.WriteFile(filepath.Join(dir, prefsFile), []byte(`{broken`), 0o644)
	if LoadPrefs(dir) != d {
		t.Fatal("malformed file")
	}
}
