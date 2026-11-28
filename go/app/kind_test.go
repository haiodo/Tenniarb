package app

import (
	"strings"
	"testing"

	"github.com/haiodo/tenniarb/go/scene"
)

// TestKindEdit: the loader keeps the command, so the inspector replaces a written kind instead of
// adding a second one, and removes it when asked.
func TestKindEdit(t *testing.T) {
	const text = "element \"A\" {\n    kind Screen\n}\n"
	tree, err := scene.LoadSource(t.TempDir(), "a.tenn", text)
	if err != nil {
		t.Fatal(err)
	}
	el := tree.File("a.tenn").Elems[0]
	if ownProp(el, "kind") == nil {
		t.Fatal("the loader dropped the kind command")
	}
	e, ok := SetPropEdit(text, el, "kind", "Component")
	if !ok || e.New != "kind Component" {
		t.Fatalf("replace: ok=%v new=%q", ok, e.New)
	}
	if got := text[:e.Start] + e.New + text[e.End:]; strings.Count(got, "kind ") != 1 || !strings.Contains(got, "kind Component") {
		t.Fatalf("replaced text:\n%s", got)
	}
	e, ok = SetPropEdit(text, el, "kind")
	if !ok || e.New != "" {
		t.Fatalf("remove: ok=%v new=%q", ok, e.New)
	}
	if got := text[:e.Start] + e.New + text[e.End:]; strings.Contains(got, "kind") {
		t.Fatalf("remove left the command:\n%s", got)
	}
}
