//go:build darwin || linux || windows

package app

import (
	"path/filepath"

	g "github.com/haiodo/gowt"
)

var tennFilters = []g.FileFilter{{Name: "Tenniarb", Pattern: "*.tenn"}, {Name: "All files", Pattern: "*"}}

// fileFilters is Open and Save As: a .tenn document, a JSON Canvas file, or anything.
var fileFilters = []g.FileFilter{
	{Name: "Tenniarb", Pattern: "*.tenn"},
	{Name: "JSON Canvas", Pattern: "*.canvas"},
	{Name: "All files", Pattern: "*"},
}

// diskChanged reports whether the file is not the version this window last read or wrote.
func (v *Viewer) diskChanged() bool {
	if v.conflict {
		return true
	}
	s, err := StampOf(v.watch.Path)
	return err == nil && s != v.watch.Last
}

// save writes the document to its file, or asks for one when it has none. False: nothing was written.
func (v *Viewer) save() bool {
	if v.session == nil {
		return false
	}
	v.endInline(true)
	v.flushDocDraft()
	if !v.saveMounted() {
		return false
	}
	path := v.state.Doc.Path
	if path == "" {
		return v.saveAs()
	}
	if v.diskChanged() && !v.win.Confirm("File changed on disk",
		"\""+filepath.Base(path)+"\" was changed by another program. Overwrite it with your version?") {
		return false
	}
	return v.writeTo(path)
}

func (v *Viewer) saveAs() bool {
	if v.session == nil {
		return false
	}
	v.endInline(true)
	v.flushDocDraft()
	if !v.saveMounted() {
		return false
	}
	dir, name := "", "Untitled.tenn"
	if p := v.state.Doc.Path; p != "" {
		dir, name = filepath.Dir(p), filepath.Base(p)
	}
	paths := v.win.FileDialog(g.FileDialog{Title: "Save As", Dir: dir, Name: name, Save: true, Filters: fileFilters})
	if len(paths) != 1 {
		return false
	}
	return v.writeTo(WithExt(paths[0]))
}

// writeTo stores the document as .tenn text or, for a .canvas path, as JSON Canvas, and makes path
// the file of the document. A canvas that would group the elements asks first.
func (v *Viewer) writeTo(path string) bool {
	if IsCanvas(path) {
		if notes, ok := v.canvasNotes(); ok {
			if v.win.MessageBox(g.Message{
				Title:   "Save as JSON Canvas",
				Text:    "JSON Canvas cannot hold everything this document has:\n\n" + notes,
				Icon:    g.IconWarning,
				Buttons: g.ButtonsOKCancel,
			}) != g.AnswerOK {
				return false
			}
		}
	}
	if err := v.writeFile(path); err != nil {
		v.win.MessageBox(g.Message{Title: "Save failed", Text: err.Error(), Icon: g.IconError, Buttons: g.ButtonsOK})
		return false
	}
	return true
}

func (v *Viewer) writeFile(path string) error {
	if v.libraryFile(path) {
		return errLibraryReadOnly(path)
	}
	text := v.text
	data := []byte(text)
	if IsCanvas(path) {
		var err error
		if data, err = v.canvasData(); err != nil {
			return err
		}
	}
	if err := WriteFileAtomic(path, data); err != nil {
		return err
	}
	stamp, _ := StampOf(path)
	v.watch = Watcher{Path: path, Last: stamp}
	oldPath := v.state.Doc.Path
	v.state.Doc.Path, v.state.Doc.Stamp = path, stamp
	if r := WorkspaceRoot(path); r != v.root || path != oldPath {
		v.root = r
		v.loadScene()
	}
	v.builtin = v.libraryFile(path)
	if v.session != nil {
		v.session.SetReadonly(v.builtin)
	}
	v.tracker.Saved(text)
	v.conflict = false
	v.agentEdits = false
	v.autosave.Cancel()
	if v.id != "" {
		DropUntitled(v.sh.dir, v.id)
		v.id = ""
	}
	if v.win != nil {
		v.sh.addRecent(path)
		v.updateTitle()
	}
	v.sh.publish(DocEvent{Path: path, Kind: EventSave, Version: v.version})
	return nil
}

// keepAgentEdit marks the change as an agent's: it shows as edited until the autosave writes it, which
// for an agent's burst is the every-tick of the shell, not the pause of a human edit.
func (v *Viewer) keepAgentEdit() {
	v.agentEdits = true
	v.autosave.Cancel() // a pending autosave is of the text before the edit
}

// scheduleAutosave runs after a change: the edits are written 2 s after the last one.
func (v *Viewer) scheduleAutosave() {
	if v.agentEdits {
		v.autosave.Cancel()
		return
	}
	if v.isDirty() || v.libsDirty() {
		v.autosave.Touch()
		return
	}
	v.autosave.Cancel()
	if v.id != "" {
		DropUntitled(v.sh.dir, v.id) // undone back to the new document
	}
}

// autosaveNow writes the edits without asking, as NSDocument autosavesInPlace does: a file in place, an
// untitled document to its stash. A file another program changed is left alone: the user decides on Save.
func (v *Viewer) autosaveNow() {
	if v.session == nil {
		return
	}
	if !v.saveMounted() {
		return
	}
	if !v.isDirty() {
		return
	}
	if v.state.Doc.Path == "" {
		if err := StashUntitled(v.sh.dir, v.id, v.text); err != nil {
			v.setBanner("Could not keep the untitled document: " + err.Error())
		}
		return
	}
	if v.diskChanged() {
		return
	}
	if err := v.writeFile(v.state.Doc.Path); err != nil {
		v.setBanner("Autosave failed: " + err.Error())
	}
}

// saveMounted writes the mounted files with unsaved edits, as autosave does for the document, and
// takes the * off the rows that show them.
func (v *Viewer) saveMounted() bool {
	if !v.libsDirty() {
		return true
	}
	if err := v.saveLibs(); err != nil {
		if v.win != nil {
			v.setBanner("Could not save the mounted file: " + err.Error())
		}
		return false
	}
	if v.win != nil {
		v.refreshOutline()
	}
	return true
}

// onClose is the answer of the window to a close request: the document is kept or discarded, and the
// frame remembered.
func (v *Viewer) onClose() bool {
	if !v.confirmDiscard() {
		return false
	}
	v.saveFrame()
	return true
}

// confirmDiscard is the answer to "may the window drop the document": true when it is saved or kept
// for the next launch, or the user does not want it saved.
func (v *Viewer) confirmDiscard() bool {
	if v.force {
		return true
	}
	v.endInline(true)
	v.flushDocDraft()
	if !v.saveMounted() {
		return false
	}
	v.asking = true
	defer func() { v.asking = false }()
	switch DecideClose(v.state.Doc.Path, v.isDirty(), v.sh.quitting) {
	case CloseNow:
		v.autosave.Cancel()
		if v.id != "" {
			DropUntitled(v.sh.dir, v.id)
		}
		return true
	case CloseSave:
		return v.save()
	case CloseStash:
		v.autosave.Cancel()
		return StashUntitled(v.sh.dir, v.id, v.text) == nil
	}
	switch v.win.MessageBox(g.Message{
		Title:   "Save changes?",
		Text:    "Do you want to save the changes made to \"Untitled\"? Your changes will be lost if you do not save them.",
		Icon:    g.IconQuestion,
		Buttons: g.ButtonsYesNoCancel,
	}) {
	case g.AnswerYes:
		return v.save()
	case g.AnswerNo:
		v.autosave.Cancel()
		DropUntitled(v.sh.dir, v.id)
		return true
	}
	return false
}
