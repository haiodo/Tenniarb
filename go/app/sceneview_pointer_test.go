//go:build darwin || linux || windows

package app

import (
	"strings"
	"testing"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/gfx"
)

func TestResizeSceneRectanglePreservesPropertiesAndUndo(t *testing.T) {
	const text = "element E { item Screen { width 400; height 300; auto-layout column; item Rectangle { absolute yes; pos 10 -20; width 40; color #d9e8ff } } }\n"
	v, sv, _ := classicView(t, text)
	pl := sv.byPath["Screen.Rectangle"]
	if pl == nil {
		t.Fatal("rectangle not found")
	}
	r := gfx.R(pl.X+sv.off.X, pl.Y+sv.off.Y, 80, 60)
	v.resizeSceneRectangle(pl, r, true, true)
	if !strings.Contains(v.text, "width 80") || !strings.Contains(v.text, "height 60") || !strings.Contains(v.text, "color #d9e8ff") {
		t.Fatalf("resize lost properties: %s", v.text)
	}
	v.session.Undo()
	if v.text != text {
		t.Fatalf("undo did not restore the source: %s", v.text)
	}
}

func TestResizeFlowPreservesUntouchedAxisAndPosition(t *testing.T) {
	const text = "element E { item Row { auto-layout row; item A { width 40; height ${60 * 2}; pos 7 9 }; item B { width 30 } } }\n"
	v, sv, _ := classicView(t, text)
	pl := sv.byPath["Row.A"]
	if pl == nil || pl.Free {
		t.Fatal("flow item not found")
	}
	r := gfx.R(pl.X+sv.off.X, pl.Y+sv.off.Y, 80, pl.H)
	v.resizeSceneRectangle(pl, r, true, false)
	if !strings.Contains(v.text, "width 80") || !strings.Contains(v.text, "height ${60 * 2}") || !strings.Contains(v.text, "pos 7 9") || strings.Contains(v.text, "absolute yes") {
		t.Fatalf("resize changed another property: %s", v.text)
	}
	v.session.Undo()
	if v.text != text {
		t.Fatalf("undo did not restore the source: %s", v.text)
	}
}

// An item placed by pos inside an absolute item of a component reached through a use: the frame of
// the selection is the only part of it the pointer can hit.
const instLineText = "element S {\n  use Kit.Card as card { pos 0 0 }\n}\n" +
	"element Kit {\n  item Card { width 200; height 120; auto-layout abs; color #ffffff\n" +
	"    item Ln { width 56; height 1; color #9aa0a6; pos 20 10 }\n  }\n}\n"

// TestScenePressOnFrameMovesSelectedItem: the frame round a selected item is its grab area, so a
// press on it starts a move and neither the press nor the drag drops the selection.
func TestScenePressOnFrameMovesSelectedItem(t *testing.T) {
	v, sv, _ := classicView(t, instLineText)
	const path = "card/Ln"
	pl := sv.byPath[path]
	if pl == nil || pl.H != 1 {
		t.Fatalf("the instance has %v at %q, want a line one point high", pl, path)
	}
	v.selectScene([]string{path})
	mid := gfx.Point{X: pl.X + pl.W/2, Y: pl.Y + pl.H/2}
	// The frame reaches selectorGrow past the box on every side.
	press := gfx.Point{X: mid.X, Y: mid.Y + selectorGrow - 1}
	if hit, move, reorder := v.scenePressPlan(press, g.Mods{}, 1); hit != pl || move != pl || reorder != nil {
		t.Fatalf("press on the frame: hit %v, move %v, reorder %v; want the item moved", hit, move, reorder)
	}
	if hit, move, _ := v.scenePressPlan(gfx.Point{X: mid.X, Y: mid.Y + selectorGrow + 2}, g.Mods{}, 1); hit == pl || move != nil {
		t.Fatalf("press past the frame: hit %v, move %v; want it to select elsewhere", hit, move)
	}

	sv.drag = sceneDrag{pl: pl, from: press, ox: pl.X, oy: pl.Y}
	at := press
	for i := 1; i <= 2; i++ {
		at.X = press.X + 10*float64(i)
		d := &sv.drag
		dx, dy := at.X-d.from.X, at.Y-d.from.Y
		d.moved = d.moved || dx != 0 || dy != 0
		v.scene.Update(func(tx *gfx.Tx) {
			if !sv.screen.MoveItem(tx, d.pl, d.ox+dx, d.oy+dy) {
				t.Errorf("move %d: the preview refused the item", i)
			}
		})
		v.drawSceneOverlay()
		if sel := v.selNodes; len(sel) != 1 || sel[0] != path {
			t.Fatalf("move %d: selection %v, want %q", i, sel, path)
		}
		if n := len(selectionOps(v.selectionPicture())); n != 1 {
			t.Fatalf("move %d: the frame of %q is %d ops, want 1", i, path, n)
		}
	}
	if want := mid.X + 20; pl.X+pl.W/2 != want {
		t.Errorf("the frame sits at %v, want it to follow the item to %v", pl.X+pl.W/2, want)
	}
}
