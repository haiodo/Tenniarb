//go:build darwin || linux || windows

package app

import (
	"slices"
	"strings"
	"testing"

	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

// findElement is the node of element name in the file the tree was loaded from.
func findElement(t *testing.T, tree *scene.Tree, name string) *scene.Node {
	t.Helper()
	file := tree.File("e.tenn")
	if file == nil {
		t.Fatal("no file e.tenn")
	}
	for _, n := range append(slices.Clone(file.Elems), file.Content...) {
		if n.Kind == scene.KElement && n.Key == name {
			return n
		}
	}
	t.Fatalf("no element %q", name)
	return nil
}

// A link names its ends among the children of the item that holds it, so a name written twice needs the
// indexes: a file with `link Node Node { source-index 1; target-index 0 }` is read back that way.
func TestLinkIndexesOfRepeatedNames(t *testing.T) {
	const src = `element "E" {
  item "Node" { pos 0 0 }
  item "Box" { pos 0 100 }
  item "Node" { pos 100 0 }
}`
	tree, err := scene.LoadSource(t.TempDir(), "e.tenn", src)
	if err != nil {
		t.Fatal(err)
	}
	el := findElement(t, tree, "E")
	var nodes []*scene.Node
	for _, c := range el.Content {
		if c.Kind == scene.KItem {
			nodes = append(nodes, c)
		}
	}
	if len(nodes) != 3 {
		t.Fatalf("%d items, want 3", len(nodes))
	}
	if i, j, ok := linkIndexes(el, nodes[0], nodes[1]); !ok || i != 0 || j != 0 {
		t.Errorf("Node 0 -> Box: %d, %d, %v, want no indexes", i, j, ok)
	}
	i, j, ok := linkIndexes(el, nodes[0], nodes[2])
	if !ok || i != 0 || j != 1 {
		t.Errorf("Node 0 -> Node 1: %d, %d, %v, want 0 and 1", i, j, ok)
	}
	if i, j, ok := linkIndexes(el, nodes[2], nodes[0]); !ok || i != 1 || j != 0 {
		t.Errorf("Node 1 -> Node 0: %d, %d, %v, want 1 and 0", i, j, ok)
	}
}

// The command written for a link is the one the loader reads: `link A B`, and the indexes in the block.
func TestSceneLinkCommandText(t *testing.T) {
	if got := CommandText("link", "A", "B"); got != "link A B" {
		t.Errorf("plain link: %q", got)
	}
	cmd := CommandText("link", "A", "B") + " { " + CommandText("source-index", "1") + "; " +
		CommandText("target-index", "0") + " }"
	if !strings.Contains(cmd, "source-index 1") || !strings.Contains(cmd, "target-index 0") {
		t.Fatalf("link with indexes: %q", cmd)
	}
	// the indexes are the ones a repeated name needs: source-index 1 is the second A of the element
	tree, err := scene.LoadSource(t.TempDir(), "e.tenn", "element \"E\" {\n  item A { pos 0 0 }\n  item A { pos 0 40 }\n  item B { pos 9 0 }\n  "+cmd+"\n}\n")
	if err != nil {
		t.Fatalf("the file does not read: %v", err)
	}
	var link *scene.Node
	for _, c := range findElement(t, tree, "E").Content {
		if c.Kind == scene.KLink {
			link = c
		}
	}
	if link == nil || link.From != "A" || link.To != "B" {
		t.Fatalf("link %+v", link)
	}
}

// A classic element that the conversion of 5a.17 turns into a scene keeps its links in the Items tree:
// each row is "A -> B", names its link even when the ends repeat, selects it, and deletes it as one
// undo step that puts the text back.
func TestConvertedClassicLinkRowsSelectAndDelete(t *testing.T) {
	const classic = `element "E" {
  item "A" { pos 0 0 }
  item "B" { pos 100 0 }
  link "A" "B"
  link "A" "B"
}
`
	v := newDoc(t, &Shell{}, "", classic)
	if model.SceneElement(v.session.Root().Elements[0]) {
		t.Fatal("the element is a scene before the conversion")
	}
	// A nested item is what makes the element a scene; the links of the classic element stay in it.
	a := NodeAt(v.elementNode(v.session.Root().Elements[0]), "A")
	if a == nil {
		t.Fatal("no item A")
	}
	e := InsertEdit(v.text, a, "item C { pos 0 0 }\nitem D { pos 0 20 }\nlink C D")
	if !v.sceneEdit(a, e) {
		t.Fatal("the conversion edit was refused")
	}
	if !model.SceneElement(v.session.Root().Elements[0]) {
		t.Fatal("the element is still classic")
	}
	show := func() *scene.Node {
		t.Helper()
		v.state.Current = v.session.Root().Elements[0]
		v.sv = viewOf(t, v.stree, v.elementNode(v.state.Current))
		return v.sv.node
	}
	el := show()
	rows := v.itemRows()
	var links []ItemRow
	for _, r := range rows {
		if r.Kind == "link" {
			links = append(links, r)
		}
	}
	if len(links) != 2 || links[0].Label != "A -> B" || links[1].Label != "A -> B" ||
		links[0].Path == "" || links[1].Path != links[0].Path+"#1" {
		t.Fatalf("link rows %v", rows)
	}
	first, second := NodeAt(el, links[0].Path), NodeAt(el, links[1].Path)
	if first == nil || second == nil || first == second || first.Kind != scene.KLink || first.From != "A" || first.To != "B" {
		t.Fatalf("the repeated ends name %v and %v", first, second)
	}
	aPath := ""
	for _, r := range rows {
		if r.Kind == "item" && r.Label == "A" {
			aPath = r.Path
		}
	}
	nestedPath := ""
	for _, r := range v.rowsAt(aPath) {
		if r.Kind == "link" && r.Label == "C -> D" {
			nestedPath = r.Path
		}
	}
	if nestedPath == "" {
		t.Fatalf("no nested link under %q", aPath)
	}
	if n := NodeAt(el, nestedPath); n == nil || n.From != "C" || n.To != "D" {
		t.Fatalf("nested link at %q: %v", nestedPath, n)
	}
	v.selNodes = []string{nestedPath}
	if n, _ := v.selectedScene(); n == nil || n.From != "C" {
		t.Fatalf("the nested row selects %v", n)
	}
	// Delete the second of the repeated links: one row goes, one undo brings it back.
	v.selNodes = []string{links[1].Path}
	v.deleteSceneNode()
	if got := strings.Count(v.text, `link "A" "B"`); got != 1 {
		t.Fatalf("%d links after the delete:\n%s", got, v.text)
	}
	el = show()
	if NodeAt(el, links[1].Path) != nil || NodeAt(el, links[0].Path) == nil {
		t.Fatalf("the wrong link went:\n%s", v.text)
	}
	v.session.Undo()
	if got := strings.Count(v.text, `link "A" "B"`); got != 2 {
		t.Fatalf("%d links after the undo:\n%s", got, v.text)
	}
	el = show()
	if first, second := NodeAt(el, links[0].Path), NodeAt(el, links[1].Path); first == nil || second == nil || first == second {
		t.Fatalf("the undone link is not addressable: %v %v", first, second)
	}
}
