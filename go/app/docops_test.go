//go:build darwin || linux || windows

package app

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
)

// TestSaveWritesAppliedItemDraft: an item a properties draft applied is what Save writes, and one undo
// takes the conversion back.
func TestSaveWritesAppliedItemDraft(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "classic.tenn")
	const text = "element \"E\" {\n    item \"A\" { title A }\n}\n"
	v := newDoc(t, &Shell{dir: dir}, path, text)
	e := v.session.Root().Elements[0]
	v.session.SetElement(e)
	v.props.target = editor.Target{Item: e.Items[0]}
	draft := v.session.PropsText(v.props.target) + "\nitem \"Child\" { title \"Child\" }"
	if !v.flushDraft(draft) {
		t.Fatal("the draft was not applied")
	}
	if v.kind != model.DocScene || !v.isDirty() {
		t.Fatalf("the applied draft did not make the document a dirty scene: %v %v", v.kind, v.isDirty())
	}
	if !v.save() {
		t.Fatal("save failed")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if got := string(data); !strings.Contains(got, `item "Child"`) {
		t.Fatalf("the saved file lacks the item:\n%s", got)
	}
	v.session.Undo()
	if v.kind != model.DocDiagram || strings.Contains(v.text, `item "Child"`) {
		t.Fatalf("one undo did not take the item back:\n%s", v.text)
	}
	// the text above is the record of the undo; the model itself is what comes back into the document
	modelText := model.ToTennStr(&v.session.Root().Element, true, true)
	if strings.Contains(modelText, `item "Child"`) || len(v.session.Element().Items) != 1 {
		t.Fatalf("the undo left the item in the model:\n%s", modelText)
	}
	if v.session.UndoManager().CanUndo() {
		t.Fatal("the draft took more than one undo step")
	}
}
