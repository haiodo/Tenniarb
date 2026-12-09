//go:build darwin || linux || windows

package app

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/scene"
)

// importC4 writes a document that mounts a copy of libraries/c4.tenn (a library has to be inside the
// workspace root, as the app insists), and opens it.
func importC4(t *testing.T) *Viewer {
	t.Helper()
	root, err := filepath.Abs("../..")
	if err != nil {
		t.Fatal(err)
	}
	src, err := os.ReadFile(filepath.Join(root, "libraries", "c4.tenn"))
	if err != nil {
		t.Skip("libraries/c4.tenn is not here")
	}
	dir := t.TempDir()
	libDir := filepath.Join(dir, "lib")
	if err := os.MkdirAll(libDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(libDir, "c4.tenn"), src, 0o644); err != nil {
		t.Fatal(err)
	}
	text := "element \"c4\" --from-file \"lib/c4.tenn\"\n" +
		"element \"Screen\" {\n    item Frame { pos 40 30; width 300; height 200 }\n}\n"
	path := filepath.Join(dir, "browser.tenn")
	v := newDoc(t, &Shell{dir: dir}, path, text)
	if v.stree == nil {
		t.Fatal("the document has no scene tree")
	}
	e := v.state.Current
	v.session.SetElement(e)
	sv := newSceneView(e, v.elementNode(e))
	v.scene = gfx.NewScene()
	if err := v.buildSceneView(sv); err != nil {
		t.Fatal(err)
	}
	v.sv = sv
	// A mounted library is not a canvas of its own: the document's own element is.
	for _, e := range v.state.Doc.Model.Elements {
		if e.Name != "Screen" {
			continue
		}
		v.session.SetElement(e)
		sv := newSceneView(e, v.elementNode(e))
		v.scene = gfx.NewScene()
		if err := v.buildSceneView(sv); err != nil {
			t.Fatal(err)
		}
		v.sv = sv
	}
	return v
}

// The pane of the browser lists what the libraries offer when it is put in that mode, and a component
// dragged out of it writes its use where it lands.
func TestComponentBrowserRowsAndDrop(t *testing.T) {
	v := importC4(t)
	if len(v.libraries()) == 0 {
		f := v.file()
		if f == nil {
			t.Fatal("no file node")
		}
		for _, e := range f.Elems {
			t.Logf("element %q mount=%v", e.Name, e.Mount != nil)
		}
		t.Fatal("the library is not mounted")
	}
	v.setItemsMode(true)
	rows := v.itemRows()
	if len(rows) < 11 {
		t.Fatalf("%d component rows, want the eleven of libraries/c4.tenn", len(rows))
	}
	var person *ItemRow
	for i := range rows {
		if rows[i].Path == "c4.Person" {
			person = &rows[i]
		}
		if !rows[i].Component || rows[i].Kind != "component" {
			t.Errorf("row %q is %q, not a component", rows[i].Label, rows[i].Kind)
		}
	}
	if person == nil {
		t.Fatalf("no c4.Person among %v", rows)
	}

	// A drop carries the path of the row: the prefix is how the canvas tells it from a text drop.
	if !v.takeComponentDrop(componentDragPrefix+"c4.Person", 10, 10) {
		t.Fatal("the drop of a component was not taken")
	}
	text := v.fileText("browser.tenn")
	if !strings.Contains(text, "use c4.Person as Person") {
		t.Errorf("the use is not in the document:\n%s", text)
	}
	if !strings.Contains(text, "pos ") {
		t.Errorf("the dropped use has no position of the drop:\n%s", text)
	}
}

// A component dropped onto an item goes inside it, at the point of the drop in the item's coordinates.
func TestComponentDropLandsInsideItemUnderPointer(t *testing.T) {
	v := importC4(t)
	v.setItemsMode(true)
	v.sv.index(v.sv.placed) // what realizeScene does before the canvas can hit-test
	v.dropComponentAt("c4.Person", &gfx.Point{X: 60, Y: -10})

	text := v.fileText("browser.tenn")
	tree, err := scene.LoadSource(filepath.Dir(v.state.Doc.Path), "browser.tenn", text)
	if err != nil {
		t.Fatal(err)
	}
	use := NodeAt(screenOf(t, tree), "Frame.Person")
	if use == nil || use.Kind != scene.KUse {
		t.Fatalf("the use is not a child of the frame:\n%s", text)
	}
	pos := ownProp(use, "pos")
	if pos == nil || strings.Join(pos.Values(), " ") != "20 -20" {
		t.Fatalf("the use is not at the drop point in the frame: pos=%v\n%s", pos, text)
	}
}

// A drop outside every item keeps the element root and the free spot.
func TestComponentDropOutsideItemUsesFreeSpot(t *testing.T) {
	v := importC4(t)
	v.setItemsMode(true)
	v.sv.index(v.sv.placed)
	x, y := v.freeSpot()
	v.dropComponentAt("c4.Person", &gfx.Point{X: 600, Y: 300})

	text := v.fileText("browser.tenn")
	tree, err := scene.LoadSource(filepath.Dir(v.state.Doc.Path), "browser.tenn", text)
	if err != nil {
		t.Fatal(err)
	}
	screen := screenOf(t, tree)
	if use := NodeAt(screen, "Frame.Person"); use != nil {
		t.Fatalf("the use landed inside the frame:\n%s", text)
	}
	use := NodeAt(screen, "Person")
	if use == nil || use.Kind != scene.KUse {
		t.Fatalf("the use is not on the canvas:\n%s", text)
	}
	pos := ownProp(use, "pos")
	if pos == nil || strings.Join(pos.Values(), " ") != numText(x)+" "+numText(y) {
		t.Fatalf("the use is not at the free spot %v,%v: pos=%v\n%s", x, y, pos, text)
	}
}

// screenOf is the element Screen of a loaded browser test document.
func screenOf(t *testing.T, tree *scene.Tree) *scene.Node {
	t.Helper()
	f := tree.File("browser.tenn")
	if f == nil {
		t.Fatalf("no browser.tenn in %v", tree.Files())
	}
	for _, e := range f.Elems {
		if e.Name == "Screen" {
			return e
		}
	}
	t.Fatal("no element Screen")
	return nil
}

// A text drop that is not a component is left to the other handlers, and a component the library does not
// offer writes nothing.
func TestComponentDropIgnoresOtherText(t *testing.T) {
	v := importC4(t)
	v.setItemsMode(true)
	if v.takeComponentDrop("hello", 0, 0) {
		t.Error("a plain text drop was taken as a component")
	}
	before := v.fileText("browser.tenn")
	v.takeComponentDrop(componentDragPrefix+"c4.Nothing", 0, 0)
	if got := v.fileText("browser.tenn"); got != before {
		t.Errorf("a component the library does not offer was written:\n%s", got)
	}
}

// A text transfer cuts the drag text at the first NUL, so a prefix that carries one reaches the canvas
// empty and the drop is refused.
func TestComponentDragPrefixHasNoNul(t *testing.T) {
	if i := strings.IndexByte(componentDragPrefix, 0); i >= 0 {
		t.Errorf("the drag prefix has a NUL at byte %d: a text transfer cuts the text there", i)
	}
}

// The browser lists nothing when no library is mounted, and the pane says so instead of an empty list.
func TestComponentBrowserWithoutLibrary(t *testing.T) {
	dir := t.TempDir()
	v := newDoc(t, &Shell{dir: dir}, filepath.Join(dir, "plain.tenn"),
		"element \"E\" { item A { width 10; height 10 } }\n")
	v.setItemsMode(true)
	rows := v.itemRows()
	if len(rows) != 1 || rows[0].Kind != "hint" || rows[0].Component {
		t.Fatalf("the pane without a library: %v, want one hint row", rows)
	}
	if !strings.Contains(rows[0].Label, "Add Library") {
		t.Errorf("the hint says %q", rows[0].Label)
	}
}

// A document that reuses its own nodes offers them like a library's: the browser groups them by the branch
// they are defined in, names them by a path from the root, and a double click inserts one into another element.
func TestOwnComponentsOfTheDocument(t *testing.T) {
	dir := t.TempDir()
	v := newDoc(t, &Shell{dir: dir}, filepath.Join(dir, "own.tenn"),
		"element Kit {\n"+
			"    item Icons {\n"+
			"        item Plus { width 10; height 10 }\n"+
			"        item Minus { width 10; height 10 }\n"+
			"    }\n"+
			"    item Chrome {\n"+
			"        item Check { width 10; height 10 }\n"+
			"    }\n"+
			"}\n"+
			"element Screen {\n"+
			"    item Frame {\n"+
			"        use Kit.Icons.Plus as plus\n"+
			"        use Kit.Chrome.Check as check\n"+
			"    }\n"+
			"}\n")
	if v.stree == nil {
		t.Fatal("the document has no scene tree")
	}
	comps := v.components("", 100)
	if len(comps) != 2 {
		t.Fatalf("own components: %+v", comps)
	}
	if c := comps[0]; c.Path != "Kit.Icons.Plus" || c.Group != "Icons" || c.Name != "Plus" {
		t.Fatalf("own component: %+v", c)
	}
	if c := comps[1]; c.Path != "Kit.Chrome.Check" || c.Group != "Chrome" {
		t.Fatalf("own component: %+v", c)
	}

	for _, e := range v.state.Doc.Model.Elements {
		if e.Name != "Screen" {
			continue
		}
		v.session.SetElement(e)
		sv := newSceneView(e, v.elementNode(e))
		v.scene = gfx.NewScene()
		if err := v.buildSceneView(sv); err != nil {
			t.Fatal(err)
		}
		v.sv = sv
	}
	v.setItemsMode(true)
	rows := v.itemRows()
	if len(rows) != 4 || rows[0].Kind != "group" || rows[0].Label != "Icons" || rows[1].Path != "Kit.Icons.Plus" ||
		rows[2].Label != "Chrome" || rows[3].Path != "Kit.Chrome.Check" {
		t.Fatalf("rows: %+v", rows)
	}
	v.activateItemRow(rows[1], nil)
	text := v.fileText("own.tenn")
	if !strings.Contains(text, "use Kit.Icons.Plus as Plus") {
		t.Errorf("a double click did not insert the document's own component:\n%s", text)
	}
	if v.sceneErr != "" {
		t.Errorf("the inserted use does not resolve: %s", v.sceneErr)
	}
}

// A double click on a component row puts the component on the canvas, at the free spot the button picks.
func TestComponentRowActivateInserts(t *testing.T) {
	v := importC4(t)
	v.setItemsMode(true)
	if rows := v.itemRows(); len(rows) == 0 {
		t.Fatal("no component rows")
	}
	// activateItem reads the row from the node data, and the tree of the pane is what a click comes from:
	// the row itself is enough for the branch under test.
	v.activateItemRow(ItemRow{Label: "Person", Kind: "component", Path: "c4.Person", Component: true}, nil)
	if text := v.fileText("browser.tenn"); !strings.Contains(text, "use c4.Person as Person") {
		t.Errorf("a double click did not insert the component:\n%s", text)
	}
}
