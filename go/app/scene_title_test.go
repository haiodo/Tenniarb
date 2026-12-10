//go:build darwin || linux || windows

package app

import (
	"path/filepath"
	"strings"
	"testing"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/scene"
)

const sceneTitleDoc = `item Page {
  item Head {
    pos 0 0
    title Hi
    width 120
    height 30
  }
  item Body {
    pos 0 40
    width 120
    height 40
  }
}
`

// titleView is the scene of sceneTitleDoc with its boxes in sv.
func titleView(t *testing.T) (*Viewer, *sceneView) {
	t.Helper()
	v := newDoc(t, &Shell{}, filepath.Join(t.TempDir(), "a.tenn"), sceneTitleDoc)
	v.sv = viewOf(t, v.stree, v.file())
	return v, v.sv
}

// boxCentre is the point in the middle of the box the canvas draws for the node at path.
func boxCentre(t *testing.T, sv *sceneView, path string) gfx.Point {
	t.Helper()
	pl := sv.byPath[path]
	if pl == nil {
		t.Fatalf("no box at %q", path)
	}
	return gfx.Point{X: pl.X + pl.W/2, Y: pl.Y + pl.H/2}
}

// TestSceneEditAtPicksTheNodeUnderASecondClick: the second click on a written node of this file opens its
// title, the first one only selects it.
func TestSceneEditAtPicksTheNodeUnderASecondClick(t *testing.T) {
	v, sv := titleView(t)
	at := boxCentre(t, sv, "Page.Head")
	pl, ok := v.sceneEditAt(at, 2)
	if !ok || pl != sv.byPath["Page.Head"] || pl.Src.Key != "Head" {
		t.Fatalf("second click opened %v %v", pl, ok)
	}
	if _, ok := v.sceneEditAt(at, 1); ok {
		t.Errorf("a single click opened a title")
	}
	if _, ok := v.sceneEditAt(gfx.Point{X: -20, Y: -20}, 2); ok {
		t.Errorf("empty space opened a title")
	}
}

// TestSceneEditAtRefusesAnInstancePart: the use around a part sets its title, not the part itself.
func TestSceneEditAtRefusesAnInstancePart(t *testing.T) {
	v := newDoc(t, &Shell{}, filepath.Join(t.TempDir(), "a.tenn"), sharedDoc)
	v.sv = viewOf(t, v.stree, v.file())
	parts := 0
	for pl := range v.sv.inst {
		at := gfx.Point{X: pl.X + pl.W/2, Y: pl.Y + pl.H/2}
		if v.sv.hitScene(at) != pl {
			continue // the click lands on a part inside this one, which is refused in its turn
		}
		parts++
		if _, ok := v.sceneEditAt(at, 2); ok {
			t.Errorf("the part at %q opened a title", v.sv.pathOf[pl])
		}
	}
	if parts == 0 {
		t.Fatal("no part of an instance is under the middle of its own box")
	}
}

// TestSceneEditAtRefusesAMountedNode: the element that mounts a file shows the items of that file and
// does not write them.
func TestSceneEditAtRefusesAMountedNode(t *testing.T) {
	v, _ := mountScreen(t)
	if v.stree == nil {
		t.Fatalf("no scene: %s", v.sceneErr)
	}
	v.sv = viewOf(t, v.stree, v.elementNode(v.session.Root().Elements[0]))
	pl := v.sv.byPath["Frame.Button"]
	if pl == nil {
		t.Fatal("no box for the button of the mounted file")
	}
	if got := v.ownFileOf(v.sv.nodeOf[pl]); got == v.rel() {
		t.Fatalf("the button is written in %q, this file is %q", got, v.rel())
	}
	if _, ok := v.sceneEditAt(boxCentre(t, v.sv, "Frame.Button"), 2); ok {
		t.Errorf("a node of a mounted file opened a title")
	}
}

// TestSceneEditAtRefusesALink: a link is not hit-testable and has no box, so only Items edits it.
func TestSceneEditAtRefusesALink(t *testing.T) {
	const text = `item Page {
  item A { pos 0 0 }
  item B { pos 100 0 }
  link A B
}
`
	v := newDoc(t, &Shell{}, filepath.Join(t.TempDir(), "a.tenn"), text)
	v.sv = viewOf(t, v.stree, v.file())
	var link *scene.Node
	var walk func(n *scene.Node)
	walk = func(n *scene.Node) {
		if n.Kind == scene.KLink {
			link = n
		}
		for _, c := range n.Content {
			walk(c)
		}
	}
	walk(v.sv.node)
	if link == nil {
		t.Fatal("no link in the scene")
	}
	if pl := v.sv.byNode[link]; pl != nil {
		t.Fatalf("the link has the box %v", pl)
	}
	a, b := v.sv.byPath["Page.A"], v.sv.byPath["Page.B"]
	if a == nil || b == nil {
		t.Fatal("no boxes for the two ends")
	}
	// the line runs between the two items, and the click on it opens the node behind it
	at := gfx.Point{X: (a.X + a.W + b.X) / 2, Y: a.Y + a.H/2}
	if pl, _ := v.sceneEditAt(at, 2); pl != nil && pl.Src == link {
		t.Errorf("the line of the link opened a title")
	}
}

// TestSceneTitleAddsOneAndUndo: a node without a title gets one as one edit, and one undo removes it.
func TestSceneTitleAddsOneAndUndo(t *testing.T) {
	v, sv := titleView(t)
	if !v.setSceneTitle(sv.byPath["Page.Body"], "First") {
		t.Fatal("the title was not applied")
	}
	want := strings.Replace(sceneTitleDoc, "    height 40\n", "    height 40\n    title First\n", 1)
	if v.text != want {
		t.Fatalf("text:\n%s", v.text)
	}
	v.session.Undo()
	if v.text != sceneTitleDoc {
		t.Errorf("one undo:\n%s", v.text)
	}
}

// TestSceneTitleReplacesOneAndUndo: a title the node shows is replaced, and one undo puts the old text
// back.
func TestSceneTitleReplacesOneAndUndo(t *testing.T) {
	v, sv := titleView(t)
	if !v.setSceneTitle(sv.byPath["Page.Head"], "Bye") {
		t.Fatal("the title was not applied")
	}
	if want := strings.Replace(sceneTitleDoc, "title Hi", "title Bye", 1); v.text != want {
		t.Fatalf("text:\n%s", v.text)
	}
	v.session.Undo()
	if v.text != sceneTitleDoc {
		t.Errorf("one undo:\n%s", v.text)
	}
}

// TestSceneTitleSameTextWritesNothing: Return on the text the node already shows, or on the empty title
// of a node that has none, leaves the file and the undo stack alone.
func TestSceneTitleSameTextWritesNothing(t *testing.T) {
	v, sv := titleView(t)
	if v.setSceneTitle(sv.byPath["Page.Head"], "Hi") {
		t.Error("an unchanged title was written")
	}
	if v.setSceneTitle(sv.byPath["Page.Body"], "") {
		t.Error("an empty title of a node that has none was written")
	}
	if v.session.UndoManager().CanUndo() {
		t.Error("a no-op left an undo step")
	}
}
