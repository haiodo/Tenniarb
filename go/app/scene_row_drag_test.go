//go:build darwin || linux || windows

package app

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

const rowDragDoc = "item Page {\n  auto-layout abs\n  item Row {\n    auto-layout row\n    width 200; height 40\n" +
	"    item A { width 20; height 20 }\n    item B { width 20; height 20 }\n  }\n" +
	"  item Box { pos 0 100; width 50; height 50 }\n}\n"

func rowDragView(t *testing.T) *Viewer {
	t.Helper()
	return newDoc(t, &Shell{}, filepath.Join(t.TempDir(), "a.tenn"), rowDragDoc)
}

func rowDragNode(t *testing.T, v *Viewer, path string) *scene.Node {
	t.Helper()
	n := NodeAt(v.file(), path)
	if n == nil {
		t.Fatalf("no node %q", path)
	}
	return n
}

// A scene row dropped before another row is written before it, as one undo step.
func TestSceneRowDropBefore(t *testing.T) {
	v := rowDragView(t)
	a, b := rowDragNode(t, v, "Page.Row.A"), rowDragNode(t, v, "Page.Row.B")
	if !v.moveSceneRow(b, a, editor.DropBefore) {
		t.Fatal("the drop wrote nothing")
	}
	want := "    item B { width 20; height 20 }\n    item A { width 20; height 20 }\n  }"
	if !strings.Contains(v.text, want) {
		t.Fatalf("the row did not take the new order:\n%s", v.text)
	}
	v.session.Undo()
	if v.text != rowDragDoc {
		t.Fatalf("undo:\n%s", v.text)
	}
}

// A scene row dropped onto another row becomes its last kid, and a flow parent drops the pos.
func TestSceneRowDropInto(t *testing.T) {
	v := rowDragView(t)
	box, row := rowDragNode(t, v, "Page.Box"), rowDragNode(t, v, "Page.Row")
	if !v.moveSceneRow(box, row, editor.DropInto) {
		t.Fatal("the drop wrote nothing")
	}
	want := "    item B { width 20; height 20 }\n    item Box { width 50; height 50 }\n  }"
	if !strings.Contains(v.text, want) || strings.Contains(v.text, "pos 0 100") {
		t.Fatalf("the box did not become the last kid of the row:\n%s", v.text)
	}
}

// A row dropped onto itself changes nothing.
func TestSceneRowDropOntoItself(t *testing.T) {
	v := rowDragView(t)
	a := rowDragNode(t, v, "Page.Row.A")
	if v.moveSceneRow(a, a, editor.DropInto) {
		t.Fatal("a drop onto itself was accepted")
	}
	if v.text != rowDragDoc {
		t.Fatalf("a drop onto itself changed the text:\n%s", v.text)
	}
}

// A node of another file is not reordered by a row drop.
func TestSceneRowDropOtherFile(t *testing.T) {
	dir := t.TempDir()
	lib := "item Parts {\n  auto-layout row\n  item A { width 20 }\n  item B { width 20 }\n}\n"
	if err := os.WriteFile(filepath.Join(dir, "kit.lib.tenn"), []byte(lib), 0o644); err != nil {
		t.Fatal(err)
	}
	main := "element \"kit\" --from-file \"kit.lib.tenn\"\nelement \"S\" { item Z { pos 0 0 } }\n"
	v := newDoc(t, &Shell{}, filepath.Join(dir, "main.tenn"), main)
	root := v.elementNode(v.session.Root().Elements[0])
	a, b := NodeAt(root, "Parts.A"), NodeAt(root, "Parts.B")
	if a == nil || b == nil || v.ownFileOf(a) != "kit.lib.tenn" {
		t.Fatalf("nodes %v %v in %q", a, b, v.ownFileOf(a))
	}
	if v.moveSceneRow(a, b, editor.DropAfter) {
		t.Fatal("a node of another file was reordered")
	}
	if v.libText("kit.lib.tenn") != lib || v.text != main {
		t.Fatalf("a refused drop changed the text:\nlib %q\ndoc %q", v.libText("kit.lib.tenn"), v.text)
	}
}

// The placeholder for an outline drop sits under the parent row, and the same place the drop writes.
func TestOutlineRowPlace(t *testing.T) {
	m := model.ReadTenn("element \"A\" {\n element \"A1\" {}\n element \"A2\" {}\n}\nelement \"B\" {}\nelement \"C\" {}\n")
	root := &m.Element
	a, b, c := m.Elements[0], m.Elements[1], m.Elements[2]
	a1 := a.Elements[0]
	cases := []struct {
		name            string
		dragged, target *model.Element
		zone            editor.DropZone
		parent, row     *model.Element
		index, at       int
		ok              bool
	}{
		{"into", c, b, editor.DropInto, b, b, 0, 0, true},
		{"before", c, a, editor.DropBefore, root, root, 0, 0, true},
		{"after", c, a, editor.DropAfter, root, root, 1, 1, true},
		{"nested after", c, a1, editor.DropAfter, a, a, 1, 1, true},
		{"root row", c, root, editor.DropBefore, root, root, 3, 3, true},
		{"empty space", a1, nil, editor.DropInto, root, root, 3, 3, true},
		{"onto itself", b, b, editor.DropInto, nil, nil, 0, 0, false},
		{"before the next", a, b, editor.DropBefore, nil, nil, 0, 0, false},
		{"after the previous", b, a, editor.DropAfter, nil, nil, 0, 0, false},
	}
	for _, c := range cases {
		parent, index, row, at, ok := outlineRowPlace(root, c.dragged, c.target, c.zone)
		if ok != c.ok || parent != c.parent || index != c.index || row != c.row || at != c.at {
			t.Errorf("%s: got parent %v index %d row %v at %d ok %v, want parent %v index %d row %v at %d ok %v",
				c.name, parent, index, row, at, ok, c.parent, c.index, c.row, c.at, c.ok)
		}
	}
}

// The placeholder for a scene drop is a row index among the full rows, while the drop index leaves
// the dragged node out; a drop into a row is its last row.
func TestSceneRowPlace(t *testing.T) {
	const text = "item P {\n  item A { width 10\n    item AA { width 5 }\n  }\n  item B { width 10 }\n  item C { width 10 }\n" +
		"  item R {\n    auto-layout row\n    item X { width 5 }\n    item Y { width 5 }\n    item Z { width 5 }\n  }\n}\n"
	tree, err := scene.LoadSource(t.TempDir(), "a.tenn", text)
	if err != nil {
		t.Fatal(err)
	}
	file := tree.File("a.tenn")
	p := NodeAt(file, "P")
	a, b, c := NodeAt(file, "P.A"), NodeAt(file, "P.B"), NodeAt(file, "P.C")
	aa := NodeAt(file, "P.A.AA")
	r, x := NodeAt(file, "P.R"), NodeAt(file, "P.R.X")
	if p == nil || a == nil || aa == nil || b == nil || c == nil || r == nil || x == nil {
		t.Fatal("the fixture lost a node")
	}
	cases := []struct {
		name            string
		dragged, target *scene.Node
		zone            editor.DropZone
		parent, row     *scene.Node
		index, at       int
		ok              bool
	}{
		{"into", c, b, editor.DropInto, b, b, 0, 0, true},
		{"before", c, a, editor.DropBefore, p, nil, 0, 0, true},
		{"after", c, a, editor.DropAfter, p, nil, 1, 1, true},
		{"nested after", c, x, editor.DropAfter, r, r, 1, 1, true},
		{"into own parent", c, p, editor.DropInto, p, nil, 3, 4, true},
		{"before another", a, c, editor.DropBefore, p, nil, 1, 2, true},
		{"empty space", a, nil, editor.DropInto, nil, nil, 0, 0, false},
		{"onto itself", b, b, editor.DropInto, nil, nil, 0, 0, false},
		{"before the next", a, b, editor.DropBefore, nil, nil, 0, 0, false},
		{"after the previous", b, a, editor.DropAfter, nil, nil, 0, 0, false},
		{"into own last", r, p, editor.DropInto, nil, nil, 0, 0, false},
		{"into its own kid", a, aa, editor.DropInto, nil, nil, 0, 0, false},
	}
	for _, c := range cases {
		parent, index, row, at, ok := sceneRowPlace(c.dragged, c.target, c.zone, p)
		if ok != c.ok || parent != c.parent || index != c.index || row != c.row || at != c.at {
			t.Errorf("%s: got parent %v index %d row %v at %d ok %v, want parent %v index %d row %v at %d ok %v",
				c.name, parent, index, row, at, ok, c.parent, c.index, c.row, c.at, c.ok)
		}
	}
}
