//go:build darwin || linux || windows

package app_test

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/haiodo/gowt/qa"
	"github.com/haiodo/gowt/qa/qatest"
)

// TestPropsKeepsInvalidDraft keeps text that does not parse in the props pane: the user fixes it there,
// and it goes away only when the code changes the text.
// TestPropsDocumentNodeConvertsTheElement: an item line typed into the properties of a classic item waits
// for the focus to leave, then lands in the Items tree and turns that element into a scene (5a.17).
func TestPropsDocumentNodeConvertsTheElement(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	defer h.open(fixture)
	data, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "Example.tenn")
	if err := os.WriteFile(file, data, 0o644); err != nil {
		t.Fatal(err)
	}
	props := func() string { return a.Find(qa.ID("props")).Node().Value }
	h.open(file)
	a.State("command", "name", "close-others")
	a.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	a.Settle()
	a.Find(qa.Text("Big yellow item").In(qa.ID("items"))).Click()
	a.Settle()
	before := props()
	if before == "" {
		t.Fatal("nothing in the pane")
	}

	// while the pane has the keyboard the draft stays: applied here it would replace the pane under the caret
	draft := before + "\nitem \"Child\" {\n    title \"Child\"\n}"
	a.Find(qa.ID("props")).Type(draft)
	time.Sleep(500 * time.Millisecond)
	a.Settle()
	if got := props(); got != draft {
		t.Fatalf("the draft went away: %q", got)
	}
	if st := h.state(); st.SceneMode || st.Kind != "diagram" {
		t.Fatalf("the draft was applied while the pane had the keyboard: %+v", st)
	}

	// the focus leaves: the item lands in the Items tree, the element is read as a scene, one undo
	a.Find(qa.ID("canvas")).ClickAt(700, 700)
	a.Settle()
	if st := h.state(); !st.SceneMode {
		t.Fatalf("the element did not turn into a scene: %+v", st)
	}
	// the kid of the item is a row under the item row, made when that row opens
	a.Find(qa.Text("Big yellow item").In(qa.ID("items"))).Expand()
	a.Settle()
	found := false
	for _, row := range h.state().Items {
		if strings.HasSuffix(row, "Child") {
			found = true
		}
	}
	if !found {
		t.Fatalf("no Child row in the Items tree: %v", h.state().Items)
	}
	if got := h.text(); !strings.Contains(got, `item "Child"`) {
		t.Fatalf("the document has no item line:\n%s", got)
	}
	for _, prop := range []string{"corner-radius", "border-color", "padding"} {
		if strings.Contains(h.text(), prop) {
			t.Fatalf("conversion materialized a classic default %q:\n%s", prop, h.text())
		}
	}
	a.State("command", "name", "undo")
	a.Settle()
	if st := h.state(); st.Kind != "diagram" {
		t.Fatalf("undo did not bring the classic diagram back: %+v", st)
	}
}

func TestPropsKeepsInvalidDraft(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	defer h.open(fixture)
	data, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "Example.tenn")
	if err := os.WriteFile(file, data, 0o644); err != nil {
		t.Fatal(err)
	}
	props := func() string { return a.Find(qa.ID("props")).Node().Value }
	h.open(file)
	a.State("command", "name", "close-others")
	a.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	a.Settle()

	// a draft that does not parse stays after the debounce and after the focus leaves the pane
	draft := "element Broken {\n  item x { color\n}\n"
	a.Find(qa.ID("props")).Type(draft)
	time.Sleep(500 * time.Millisecond)
	a.Settle()
	a.Find(qa.ID("canvas")).ClickAt(700, 700)
	a.Settle()
	if got := props(); got != draft {
		t.Fatalf("the draft went away: %q", got)
	}
	if st := h.state(); !contains(st.Outline, "Basic steps") {
		t.Fatalf("the document went away: %q", st.Outline)
	}

	// the code changes the text: the draft makes way for it
	a.Find(qa.ID("insp-name")).Type("Steps")
	a.Find(qa.ID("insp-name")).Key("Enter")
	time.Sleep(400 * time.Millisecond)
	a.Settle()
	if got := props(); strings.Contains(got, "Broken") || !strings.Contains(got, "Steps") {
		t.Fatalf("the draft outlived the new text: %q", got)
	}
}

const sceneKidDoc = `element "Screen" {
    item "Card" {
        width 100
        height 50
        item "Group" { width 10; height 10; item "Inner" { width 1; height 1 } }
    }
    link "Card" "Card"
}
`

// TestSceneCodeKeepsTypedKid keeps a kid typed in full in the Code section: its properties stay on
// screen to keep writing them, while the kids already there stay stubs.
func TestSceneCodeKeepsTypedKid(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	defer h.open(fixture)
	file := filepath.Join(t.TempDir(), "screen.tenn")
	if err := os.WriteFile(file, []byte(sceneKidDoc), 0o644); err != nil {
		t.Fatal(err)
	}
	props := func() string { return a.Find(qa.ID("props")).Node().Value }
	h.open(file)
	a.State("command", "name", "close-others")
	a.Find(qa.Text("Screen").In(qa.ID("outline"))).Click()
	a.Settle()
	a.Find(qa.Text("Card").In(qa.ID("items"))).Click()
	a.Settle()
	before := props()
	if !strings.Contains(before, "item \"Group\"\n") {
		t.Fatalf("the kid with kids is not a stub: %q", before)
	}

	draft := strings.Replace(before, "    item \"Group\"", "    item \"New\" { width 5 }\n    item \"Group\"", 1)
	a.Find(qa.ID("props")).Type(draft)
	time.Sleep(500 * time.Millisecond)
	a.Settle()
	got := props()
	if !strings.Contains(got, "item \"New\" { width 5 }") {
		t.Fatalf("the new kid was stubbed: %q", got)
	}
	if !strings.Contains(got, "item \"Group\"\n") {
		t.Fatalf("the kid already there is shown: %q", got)
	}
	if scene := string(a.State("scene")); !strings.Contains(scene, "Card.New") {
		t.Fatalf("the item is not in the scene: %s", scene)
	}
}

const sceneElementDoc = `element "Screen" {
    width 200
    height 100
    item "Card" { width 10; height 10; item "Inner" { width 1; height 1 } }
}
`

// TestSceneCodeShowsElement: with no node selected the Code section shows the element itself, so its
// own properties are there to edit; its items stay stubs.
func TestSceneCodeShowsElement(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	defer h.open(fixture)
	file := filepath.Join(t.TempDir(), "screen.tenn")
	if err := os.WriteFile(file, []byte(sceneElementDoc), 0o644); err != nil {
		t.Fatal(err)
	}
	props := func() string { return a.Find(qa.ID("props")).Node().Value }
	h.open(file)
	a.State("command", "name", "close-others")
	a.Find(qa.Text("Screen").In(qa.ID("outline"))).Click()
	a.Settle()
	before := props()
	if !strings.Contains(before, "width 200") || !strings.Contains(before, "item \"Card\"\n") {
		t.Fatalf("the element's own lines are not there: %q", before)
	}
	a.Find(qa.ID("props")).Type(strings.Replace(before, "width 200", "width 150", 1))
	time.Sleep(500 * time.Millisecond)
	a.Settle()
	if got := h.text(); !strings.Contains(got, "width 150") {
		t.Fatalf("the element kept its width: %q", got)
	}
}
