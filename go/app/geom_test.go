//go:build darwin || linux || windows

package app

import (
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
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
