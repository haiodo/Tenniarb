package scene

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/haiodo/gowt/gfx"
)

func TestResizePreviewReflowsWithoutChangingTree(t *testing.T) {
	root := t.TempDir()
	const text = "element E { item Row { auto-layout row; item A { width 40; height 30; min-width 30 }; item B { width 20; height 30 } } }\n"
	if err := os.WriteFile(filepath.Join(root, "e.tenn"), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	tree, err := Load(root, "e.tenn")
	if err != nil {
		t.Fatal(err)
	}
	el := tree.File("e.tenn").Elems[0]
	a := el.Content[0].Content[0]
	build := func(preview *ResizePreview) *Screen {
		t.Helper()
		var screen *Screen
		gfx.NewScene().Update(func(tx *gfx.Tx) {
			screen, err = tree.BuildElement(tx, nil, el, Options{ResizePreview: preview})
		})
		if err != nil {
			t.Fatal(err)
		}
		return screen
	}
	before := build(nil).Placed().Kids[0].Kids
	width := 100.0
	preview := build(&ResizePreview{Node: a, Width: &width}).Placed().Kids[0].Kids
	minimum := 10.0
	clamped := build(&ResizePreview{Node: a, Width: &minimum}).Placed().Kids[0].Kids
	after := build(nil).Placed().Kids[0].Kids
	if preview[0].W != 100 || preview[1].X <= before[1].X || clamped[0].W != 30 || after[0].W != before[0].W || after[1].X != before[1].X {
		t.Fatalf("before=%v,%v preview=%v,%v after=%v,%v", before[0].W, before[1].X, preview[0].W, preview[1].X, after[0].W, after[1].X)
	}
}

// MoveItem is the drag preview: the box moves to the new place and the links attached to it are drawn
// again, so the line follows the box before the model is written.
func TestMoveItemFollowsLinks(t *testing.T) {
	root := t.TempDir()
	text := `element "E" {
  item A { pos 0 0; size 40 }
  item B { pos 200 0; size 40 }
  link A B { display arrow }
}
`
	if err := os.WriteFile(filepath.Join(root, "e.tenn"), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	tree, err := Load(root, "e.tenn")
	if err != nil {
		t.Fatal(err)
	}
	var sc *Screen
	gs := gfx.NewScene()
	gs.Update(func(tx *gfx.Tx) {
		sc, err = tree.Build(tx, nil, "E", Options{Measurer: gfx.DefaultMeasurer})
	})
	if err != nil || sc == nil {
		t.Fatalf("build: %v", err)
	}
	gs.Commit()
	var a, link *RNode
	var walk func(rn *RNode)
	walk = func(rn *RNode) {
		switch rn.Kind {
		case RItem:
			if rn.Name == "A" {
				a = rn
			}
		case RLink:
			link = rn
		}
		for _, k := range rn.Kids {
			walk(k)
		}
	}
	walk(sc.tree)
	if a == nil || link == nil {
		t.Fatal("no item A or no link")
	}
	var pl *Placed
	var find func(p *Placed)
	find = func(p *Placed) {
		if p.r == a {
			pl = p
		}
		for _, k := range p.Kids {
			find(k)
		}
	}
	find(sc.Placed())
	if pl == nil {
		t.Fatal("item A is not placed")
	}
	linkNode := sc.gfx[link]
	if linkNode == nil || linkNode.Picture() == nil {
		t.Fatal("the link is not drawn")
	}
	before := linkNode.Picture().Bounds
	gs.Update(func(tx *gfx.Tx) { sc.MoveItem(tx, pl, 0, 120) })
	gs.Commit()
	if tr := pl.Gfx.Transform(); tr[4] != 0 || tr[5] != 120 {
		t.Errorf("item A at %v,%v, want 0,120", tr[4], tr[5])
	}
	after := linkNode.Picture().Bounds
	if after == before {
		t.Fatalf("the link still starts where it did: %v", after)
	}
	if after.Min.Y < before.Min.Y {
		t.Errorf("the link went up to %v from %v, the box moved down", after.Min.Y, before.Min.Y)
	}
}

// An item of a flow is placed by its parent: moving it needs the layout again, so MoveItem refuses.
func TestMoveItemRefusesFlowItems(t *testing.T) {
	root := t.TempDir()
	text := `element "E" {
  item Row { auto-layout column; item A { size 10 } }
}
`
	if err := os.WriteFile(filepath.Join(root, "e.tenn"), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	tree, err := Load(root, "e.tenn")
	if err != nil {
		t.Fatal(err)
	}
	var sc *Screen
	gs := gfx.NewScene()
	gs.Update(func(tx *gfx.Tx) {
		sc, err = tree.Build(tx, nil, "E", Options{Measurer: gfx.DefaultMeasurer})
	})
	if err != nil || sc == nil {
		t.Fatalf("build: %v", err)
	}
	var pl *Placed
	var find func(p *Placed)
	find = func(p *Placed) {
		if p.Src != nil && p.Src.Name == "A" {
			pl = p
		}
		for _, k := range p.Kids {
			find(k)
		}
	}
	find(sc.Placed())
	if pl == nil {
		t.Fatal("no item A")
	}
	ok := false
	gs.Update(func(tx *gfx.Tx) { ok = sc.MoveItem(tx, pl, 50, 50) })
	if ok {
		t.Error("MoveItem moved an item of a flow")
	}
}

// moveTree is the screen of an item under an item with an origin of its own, with its boxes by name.
func moveTree(t *testing.T) (*gfx.Scene, *Screen, map[string]*Placed) {
	t.Helper()
	text := `element "E" {
  item Frame { pos 30 40; size 300 200
    item Mid { pos 5 7; size 200 100
      item Leaf { pos 3 4; size 20 }
    }
  }
}
`
	root := t.TempDir()
	writeTestFile(t, root, "a.tenn", []byte(text))
	tree, err := Load(root, "a.tenn")
	if err != nil {
		t.Fatal(err)
	}
	gs := gfx.NewScene()
	var sc *Screen
	gs.Update(func(tx *gfx.Tx) {
		sc, err = tree.Build(tx, nil, "E", Options{Measurer: gfx.DefaultMeasurer})
	})
	if err != nil || sc == nil {
		t.Fatalf("build: %v", err)
	}
	gs.Commit()
	placed := map[string]*Placed{}
	var walk func(p *Placed)
	walk = func(p *Placed) {
		if p.Src != nil {
			placed[p.Src.Name] = p
		}
		for _, k := range p.Kids {
			walk(k)
		}
	}
	walk(sc.Placed())
	return gs, sc, placed
}

// MoveItem takes the coordinates of the root: an item under a parent with an origin of its own lands
// under the pointer, and its drawn box moves on top of the place it has in that parent.
func TestMoveItemKeepsTheItemUnderThePointer(t *testing.T) {
	gs, sc, placed := moveTree(t)
	pl := placed["Mid"]
	if pl == nil {
		t.Fatal("no item Mid")
	}
	x, y := pl.X, pl.Y
	t0 := pl.Gfx.Transform()
	if t0[4] == x && t0[5] == y {
		t.Fatalf("item Mid sits at the origin of its parent: %v at %v,%v", t0[4:6], x, y)
	}
	gs.Update(func(tx *gfx.Tx) {
		if !sc.MoveItem(tx, pl, pl.X+20, pl.Y+10) {
			t.Error("MoveItem refused an item of an absolute parent")
		}
	})
	gs.Commit()
	if pl.X != x+20 || pl.Y != y+10 {
		t.Errorf("item Mid at %v,%v, want %v,%v", pl.X, pl.Y, x+20, y+10)
	}
	if tr := pl.Gfx.Transform(); tr[4] != t0[4]+20 || tr[5] != t0[5]+10 {
		t.Errorf("item Mid drawn at %v,%v, want %v,%v", tr[4], tr[5], t0[4]+20, t0[5]+10)
	}
}

// The boxes under the moved item are in the coordinates of the root too: the frame of a selected
// descendant follows the ancestor it sits in, while the drawn nodes move with it already.
func TestMoveItemMovesTheBoxesUnderIt(t *testing.T) {
	gs, sc, placed := moveTree(t)
	mid, leaf := placed["Mid"], placed["Leaf"]
	if mid == nil || leaf == nil {
		t.Fatalf("no items Mid and Leaf: %v", placed)
	}
	x, y := leaf.X, leaf.Y
	t0 := leaf.Gfx.Transform()
	gs.Update(func(tx *gfx.Tx) { sc.MoveItem(tx, mid, mid.X+20, mid.Y+10) })
	gs.Commit()
	if leaf.X != x+20 || leaf.Y != y+10 {
		t.Errorf("item Leaf at %v,%v, want %v,%v", leaf.X, leaf.Y, x+20, y+10)
	}
	if tr := leaf.Gfx.Transform(); tr != t0 {
		t.Errorf("item Leaf drawn at %v, want %v: it follows the parent", tr, t0)
	}
}
