//go:build darwin || linux || windows

package app_test

import (
	"encoding/json"
	"image"
	"image/png"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/haiodo/gowt/qa"
	"github.com/haiodo/gowt/qa/qatest"

	"github.com/haiodo/tenniarb/go/model"
)

var fixture, cfgDir, serviceDir string

// TestMain builds the app with the QA server and starts it on a copy of Example.tenn. Windows open
// only with GOWT_GUI_TEST=1.
func TestMain(m *testing.M) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		os.Exit(m.Run())
	}
	dir, err := os.MkdirTemp("", "tenniarbqa")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(dir)
	data, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		panic(err)
	}
	fixture = filepath.Join(dir, "Example.tenn")
	if err := os.WriteFile(fixture, data, 0o644); err != nil {
		panic(err)
	}
	// The application reads its settings here, not from the user's config directory. The quick panel
	// would open after every click on an item, so the editor tests start with it off.
	cfg := filepath.Join(dir, "config")
	if err := os.MkdirAll(cfg, 0o755); err != nil {
		panic(err)
	}
	if err := os.WriteFile(filepath.Join(cfg, "settings.json"), []byte(`{"quickPanel": false, "checkUpdates": false}`), 0o644); err != nil {
		panic(err)
	}
	os.Setenv("TENNIARB_CONFIG_DIR", cfg)
	cfgDir = cfg
	// The app connects to tenniarb-service here, never to the user's; the socket path must stay short.
	serviceDir = filepath.Join(dir, "svc")
	if err := os.Mkdir(serviceDir, 0o700); err != nil {
		panic(err)
	}
	os.Setenv("TENNIARB_SERVICE_DIR", serviceDir)
	stub := filepath.Join(dir, "embed-stub.js")
	if err := os.WriteFile(stub, []byte("/*embed stub*/"), 0o644); err != nil {
		panic(err)
	}
	os.Setenv("TENNIARB_EMBED", stub)
	bin := filepath.Join(dir, "tenniarb")
	if runtime.GOOS == "windows" {
		bin += ".exe"
	}
	if out, err := exec.Command("go", "build", "-tags", "gowtqa", "-o", bin, "../cmd/tenniarb").CombinedOutput(); err != nil {
		println(string(out))
		os.Exit(1)
	}
	qatest.Main(m, bin, fixture)
}

type viewerState struct {
	Path               string
	Title              string
	Error              string
	Element            []string
	Zoom               float64
	OriginX            float64
	OriginY            float64
	Canvas             []int
	InspectorWidth     int
	TitleToolbarHeight int
	Frame              []int
}

func TestFeatureMapScreenshot(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" || os.Getenv("GOWT_QA_ARTIFACTS") == "" {
		t.Skip("set GOWT_GUI_TEST and GOWT_QA_ARTIFACTS to capture the feature map")
	}
	path, err := filepath.Abs("../../tenniarb.tenn")
	if err != nil {
		t.Fatal(err)
	}
	h := qaHelpers{t: t, app: qatest.App(t)}
	a := h.app
	h.open(path)
	a.State("command", "name", "close-others")
	a.State("command", "name", "window-size", "width", 1500, "height", 950)
	a.State("select", "path", path, "element", []string{"Tenniarb", "MVP"}, "nodes", []string{})
	a.State("command", "name", "toolbar", "item", "fit")
	a.Settle()
	st := editor(t, a)
	if st.Path != path || !slices.Equal(st.Element, []string{"Tenniarb", "MVP"}) || len(st.Selection) != 0 || st.Popover {
		t.Fatalf("unexpected feature map state: %+v", st)
	}
	canvas := state(t, a).Canvas
	for _, name := range []string{"Tenniarb", "UI", "Model", "Quality"} {
		box, ok := st.Screen[name]
		if !ok || len(box) != 4 || box[0] < 0 || box[1] < 0 || box[0]+box[2] > float64(canvas[0]) || box[1]+box[3] > float64(canvas[1]) {
			t.Fatalf("%s is outside the canvas %v: %v", name, canvas, box)
		}
	}
	a.Shot("tenniarb-mvp")
}

// emptyPoint is a canvas point no item covers: a click there clears the selection, a right click opens
// the menu of the canvas. The view keeps the zoom when elements are switched, so a corner is not always
// empty.
func emptyPoint(t *testing.T, app *qatest.Client) (x, y float64) {
	t.Helper()
	var s struct {
		Canvas []int
		Screen map[string][]float64
	}
	if err := json.Unmarshal(app.State("state"), &s); err != nil {
		t.Fatal(err)
	}
	// the screen map is keyed by name, so items that share a name keep one box; the scene map is
	// keyed by path and keeps them all
	var scene map[string]struct{ Box []float64 }
	if err := json.Unmarshal(app.State("scene"), &scene); err != nil {
		t.Fatal(err)
	}
	boxes := make([][]float64, 0, len(s.Screen)+len(scene))
	for _, r := range s.Screen {
		boxes = append(boxes, r)
	}
	for _, n := range scene {
		boxes = append(boxes, n.Box)
	}
	for yy := 10.0; yy < float64(s.Canvas[1]); yy += 40 {
		for xx := 10.0; xx < float64(s.Canvas[0]); xx += 40 {
			free := true
			for _, r := range boxes {
				if xx >= r[0] && xx <= r[0]+r[2] && yy >= r[1] && yy <= r[1]+r[3] {
					free = false
					break
				}
			}
			if free {
				return xx, yy
			}
		}
	}
	t.Fatal("no empty point on the canvas outside item and link bounds")
	return 0, 0
}

func state(t *testing.T, app *qatest.Client) viewerState {
	t.Helper()
	var s viewerState
	if err := json.Unmarshal(app.State("state"), &s); err != nil {
		t.Fatal(err)
	}
	return s
}

func TestWorkspaceCards(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	app.Settle()
	canvas := app.Find(qa.ID("canvas-card")).Node()
	inspector := app.Find(qa.ID("inspector-card")).Node()
	code := app.Find(qa.ID("code-card")).Node()
	for id, node := range map[string]qa.Node{"canvas": canvas, "inspector": inspector, "code": code} {
		if !node.Visible || node.Bounds[2] <= 0 || node.Bounds[3] <= 0 {
			t.Fatalf("%s card bounds: %+v", id, node)
		}
	}
	title := app.Find(qa.ID("document-title")).Node()
	wantTitle := state(t, app).Title
	if !title.Visible || title.Text != wantTitle {
		t.Fatalf("canvas document title: %+v", title)
	}
	checkTitlePosition := func(stage string) {
		t.Helper()
		title := app.Find(qa.ID("document-title")).Node()
		drag := app.Find(qa.ID("canvas-drag")).Node()
		if title.Bounds[0] < drag.Bounds[0] || title.Bounds[1] < drag.Bounds[1] ||
			title.Bounds[0]+title.Bounds[2] > drag.Bounds[0]+drag.Bounds[2] || title.Bounds[1]+title.Bounds[3] > drag.Bounds[1]+drag.Bounds[3] {
			t.Fatalf("%s: document title is outside canvas drag area: title %v, drag %v", stage, title.Bounds, drag.Bounds)
		}
	}
	checkTitlePosition("initial")
	header := app.Find(qa.ID("inspector-drag")).Node()
	if !header.Visible || header.Bounds[2] <= 0 || header.Bounds[3] <= 0 {
		t.Fatalf("inspector header bounds: %+v", header)
	}
	var titleLabels []qa.Node
	var findTitleLabels func([]qa.Node)
	findTitleLabels = func(nodes []qa.Node) {
		for _, n := range nodes {
			if n.Visible && n.Class == "Label" && n.Text == wantTitle {
				titleLabels = append(titleLabels, n)
			}
			findTitleLabels(n.Children)
		}
	}
	findTitleLabels(app.Dump())
	if len(titleLabels) != 1 || titleLabels[0].ID != "document-title" {
		t.Fatalf("visible document title labels: %+v", titleLabels)
	}
	checkNative := func(stage string) {
		t.Helper()
		if runtime.GOOS != "darwin" {
			return
		}
		canvas := app.Find(qa.ID("canvas-card")).Node()
		inspector := app.Find(qa.ID("inspector-card")).Node()
		if canvas.Bounds[1] != inspector.Bounds[1] {
			t.Fatalf("%s: card Y differs: canvas %v, inspector %v", stage, canvas.Bounds, inspector.Bounds)
		}
		top := state(t, app).TitleToolbarHeight
		if top <= 0 {
			t.Fatalf("%s: title/toolbar height %d", stage, top)
		}
		fields := inspFields(app.Dump())
		if len(fields) == 0 {
			t.Fatalf("%s: no visible inspector fields", stage)
		}
		for _, field := range fields {
			if field.Bounds[1] < top {
				t.Fatalf("%s: %s starts at %d under title/toolbar height %d", stage, field.ID, field.Bounds[1], top)
			}
		}
		for _, id := range []string{"canvas-drag", "inspector-drag"} {
			area := app.Find(qa.ID(id)).Node()
			if !area.Visible || area.Bounds[2] <= 0 || area.Bounds[3] <= 0 {
				t.Fatalf("%s: window drag area %s is not visible: %+v", stage, id, area)
			}
		}
	}
	checkNative("initial")
	if gap := inspector.Bounds[0] - (canvas.Bounds[0] + canvas.Bounds[2]); gap < 6 || gap > 10 {
		t.Fatalf("gap between canvas and inspector cards: %d, want 6-10", gap)
	}
	if gap := code.Bounds[1] - (canvas.Bounds[1] + canvas.Bounds[3]); gap < 6 || gap > 10 {
		t.Fatalf("gap between canvas and code cards: %d, want 6-10", gap)
	}
	if code.Bounds[0] != canvas.Bounds[0] || code.Bounds[2] != canvas.Bounds[2] {
		t.Fatalf("code is not aligned with the canvas column: canvas %v, code %v", canvas.Bounds, code.Bounds)
	}
	if runtime.GOOS == "darwin" {
		ids := []string{"toggle-sidebar", "new-element", "delete-element", "toggle-items", "sidebar-more"}
		checkIcons := func(wide, narrow bool) {
			t.Helper()
			sidebar := app.Find(qa.ID("sidebar")).Node()
			var previous qa.Node
			for _, id := range ids {
				e := app.Find(qa.ID(id))
				if !e.Exists() {
					if wide && id != "sidebar-more" {
						t.Fatalf("sidebar width %d: %s is missing from the wide sidebar", sidebar.Bounds[2], id)
					}
					continue
				}
				node := e.Node()
				if !node.Visible {
					t.Fatalf("sidebar width %d: %s is not visible", sidebar.Bounds[2], id)
				}
				if node.Bounds[0]+node.Bounds[2] > sidebar.Bounds[0]+sidebar.Bounds[2] {
					t.Fatalf("sidebar width %d: %s crosses the sidebar edge: %v, %v", sidebar.Bounds[2], id, node.Bounds, sidebar.Bounds)
				}
				card := app.Find(qa.ID("canvas-card")).Node()
				if node.Bounds[0]+node.Bounds[2] > card.Bounds[0] {
					t.Fatalf("sidebar width %d: %s crosses into the canvas card: %v, %v", sidebar.Bounds[2], id, node.Bounds, card.Bounds)
				}
				if previous.ID != "" && previous.Bounds[0] >= node.Bounds[0] {
					t.Fatalf("sidebar width %d: toolbar order: %v then %v", sidebar.Bounds[2], previous, node)
				}
				previous = node
			}
			if narrow && !app.Find(qa.ID("sidebar-more")).Exists() {
				t.Fatalf("sidebar width %d: the narrow sidebar has no More", sidebar.Bounds[2])
			}
			if wide {
				var last qa.Node
				for _, id := range ids[1:] {
					if e := app.Find(qa.ID(id)); e.Exists() && e.Node().Visible {
						last = e.Node()
					}
				}
				if last.ID == "" {
					t.Fatal("wide sidebar: no trailing actions")
				}
				if gap := sidebar.Bounds[0] + sidebar.Bounds[2] - (last.Bounds[0] + last.Bounds[2]); gap < 3 || gap > 5 {
					t.Fatalf("sidebar width %d: %s ends %d points before the sidebar edge, want 4", sidebar.Bounds[2], last.ID, gap)
				}
			}
		}
		app.State("command", "name", "sidebar-width", "width", 360)
		app.Settle()
		checkIcons(true, false)
		expandedCanvas := app.Find(qa.ID("canvas-card")).Node().Bounds
		expandedX := app.Find(qa.ID("document-title")).Node().Bounds[0]
		app.Shot("workspace-sidebar-wide")
		app.State("command", "name", "toolbar", "item", "sidebar")
		app.Settle()
		if toggle := app.Find(qa.ID("toggle-sidebar")); !toggle.Exists() || !toggle.Node().Visible {
			t.Fatal("hidden sidebar has no visible toggle-sidebar")
		}
		for _, id := range []string{"new-element", "delete-element", "toggle-items", "sidebar-more"} {
			if e := app.Find(qa.ID(id)); e.Exists() && e.Node().Visible {
				t.Fatalf("hidden sidebar still shows %s", id)
			}
		}
		checkTitlePosition("hidden sidebar")
		hiddenTitle := app.Find(qa.ID("document-title")).Node()
		toggle := app.Find(qa.ID("toggle-sidebar")).Node()
		if hiddenTitle.Bounds[0] >= expandedX {
			t.Fatalf("hidden sidebar: document title did not move left: %d -> %d", expandedX, hiddenTitle.Bounds[0])
		}
		toggleRight := toggle.Bounds[0] + toggle.Bounds[2]
		if hiddenTitle.Bounds[0] < toggleRight {
			t.Fatalf("hidden sidebar: document title starts at %d before toggle-sidebar ends at %d", hiddenTitle.Bounds[0], toggleRight)
		}
		if gap := hiddenTitle.Bounds[0] - toggleRight; gap < 7 || gap > 9 {
			t.Fatalf("hidden sidebar: gap after toggle-sidebar is %d, want 8 +/- 1", gap)
		}
		app.Shot("workspace-sidebar-hidden")
		hiddenCanvas := app.Find(qa.ID("canvas-card")).Node().Bounds
		hiddenCode := app.Find(qa.ID("code-card")).Node().Bounds
		if hiddenCanvas[0] != 4 || hiddenCode[0] != hiddenCanvas[0] || hiddenCode[2] != hiddenCanvas[2] {
			t.Fatalf("hidden sidebar: canvas %v, code %v", hiddenCanvas, hiddenCode)
		}
		app.State("command", "name", "toolbar", "item", "inspector")
		app.State("command", "name", "toolbar", "item", "code")
		app.Settle()
		allHidden := app.Find(qa.ID("canvas-card")).Node().Bounds
		frame := state(t, app).Frame
		if len(frame) != 4 || allHidden[0] != 4 || frame[2]-(allHidden[0]+allHidden[2]) != 4 {
			t.Fatalf("all panels hidden: canvas %v, frame %v", allHidden, frame)
		}
		app.Shot("workspace-all-hidden")
		app.State("command", "name", "toolbar", "item", "code")
		app.State("command", "name", "toolbar", "item", "inspector")
		app.Settle()
		if got := app.Find(qa.ID("canvas-card")).Node().Bounds; got != hiddenCanvas {
			t.Fatalf("restored inspector and code: canvas %v, want %v", got, hiddenCanvas)
		}
		app.State("command", "name", "toolbar", "item", "sidebar")
		app.Settle()
		if got := app.Find(qa.ID("canvas-card")).Node().Bounds; got != expandedCanvas {
			t.Fatalf("restored sidebar: canvas %v, want %v", got, expandedCanvas)
		}
		checkTitlePosition("shown sidebar")
		if shownX := app.Find(qa.ID("document-title")).Node().Bounds[0]; shownX != expandedX {
			t.Fatalf("shown sidebar: document title X is %d, want expanded X %d", shownX, expandedX)
		}
		checkIcons(true, false)
		app.State("command", "name", "sidebar-width", "width", 200)
		app.Settle()
		checkIcons(false, true)
		app.Shot("workspace-sidebar-narrow")
		for width := 180; width <= 360; width += 4 {
			app.State("command", "name", "sidebar-width", "width", width)
			app.Settle()
			checkIcons(false, false)
		}
		app.State("command", "name", "sidebar-width", "width", 264)
		app.Settle()
		findSash := func() qa.Node {
			t.Helper()
			sidebar := app.Find(qa.ID("sidebar")).Node()
			edge := sidebar.Bounds[0] + sidebar.Bounds[2]
			var best qa.Node
			distance := 1 << 30
			var walk func([]qa.Node)
			walk = func(nodes []qa.Node) {
				for _, n := range nodes {
					if n.Class == "Sash" && n.Bounds[3] > n.Bounds[2] {
						d := n.Bounds[0] + n.Bounds[2]/2 - edge
						if d < 0 {
							d = -d
						}
						if d < distance {
							best, distance = n, d
						}
					}
					walk(n.Children)
				}
			}
			walk(app.Dump())
			if best.Class == "" {
				t.Fatal("no vertical sidebar sash")
			}
			return best
		}
		dragSidebar := func(width int) {
			t.Helper()
			sash := findSash()
			app.State("command", "name", "sidebar-drag", "x", sash.Bounds[0], "width", width)
			app.Settle()
			want := width
			if width == 200 {
				itemWidth := app.Find(qa.ID("toggle-sidebar")).Node().Bounds[2]
				want = 92 + 3*itemWidth + 4 // the working sidebar minimum from the measured native item, trailing padding included
			}
			if got := app.Find(qa.ID("sidebar")).Node().Bounds[2]; got != want {
				t.Fatalf("sidebar drag to %d produced width %d, want %d", width, got, want)
			}
			checkIcons(false, width == 200)
		}
		dragSidebar(200)
		app.Shot("workspace-sidebar-drag")
		dragSidebar(264)
	}
	checkTrailing := func(stage, shot string) {
		t.Helper()
		if runtime.GOOS != "darwin" {
			return
		}
		s := state(t, app)
		if len(s.Frame) != 4 || s.Frame[2] <= 0 {
			t.Fatalf("%s: window frame %v", stage, s.Frame)
		}
		f, err := os.Open(shot)
		if err != nil {
			t.Fatal(err)
		}
		img, err := png.Decode(f)
		f.Close()
		if err != nil {
			t.Fatal(err)
		}
		scale := float64(img.Bounds().Dx()) / float64(s.Frame[2])
		toolItem := func(text string) qa.Node {
			var found []qa.Node
			for _, n := range app.Find(qa.Class("ToolItem")).Nodes() {
				if n.Text == text {
					found = append(found, n)
				}
			}
			if len(found) != 1 {
				t.Fatalf("%s: %d ToolItem %q, want 1", stage, len(found), text)
			}
			return found[0]
		}
		for _, tc := range []struct {
			cardID, text, id string
			gap              float64
		}{
			{"canvas-card", "Comment Mode (C)", "comment-mode", 16},
			{"inspector-card", "Hide Inspector", "", 12},
		} {
			card := app.Find(qa.ID(tc.cardID)).Node()
			icon := toolItem(tc.text)
			if tc.id != "" && icon.ID != tc.id {
				t.Fatalf("%s: %s ID %q, want %q", stage, tc.text, icon.ID, tc.id)
			}
			if !card.Visible || !icon.Visible || icon.Bounds[2] <= 0 || icon.Bounds[3] <= 0 {
				t.Fatalf("%s: %s or %s is not visible: card %+v icon %+v", stage, tc.cardID, tc.text, card, icon)
			}
			cardRight := float64(card.Bounds[0] + card.Bounds[2])
			if icon.Bounds[0] < card.Bounds[0] || float64(icon.Bounds[0]+icon.Bounds[2]) > cardRight {
				t.Fatalf("%s: %s is not inside %s: icon %v card %v", stage, tc.text, tc.cardID, icon.Bounds, card.Bounds)
			}
			right, ok := toolbarGlyphRight(img, icon.Bounds, cardRight, scale)
			if !ok {
				t.Fatalf("%s: no %s ink in %v", stage, tc.text, icon.Bounds)
			}
			gap := cardRight - right
			if gap < tc.gap-1 || gap > tc.gap+1 {
				t.Fatalf("%s: %s ink ends %.1f pt left of %s, want %.0f +/- 1; icon %v card %v", stage, tc.text, gap, tc.cardID, tc.gap, icon.Bounds, card.Bounds)
			}
		}
	}
	lightShot := app.Shot("workspace-cards-light")
	checkTrailing("light", lightShot)
	app.State("command", "name", "appearance", "mode", "dark")
	time.Sleep(500 * time.Millisecond)
	app.Settle()
	checkNative("dark")
	darkShot := app.Shot("workspace-cards-dark")
	checkTrailing("dark", darkShot)
	app.State("command", "name", "appearance", "mode", "light")
	app.Settle()
	checkNative("light")
	initialOuter := state(t, app).InspectorWidth
	initialCard := inspector.Bounds[2]
	app.State("command", "name", "inspector-width", "width", initialOuter+40)
	app.Settle()
	resized := app.Find(qa.ID("inspector-card")).Node().Bounds[2]
	checkNative("resized inspector")
	if resized-initialCard != 40 {
		t.Fatalf("inspector card delta: %d -> %d, want +40", initialCard, resized)
	}
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	app.Settle()
	checkNative("selection")
	if got := app.Find(qa.ID("inspector-card")).Node().Bounds[2]; got != resized {
		t.Fatalf("selection reset inspector width: %d -> %d", resized, got)
	}
	app.State("command", "name", "inspector-width", "width", initialOuter)
	app.Settle()
	if got := state(t, app).InspectorWidth; got != initialOuter {
		t.Fatalf("inspector outer width was not restored: %d -> %d", initialOuter, got)
	}
	if got := app.Find(qa.ID("inspector-card")).Node().Bounds[2]; got != initialCard {
		t.Fatalf("inspector card width was not restored: %d -> %d", initialCard, got)
	}
	openText(t, app, "element \"Unnamed diagram\" {\n kind Screen\n}\n", "Unnamed diagram")
	app.Settle()
	shot := app.Shot("workspace-scene-light")
	data, err := json.MarshalIndent(app.Dump(), "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(filepath.Dir(shot), "scene-dump.json"), data, 0o644); err != nil {
		t.Fatal(err)
	}
}

// toolbarGlyphRight finds the right edge in window points of the ink drawn inside the toolbar
// item viewer whose frame is b, scanning left of cardRight so the card edge is not taken for ink.
func toolbarGlyphRight(img image.Image, b [4]int, cardRight, scale float64) (float64, bool) {
	tb := img.Bounds()
	px := func(v float64) int { return int(v * scale) }
	x0 := px(float64(b[0]) + float64(b[2])*0.06)
	x1 := min(px(float64(b[0]+b[2])-4), px(cardRight-4))
	y0 := px(float64(b[1]) + float64(b[3])*0.25)
	y1 := px(float64(b[1]) + float64(b[3])*0.75)
	right := -1
	for y := y0; y < y1; y++ {
		if y < tb.Min.Y || y >= tb.Max.Y {
			continue
		}
		rr, rg, rb, _ := img.At(x0, y).RGBA()
		for x := x0 + 1; x <= x1; x++ {
			if x < tb.Min.X || x >= tb.Max.X {
				continue
			}
			r, g, bl, _ := img.At(x, y).RGBA()
			d := int(r>>8) - int(rr>>8)
			if d < 0 {
				d = -d
			}
			e := int(g>>8) - int(rg>>8)
			if e < 0 {
				e = -e
			}
			f := int(bl>>8) - int(rb>>8)
			if f < 0 {
				f = -f
			}
			if d+e+f > 60 && x > right {
				right = x
			}
		}
	}
	if right < 0 {
		return 0, false
	}
	return float64(right+1) / scale, true
}

func TestViewer(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	app.Settle()
	// The broken file below is written to the shared fixture: put it back for the tests that open it.
	orig, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.WriteFile(fixture, orig, 0o644) })
	app.Shot("viewer-open")

	s := state(t, app)
	if s.Path != fixture || len(s.Element) != 0 {
		t.Fatalf("open state %+v", s)
	}

	app.Find(qa.Class("TreeItem").In(qa.ID("outline"))).Nodes() // outline is populated
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	s = state(t, app)
	if len(s.Element) != 2 || s.Element[1] != "Basic steps" {
		t.Fatalf("after select %+v", s)
	}
	app.Shot("viewer-basic-steps")

	z := s.Zoom
	app.State("zoom", "factor", 2.0)
	app.State("pan", "dx", 40.0, "dy", 20.0)
	s2 := state(t, app)
	if s2.Zoom != z*2 {
		t.Fatalf("zoom %v -> %v", z, s2.Zoom)
	}
	app.Shot("viewer-zoomed")

	later := time.Now().Add(time.Hour)
	os.Chtimes(fixture, later, later)
	time.Sleep(1500 * time.Millisecond)
	app.Settle()
	s3 := state(t, app)
	if len(s3.Element) != 2 || s3.Zoom != s2.Zoom || s3.OriginX != s2.OriginX {
		t.Fatalf("reload lost selection or viewport: %+v vs %+v", s3, s2)
	}

	// a broken file shows the error and keeps the diagram
	if err := os.WriteFile(fixture, []byte("element \"A\" {"), 0o644); err != nil {
		t.Fatal(err)
	}
	time.Sleep(1500 * time.Millisecond)
	app.Settle()
	s4 := state(t, app)
	if s4.Error == "" || len(s4.Element) != 2 {
		t.Fatalf("parse error state %+v", s4)
	}
	app.Shot("viewer-parse-error")

	// File > Open with the scripted file dialog
	other := filepath.Join(filepath.Dir(fixture), "Other.tenn")
	if err := os.WriteFile(other, []byte("element \"Solo\" {\n item \"One\" { pos 0 0 }\n}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	app.Answer(qa.Dialog{Kind: "file", Reply: other})
	menu(app, "Open...")
	app.State("command", "name", "close-others") // Open makes a window of its own
	if s5 := state(t, app); s5.Path != other || s5.Error != "" {
		t.Fatalf("after open %+v", s5)
	}
	app.Find(qa.Text("Solo")).Click()
	time.Sleep(300 * time.Millisecond)
	app.Shot("viewer-other-file")
}

type editorState struct {
	Path      string
	Dirty     bool
	Title     string
	Inline    bool
	Popover   bool
	CanUndo   bool
	CanRedo   bool
	Selection []string
	Items     map[string][]float64
	Links     []string
	ItemCount int
	Screen    map[string][]float64
	Zoom      float64
	OriginX   float64
	OriginY   float64
	Element   []string
	Outline   []string
}

func editor(t *testing.T, app *qatest.Client) editorState {
	t.Helper()
	var s editorState
	if err := json.Unmarshal(app.State("state"), &s); err != nil {
		t.Fatal(err)
	}
	return s
}

func center(r []float64) (x, y float64) { return r[0] + r[2]/2, r[1] + r[3]/2 }

// linkMods is the drag modifier that draws a link: Ctrl on macOS, Ctrl+Alt where Ctrl toggles the
// selection (editor.PCKeys).
func linkMods() string {
	if runtime.GOOS == "darwin" {
		return "Ctrl"
	}
	return "Ctrl+Alt"
}

// itemNames lists the items of an element of a parsed document.
func itemNames(t *testing.T, text string, path ...string) map[string]*model.DiagramItem {
	t.Helper()
	m := model.ReadTenn(text)
	if m == nil {
		t.Fatalf("saved text does not parse:\n%s", text)
	}
	e := &m.Element
	for _, name := range path {
		var next *model.Element
		for _, c := range e.Elements {
			if c.Name == name {
				next = c
			}
		}
		if next == nil {
			t.Fatalf("no element %q in the saved text", name)
		}
		e = next
	}
	out := map[string]*model.DiagramItem{}
	for _, i := range e.Items {
		out[i.Name] = i
	}
	return out
}

// linksOf lists the links of an element of a parsed document as "source -> target".
func linksOf(t *testing.T, text string, path ...string) []string {
	t.Helper()
	m := model.ReadTenn(text)
	if m == nil {
		t.Fatalf("saved text does not parse:\n%s", text)
	}
	e := &m.Element
	for _, name := range path {
		i := slices.IndexFunc(e.Elements, func(c *model.Element) bool { return c.Name == name })
		if i < 0 {
			t.Fatalf("no element %q in the saved text", name)
		}
		e = e.Elements[i]
	}
	var out []string
	for _, i := range e.Items {
		if i.IsLink() && i.Source != nil && i.Target != nil {
			out = append(out, i.Source.Name+" -> "+i.Target.Name)
		}
	}
	return out
}

func TestEditor(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	dir, err := os.MkdirTemp(os.Getenv("TENNIARB_GUI_DIR"), "editor")
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(dir, "Example.tenn")
	if err := os.WriteFile(file, data, 0o644); err != nil {
		t.Fatal(err)
	}
	read := func() string { b, _ := os.ReadFile(file); return string(b) }
	shot := func(name string) {
		app.Shot(name)
	}
	element := []string{"Documentation", "Basic steps"}
	canvas := app.Find(qa.ID("canvas"))
	inline := qa.Class("Text").In(qa.ID("canvas"))

	app.Answer(qa.Dialog{Kind: "file", Reply: file})
	menu(app, "Open...")
	app.State("command", "name", "close-others")
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	app.Settle()
	s := editor(t, app)
	if s.Path != file || s.Dirty || s.CanUndo || len(s.Items) == 0 {
		t.Fatalf("open: %+v", s)
	}
	shot("01-open")
	// A switch keeps the zoom of the element left (TestSwitchKeepsCamera), so the element's own view is
	// the one fit gives, not the one the switch left.
	app.State("fit")
	app.Settle()
	opened := editor(t, app)

	// gestures reach the camera through the view's router
	z0 := state(t, app)
	canvas.Pinch(qa.PinchEvent{X: 400, Y: 300, Magnification: 0.5, Phase: "changed"})
	z1 := state(t, app)
	if z1.Zoom <= z0.Zoom {
		t.Fatalf("pinch: zoom %v -> %v", z0.Zoom, z1.Zoom)
	}
	canvas.ScrollEvent(qa.ScrollEvent{X: 400, Y: 300, DX: 30, DY: 20, Precise: true})
	if z2 := state(t, app); z2.OriginX == z1.OriginX && z2.OriginY == z1.OriginY {
		t.Fatalf("scroll did not pan: %+v", z2)
	}
	app.State("fit")
	app.Settle()
	if s = editor(t, app); !sameScreen(opened.Screen, s.Screen) {
		t.Fatalf("fit does not restore the opened view: %v vs %v", opened.Screen, s.Screen)
	}

	// select by a click
	x, y := center(s.Screen["Item"])
	still := s
	canvas.ClickAt(x, y)
	if s = editor(t, app); len(s.Selection) != 1 || s.Selection[0] != "Item" || s.Dirty {
		t.Fatalf("click did not select the item: %+v", s)
	}
	// a selection moves nothing: the camera and every item stay where they were on screen
	if s.Zoom != still.Zoom || s.OriginX != still.OriginX || s.OriginY != still.OriginY || !sameScreen(still.Screen, s.Screen) {
		t.Fatalf("click moved the content: camera %v,%v,%v -> %v,%v,%v\nscreen %v\n   -> %v",
			still.Zoom, still.OriginX, still.OriginY, s.Zoom, s.OriginX, s.OriginY, still.Screen, s.Screen)
	}
	shot("02-selected")

	// drag it: the view points moved are the scene units moved times the zoom
	const dx, dy = 140.0, -70.0
	item := s.Items["Item"]
	canvas.DragTo(x, y, x+dx*s.Zoom, y-dy*s.Zoom)
	s = editor(t, app)
	moved := s.Items["Item"]
	if !s.Dirty || !strings.Contains(s.Title, "Edited") || !s.CanUndo || !approx(moved[0], item[0]+dx) || !approx(moved[1], item[1]+dy) {
		t.Fatalf("drag: dirty=%v title=%q undo=%v before %v after %v", s.Dirty, s.Title, s.CanUndo, item, moved)
	}
	shot("04-dragged")

	// Tab adds a top-level item
	before := len(s.Items)
	app.Key("Tab")
	s = editor(t, app)
	if len(s.Items) != before+1 || len(s.Selection) != 1 || !strings.HasPrefix(s.Selection[0], "Untitled") {
		t.Fatalf("Tab: %d items, selection %v", len(s.Items), s.Selection)
	}
	fresh := s.Selection[0]
	shot("05-added")

	// Enter opens the inline editor over it; Escape drops the typed text
	app.Key("Enter")
	if s = editor(t, app); !s.Inline {
		t.Fatalf("Enter did not open the inline editor: %+v", s)
	}
	app.Find(inline).Type("Dropped")
	app.Key("Esc")
	if s = editor(t, app); s.Inline || s.Items[fresh] == nil || s.Items["Dropped"] != nil {
		t.Fatalf("Escape: inline=%v items=%v", s.Inline, keys(s.Items))
	}

	// Enter again, type a name, Enter commits
	app.Key("Enter")
	app.Find(inline).Type("Renamed item")
	shot("06-inline-typed")
	app.Key("Enter")
	s = editor(t, app)
	if s.Inline || s.Items["Renamed item"] == nil || s.Items[fresh] != nil {
		t.Fatalf("rename: inline=%v items=%v", s.Inline, keys(s.Items))
	}
	shot("07-renamed")

	// undo the rename, then redo it
	app.Key("Mod+Z")
	if s = editor(t, app); s.Items[fresh] == nil || s.Items["Renamed item"] != nil || !s.CanRedo {
		t.Fatalf("undo: %v", keys(s.Items))
	}
	shot("08-undone")
	app.Key("Mod+Shift+Z")
	if s = editor(t, app); s.Items["Renamed item"] == nil || s.Items[fresh] != nil {
		t.Fatalf("redo: %v", keys(s.Items))
	}
	shot("09-redone")

	// a double click opens the editor over the item under the pointer
	x, y = center(s.Screen["Renamed item"])
	canvas.DoubleClickAt(x, y)
	if s = editor(t, app); !s.Inline {
		t.Fatalf("double click did not open the inline editor: %+v", s)
	}
	app.Key("Esc")

	// Cmd+D duplicates the selection, Delete removes the copy
	if s = editor(t, app); s.Inline {
		t.Fatalf("Escape left the inline editor open: %+v", s)
	}
	count := s.ItemCount
	app.Key("Mod+D") // the links that end at the item are cloned with it
	if s = editor(t, app); s.ItemCount <= count {
		t.Fatalf("duplicate: %d items, was %d", s.ItemCount, count)
	}
	app.Key("Delete")
	if s = editor(t, app); s.ItemCount != count {
		t.Fatalf("delete: %d items, was %d", s.ItemCount, count)
	}

	// Ctrl-drag from one item to another draws a link (Ctrl+Alt where Ctrl toggles the selection)
	links := len(s.Links)
	fx, fy := center(s.Screen["Item"])
	tx, ty := center(s.Screen["New Item"])
	canvas.Pointer(qa.PointerEvent{Kind: "drag", X: fx, Y: fy, ToX: tx, ToY: ty, Mods: linkMods()})
	if s = editor(t, app); len(s.Links) != links+1 || !slices.Contains(s.Links, "Item -> New Item") {
		t.Fatalf("ctrl-drag: links %v, were %d", s.Links, links)
	}
	shot("10-linked")

	// save: the file is the new text, written atomically
	app.Key("Mod+S")
	s = editor(t, app)
	if s.Dirty || strings.Contains(s.Title, "Edited") {
		t.Fatalf("still dirty after save: %+v", s)
	}
	saved := itemNames(t, read(), element...)
	was := itemNames(t, string(data), element...)
	if saved["Renamed item"] == nil || saved["Item"] == nil || !approx(saved["Item"].X, was["Item"].X+dx) || !approx(saved["Item"].Y, was["Item"].Y+dy) {
		t.Fatalf("saved file: Item %+v", saved["Item"])
	}
	for name := range was {
		if saved[name] == nil {
			t.Errorf("item %q lost in the saved file", name)
		}
	}
	for _, l := range []string{"Item -> Renamed item", "Item -> New Item"} {
		if !slices.Contains(linksOf(t, read(), element...), l) {
			t.Errorf("the link %s is not in the saved file", l)
		}
	}
	if ents, _ := os.ReadDir(dir); len(ents) != 1 {
		t.Errorf("temp files left in %s: %v", dir, ents)
	}
	shot("11-saved")

	// the context menu of the canvas: a right click on an item, then an entry
	x, y = center(s.Screen["Renamed item"])
	count = s.ItemCount
	canvas.RightClickAt(x, y)
	app.Find(qa.Text("Duplicate").In(qa.ID("canvas"))).Click()
	if s = editor(t, app); s.ItemCount <= count || !s.Dirty {
		t.Fatalf("canvas menu Duplicate: %d items, was %d", s.ItemCount, count)
	}
	app.Key("Mod+Z")
	if s = editor(t, app); s.ItemCount != count {
		t.Fatalf("undo of the menu Duplicate: %d items, was %d", s.ItemCount, count)
	}

	// the context menu of the outline
	rows := len(app.Find(qa.Class("TreeItem").In(qa.ID("outline"))).Nodes())
	tree := app.Find(qa.ID("outline"))
	tree.RightClickAt(40, 12)
	app.Find(qa.Text("New element").In(qa.ID("outline"))).Click()
	if got := len(app.Find(qa.Class("TreeItem").In(qa.ID("outline"))).Nodes()); got != rows+1 {
		t.Fatalf("outline menu New element: %d rows, was %d", got, rows)
	}
	app.Key("Mod+Z")
	if got := len(app.Find(qa.Class("TreeItem").In(qa.ID("outline"))).Nodes()); got != rows {
		t.Fatalf("undo of New element: %d rows, was %d", got, rows)
	}
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	s = editor(t, app)

	// a change on disk while the document has edits: keep the edits, the file stays, Save asks
	canvas.ClickAt(center(s.Screen["Renamed item"]))
	app.Key("Right")
	if s = editor(t, app); !s.Dirty {
		t.Fatal("arrow key did not edit")
	}
	app.Answer(qa.Dialog{Kind: "confirm", Reply: false})
	other := strings.Replace(read(), "Renamed item", "Changed outside", 1)
	if err := os.WriteFile(file, []byte(other), 0o644); err != nil {
		t.Fatal(err)
	}
	time.Sleep(1500 * time.Millisecond)
	app.Settle()
	s = editor(t, app)
	if !s.Dirty || s.Items["Renamed item"] == nil {
		t.Fatalf("reload clobbered the edits: dirty=%v items=%v", s.Dirty, keys(s.Items))
	}
	app.Answer(qa.Dialog{Kind: "confirm", Reply: true})
	app.Key("Mod+S")
	if s = editor(t, app); s.Dirty || !strings.Contains(read(), "Renamed item") {
		t.Fatalf("overwrite save: dirty=%v", s.Dirty)
	}

	// the quick style panel opens over a single selected item
	x, y = center(s.Screen["Item"])
	canvas.ClickAt(x, y)
	menu(app, "Quick Style Panel")
	if s = editor(t, app); !s.Popover {
		t.Fatalf("quick panel not shown: %+v", s)
	}
	app.Shot("12-quick-panel")
	// Esc closes the panel
	app.Key("Esc")
	if s = editor(t, app); s.Popover {
		t.Fatalf("the panel stayed open after Esc: %+v", s)
	}

	// rename a row of the outline: Rename edits the row in place (a double click opens the items)
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	app.Key("Mod+Shift+R")
	field := app.Find(qa.Class("Text").In(qa.ID("outline")))
	field.Type("Steps")
	app.Shot("13-rename")
	field.Key("Enter")
	if s = editor(t, app); !slices.Contains(s.Outline, "Documentation/Steps") {
		t.Fatalf("rename: %+v", s)
	}
	app.Key("Mod+Z")

	// autosave: an edit is written 2 s after the last change, nobody asks
	onDisk := read()
	canvas.ClickAt(center(editor(t, app).Screen["Renamed item"]))
	app.Key("Left")
	if s = editor(t, app); !s.Dirty {
		t.Fatal("arrow key did not edit")
	}
	time.Sleep(2600 * time.Millisecond)
	app.Settle()
	if s = editor(t, app); s.Dirty || read() == onDisk {
		t.Fatalf("autosave: dirty=%v, file changed=%v", s.Dirty, read() != onDisk)
	}

	// closing a window with edits writes them first, and the window goes; another window stays
	app.Key("Right")
	onDisk = read()
	menu(app, "New")
	if s = editor(t, app); s.Path != "" {
		t.Fatalf("New did not make an untitled window: %+v", s)
	}
	app.Find(inWindow(qa.Text("Close Window"), "Example.tenn - Edited")).Click()
	if read() == onDisk {
		t.Fatal("closing did not save the edit")
	}
	if s = editor(t, app); s.Path != "" {
		t.Fatalf("window state after close: %+v", s)
	}
}

func gotoAsked(t *testing.T, app *qatest.Client) int {
	t.Helper()
	var s struct{ GotoAsked int }
	if err := json.Unmarshal(app.State("state"), &s); err != nil {
		t.Fatal(err)
	}
	return s.GotoAsked
}

// menu clicks a menu item; a toolbar button with the same title is a ToolItem, not picked.
func menu(app *qatest.Client, title string) {
	app.Find(qa.Selector{Class: "MenuItem", Text: title}).Click()
}

// shotTitle shoots the window that shows title now: ShotTitle looks the title up twice, and autosave
// changes the " - Edited" suffix in between. The window is taken by index, matched without the suffix.
func shotTitle(app *qatest.Client, name, title string) string {
	base := strings.TrimSuffix(title, " - Edited")
	raw, err := app.Call("windows", nil)
	var wins []struct {
		Index int    `json:"index"`
		Title string `json:"title"`
	}
	if err == nil && json.Unmarshal(raw, &wins) == nil {
		for _, w := range wins {
			if strings.TrimSuffix(w.Title, " - Edited") == base {
				return app.ShotWindow(name, w.Index)
			}
		}
	}
	return app.ShotTitle(name, title) // the miss is reported with the title
}

func sameScreen(a, b map[string][]float64) bool {
	if len(a) != len(b) {
		return false
	}
	for name, ra := range a {
		rb := b[name]
		if len(rb) != len(ra) {
			return false
		}
		for i := range ra {
			if math.Abs(ra[i]-rb[i]) > 0.01 {
				return false
			}
		}
	}
	return true
}

func approx(a, b float64) bool { return math.Abs(a-b) < 1e-6 }

func keys(m map[string][]float64) []string {
	var out []string
	for k := range m {
		out = append(out, k)
	}
	return out
}

type panelState struct {
	Dirty       bool
	CanUndo     bool
	Props       string
	PropsValues map[string]string
	PropsStyles int
	Selection   []string
	Items       map[string][]float64
	Screen      map[string][]float64
	Outline     []string
	Rows        map[string][]int
	Element     []string
}

func panels(t *testing.T, app *qatest.Client) panelState {
	t.Helper()
	var s panelState
	if err := json.Unmarshal(app.State("state"), &s); err != nil {
		t.Fatal(err)
	}
	return s
}

// TestPanels drives the properties panel, Goto Item and the outline drag with real input.
func TestPanels(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	dir, err := os.MkdirTemp(os.Getenv("TENNIARB_GUI_DIR"), "panels")
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("../../web/fixtures/Example.tenn")
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(dir, "Example.tenn")
	if err := os.WriteFile(file, data, 0o644); err != nil {
		t.Fatal(err)
	}
	read := func() string { b, _ := os.ReadFile(file); return string(b) }
	canvas := app.Find(qa.ID("canvas"))
	props := app.Find(qa.Class("StyledText"))
	wait := func() { time.Sleep(700 * time.Millisecond); app.Settle() }

	app.Answer(qa.Dialog{Kind: "message", Reply: "No"}) // TestEditor left edits in the shared window
	app.Answer(qa.Dialog{Kind: "file", Reply: file})
	menu(app, "Open...")
	app.State("command", "name", "close-others") // Open makes a window of its own
	app.Find(qa.Text("Basic steps").In(qa.ID("outline"))).Click()
	app.Settle()

	// the panel shows the element until an item is selected, then the item
	s := panels(t, app)
	if !strings.Contains(s.Props, "name \"Basic steps\"") {
		t.Fatalf("element text: %q", s.Props)
	}
	x, y := center(s.Screen["Item"])
	canvas.ClickAt(x, y)
	s = panels(t, app)
	if !strings.Contains(s.Props, "color green") || s.PropsStyles == 0 {
		t.Fatalf("item text: %q styles %d", s.Props, s.PropsStyles)
	}
	app.Shot("20-props-item")

	// typing in the panel changes the item: a name with an emoji, a color, an expression
	props.Type("name \"Item \U0001F600\"\npos -555.0 -189.0\ncolor blue\nfont-size ${10 + 20}")
	wait()
	s = panels(t, app)
	if s.Items["Item \U0001F600"] == nil || !s.Dirty || !s.CanUndo {
		t.Fatalf("typed text did not reach the canvas: items %v dirty=%v", keys(s.Items), s.Dirty)
	}
	if s.PropsValues["3"] != "30" {
		t.Fatalf("expression value: %v", s.PropsValues)
	}
	app.Shot("21-props-typed")

	// undo and redo through the model, the panel follows
	app.Key("Mod+Z")
	s = panels(t, app)
	if s.Items["Item \U0001F600"] != nil || !strings.Contains(s.Props, "color green") {
		t.Fatalf("undo: items %v props %q", keys(s.Items), s.Props)
	}
	app.Key("Mod+Shift+Z")
	s = panels(t, app)
	if s.Items["Item \U0001F600"] == nil || !strings.Contains(s.Props, "color blue") {
		t.Fatalf("redo: items %v props %q", keys(s.Items), s.Props)
	}

	// a text that does not parse is marked and changes nothing
	props.Type("name \"Item \U0001F600\"\ncolor {")
	wait()
	s = panels(t, app)
	if s.Items["Item \U0001F600"] == nil || s.PropsStyles == 0 || !strings.Contains(s.Props, "color {") {
		t.Fatalf("broken text: items %v styles %d props %q", keys(s.Items), s.PropsStyles, s.Props)
	}
	app.Shot("22-props-error")

	// a click on another item replaces the text
	x, y = center(s.Screen["New Item"])
	canvas.ClickAt(x, y)
	if s = panels(t, app); !strings.Contains(s.Props, "name \"New Item\"") {
		t.Fatalf("selection did not update the panel: %q", s.Props)
	}

	// save: the file has the typed item
	app.Key("Mod+S")
	if got := itemNames(t, read(), "Documentation", "Basic steps"); got["Item \U0001F600"] == nil {
		t.Fatalf("saved file lacks the item typed in the panel: %v", read())
	}

	// Goto Item: Cmd+F opens the popover with the field focused, typing selects and centers the
	// first result, Enter goes to the next one, Esc closes the popover
	asked := gotoAsked(t, app)
	canvas.Key("Mod+F")
	if gotoAsked(t, app) != asked+1 {
		t.Fatal("Cmd+F did not reach Goto Item")
	}
	gotoField := app.Find(qa.ID("goto-field"))
	for i := 0; i < 20 && !gotoField.Node().Focused; i++ {
		time.Sleep(100 * time.Millisecond)
	}
	if !gotoField.Node().Focused {
		t.Fatalf("Cmd+F did not focus the Goto Item field: %+v", gotoField.Node())
	}
	gotoField.Type("'Ctrl'")
	s = panels(t, app)
	if len(s.Selection) != 1 || s.Selection[0] != "hold 'Ctrl'" {
		t.Fatalf("search did not select: %v", s.Selection)
	}
	cx, cy := center(s.Screen["hold 'Ctrl'"])
	if cv := state(t, app).Canvas; math.Abs(cx-float64(cv[0])/2) > 2 || math.Abs(cy-float64(cv[1])/2) > 2 {
		t.Fatalf("the found item is at %v,%v, the canvas is %v", cx, cy, cv)
	}
	app.Shot("23-goto")
	gotoField.Key("Enter")
	app.Settle()
	gotoField.Key("Esc")
	app.Settle()
	if app.Find(qa.ID("goto-field")).Exists() {
		t.Fatal("Esc left the Goto Item popover open")
	}

	// drop "General info" on the top edge of "Basic steps": the order of the siblings flips
	s = panels(t, app)
	if !slices.Equal(s.Outline, []string{"Documentation", "Documentation/Basic steps", "Documentation/General info"}) {
		t.Fatalf("outline %v", s.Outline)
	}
	to := s.Rows["Basic steps"]
	tree := app.Find(qa.ID("outline"))
	app.Find(qa.Text("General info").In(qa.ID("outline"))).DragDropToAt(tree, to[0]+20, to[1]+1)
	wait()
	s = panels(t, app)
	if !slices.Equal(s.Outline, []string{"Documentation", "Documentation/General info", "Documentation/Basic steps"}) {
		t.Fatalf("drag did not move the element: %v", s.Outline)
	}
	app.Shot("24-outline-dragged")
	app.Key("Mod+Z")
	if s = panels(t, app); s.Outline[1] != "Documentation/Basic steps" {
		t.Fatalf("undo of the drag: %v", s.Outline)
	}
}

func TestPropsContextMenu(t *testing.T) {
	if os.Getenv("GOWT_GUI_TEST") == "" {
		t.Skip("set GOWT_GUI_TEST=1 to open windows")
	}
	app := qatest.App(t)
	props := app.Find(qa.ID("props"))
	const text = "name \"Root\""
	mod := "Ctrl"
	if runtime.GOOS == "darwin" { // the menu shows the platform's modifier
		mod = "Cmd"
	}
	props.Type(text)
	for _, item := range []struct {
		label, shortcut string
	}{{"Cut", mod + "+X"}, {"Copy", mod + "+C"}, {"Paste", mod + "+V"}, {"Select All", mod + "+A"}} {
		props.RightClickAt(12, 12)
		node := app.Find(qa.Text(item.label).In(qa.ID("props"))).Node()
		if node.Value != item.shortcut {
			t.Errorf("%s shortcut %q, want %q", item.label, node.Value, item.shortcut)
		}
	}
	props.RightClickAt(12, 12)
	app.Find(qa.Text("Select All").In(qa.ID("props"))).Click()
	props.RightClickAt(12, 12)
	app.Find(qa.Text("Copy").In(qa.ID("props"))).Click()
	props.Type("x")
	app.SetClipboard(qa.Clipboard{Text: text})
	props.RightClickAt(12, 12)
	app.Find(qa.Text("Paste").In(qa.ID("props"))).Click()
	if got := props.Node().Value; !strings.Contains(got, text) {
		t.Fatalf("paste: %q does not contain %q", got, text)
	}
	props.RightClickAt(12, 12)
	app.Find(qa.Text("Cut").In(qa.ID("props"))).Click()
}
