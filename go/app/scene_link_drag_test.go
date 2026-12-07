//go:build darwin || linux || windows

package app

import (
	"strings"
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/geometry"
	"github.com/haiodo/tenniarb/go/model"
)

// A lone dragged link previews the control point the drop writes, while the text keeps the old pos
// until the release.
func TestClassicDragPreviewMovesALink(t *testing.T) {
	const text = "element D { item A { pos 0 0; width 80; height 40 }; item B { pos 300 0; width 80; height 40 }; link A B { pos 0 120; layout quad } }"
	v, _, el := classicView(t, text)
	var link *model.DiagramItem
	for _, it := range el.Items {
		if it.IsLink() {
			link = it
		}
	}
	if link == nil {
		t.Fatal("the text has no link")
	}
	path := v.classicLinkPath(link)
	if path == nil || len(path.Pts) != 3 {
		t.Fatalf("the link is not drawn as a quad: %v", path)
	}
	before := append([]gfx.Point(nil), path.Pts...)
	initial := v.text
	p := before[0].Mul(0.25).Add(before[1].Mul(0.5)).Add(before[2].Mul(0.25))
	p.X += v.sv.off.X
	p.Y += v.sv.off.Y
	at := v.smap.ToScene(p)
	if !v.session.MouseDown(editor.MouseEvent{P: at, Clicks: 1}) {
		t.Fatal("the press on the curve grabbed nothing")
	}
	if sel := v.session.Selection(); len(sel) != 1 || sel[0] != link {
		t.Fatalf("the press selected %v, want the link", sel)
	}
	to := geometry.Point{X: at.X + 30, Y: at.Y + 40}
	v.session.MouseMove(editor.MouseEvent{P: to})
	v.scene.Update(func(tx *gfx.Tx) { v.dragPreview(at, to, tx) })
	v.scene.Commit()
	during := v.classicLinkPath(link)
	if len(during.Pts) != 3 {
		t.Fatalf("the preview drew %d points, want 3", len(during.Pts))
	}
	want := gfx.Point{X: before[1].X + 30, Y: before[1].Y - 40}
	if during.Pts[1] != want {
		t.Errorf("the preview put the control point at %v, want %v", during.Pts[1], want)
	}
	if v.text != initial {
		t.Error("the drag preview wrote the text")
	}
	v.session.MouseUp(editor.MouseEvent{P: to})
	if link.X != 30 || link.Y != 160 {
		t.Errorf("the drop wrote pos %v %v, want 30 160", link.X, link.Y)
	}
	if !strings.Contains(v.text, "pos 30.0 160.0") {
		t.Errorf("the text has no written pos: %s", v.text)
	}
}
