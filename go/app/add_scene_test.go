//go:build darwin || linux || windows

package app

import (
	"path/filepath"
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/scene"
)

// TestAddSceneItemUnderLinkTargetsElement: Add with a link selected writes the item into the element,
// with a pos, not into the link block where the tree and the canvas would drop it; one undo takes it
// back.
func TestAddSceneItemUnderLinkTargetsElement(t *testing.T) {
	dir := t.TempDir()
	const text = "element \"E\" {\n    item Frame { auto-layout column; item A; item B; link A B }\n}\n"
	v := newDoc(t, &Shell{dir: dir}, filepath.Join(dir, "screen.tenn"), text)
	e := v.state.Current
	v.session.SetElement(e)
	sv := newSceneView(e, v.elementNode(e))
	v.scene = gfx.NewScene()
	if err := v.buildSceneView(sv); err != nil {
		t.Fatal(err)
	}
	v.sv = sv
	link := NodeAt(sv.node, "Frame.link A -> B")
	if link == nil || link.Kind != scene.KLink {
		t.Fatalf("no link in the scene: %v", link)
	}
	v.selNodes = []string{NodePath(sv.node, link)}
	v.addSceneItem("Box")
	el := v.elementNode(v.state.Current)
	box := NodeAt(el, "Box")
	if box == nil {
		t.Fatalf("no Box after Add:\n%s", v.text)
	}
	if box.Parent != el {
		t.Fatalf("Box went under %v, not the element:\n%s", box.Parent.Kind, v.text)
	}
	if ownProp(box, "pos") == nil {
		t.Fatalf("Box has no pos:\n%s", v.text)
	}
	v.session.Undo()
	if v.text != text {
		t.Fatalf("one undo did not take the item back:\n%s", v.text)
	}
}
