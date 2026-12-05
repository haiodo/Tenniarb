//go:build darwin || linux || windows

package app

import (
	"testing"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

func TestClassicLinkSelectionFollowsDrawnPath(t *testing.T) {
	const text = "element D { item A { pos 0 0; width 80; height 40 }; item B { pos 300 0; width 80; height 40 }; link A B { pos 0 120; layout quad } }"
	v, _, el := classicView(t, text)
	var link *model.DiagramItem
	for _, it := range el.Items {
		if it.IsLink() {
			link = it
		}
	}
	path := v.classicLinkPath(link)
	if path == nil {
		t.Fatal("link has no drawn path")
	}
	pts := path.Pts
	if len(pts) != 3 {
		t.Fatalf("quad points: %v", pts)
	}
	p := pts[0].Mul(0.25).Add(pts[1].Mul(0.5)).Add(pts[2].Mul(0.25))
	p.X += v.sv.off.X
	p.Y += v.sv.off.Y
	at := v.smap.ToScene(p)
	if !v.session.MouseDown(editor.MouseEvent{P: at, Clicks: 1}) {
		t.Fatal("press on the curve grabbed nothing")
	}
	v.session.MouseUp(editor.MouseEvent{P: at})
	if sel := v.session.Selection(); len(sel) != 1 || sel[0] != link {
		t.Fatalf("selection: %v", sel)
	}
	pic := v.selectionPicture()
	if pic.Len() == 0 {
		t.Fatal("selected link has no overlay")
	}
	var iter gfx.Iter
	iter.Reset(pic)
	if !iter.Next() || iter.Op().Kind != gfx.OpStrokeShadow {
		t.Fatal("selected link has no stroked overlay")
	}
	hit, ok := iter.Op().Path.Nearest(p)
	if !ok || hit.Dist > 0.01 {
		t.Fatalf("overlay misses the drawn curve: %v", hit.Dist)
	}
	g := canvasGeom{v}
	a, _ := g.centre(link.Source)
	b, _ := g.centre(link.Target)
	at.X, at.Y = (a.X+b.X)/2, (a.Y+b.Y)/2
	v.session.MouseDown(editor.MouseEvent{P: at, Clicks: 1})
	v.session.MouseUp(editor.MouseEvent{P: at})
	if sel := v.session.Selection(); len(sel) != 0 {
		t.Fatalf("old straight line selected %v", sel)
	}
	old := path.Pts[0]
	pl := v.classicPlaced(link.Source)
	v.scene.Update(func(tx *gfx.Tx) {
		if !v.sv.screen.MoveItem(tx, pl, pl.X+20, pl.Y) {
			t.Error("could not move link endpoint")
		}
	})
	if next := v.classicLinkPath(link); next == nil || next.Pts[0] == old {
		t.Fatal("link path was not updated before scene commit")
	}
}

// A box of the canvas is the box of an item the element still holds: a deleted one answers none, so the
// session lets go of it. A deleted link that still answers a box stays in the selection, and the next
// press with the line modifier picks it up as the item under the pointer instead of drawing a line.
func TestDeletedItemHasNoBox(t *testing.T) {
	const text = "element \"D\" {\n  item A { pos 0 0 }\n  item B { pos 200 0 }\n  link \"A\" \"B\" { display arrow }\n}\n"
	v, _, el := classicView(t, text)
	var link *model.DiagramItem
	for _, it := range el.Items {
		if it.Kind == model.ItemKindLink {
			link = it
		}
	}
	if link == nil {
		t.Fatal("the fixture has no link")
	}
	if _, ok := v.session.Geometry().Box(link); !ok {
		t.Fatal("the link drawn between A and B has no box")
	}
	v.session.Select([]*model.DiagramItem{link})
	v.session.DeleteSelection()
	if _, ok := v.session.Geometry().Box(link); ok {
		t.Error("a deleted link still answers a box")
	}
	if sel := v.session.Selection(); len(sel) != 0 {
		t.Errorf("the selection kept %d deleted items", len(sel))
	}
}

// TestReorderStartOfFlowKids: a press on a kid of a row or a column starts a reorder among its
// siblings; a free item, the kid of the element and a kid without siblings pan as before.
func TestReorderStartOfFlowKids(t *testing.T) {
	const text = "element \"E\" {\n  item Row { auto-layout row\n    item A { width 40; height 20 }\n    item B { width 40; height 20 }\n" +
		"    item C { width 40; height 20 }\n  }\n  item Col { auto-layout column\n    item X { width 20; height 10 }\n    item Y { width 20; height 10 }\n  }\n" +
		"  item Free { pos 0 200; width 30; height 30 }\n  item Lone { auto-layout column; item Only { width 10; height 10 } }\n}\n"
	v, sv, _ := classicView(t, text)
	pl := func(path string) *scene.Placed { return sv.byNode[NodeAt(sv.node, path)] }
	a, c := pl("Row.A"), pl("Row.C")
	if a == nil || c == nil {
		t.Fatalf("the row has no kids of its own: %v", sv.byNode)
	}
	row := sv.reorderStart(pl("Row.B"))
	if row == nil {
		t.Fatal("no reorder on a kid of a row")
	}
	if row.parent != pl("Row") || row.vert {
		t.Errorf("reorder in %v (vertical %v), want the row laid out across", row.parent, row.vert)
	}
	if len(row.sibs) != 2 || row.sibs[0] != a || row.sibs[1] != c {
		t.Errorf("siblings %v, want the two other kids of the row", row.sibs)
	}
	if got := reorderIndex(row.sibs, gfx.Point{X: a.X - 1}, false); got != 0 {
		t.Errorf("left of the first kid: index %d, want 0", got)
	}
	if got := reorderIndex(row.sibs, gfx.Point{X: a.X + a.W/2 + 1}, false); got != 1 {
		t.Errorf("past the middle of the first kid: index %d, want 1", got)
	}
	if got := reorderIndex(row.sibs, gfx.Point{X: c.X + c.W + 1}, false); got != 2 {
		t.Errorf("past the last kid: index %d, want 2", got)
	}
	col := sv.reorderStart(pl("Col.Y"))
	if col == nil || !col.vert {
		t.Fatalf("reorder in a column: %v", col)
	}
	x := pl("Col.X")
	if got := reorderIndex(col.sibs, gfx.Point{Y: x.Y + x.H/2 + 1}, true); got != 1 {
		t.Errorf("past the middle of the first kid of a column: index %d, want 1", got)
	}
	// the line of the drag lands where the kid would go, across the flow and as long as the parent
	sv.reorder = row
	row.index, row.moved = 1, true
	line, ok := sv.reorderLine()
	rowBox := pl("Row")
	if !ok || line[0].X != c.X+sv.off.X || line[0].Y != rowBox.Y+sv.off.Y || line[1].Y != rowBox.Y+rowBox.H+sv.off.Y {
		t.Errorf("the line of a row at 1 is %v, want a vertical one at %v over the row", line, c.X+sv.off.X)
	}
	sv.reorder = col
	col.index, col.moved = 1, true
	line, ok = sv.reorderLine()
	colBox := pl("Col")
	y := pl("Col.Y").Y
	if !ok || line[0].Y != y+sv.off.Y || line[0].X != colBox.X+sv.off.X || line[1].X != colBox.X+colBox.W+sv.off.X {
		t.Errorf("the line of a column at 1 is %v, want a horizontal one at %v over the column", line, y+sv.off.Y)
	}
	// a sibling with no box, as a link is, keeps the place of the one before it
	withLink := []*scene.Placed{{X: 0, W: 40, H: 20}, nil, {X: 100, W: 40, H: 20}}
	if got := reorderIndex(withLink, gfx.Point{X: 60}, false); got != 1 {
		t.Errorf("a sibling with no box: index %d, want 1", got)
	}
	for _, path := range []string{"Row", "Free", "Lone.Only"} {
		if r := sv.reorderStart(pl(path)); r != nil {
			t.Errorf("%s starts a reorder: %v", path, r)
		}
	}
	if sv.reorderStart(nil) != nil {
		t.Error("a press on nothing starts a reorder")
	}
	_ = v
}

// A press reorders a flow kid only when it is already selected: a press on a kid of the selected
// container moves the container, and with nothing selected the press selects the kid and pans.
func TestScenePressReorderNeedsSelection(t *testing.T) {
	const text = "element \"E\" {\n  item Row { auto-layout row\n    item A { width 40; height 20 }\n    item B { width 40; height 20 }\n" +
		"    item C { width 40; height 20 }\n  }\n}\n"
	v, sv, _ := classicView(t, text)
	pl := func(path string) *scene.Placed { return sv.byNode[NodeAt(sv.node, path)] }
	b := pl("Row.B")
	if b == nil {
		t.Fatal("the row has no B")
	}
	at := gfx.Point{X: b.X + b.W/2, Y: b.Y + b.H/2}
	cases := []struct {
		name    string
		sel     []string
		hit     *scene.Placed
		move    *scene.Placed
		reorder bool
	}{
		{"selected kid reorders", []string{"Row.B"}, b, nil, true},
		{"selected container moves", []string{"Row"}, pl("Row"), pl("Row"), false},
		{"nothing selected selects the kid", nil, b, nil, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			v.selectScene(c.sel)
			hit, move, reorder := v.scenePressPlan(at, g.Mods{}, 1)
			if hit != c.hit || move != c.move || (reorder != nil) != c.reorder {
				t.Fatalf("hit %v, move %v, reorder %v; want hit %v, move %v, reorder %v", hit, move, reorder, c.hit, c.move, c.reorder)
			}
		})
	}
}
