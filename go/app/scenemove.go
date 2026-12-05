//go:build darwin || linux || windows

package app

import (
	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/scene"
)

// moveNodeBy is Cmd+Alt+Up/Down on a scene node: the node changes places with the sibling before or
// after it, as one text edit and one undo step. The selection follows the node.
func (v *Viewer) moveNodeBy(delta int) {
	n, _ := v.selectedScene()
	if n == nil || n.Parent == nil {
		return
	}
	e, at, ok := MoveNodeEdit(v.fileText(v.ownFileOf(n)), n, delta)
	if !ok || !v.sceneEditIn(v.ownFileOf(n), n, e) {
		return
	}
	v.selectMoved(at)
}

// moveNodeInto is Cmd+Alt+Left/Right on a scene node: the node becomes the last kid of the sibling
// before it or the first kid of the one after it, as one text edit and one undo step.
func (v *Viewer) moveNodeInto(delta int) {
	n, _ := v.selectedScene()
	if n == nil || n.Parent == nil {
		return
	}
	e, at, ok := MoveNodeIntoEdit(v.fileText(v.ownFileOf(n)), n, delta)
	if !ok || !v.sceneEditIn(v.ownFileOf(n), n, e) {
		return
	}
	v.selectMoved(at)
}

// moveSceneRow writes a scene row dropped on target in zone as one edit and one undo step. A node
// of another file or a drop that changes nothing keeps the text.
func (v *Viewer) moveSceneRow(dragged, target *scene.Node, zone editor.DropZone) bool {
	if dragged == nil || v.ownFileOf(dragged) != v.rel() {
		return false
	}
	var top *scene.Node
	if v.sv != nil {
		top = v.sv.node
	}
	parent, index, _, _, ok := sceneRowPlace(dragged, target, zone, top)
	if !ok {
		return false
	}
	file := v.ownFileOf(dragged)
	e, at, ok := MoveNodeToEdit(v.fileText(file), dragged, parent, index)
	if !ok || !v.sceneEditIn(file, dragged, e) {
		return false
	}
	v.selectMoved(at)
	return true
}

// moveSelected is Element > Move Up/Down: the selected node of a scene, else the element.
func (v *Viewer) moveSelected(delta int) {
	if v.sceneMode() && len(v.selNodes) > 0 {
		v.moveNodeBy(delta)
		return
	}
	v.moveElement(delta)
}

// selectMoved selects the node that starts at at in the scene tree read after an edit.
func (v *Viewer) selectMoved(at int) {
	if at < 0 || v.sv == nil || v.sv.node == nil {
		return
	}
	if n := nodeStartingAt(v.sv.node, at); n != nil {
		v.selectScene([]string{NodePath(v.sv.node, n)})
	}
}
