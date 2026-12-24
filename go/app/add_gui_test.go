//go:build darwin || linux || windows

package app_test

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/haiodo/gowt/qa"
	"github.com/haiodo/gowt/qa/qatest"
	"github.com/haiodo/tenniarb/go/model"
)

// TestAddFrame is Edit > Add > Frame in an empty screen: a frame with a size lands on the canvas,
// selected, and the item list takes its name.
func TestAddFrame(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "screen.tenn")
	if err := os.WriteFile(file, []byte("element \"Screen\" { }\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	// the later tests start on the fixture, as they find it
	t.Cleanup(func() {
		h.open(fixture)
		a.State("command", "name", "close-others")
	})
	h.open(file)
	a.State("command", "name", "close-others")
	a.Find(qa.Text("Screen").In(qa.ID("outline"))).Click()
	a.Settle()
	menu(a, "Frame")
	a.Settle()
	scene := string(a.State("scene"))
	if !strings.Contains(scene, `"Frame"`) {
		t.Fatalf("no frame on the canvas: %s", scene)
	}
	if n := h.scene()["Frame"]; n.Box[2] <= 0 || n.Box[3] <= 0 {
		t.Fatalf("the frame has no size: %+v", n)
	}
	if st := h.state(); !st.CanUndo || len(st.Nodes) != 1 || st.ItemSelected != "Frame" {
		t.Fatalf("state after Add > Frame: %+v", st)
	}
}

// addEntry picks an entry of the Add menu of the Items pane: the menu bar carries items of the same
// titles, so the click is aimed inside the menu of the button.
func addEntry(t *testing.T, a *qatest.Client, label string) {
	t.Helper()
	a.Find(qa.Selector{Class: "MenuItem", Text: label}.In(qa.ID("items-add"))).Click()
	a.Settle()
}

// TestItemsAddClassic: the "+" of the Items pane on a classic diagram offers the classic items, not the
// scene kinds that silently did nothing there, and New Item adds a row.
func TestItemsAddClassic(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	h.open(fixture)
	a.Settle()
	if h.state().SceneMode {
		t.Fatal("the fixture is not a classic diagram")
	}
	// the document itself is on the canvas at open, and Add is off until an element is selected
	a.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	a.Settle()
	before := len(h.state().Items)
	a.Find(qa.ID("items-add")).Click()
	a.Settle()
	addEntry(t, a, "New Item")
	if got := len(h.state().Items); got != before+1 {
		t.Fatalf("New Item from the + of the Items pane: %d rows, want %d", got, before+1)
	}
}

// TestTabAddsLinkedItems: the first Tab comes from the outline, the second from the classic canvas.
func TestTabAddsLinkedItems(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	if st := h.state(); st.SceneMode || st.Kind != "diagram" {
		t.Fatalf("File > New is not a classic diagram: %+v", st)
	}
	a.Find(qa.Text("Unnamed diagram").In(qa.ID("outline"))).Click()
	a.Settle()
	a.Key("Tab")
	a.Settle()
	a.Key("Tab")
	a.Settle()
	m := model.ReadTenn(h.text())
	if m == nil || len(m.Elements) != 1 {
		t.Fatalf("Tab changed the document elements:\n%s", h.text())
	}
	diagram := m.Elements[0]
	if diagram.Name != "Unnamed diagram" || model.SceneElement(diagram) || len(diagram.Items) != 3 {
		t.Fatalf("Tab did not add two items and one link to the classic diagram:\n%s", h.text())
	}
	for i, want := range []string{"Untitled 1", "Untitled 2"} {
		item := diagram.Items[i]
		if item.Name != want || item.Kind != model.ItemKindItem || item.IsLink() || item.Parent != diagram {
			t.Fatalf("item %d is not a free diagram child: %+v", i, item)
		}
	}
	link := diagram.Items[2]
	if !link.IsLink() || link.Source != diagram.Items[0] || link.Target != diagram.Items[1] {
		t.Fatalf("the second Tab did not link Untitled 1 to Untitled 2: %+v", link)
	}
	first, second := diagram.Items[0], diagram.Items[1]
	if second.Y != first.Y || second.X <= first.X {
		t.Fatalf("the linked item is not right of the first at the same baseline: %v, %v", first, second)
	}
	if st := h.state(); st.SceneMode || st.ItemSelected != "Untitled 2" || !st.CanUndo {
		t.Fatalf("the second item is not selected: %+v", st)
	}
	a.Key("Mod+Z")
	a.Settle()
	if m = model.ReadTenn(h.text()); m == nil || len(m.Elements) != 1 || len(m.Elements[0].Items) != 1 {
		t.Fatalf("undo did not remove the second item and its link:\n%s", h.text())
	}
}

func TestCreationBar(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	checkButtons := func(want map[string][2]bool) {
		t.Helper()
		found := map[string]qa.Node{}
		var walk func([]qa.Node)
		walk = func(nodes []qa.Node) {
			for _, n := range nodes {
				if _, ok := want[n.ID]; ok {
					found[n.ID] = n
				}
				walk(n.Children)
			}
		}
		walk(a.Dump())
		for id, state := range want {
			n, ok := found[id]
			if (!ok && state[0]) || (ok && (n.Visible != state[0] || (state[0] && n.Enabled != state[1]))) {
				t.Fatalf("%s: node=%+v found=%v, want visible=%v enabled=%v", id, n, ok, state[0], state[1])
			}
		}
	}
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	checkButtons(map[string][2]bool{"create-item": {true, true}, "create-screen": {true, true}, "create-linked": {false, false}, "create-Frame": {false, false}, "create-Row": {false, false}, "create-Text": {false, false}, "create-Box": {false, false}})
	a.Shot("creation-empty")
	a.Find(qa.ID("create-item")).Click()
	a.Settle()
	if m := model.ReadTenn(h.text()); len(m.Elements[0].Items) != 1 {
		t.Fatalf("New Item: %s", h.text())
	}
	checkButtons(map[string][2]bool{"create-item": {true, true}, "create-linked": {true, true}, "create-screen": {false, false}, "create-Frame": {false, false}, "create-Row": {false, false}, "create-Text": {false, false}, "create-Box": {false, false}})
	menu(a, "Select None")
	a.Settle()
	checkButtons(map[string][2]bool{"create-item": {true, true}, "create-linked": {true, false}, "create-screen": {false, false}})
	a.Shot("creation-classic")
	a.Find(qa.Text("Untitled 1").In(qa.ID("items"))).Click()
	a.Settle()
	checkButtons(map[string][2]bool{"create-linked": {true, true}})
	a.Find(qa.ID("create-linked")).Click()
	a.Settle()
	if m := model.ReadTenn(h.text()); len(m.Elements[0].Items) != 3 || !m.Elements[0].Items[2].IsLink() {
		t.Fatalf("New Linked Item: %s", h.text())
	}
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	a.Find(qa.ID("create-screen")).Click()
	a.Settle()
	a.Find(qa.Selector{Class: "MenuItem", Text: "Desktop 1440 x 900"}.In(qa.ID("create-screen-menu"))).Click()
	a.Settle()
	if !strings.Contains(h.text(), "width 1440") || !h.state().SceneMode {
		t.Fatalf("New Screen: %s", h.text())
	}
	checkButtons(map[string][2]bool{"create-item": {false, false}, "create-linked": {false, false}, "create-screen": {false, false}, "create-Frame": {true, true}, "create-Row": {true, true}, "create-Text": {true, true}, "create-Box": {true, true}})
	a.Shot("creation-scene")
	a.State("command", "name", "window-size", "width", 960, "height", 760)
	a.Settle()
	checkButtons(map[string][2]bool{"create-more": {true, true}, "create-Frame": {false, false}, "create-Row": {false, false}, "create-Text": {false, false}, "create-Box": {false, false}})
	title := a.Find(qa.ID("document-title")).Node()
	more := a.Find(qa.ID("create-more")).Node()
	if runtime.GOOS == "darwin" && title.Bounds[0]+title.Bounds[2] > more.Bounds[0] {
		t.Fatalf("title overlaps creation button: title %v, button %v", title.Bounds, more.Bounds)
	}
	a.Shot("creation-scene-narrow")
	a.Find(qa.ID("create-more")).Click()
	a.Settle()
	for _, name := range []string{"Frame", "Row", "Text", "Box"} {
		if !a.Find(qa.Selector{Class: "MenuItem", Text: name}.In(qa.ID("create-more-menu"))).Exists() {
			t.Fatalf("%s is missing from the compact menu", name)
		}
	}
	a.Key("Esc")
	a.Settle()
	a.State("command", "name", "sidebar-width", "width", 300)
	a.State("command", "name", "inspector-width", "width", 360)
	a.Settle()
	title = a.Find(qa.ID("document-title")).Node()
	more = a.Find(qa.ID("create-more")).Node()
	if runtime.GOOS == "darwin" && title.Bounds[0]+title.Bounds[2] > more.Bounds[0] {
		t.Fatalf("title overlaps creation button with wide panels: title %v, button %v", title.Bounds, more.Bounds)
	}
	a.Shot("creation-scene-wide-panels")
	a.State("command", "name", "sidebar-width", "width", 264)
	a.State("command", "name", "inspector-width", "width", 306)
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.Settle()
	a.Find(qa.ID("create-Frame")).Click()
	a.Key("Esc")
	a.Settle()
	if st := h.state(); len(st.Nodes) != 1 || st.Nodes[0] != "Screen.Frame" {
		t.Fatalf("nested Frame: %+v\n%s", st, h.text())
	}
	menu(a, "Undo")
	a.Settle()
	menu(a, "Undo")
	a.Settle()
	if st := h.state(); st.SceneMode || len(model.ReadTenn(h.text()).Elements[0].Items) != 0 {
		t.Fatalf("undo did not restore the empty classic diagram: %+v\n%s", st, h.text())
	}
}

// TestItemsAddRowHover: the "+" that appears on a row on hover adds into that row on one click, without
// selecting the row first — the way a reader presses it.
func TestItemsAddRowHover(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := restDoc(t, h, "Hover.tenn", moveDoc)
	tree := a.Find(qa.ID("items"))
	a.State("select", "path", file, "element", []string{"Screen"}, "nodes", []string{})
	restWait(a)
	row, ok := readRest(t, a).ItemRows["A"]
	if !ok {
		t.Fatalf("no row A")
	}
	tree.Pointer(qa.PointerEvent{Kind: "move", X: float64(row.Box[0] + 20), Y: float64(row.Box[1] + row.Box[3]/2)})
	restWait(a)
	s := readRest(t, a)
	if len(s.ItemsAdd) != 2 {
		t.Fatalf("no + on the row A: %+v", s.ItemsAdd)
	}
	// The "+" is drawn at the right edge of the row, past the end of its column: a click on the glyph
	// itself must count too.
	tree.ClickAt(float64(s.ItemsAdd[0]+12), float64(s.ItemsAdd[1]))
	restWait(a)
	if got := h.text(); !strings.Contains(got, "item Frame") {
		t.Fatalf("the row + wrote nothing:\n%s", got)
	}
	if s := readRest(t, a); len(s.Nodes) != 1 || s.Nodes[0] != "A.Frame" {
		t.Fatalf("the row + added to %v, want A.Frame", s.Nodes)
	}
}

// TestItemsAddFrameDrags: a Frame added to the element gets a place of its own and a fill, so it shows
// on the canvas and drags; a bare `item Frame` landed at 0,0, drew nothing and could not be moved.
func TestItemsAddFrameDrags(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	text := "element Screen {\n\tauto-layout abs\n\titem A { pos 0 0; width 80; height 40; color #cccccc; item T { title A } }\n}\n"
	file := filepath.Join(t.TempDir(), "frame.tenn")
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		h.open(fixture)
		a.State("command", "name", "close-others")
	})
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("select", "path", file, "element", []string{"Screen"}, "nodes", []string{})
	a.Settle()

	a.Find(qa.ID("items-add")).Click()
	a.Settle()
	addEntry(t, a, "Frame")
	a.Key("Esc") // the new node opens for renaming
	a.Settle()

	got := h.text()
	if !strings.Contains(got, "item Frame { pos ") {
		t.Fatalf("the frame has no place of its own:\n%s", got)
	}
	if strings.Contains(got, "item Frame { pos 0 0;") {
		t.Fatalf("the frame landed on the node already there:\n%s", got)
	}
	var box []float64
	for path, n := range h.scene() {
		if strings.HasSuffix(path, "Frame") {
			box = n.Box
		}
	}
	if len(box) != 4 || box[2] <= 0 || box[3] <= 0 {
		t.Fatalf("the frame is not drawn: %v", box)
	}
	// the drag starts on the node the URL, the outline or a click selects
	a.State("select", "path", file, "element", []string{"Screen"}, "nodes", []string{"Frame"})
	a.Settle()
	x, y := box[0]+box[2]/2, box[1]+box[3]/2
	a.Find(qa.ID("canvas")).DragTo(x, y, x+40, y+20)
	restWait(a)
	if after := h.text(); after == got {
		t.Fatalf("the frame did not drag:\n%s", after)
	}
}

// TestItemsAddDocumentRoot: the canvas at open holds the document itself, which is a diagram of items, so
// Add stays on and adds into it — the root is where a classic report starts.
func TestItemsAddDocumentRoot(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	h.open(fixture)
	a.Settle()
	if h.state().SceneMode {
		t.Fatal("the fixture is not a classic diagram")
	}
	// the document at open: no element chosen, the root of the file on the canvas
	a.State("select", "path", fixture, "nodes", []string{})
	a.Settle()
	if b := a.Find(qa.ID("items-add")); !b.Node().Enabled {
		t.Fatalf("Add is off on the document itself: %s", a.State("state"))
	}
}
