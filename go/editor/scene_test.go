package editor

import (
	"testing"

	"github.com/haiodo/tenniarb/go/scene"
)

// A drop onto the middle of a row appends to its kids; the top and bottom edges place among the
// siblings, counting the kids without the dragged one as MoveNodeToEdit does.
func TestSceneDropPlace(t *testing.T) {
	const text = "item P {\n" +
		"  item A { width 10 }\n  item B { width 10 }\n  item C { width 10 }\n" +
		"  item R {\n    auto-layout row\n    item X { width 5 }\n    item Y { width 5 }\n    item Z { width 5 }\n  }\n}\n"
	tree, err := scene.LoadSource(t.TempDir(), "a.tenn", text)
	if err != nil {
		t.Fatal(err)
	}
	var nodeNamed func(n *scene.Node, name string) *scene.Node
	nodeNamed = func(n *scene.Node, name string) *scene.Node {
		if n.Name == name {
			return n
		}
		for _, k := range SceneKids(n) {
			if got := nodeNamed(k, name); got != nil {
				return got
			}
		}
		return nil
	}
	file := tree.File("a.tenn")
	a, b, c := nodeNamed(file, "A"), nodeNamed(file, "B"), nodeNamed(file, "C")
	p, r, x := nodeNamed(file, "P"), nodeNamed(file, "R"), nodeNamed(file, "X")
	if a == nil || b == nil || c == nil || p == nil || r == nil || x == nil {
		t.Fatalf("the fixture is incomplete: %v", file)
	}
	cases := []struct {
		name         string
		dragged, tgt *scene.Node
		zone         DropZone
		parent       *scene.Node
		index        int
		ok           bool
	}{
		{"into", c, b, DropInto, b, 0, true},
		{"before", c, a, DropBefore, p, 0, true},
		{"after", c, a, DropAfter, p, 1, true},
		{"nested after", c, x, DropAfter, r, 1, true},
		{"empty space", a, nil, DropInto, nil, 0, false},
		{"onto itself", b, b, DropInto, nil, 0, false},
		{"before the next one", a, b, DropBefore, nil, 0, false},
		{"after itself", b, a, DropAfter, nil, 0, false},
		{"into own subtree", r, x, DropInto, x, 0, true}, // MoveNodeToEdit refuses it
		{"into own parent", c, p, DropInto, p, 3, true},
		{"into own parent when last", r, p, DropInto, nil, 0, false},
	}
	for _, c := range cases {
		parent, index, ok := SceneDropPlace(c.dragged, c.tgt, c.zone)
		if parent != c.parent || index != c.index || ok != c.ok {
			t.Errorf("%s: got %v %d %v, want %v %d %v", c.name, parent, index, ok, c.parent, c.index, c.ok)
		}
	}
}
