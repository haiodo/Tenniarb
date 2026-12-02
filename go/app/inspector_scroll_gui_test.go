//go:build darwin || linux || windows

package app_test

import (
	"fmt"
	"os"
	"strings"
	"testing"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/qa"
	"github.com/haiodo/gowt/qa/qatest"
)

// inspScroll is the inspector pane and the container it scrolls, as the window has them now. gowt
// scrolls a Composite it makes itself, so the content is the one Composite child of the pane: the
// scroll bars beside it are ScrollBar controls.
func inspScroll(t *testing.T, app *qatest.Client) (pane, content qa.Node) {
	t.Helper()
	var find func(nodes []qa.Node) *qa.Node
	find = func(nodes []qa.Node) *qa.Node {
		for i := range nodes {
			if nodes[i].ID == "insp-scroll" {
				return &nodes[i]
			}
			if n := find(nodes[i].Children); n != nil {
				return n
			}
		}
		return nil
	}
	p := find(app.Dump())
	if p == nil {
		t.Fatal("no insp-scroll control in the window: is the inspector shown?")
	}
	for _, c := range p.Children {
		if c.Class == "Composite" {
			return *p, c
		}
	}
	t.Fatalf("the inspector pane scrolls no content, only %d children", len(p.Children))
	return
}

// inspFields lists the controls of the inspector, the pane excluded.
func inspFields(nodes []qa.Node) []qa.Node {
	var out []qa.Node
	for _, n := range nodes {
		if strings.HasPrefix(n.ID, "insp-") && n.Visible && n.ID != "insp-scroll" {
			out = append(out, n)
		}
		out = append(out, inspFields(n.Children)...)
	}
	return out
}

func assertInspScrollBottom(t *testing.T, app *qatest.Client) {
	t.Helper()
	pane, content := inspScroll(t, app)
	contentBottom := content.Bounds[1] + content.Bounds[3]
	paneBottom := pane.Bounds[1] + pane.Bounds[3]
	if delta := contentBottom - paneBottom; delta < -1 || delta > 1 {
		t.Fatalf("the inspector content bottom is %d, pane bottom is %d, want a difference of at most 1", contentBottom, paneBottom)
	}
	fields := inspFields(app.Dump())
	if len(fields) == 0 {
		t.Fatal("no visible inspector controls after scrolling to the end")
	}
	lastBottom := fields[0].Bounds[1] + fields[0].Bounds[3]
	lastID := fields[0].ID
	for _, field := range fields[1:] {
		if fieldBottom := field.Bounds[1] + field.Bounds[3]; fieldBottom > lastBottom {
			lastBottom, lastID = fieldBottom, field.ID
		}
	}
	if lastBottom < pane.Bounds[1] || lastBottom > paneBottom {
		t.Fatalf("the last visible inspector control %s ends at %d outside the pane viewport %d..%d", lastID, lastBottom, pane.Bounds[1], paneBottom)
	}
}

// TestInspectorScrolls keeps both halves of the inspector layout, which pull against each other: the
// content is taller than the panel and scrolls vertically, and no control is wider than the panel.
// 8e826d5 clamped the width and wrote 0 for the height, so the measured height was dropped and the
// long inspector stopped scrolling.
func TestInspectorScrolls(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	openText(t, app, "", "General info")

	// The item with the most properties in the fixture: pos, image, title, display and layer, so its
	// inspector is the longest one Example.tenn can show.
	rect, ok := insp(t, app).Screen["Main Window"]
	if !ok {
		t.Fatal("no Main Window on the canvas of General info")
	}
	app.Find(qa.ID("canvas")).ClickAt(center(rect))
	app.Settle()
	if s := insp(t, app); len(s.Selection) != 1 || s.Selection[0] != "Main Window" {
		t.Fatalf("click on the item selected %v", s.Selection)
	}

	initialOuter := state(t, app).InspectorWidth
	minimum := initialOuter - g.Scaled(24)
	app.State("command", "name", "inspector-width", "width", 160)
	app.Settle()
	if got := state(t, app).InspectorWidth; got != minimum {
		t.Fatalf("inspector minimum: got outer %d, want %d", got, minimum)
	}
	pane, content := inspScroll(t, app)
	t.Logf("pane %v, content %v", pane.Bounds, content.Bounds)
	if content.Bounds[3] <= pane.Bounds[3] {
		t.Fatalf("the inspector content is %d points high in a %d pane: nothing is left to scroll",
			content.Bounds[3], pane.Bounds[3])
	}

	// The width is the half 8e826d5 fixed: the content asks for a little more than the panel - the rows
	// carry a width of their own now - so the pane holds it to its own width, and no control sticks out
	// of the window where it is cut.
	if content.Bounds[2] > pane.Bounds[2] {
		t.Fatalf("the inspector content is %d points wide in a %d pane", content.Bounds[2], pane.Bounds[2])
	}
	var over []string
	left, right := pane.Bounds[0], pane.Bounds[0]+pane.Bounds[2]
	for _, n := range inspFields(app.Dump()) {
		if n.Bounds[0] < left-1 || n.Bounds[0]+n.Bounds[2] > right+1 {
			over = append(over, fmt.Sprintf("%s %v", n.ID, n.Bounds))
		}
	}
	if len(over) > 0 {
		t.Fatalf("controls pass the inspector pane %d..%d: %s", left, right, strings.Join(over, ", "))
	}

	// Scrolling is geometry, not a picture: the content moves up in the window and the pane keeps it.
	before := content.Bounds[1]
	app.Find(qa.ID("insp-scroll")).ScrollBy(0, 200)
	app.Settle()
	_, after := inspScroll(t, app)
	if moved := before - after.Bounds[1]; moved < 100 {
		t.Fatalf("the inspector moved %d points of the 200 asked for: content %d high, pane %d",
			moved, after.Bounds[3], pane.Bounds[3])
	}
	// The bottom of the content is reachable: a scroll past the end stops there, and the top is off
	// screen, so the whole inspector can be seen.
	app.Find(qa.ID("insp-scroll")).ScrollBy(0, 10000)
	app.Settle()
	_, bottom := inspScroll(t, app)
	assertInspScrollBottom(t, app)
	if bottom.Bounds[1] >= pane.Bounds[1] {
		t.Fatalf("the content did not move up: %v in the pane %v", bottom.Bounds, pane.Bounds)
	}
	app.State("command", "name", "inspector-width", "width", initialOuter)
	app.Settle()
	if got := state(t, app).InspectorWidth; got != initialOuter {
		t.Fatalf("inspector outer width was not restored: %d -> %d", initialOuter, got)
	}
}

// TestInspectorScrollsUntitled reproduces the default element inspector of File > New.
func TestInspectorScrollsUntitled(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	menu(app, "New")
	app.Settle()
	app.State("command", "name", "close-others")
	app.Settle()
	app.Find(qa.Text("Unnamed diagram").In(qa.ID("outline"))).Click()
	app.Settle()
	if got := state(t, app).Element; len(got) != 1 || got[0] != "Unnamed diagram" {
		t.Fatalf("File > New selection is %v, want Unnamed diagram", got)
	}

	pane, content := inspScroll(t, app)
	if content.Bounds[3] <= pane.Bounds[3] {
		t.Fatalf("the default inspector content is %d points high in a %d pane: nothing is left to scroll",
			content.Bounds[3], pane.Bounds[3])
	}
	app.Find(qa.ID("insp-scroll")).ScrollBy(0, 10000)
	app.Settle()
	assertInspScrollBottom(t, app)
}
