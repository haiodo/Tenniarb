//go:build darwin || linux || windows

package app

import (
	"path/filepath"
	"slices"
	"testing"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/scene"
)

const classicItemsDoc = `element "Old" {
    item A { pos 0 0; width 80; height 40; title "A" }
    item B { pos 200 0; width 80; height 40; title "B" }
    link A B
}
`

// classicItemsView shows the element Old of classicItemsDoc the way the canvas does, without a window.
func classicItemsView(t *testing.T) *Viewer {
	t.Helper()
	v := newDoc(t, &Shell{}, filepath.Join(t.TempDir(), "m.tenn"), classicItemsDoc)
	el := Resolve(&v.session.Root().Element, []string{"Old"})
	if el == nil {
		t.Fatal("no element Old")
	}
	v.state.Current = el
	v.sv = viewOf(t, v.stree, v.elementNode(el))
	v.sv.classic = !v.isScene(el)
	if !v.sv.classic {
		t.Fatal("the fixture is not a classic diagram")
	}
	return v
}

// The Items pane of a classic diagram reads the nodes of the tree, in file order; every row names the
// item of the model that its node writes, so the canvas and the commands keep their item.
func TestClassicItemRowsComeFromTheTree(t *testing.T) {
	v := classicItemsView(t)
	rows := v.itemRows()
	var got []string
	for _, r := range rows {
		got = append(got, r.Label)
	}
	if want := []string{"A", "B", "A -> B"}; !slices.Equal(got, want) {
		t.Fatalf("rows %q, want %q", got, want)
	}
	el := v.state.Current
	if len(rows) != 3 || rows[0].Item != el.Items[0] || rows[1].Item != el.Items[1] || rows[2].Item != el.Items[2] {
		t.Fatalf("rows %+v do not carry the items of the element", rows)
	}
	if !rows[2].Item.IsLink() || rows[2].Item.Source.Name != "A" || rows[2].Item.Target.Name != "B" {
		t.Errorf("the link row carries %+v", rows[2].Item)
	}
	for _, r := range rows {
		n := NodeAt(v.sv.node, r.Path)
		if r.Path == "" || n == nil || r.Item == nil {
			t.Errorf("row %q names node %v and item %v", r.Path, n, r.Item)
		}
	}
	if n := NodeAt(v.sv.node, rows[2].Path); n == nil || n.Kind != scene.KLink {
		t.Errorf("the link row names %v", n)
	}
}

// The Items pane of a scene reads the same nodes it did: no row carries a classic item.
func TestSceneItemRowsKeepTheirNodes(t *testing.T) {
	tree := loadText(t, t.TempDir(), screensText)
	root := tree.File("a.tenn")
	v := &Viewer{docCore: &docCore{}, sv: viewOf(t, tree, root)}
	rows := v.itemRows()
	if got, want := labels(rows), labels(SceneRows(root, "")); !slices.Equal(got, want) {
		t.Fatalf("rows %q, want %q", got, want)
	}
	for _, r := range rows {
		if r.Item != nil {
			t.Errorf("row %q carries item %+v", r.Path, r.Item)
		}
	}
}

// A click on a row of a classic diagram selects the item in the session and the node it is written as,
// so one row drives both layers.
func TestClassicRowSelectsItsItemAndNode(t *testing.T) {
	v := classicItemsView(t)
	rows := v.itemRows()
	v.selectItemRow(&rows[1])
	if sel := v.session.Selection(); len(sel) != 1 || sel[0] != rows[1].Item {
		t.Fatalf("the session selects %v, want item %+v", sel, rows[1].Item)
	}
	if want := []string{rows[1].Path}; !slices.Equal(v.selNodes, want) {
		t.Fatalf("the node selection %q, want %q", v.selNodes, want)
	}
	v.selectItemRow(&rows[2])
	if sel := v.session.Selection(); len(sel) != 1 || sel[0] != rows[2].Item || !sel[0].IsLink() {
		t.Fatalf("the link row selects %v", sel)
	}
	if want := []string{rows[2].Path}; !slices.Equal(v.selNodes, want) {
		t.Fatalf("the link row selects nodes %q, want %q", v.selNodes, want)
	}
}

// A row of a classic diagram dropped before another is written before it, as one undo step: a classic
// document keeps the text of the edit, so the undo brings the whole text back.
func TestClassicRowDropReordersItems(t *testing.T) {
	v := classicItemsView(t)
	before := v.text
	a, b := NodeAt(v.sv.node, "A"), NodeAt(v.sv.node, "B")
	if a == nil || b == nil {
		t.Fatal("the fixture lost an item")
	}
	if !v.moveSceneRow(b, a, editor.DropBefore) {
		t.Fatal("the drop wrote nothing")
	}
	if v.text == before {
		t.Fatal("the drop left the text as it was")
	}
	if first := v.state.Current.Items[0]; first.Name != "B" {
		t.Fatalf("the model keeps the item %q first", first.Name)
	}
	kids := editor.SceneKids(v.elementNode(v.state.Current))
	if len(kids) != 3 || kids[0].Name != "B" || kids[1].Name != "A" {
		t.Fatalf("the text writes %v first", kids)
	}
	v.session.Undo()
	if v.text != before {
		t.Fatalf("undo:\n%s", v.text)
	}
	if first := v.state.Current.Items[0]; first.Name != "A" {
		t.Fatalf("the undo leaves the item %q first", first.Name)
	}
}
