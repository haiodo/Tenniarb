//go:build darwin || linux || windows

package app_test

import (
	"encoding/json"
	"fmt"
	"math"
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

func TestTabFromVirtualRoot(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "root.tenn")
	initial := "element Diagram { item Existing { pos 0 0 }; element Nested { item Child { pos 0 0 } } }\n"
	if err := os.WriteFile(file, []byte(initial), 0o644); err != nil {
		t.Fatal(err)
	}
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("select", "path", file, "element", []string{}, "nodes", []string{})
	a.Settle()
	a.Find(qa.ID("canvas")).Focus()
	a.Key("Tab")
	a.Settle()
	first := editor(t, a)
	if len(first.Selection) != 1 || len(first.Element) != 1 || first.Element[0] != "Diagram" {
		t.Fatalf("first Tab selection: %+v", first)
	}
	name := first.Selection[0]
	box := first.Screen[name]
	if len(box) != 4 || box[2] <= 0 || box[3] <= 0 || !strings.Contains(h.text(), "item \""+name+"\"") {
		t.Fatalf("first item is not drawn and saved: %v\n%s", box, h.text())
	}
	firstText := h.text()
	a.Key("Tab")
	a.Settle()
	second := editor(t, a)
	if len(second.Selection) != 1 || second.Selection[0] == name || len(second.Screen[second.Selection[0]]) != 4 || !strings.Contains(h.text(), "link \""+name+"\" \""+second.Selection[0]+"\"") {
		t.Fatalf("second Tab did not add a visible linked item: %+v\n%s", second, h.text())
	}
	a.Key("Mod+Z")
	a.Settle()
	if h.text() != firstText {
		t.Fatalf("undo did not restore the first item:\n%s", h.text())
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

func TestDrawRectangle(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "rectangle.tenn")
	text := "element E { item Screen { pos 0 0; width 400; height 300; auto-layout column; color #ffffff } }\n"
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	menu(a, "Zoom In")
	a.Settle()
	box := h.scene()["Screen"].Box
	if len(box) != 4 {
		t.Fatalf("no Screen: %+v", h.scene())
	}
	canvas := a.Find(qa.ID("canvas"))
	menu(a, "Comment Mode")
	a.Settle()
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.DragTo(box[0]+120, box[1]+100, box[0]+40, box[1]+40)
	a.Settle()
	if st := h.state(); len(st.Nodes) != 1 || st.Nodes[0] != "Screen.Rectangle" {
		t.Fatalf("new rectangle is not selected: %+v\n%s", st, h.text())
	}
	if got := h.text(); !strings.Contains(got, "absolute yes") || !strings.Contains(got, "color #d9e8ff") {
		t.Fatalf("rectangle is not absolute and filled: %s", got)
	}
	screen := h.scene()["Screen"].Box
	placed := h.scene()["Screen.Rectangle"].Box
	if math.Abs(placed[0]-screen[0]-40) > 2 || math.Abs(placed[1]-screen[1]-40) > 2 || math.Abs(placed[2]-80) > 2 || math.Abs(placed[3]-60) > 2 {
		t.Fatalf("rectangle does not match the drag at zoom: screen %v rectangle %v", screen, placed)
	}
	a.Shot("rectangle-created")
	rect := h.scene()["Screen.Rectangle"].Box
	canvas.DragTo(rect[0]+rect[2]+11, rect[1]+rect[3]+11, rect[0]+rect[2]+41, rect[1]+rect[3]+31)
	a.Settle()
	resized := h.scene()["Screen.Rectangle"].Box
	if resized[2] <= rect[2] || resized[3] <= rect[3] {
		t.Fatalf("resize: before %v, after %v", rect, resized)
	}
	menu(a, "Undo")
	a.Settle()
	menu(a, "Redo")
	a.Settle()
	if got := h.scene()["Screen.Rectangle"].Box; got[2] <= rect[2] || got[3] <= rect[3] {
		t.Fatalf("redo did not restore resize: %v", got)
	}
	menu(a, "Undo")
	a.Settle()
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.DragTo(box[0]+180, box[1]+40, box[0]+240, box[1]+100)
	a.Settle()
	if st := h.state(); len(st.Nodes) != 1 || st.Nodes[0] != "Screen.Rectangle_2" {
		t.Fatalf("second rectangle is not a sibling: %+v\n%s", st, h.text())
	}
	menu(a, "Undo")
	a.Settle()
	menu(a, "Undo")
	a.Settle()
	if strings.Contains(h.text(), "item Rectangle") {
		t.Fatalf("undo left the rectangle: %s", h.text())
	}
}

func TestDrawRectangleAfterNewScreen(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.Settle()
	a.Find(qa.ID("create-screen")).Click()
	a.Settle()
	a.Find(qa.Selector{Class: "MenuItem", Text: "Desktop 1440 x 900"}.In(qa.ID("create-screen-menu"))).Click()
	a.Settle()
	box := h.scene()["Screen"].Box
	if len(box) != 4 {
		t.Fatalf("no Screen: %+v", h.scene())
	}
	a.Find(qa.ID("draw-rectangle")).Click()
	a.Find(qa.ID("canvas")).DragTo(box[0]+40, box[1]+40, box[0]+120, box[1]+100)
	a.Settle()
	if st := h.state(); len(st.Nodes) != 1 || st.Nodes[0] != "Screen.Rectangle" {
		t.Fatalf("rectangle after New Screen: %+v\n%s", st, h.text())
	}
	a.Shot("rectangle-new-screen")
}

func TestDrawRectangleExistingDiagramPosition(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "existing.tenn")
	text := "element E { item A { pos 0 0; width 100; height 60 }; item B { pos 240 0; width 100; height 60 }; link A B }\n"
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.State("select", "path", file, "element", []string{"E"}, "nodes", []string{})
	a.Settle()
	menu(a, "Zoom Out")
	menu(a, "Zoom Out")
	a.Settle()
	canvas := a.Find(qa.ID("canvas"))
	before := h.text()
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 25, Y: 25})
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: 25, Y: 25})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 165, Y: 115, Button: 1})
	a.Settle()
	if h.text() != before {
		t.Fatal("preview changed the document")
	}
	a.Shot("existing-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: 165, Y: 115})
	a.Settle()
	box := h.scene()["Rectangle"].Box
	if len(box) != 4 || math.Abs(box[0]-25) > 2 || math.Abs(box[1]-25) > 2 || math.Abs(box[2]-140) > 2 || math.Abs(box[3]-90) > 2 {
		t.Fatalf("created rectangle differs from preview: %v, state %+v, text %s", box, h.state(), h.text())
	}
	if h.state().ItemSelected != "Rectangle" {
		t.Fatalf("rectangle is not selected: %+v", h.state())
	}
	a.Shot("existing-after")
}

func TestDrawRectangleClassic(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.Settle()
	canvas := a.Find(qa.ID("canvas"))
	before := h.text()
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.ClickAt(40, 40)
	a.Settle()
	if h.text() != before {
		t.Fatal("click created a rectangle")
	}
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: 40, Y: 40})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 120, Y: 100, Button: 1})
	a.Settle()
	a.Shot("classic-active-after-click")
	a.Key("Esc")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: 120, Y: 100})
	a.Settle()
	if h.text() != before {
		t.Fatal("Escape after click changed the document")
	}
	a.Find(qa.ID("draw-rectangle")).Click()
	a.Key("Esc")
	a.Settle()
	if h.text() != before {
		t.Fatal("Escape changed the document")
	}
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: 40, Y: 40})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 120, Y: 100, Button: 1})
	a.Key("Esc")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: 120, Y: 100})
	a.Settle()
	if h.text() != before {
		t.Fatal("Escape during drawing changed the document")
	}
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: 150, Y: 140})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 50, Y: 60, Button: 1})
	a.Settle()
	if h.text() != before {
		t.Fatal("preview changed the document")
	}
	a.Shot("classic-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: 50, Y: 60})
	a.Settle()
	box := h.scene()["Rectangle"].Box
	if len(box) != 4 || h.state().ItemSelected != "Rectangle" {
		t.Fatalf("rectangle is not drawn and selected: %+v\n%s", h.state(), h.text())
	}
	created := h.text()
	canvas.ClickAt(box[0]+box[2]+8, box[1]+box[3]+11)
	a.Settle()
	if h.text() != created {
		t.Fatal("click on a handle changed the rectangle")
	}
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: box[0] + box[2] + 11, Y: box[1] + box[3] + 11})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: box[0] + box[2] + 41, Y: box[1] + box[3] + 31, Button: 1})
	a.Settle()
	preview := h.scene()["Rectangle"].Box
	if h.text() != created || preview[2] <= box[2] || preview[3] <= box[3] {
		t.Fatalf("classic preview: %v, text %s", preview, h.text())
	}
	a.Shot("classic-resize-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: box[0] + box[2] + 41, Y: box[1] + box[3] + 31})
	a.Settle()
	resized := h.scene()["Rectangle"].Box
	if resized[2] <= box[2] || resized[3] <= box[3] {
		t.Fatalf("resize: %v -> %v", box, resized)
	}
	a.Shot("classic-resized")
	menu(a, "Undo")
	a.Settle()
	menu(a, "Redo")
	a.Settle()
	if again := h.scene()["Rectangle"].Box; again[2] <= box[2] || again[3] <= box[3] {
		t.Fatalf("redo did not restore resize: %v", again)
	}
	menu(a, "Undo")
	a.Settle()
	menu(a, "Undo")
	a.Settle()
	if strings.Contains(h.text(), "item Rectangle") {
		t.Fatalf("undo left the rectangle: %s", h.text())
	}
}

func TestResizeFlowPreview(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "resize-flow.tenn")
	text := "element E { item Screen { pos 0 0; width 600; height 400; auto-layout column; color #ffffff; item Row { width 500; height 40; auto-layout row; gap 5; item Frame { width 120; height 120; color #d9e8ff }; item Peer { width 80; height 40; color #cccccc } } } }\n"
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.State("select", "path", file, "element", []string{"E"}, "nodes", []string{"Screen.Row.Frame"})
	a.Settle()
	before := h.text()
	scene := h.scene()
	frame, peer := scene["Screen.Row.Frame"].Box, scene["Screen.Row.Peer"].Box
	if len(frame) != 4 || len(peer) != 4 {
		t.Fatalf("missing frame or sibling: %+v", scene)
	}
	canvas := a.Find(qa.ID("canvas"))
	x, y := frame[0]+frame[2]+11, frame[1]+frame[3]+11
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: x, Y: y})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: x + 50, Y: y, Button: 1})
	a.Settle()
	preview := h.scene()
	if h.text() != before || preview["Screen.Row.Frame"].Box[2] <= frame[2] || preview["Screen.Row.Peer"].Box[0] <= peer[0] {
		t.Fatalf("preview did not resize and reflow without writing: %+v\n%s", preview, h.text())
	}
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: x, Y: y, Button: 1})
	a.Settle()
	if restored := h.scene(); math.Abs(restored["Screen.Row.Frame"].Box[2]-frame[2]) > 1 || math.Abs(restored["Screen.Row.Peer"].Box[0]-peer[0]) > 1 {
		t.Fatalf("return to start did not restore preview: %+v", restored)
	}
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: x + 50, Y: y, Button: 1})
	a.Settle()
	a.Shot("flow-preview")
	a.Key("Esc")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: x + 50, Y: y})
	a.Settle()
	if h.text() != before || math.Abs(h.scene()["Screen.Row.Peer"].Box[0]-peer[0]) > 1 {
		t.Fatalf("Escape did not restore layout: %+v\n%s", h.scene(), h.text())
	}
	canvas.DragTo(x, y, x+50, y)
	a.Settle()
	after := h.text()
	committed := h.scene()
	if math.Abs(committed["Screen.Row.Frame"].Box[2]-preview["Screen.Row.Frame"].Box[2]) > 1 || math.Abs(committed["Screen.Row.Peer"].Box[0]-preview["Screen.Row.Peer"].Box[0]) > 1 {
		t.Fatalf("commit differs from preview: preview %+v, committed %+v", preview, committed)
	}
	frameStart, peerStart := strings.Index(after, "item Frame"), strings.Index(after, "item Peer")
	if frameStart < 0 || peerStart <= frameStart {
		t.Fatalf("resize changed child order: %s", after)
	}
	frameText := after[frameStart:peerStart]
	if !strings.Contains(frameText, "height 120") || strings.Contains(frameText, "absolute") || strings.Contains(frameText, "pos ") {
		t.Fatalf("resize changed the flow or height: %s", after)
	}
	menu(a, "Undo")
	a.Settle()
	if h.text() != before {
		t.Fatalf("undo did not restore the source: %s", h.text())
	}
}

func TestResizeFreePreviewKeepsCamera(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	file := filepath.Join(t.TempDir(), "resize-free.tenn")
	text := "element E { item A { pos 0 0; width 100; height 100; auto-layout abs; color #d9e8ff }; item B { pos 250 0; width 100; height 80; color #cccccc } }\n"
	if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	h.open(file)
	a.State("command", "name", "close-others")
	a.State("select", "path", file, "element", []string{"E"}, "nodes", []string{"A"})
	a.Settle()
	before := h.text()
	boxes := h.scene()
	item, peer := boxes["A"].Box, boxes["B"].Box
	canvas := a.Find(qa.ID("canvas"))
	bounds := canvas.Node().Bounds
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: item[0] + item[2] + 11, Y: item[1] + item[3] + 11})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: float64(bounds[2] - 4), Y: float64(bounds[3] - 4), Button: 1})
	a.Settle()
	a.Shot("free-label-at-edge")
	a.Key("Esc")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: float64(bounds[2] - 4), Y: float64(bounds[3] - 4)})
	a.Settle()
	if h.text() != before {
		t.Fatal("Escape at the canvas edge changed the document")
	}
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: item[0] - 11, Y: item[1] - 11})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: item[0] - 61, Y: item[1] - 41, Button: 1})
	a.Settle()
	preview := h.scene()
	if h.text() != before || preview["A"].Box[2] <= item[2] || math.Abs(preview["B"].Box[0]-peer[0]) > 1 || math.Abs(preview["B"].Box[1]-peer[1]) > 1 {
		t.Fatalf("free preview moved the camera or wrote text: %+v\n%s", preview, h.text())
	}
	a.Shot("free-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: item[0] - 61, Y: item[1] - 41})
	a.Settle()
	committed := h.scene()
	if math.Abs(committed["B"].Box[0]-peer[0]) > 1 || math.Abs(committed["B"].Box[1]-peer[1]) > 1 || math.Abs(committed["A"].Box[2]-preview["A"].Box[2]) > 1 {
		t.Fatalf("commit moved the camera or differs from preview: preview %+v, committed %+v", preview, committed)
	}
	menu(a, "Undo")
	a.Settle()
	if h.text() != before {
		t.Fatalf("undo did not restore the source: %s", h.text())
	}
}

func TestResizeHandlesAtZoom(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	for _, profile := range []struct{ name, extra string }{{"classic", ""}, {"scene", "; auto-layout abs"}} {
		file := filepath.Join(t.TempDir(), profile.name+".tenn")
		text := "element E { item A { pos 0 0; width 120; height 80; color #d9e8ff" + profile.extra + " } }\n"
		if err := os.WriteFile(file, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
		h.open(file)
		a.State("command", "name", "close-others")
		a.State("command", "name", "window-size", "width", 1180, "height", 760)
		a.State("select", "path", file, "element", []string{"E"}, "nodes", []string{})
		a.Settle()
		canvas := a.Find(qa.ID("canvas"))
		box := h.scene()["A"].Box
		canvas.ClickAt(box[0]+box[2]/2, box[1]+box[3]/2)
		a.Settle()
		checkHandle := func() {
			t.Helper()
			box := h.scene()["A"].Box
			before := h.text()
			x, y := box[0]+box[2]+11+3, box[1]+box[3]+11
			canvas.ClickAt(x, y)
			a.Settle()
			if h.text() != before {
				t.Fatalf("%s: handle click changed the document", profile.name)
			}
			canvas.DragTo(x, y, x+20, y+15)
			a.Settle()
			after := h.scene()["A"].Box
			if math.Abs(after[2]-box[2]-20) > 2 || math.Abs(after[3]-box[3]-15) > 2 || math.Abs(after[0]-box[0]) > 1 || math.Abs(after[1]-box[1]) > 1 {
				t.Fatalf("%s: handle jumped at zoom %v: %v -> %v", profile.name, h.state().Zoom, box, after)
			}
			menu(a, "Undo")
			a.Settle()
			if h.text() != before {
				t.Fatalf("%s: undo did not restore the source", profile.name)
			}
		}
		menu(a, "Reset Zoom")
		for i := 0; i < 3; i++ {
			menu(a, "Zoom Out")
		}
		a.Settle()
		if h.state().Zoom >= 1 {
			t.Fatalf("%s: zoom out did not reduce zoom", profile.name)
		}
		a.Shot(profile.name + "-zoom-out")
		checkHandle()
		menu(a, "Reset Zoom")
		a.Settle()
		if math.Abs(h.state().Zoom-1) > 0.001 {
			t.Fatalf("%s: reset zoom is %v", profile.name, h.state().Zoom)
		}
		box = h.scene()["A"].Box
		for i, point := range [][2]float64{
			{box[0] - 11, box[1] - 11}, {box[0] + box[2] + 11, box[1] - 11},
			{box[0] + box[2] + 11, box[1] + box[3] + 11}, {box[0] - 11, box[1] + box[3] + 11},
		} {
			canvas.Pointer(qa.PointerEvent{Kind: "move", X: point[0], Y: point[1]})
			a.Settle()
			var state struct {
				ResizeHover  int  `json:"resizeHover"`
				ResizeCursor bool `json:"resizeCursor"`
			}
			if err := json.Unmarshal(a.State("state"), &state); err != nil || state.ResizeHover != i+1 || !state.ResizeCursor {
				t.Fatalf("%s: handle %d: state %+v, error %v", profile.name, i+1, state, err)
			}
			a.Shot(fmt.Sprintf("%s-hover-%d", profile.name, i+1))
		}
		a.Shot(profile.name + "-zoom-100")
		checkHandle()
		for i := 0; i < 3; i++ {
			menu(a, "Zoom In")
		}
		a.Settle()
		if h.state().Zoom <= 1 || h.state().ItemSelected != "A" {
			t.Fatalf("%s: zoom in or selection: %+v", profile.name, h.state())
		}
		a.Shot(profile.name + "-zoom-in")
		checkHandle()
		menu(a, "Zoom to Fit")
		a.Settle()
		if h.state().ItemSelected != "A" {
			t.Fatalf("%s: fit lost selection", profile.name)
		}
		beforeWheel := h.state().Zoom
		canvas.ScrollEvent(qa.ScrollEvent{X: 300, Y: 200, DY: 40, Precise: true, Mods: "Mod"})
		a.Settle()
		if h.state().ItemSelected != "A" || math.Abs(h.state().Zoom-beforeWheel) < 0.001 {
			t.Fatalf("%s: wheel did not zoom or lost selection: %+v", profile.name, h.state())
		}
		a.Shot(profile.name + "-wheel")
		a.State("command", "name", "appearance", "mode", "dark")
		a.Settle()
		a.Shot(profile.name + "-dark")
		a.State("command", "name", "appearance", "mode", "light")
		a.Settle()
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

func TestDrawRectangleAfterLinkedItem(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1180, "height", 760)
	a.Settle()
	a.Find(qa.ID("create-item")).Click()
	a.Settle()
	a.Find(qa.ID("create-linked")).Click()
	a.Settle()
	menu(a, "Zoom In")
	menu(a, "Zoom In")
	a.Settle()
	before := h.text()
	a.Shot("linked-before")
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas := a.Find(qa.ID("canvas"))
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 25, Y: 25})
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: 25, Y: 25})
	canvas.Pointer(qa.PointerEvent{Kind: "move", X: 165, Y: 115, Button: 1})
	a.Settle()
	a.Shot("linked-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: 165, Y: 115})
	a.Settle()
	box := h.scene()["Rectangle"].Box
	if len(box) != 4 || math.Abs(box[0]-25) > 2 || math.Abs(box[1]-25) > 2 || math.Abs(box[2]-140) > 2 || math.Abs(box[3]-90) > 2 {
		t.Fatalf("created rectangle differs from preview: %v, state %+v, before %s, after %s", box, h.state(), before, h.text())
	}
	if h.state().ItemSelected != "Rectangle" {
		t.Fatalf("rectangle is not selected: %+v", h.state())
	}
	a.Shot("linked-after")
	canvas.DragTo(box[0]+box[2]/2, box[1]+box[3]/2, box[0]+box[2]/2+30, box[1]+box[3]/2+20)
	a.Settle()
	moved := h.scene()["Rectangle"].Box
	if len(moved) != 4 || math.Abs(moved[0]-box[0]-30) > 2 || math.Abs(moved[1]-box[1]-20) > 2 {
		t.Fatalf("move: %v -> %v", box, moved)
	}
	canvas.DragTo(moved[0]+moved[2]+11, moved[1]+moved[3]+11, moved[0]+moved[2]+41, moved[1]+moved[3]+31)
	a.Settle()
	resized := h.scene()["Rectangle"].Box
	if len(resized) != 4 || resized[2] <= moved[2] || resized[3] <= moved[3] {
		t.Fatalf("resize: %v -> %v", moved, resized)
	}
	a.Shot("linked-resized")
	menu(a, "Undo")
	menu(a, "Undo")
	a.Settle()
	restored := h.scene()["Rectangle"].Box
	if len(restored) != 4 || math.Abs(restored[0]-box[0]) > 2 || math.Abs(restored[1]-box[1]) > 2 || math.Abs(restored[2]-box[2]) > 2 || math.Abs(restored[3]-box[3]) > 2 {
		t.Fatalf("undo move and resize: %v -> %v", box, restored)
	}
	first := h.scene()["Untitled_1"].Box
	if len(first) != 4 {
		t.Fatalf("missing first item: %v", h.scene())
	}
	links := len(editor(t, a).Links)
	canvas.Pointer(qa.PointerEvent{Kind: "drag", X: first[0] + first[2]/2, Y: first[1] + first[3]/2, ToX: box[0] + box[2]/2, ToY: box[1] + box[3]/2, Mods: linkMods()})
	a.Settle()
	if got := len(editor(t, a).Links); got != links+1 {
		t.Fatalf("link count: %d -> %d", links, got)
	}
	a.Shot("linked-new-link")
	width := float64(canvas.Node().Bounds[2])
	a.Find(qa.ID("draw-rectangle")).Click()
	canvas.Pointer(qa.PointerEvent{Kind: "down", X: width - 145, Y: 25})
	for i := 1; i <= 20; i++ {
		canvas.Pointer(qa.PointerEvent{Kind: "move", X: width - 145 + float64(i)*6, Y: 25 + float64(i)*4, Button: 1})
	}
	a.Settle()
	a.Shot("edge-preview")
	canvas.Pointer(qa.PointerEvent{Kind: "up", X: width - 25, Y: 105})
	a.Settle()
	edge := h.scene()["Rectangle_2"].Box
	if len(edge) != 4 || math.Abs(edge[0]-(width-145)) > 2 || math.Abs(edge[1]-25) > 2 || math.Abs(edge[2]-120) > 2 || math.Abs(edge[3]-80) > 2 {
		t.Fatalf("edge rectangle differs from preview: %v, canvas width %v", edge, width)
	}
	a.Shot("edge-after")
	menu(a, "Undo")
	a.Settle()
	if len(h.scene()["Rectangle_2"].Box) != 0 {
		t.Fatal("undo left the edge rectangle")
	}
}

func TestOutlineTabCreatesItems(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	before := h.text()
	a.Find(qa.ID("outline")).Focus()
	a.Key("Tab")
	a.Settle()
	if h.text() != before {
		t.Fatalf("Tab without a selected element changed the document: %s", h.text())
	}
	a.Find(qa.Text("Unnamed diagram").In(qa.ID("outline"))).Click()
	a.Settle()
	before = h.text()
	a.Key("Shift+Tab")
	a.Settle()
	if h.text() != before {
		t.Fatalf("Shift-Tab changed document: %s", h.text())
	}
	a.Find(qa.Text("Unnamed diagram").In(qa.ID("outline"))).Click()
	a.Find(qa.ID("outline")).Focus()
	a.Key("Tab")
	a.Settle()
	m := model.ReadTenn(h.text())
	if len(m.Elements) != 1 || len(m.Elements[0].Items) != 1 || m.Elements[0].Items[0].IsLink() {
		t.Fatalf("outline Tab did not add one item: %s", h.text())
	}
	created := h.text()
	a.Find(qa.ID("insp-name")).Focus()
	a.Key("Tab")
	a.Settle()
	if h.text() != created {
		t.Fatalf("Tab from text field changed document: %s", h.text())
	}
	a.Find(qa.ID("items")).Focus()
	a.Key("Tab")
	a.Settle()
	if h.text() != created {
		t.Fatalf("Tab from Items changed document: %s", h.text())
	}
	menu(a, "Undo")
	a.Settle()
	if h.text() != before {
		t.Fatalf("outline Tab undo: %s", h.text())
	}
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	a.Find(qa.ID("create-screen")).Click()
	a.Find(qa.Selector{Class: "MenuItem", Text: "Desktop 1440 x 900"}.In(qa.ID("create-screen-menu"))).Click()
	a.Settle()
	before = h.text()
	a.Find(qa.Text("Unnamed diagram").In(qa.ID("outline"))).Click()
	a.Find(qa.ID("outline")).Focus()
	a.Settle()
	a.Key("Tab")
	a.Settle()
	if st := h.state(); len(st.Nodes) != 1 || st.Nodes[0] != "Frame" {
		t.Fatalf("outline Tab did not add a top-level Frame: %+v\n%s", st, h.text())
	}
	a.Shot("outline-scene-tab")
	a.Key("Esc")
	menu(a, "Undo")
	a.Settle()
	if h.text() != before {
		t.Fatalf("scene outline Tab undo: %s", h.text())
	}
}

func TestTabAfterMoveAndResize(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	menu(a, "New")
	a.Settle()
	a.State("command", "name", "close-others")
	a.Settle()
	a.Find(qa.ID("create-item")).Click()
	a.Settle()
	menu(a, "Zoom In")
	menu(a, "Zoom In")
	a.Settle()
	canvas := a.Find(qa.ID("canvas"))
	for i, names := range [][2]string{{"Untitled_1", "Untitled_2"}, {"Untitled_2", "Untitled_3"}} {
		box := h.scene()[names[0]].Box
		if len(box) != 4 {
			t.Fatalf("missing %s: %v", names[0], h.scene())
		}
		if i == 1 {
			canvas.DragTo(box[0]+box[2]+11, box[1]+box[3]+11, box[0]+box[2]+41, box[1]+box[3]+31)
			a.Settle()
			box = h.scene()[names[0]].Box
		}
		canvas.DragTo(box[0]+box[2]/2, box[1]+box[3]/2, box[0]+box[2]/2-80, box[1]+box[3]/2-45)
		a.Settle()
		fromBefore := h.scene()[names[0]].Box
		zoom := h.state().Zoom
		before := h.text()
		canvas.Focus()
		a.Key("Tab")
		a.Settle()
		from, to := h.scene()[names[0]].Box, h.scene()[names[1]].Box
		if len(from) != 4 || len(to) != 4 || math.Abs(to[0]-(from[0]+from[2])-10*h.state().Zoom) > 2 || math.Abs(to[1]-from[1]) > 2 {
			t.Fatalf("after move %s -> %s: %v -> %v, zoom %v", names[0], names[1], from, to, h.state().Zoom)
		}
		width, height := float64(canvas.Node().Bounds[2]), float64(canvas.Node().Bounds[3])
		if to[0] < -1 || to[1] < -1 || to[0]+to[2] > width+1 || to[1]+to[3] > height+1 || h.state().Zoom != zoom {
			t.Fatalf("new item outside canvas or zoom changed: %v, canvas %v x %v, zoom %v", to, width, height, h.state().Zoom)
		}
		wantShift := fromBefore[0] + fromBefore[2] + 10*zoom + to[2] - width
		if wantShift > 0 {
			wantShift += 15
		} else {
			wantShift = 0
		}
		if math.Abs((fromBefore[0]-from[0])-wantShift) > 2 {
			t.Fatalf("camera did not move minimally: from %v to %v, want shift %v", fromBefore, from, wantShift)
		}
		if len(editor(t, a).Links) != i+1 {
			t.Fatalf("missing link after Tab: %+v", editor(t, a).Links)
		}
		a.Shot("tab-after-move-" + names[1])
		if i == 1 {
			menu(a, "Undo")
			a.Settle()
			if h.text() != before {
				t.Fatalf("undo did not remove the last item and link: %s", h.text())
			}
		}
	}
}
