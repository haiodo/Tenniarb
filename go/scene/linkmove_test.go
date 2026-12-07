package scene

import (
	"testing"

	"github.com/haiodo/gowt/gfx"
)

// buildLinkScreen is buildScreen with the scene the screen was drawn into, for a preview update.
func buildLinkScreen(t *testing.T, src string) (*Screen, *gfx.Scene) {
	t.Helper()
	root := t.TempDir()
	writeTestFile(t, root, "a.tenn", []byte(src))
	tree, err := Load(root, "a.tenn")
	if err != nil {
		t.Fatal(err)
	}
	gs := gfx.NewScene()
	var sc *Screen
	gs.Update(func(tx *gfx.Tx) {
		sc, err = tree.Build(tx, nil, "E", Options{Measurer: gfx.DefaultMeasurer})
	})
	if err != nil {
		t.Fatal(err)
	}
	gs.Commit()
	return sc, gs
}

// linkNode is the command node of the only link of sc.
func linkNode(t *testing.T, sc *Screen) *Node {
	t.Helper()
	for rn := range sc.gfx {
		if rn.Kind == RLink && rn.Src != nil {
			return rn.Src
		}
	}
	t.Fatal("the screen draws no link")
	return nil
}

func samePoints(a, b []gfx.Point) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// MoveLink shifts the control point of a link with pos and draws it again; a zero shift draws from the
// stored pos. The model and the pos prop are not touched.
func TestMoveLinkShiftsControlPoint(t *testing.T) {
	sc, gs := buildLinkScreen(t, `element "E" {
  item A { pos 0 0; size 40 }
  item B { pos 200 0; size 40 }
  link A B { pos 0 120; layout quad }
}
`)
	ln := linkNode(t, sc)
	before := sc.LinkPath(ln).Pts
	if len(before) != 3 {
		t.Fatalf("quad path has %d points, want 3", len(before))
	}
	rn, _ := sc.linkRNode(ln)
	pr := rn.prop("pos")
	px, _ := pr.num(0)
	py, _ := pr.num(1)
	var ok bool
	gs.Update(func(tx *gfx.Tx) { ok = sc.MoveLink(tx, ln, 20, -30) })
	gs.Commit()
	if !ok {
		t.Fatal("MoveLink refused a link with a pos")
	}
	after := sc.LinkPath(ln).Pts
	if after[1].X != before[1].X+20 || after[1].Y != before[1].Y-30 {
		t.Errorf("control point %v, want %v", after[1], gfx.Point{X: before[1].X + 20, Y: before[1].Y - 30})
	}
	if x, _ := pr.num(0); x != px {
		t.Errorf("MoveLink wrote pos x %v, want %v", x, px)
	}
	if y, _ := pr.num(1); y != py {
		t.Errorf("MoveLink wrote pos y %v, want %v", y, py)
	}
	gs.Update(func(tx *gfx.Tx) { ok = sc.MoveLink(tx, ln, -20, 30) })
	gs.Commit()
	if shift := sc.LinkPath(ln).Pts[1]; !ok || shift.X != before[1].X-20 || shift.Y != before[1].Y+30 {
		t.Errorf("the other shift drew %v, want %v", shift, gfx.Point{X: before[1].X - 20, Y: before[1].Y + 30})
	}
	gs.Update(func(tx *gfx.Tx) { ok = sc.MoveLink(tx, ln, 0, 0) })
	gs.Commit()
	if !ok || !samePoints(sc.LinkPath(ln).Pts, before) {
		t.Errorf("the zero shift did not draw the stored pos again: %v, want %v", sc.LinkPath(ln).Pts, before)
	}
}

// A straight link has no pos yet: the preview draws the control point the drop writes, from the middle
// of the ends.
func TestMoveLinkPreviewsNewControlPoint(t *testing.T) {
	sc, gs := buildLinkScreen(t, `element "E" {
  item A { pos 0 0; size 40 }
  item B { pos 200 0; size 40 }
  link A B { display arrow }
}
`)
	ln := linkNode(t, sc)
	before := sc.LinkPath(ln).Pts
	if len(before) != 2 {
		t.Fatalf("straight path has %d points, want 2", len(before))
	}
	gs.Update(func(tx *gfx.Tx) { sc.MoveLink(tx, ln, 15, 25) })
	gs.Commit()
	after := sc.LinkPath(ln).Pts
	if len(after) != 3 {
		t.Fatalf("preview path has %d points, want 3", len(after))
	}
	mid := gfx.Point{X: (before[0].X + before[1].X) / 2, Y: (before[0].Y + before[1].Y) / 2}
	if after[1].X != mid.X+15 || after[1].Y != mid.Y+25 {
		t.Errorf("control point %v, want %v", after[1], gfx.Point{X: mid.X + 15, Y: mid.Y + 25})
	}
}

// An elbow draws no control point of its own: MoveLink refuses it and the path stays.
func TestMoveLinkRefusesElbow(t *testing.T) {
	sc, gs := buildLinkScreen(t, `element "E" {
  item A { pos 0 0; size 40 }
  item B { pos 200 0; size 40 }
  link A B { route elbow }
}
`)
	ln := linkNode(t, sc)
	before := sc.LinkPath(ln).Pts
	var ok bool
	gs.Update(func(tx *gfx.Tx) { ok = sc.MoveLink(tx, ln, 20, -30) })
	gs.Commit()
	if ok {
		t.Error("MoveLink moved an elbow")
	}
	if !samePoints(sc.LinkPath(ln).Pts, before) {
		t.Errorf("the elbow path changed: %v, want %v", sc.LinkPath(ln).Pts, before)
	}
}
