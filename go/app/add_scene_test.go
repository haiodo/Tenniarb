//go:build darwin || linux || windows

package app

import (
	"path/filepath"
	"strings"
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/scene"
)

func TestCreationTargetInNewDocument(t *testing.T) {
	v := newDoc(t, &Shell{dir: t.TempDir()}, "", NewDocumentText)
	v.creationTarget()
	if v.state.Current != v.state.Doc.Model.Elements[0] {
		t.Fatal("creation did not select the new diagram")
	}
	v.session.AddTopItem()
	if len(v.state.Doc.Model.Element.Items) != 0 || len(v.state.Current.Items) != 1 {
		t.Fatalf("item was not added to the diagram: %s", v.text)
	}
	v.session.Undo()
	if len(v.state.Current.Items) != 0 {
		t.Fatalf("undo did not empty the diagram: %s", v.text)
	}
}

func TestRootTabCreatesInOnlyDiagram(t *testing.T) {
	v := newDoc(t, &Shell{dir: t.TempDir()}, "", `element "Diagram" { item Existing; element Child {} }`)
	v.session.SetElement(&v.session.Root().Element)
	v.session.AddNewItem(false)
	v.session.AddNewItem(false)
	if v.state.Current != v.session.Root().Elements[0] || len(v.state.Current.Items) != 4 {
		t.Fatalf("items not created in diagram: %s", v.text)
	}
	if len(v.session.Root().Items) != 0 || !strings.Contains(v.text, "Untitled 2") {
		t.Fatalf("items not saved in diagram: %s", v.text)
	}
	v.session.Undo()
	if strings.Contains(v.text, "Untitled 2") {
		t.Fatalf("undo failed: %s", v.text)
	}
}

func TestRootTabRequiresUnambiguousDiagram(t *testing.T) {
	for _, text := range []string{`element A {}; element B {}`, `element A { kind Screen }`} {
		v := newDoc(t, &Shell{dir: t.TempDir()}, "", text)
		v.session.SetElement(&v.session.Root().Element)
		before := v.text
		v.session.AddNewItem(false)
		if v.text != before || len(v.session.Root().Items) != 0 {
			t.Fatalf("ambiguous root changed: %s", v.text)
		}
	}
}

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
