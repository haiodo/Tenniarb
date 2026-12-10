//go:build darwin || linux || windows

package app

import (
	"slices"
	"strings"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/gfx"
	"github.com/haiodo/gowt/swt"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

// placeRow is the placeholder row a drag shows where its row would land. gowt has no insert at an
// index, so the raw item is kept to remove it again.
type placeRow struct {
	tree   *g.TreeView
	parent *swt.TreeItem // nil for the top of the tree
	index  int
	item   *swt.TreeItem
	color  *swt.Color
}

// show puts the placeholder at index under row, or at the top of the tree for a nil row. The same
// place keeps the row it has; another place removes it and inserts it anew.
func (p *placeRow) show(tree *g.TreeView, row *g.Node, index int, label string) {
	if tree == nil {
		p.hide()
		return
	}
	var parent *swt.TreeItem
	if row != nil {
		parent = row.Unwrap()
	}
	if p.item != nil && !p.item.IsDisposed() && p.tree == tree && p.parent == parent && p.index == index {
		return
	}
	p.hide()
	insert := index
	var it *swt.TreeItem
	if parent == nil {
		if n := len(tree.Roots()); insert > n {
			insert = n
		}
		it = swt.NewTreeItemParentStyleIndex(tree.Unwrap(), swt.NONE, int32(insert))
	} else {
		row.SetExpanded(true)
		if n := len(row.Children()); insert > n {
			insert = n
		}
		it = swt.NewTreeItemParentItemStyleIndex(parent, swt.NONE, int32(insert))
	}
	it.SetTextIndexString(0, label)
	if p.color == nil {
		p.color = swt.NewColorRedGreenBlue(0, 122, 255)
	}
	it.SetBackground(p.color)
	tree.Unwrap().Redraw()
	p.tree, p.parent, p.index, p.item = tree, parent, index, it
}

// hide removes the placeholder, if one is shown.
func (p *placeRow) hide() {
	if p.item == nil && p.tree == nil {
		return
	}
	if p.item != nil && !p.item.IsDisposed() {
		p.item.Dispose()
	}
	if p.tree != nil && !p.tree.Unwrap().IsDisposed() {
		p.tree.Unwrap().Redraw()
	}
	p.parent, p.index, p.item, p.tree = nil, 0, nil, nil
}

// outlineRowPlace is where a drop lands: the parent element and index MoveElement writes, plus the
// row and index for the placeholder. A nil row is the top of the tree.
func outlineRowPlace(root, dragged, target *model.Element, zone editor.DropZone) (parent *model.Element, index int, row *model.Element, at int, ok bool) {
	parent, index, ok = editor.DropPlace(root, dragged, target, zone)
	if !ok {
		return nil, 0, nil, 0, false
	}
	return parent, index, parent, index, true
}

// sceneRowPlace is where a scene drop lands: the parent node and index MoveNodeToEdit writes, plus
// the row and index for the placeholder. A nil row is the top of the Items tree.
func sceneRowPlace(dragged, target *scene.Node, zone editor.DropZone, top *scene.Node) (parent *scene.Node, index int, row *scene.Node, at int, ok bool) {
	parent, index, ok = editor.SceneDropPlace(dragged, target, zone)
	if !ok {
		return nil, 0, nil, 0, false
	}
	row = parent
	if row == top {
		row = nil
	}
	if parent.Kind == scene.KLink || parent.Range == (scene.Range{}) {
		return nil, 0, nil, 0, false
	}
	for p := parent; p != nil; p = p.Parent {
		if p == dragged {
			return nil, 0, nil, 0, false
		}
	}
	if zone == editor.DropInto {
		at = len(editor.SceneKids(target))
	} else if own := slices.Index(editor.SceneKids(parent), dragged); own >= 0 && own < index {
		at = index + 1
	} else {
		at = index
	}
	return parent, index, row, at, true
}

// outlineTarget is the row under the pointer and the part of it the drop lands on.
func outlineTarget(tree *g.TreeView, x, y int) (*g.Node, editor.DropZone) {
	n, _ := tree.CellAt(x, y)
	zone := editor.DropInto
	if n != nil {
		b := n.Unwrap().GetBounds()
		zone = editor.ZoneAt(y, int(b.Y), int(b.Height))
	}
	return n, zone
}

func elementOf(n *g.Node) *model.Element {
	if n == nil {
		return nil
	}
	e, _ := n.Data().(*model.Element)
	return e
}

// dragAndDrop lets the outline rows be dragged: onto a row to move the element inside it, to the top
// or bottom edge of a row to put it next to it (Swift outlineView acceptDrop).
func (v *Viewer) dragAndDrop() {
	g.DragFrom(v.tree, g.Drag{
		Ops: g.OpMove | g.OpCopy,
		OnStart: func() bool {
			v.outlinePlace.hide()
			v.itemsUI.dropPlace.hide()
			v.dragging = nil
			// the press that starts a drag has selected the row
			if sel := v.tree.Selected(); len(sel) == 1 {
				v.dragging = elementOf(sel[0])
			}
			if v.session == nil || v.dragging == nil || v.dragging.Parent == nil {
				v.dragging = nil
				return false
			}
			return true
		},
		Text:   func() string { return v.session.CopyElement(v.dragging) },
		OnDone: func(g.Op) { v.outlinePlace.hide(); v.dragging = nil },
	})
	g.DropOn(v.tree, g.Drop{
		Ops: g.OpMove | g.OpCopy,
		Over: func(x, y int) bool {
			v.dropAt = [2]int{x, y}
			if v.dragging == nil {
				v.outlinePlace.hide()
				return false
			}
			n, zone := outlineTarget(v.tree, x, y)
			v.showOutlinePlace(n, zone)
			return true
		},
		Text: func(string, g.Op) { v.dropElement() },
	})
}

// dropElement moves the dragged element to where the drag was last over the outline.
func (v *Viewer) dropElement() {
	v.outlinePlace.hide()
	dragged := v.dragging
	v.dragging = nil
	if v.session == nil || dragged == nil || v.state.Doc.Model == nil {
		return
	}
	n, zone := outlineTarget(v.tree, v.dropAt[0], v.dropAt[1])
	root := &v.state.Doc.Model.Element
	if parent, index, _, _, ok := outlineRowPlace(root, dragged, elementOf(n), zone); ok {
		v.session.MoveElement(dragged, parent, index)
	}
}

// showOutlinePlace puts the placeholder where the outline row under the pointer would be dropped.
func (v *Viewer) showOutlinePlace(target *g.Node, zone editor.DropZone) {
	if v.dragging == nil || v.state.Doc.Model == nil {
		v.outlinePlace.hide()
		return
	}
	_, _, row, at, ok := outlineRowPlace(&v.state.Doc.Model.Element, v.dragging, elementOf(target), zone)
	if !ok {
		v.outlinePlace.hide()
		return
	}
	v.outlinePlace.show(v.tree, v.nodeOf(row), at, v.rowLabel(v.dragging))
}

// componentDragPrefix marks the text a component row carries, told from the text drop of an outline row.
const componentDragPrefix = "tenniarb-component:"

// sceneRowDragPrefix marks the text a scene row of the Items pane carries to its own drop.
const sceneRowDragPrefix = "tenniarb-scene-row:"

// dragComponents drags a component row onto the canvas, where the drop writes the use, and a scene
// row onto another row of the tree, where the drop writes the new order.
func (v *Viewer) dragComponents() {
	l := &v.itemsUI
	if l.tree == nil || v.view == nil {
		return
	}
	// The canvas takes the drop: x, y are its own points, and the camera turns them into the scene.
	var last [2]int
	g.DropOn(v.view.Canvas(), g.Drop{
		Ops:  g.OpCopy,
		Over: func(x, y int) bool { last = [2]int{x, y}; return true },
		Text: func(text string, _ g.Op) { v.takeComponentDrop(text, last[0], last[1]) },
	})
	g.DropOn(l.tree, g.Drop{
		Ops: g.OpMove,
		Over: func(x, y int) bool {
			l.dropAt = [2]int{x, y}
			if l.dragScene == "" {
				l.dropPlace.hide()
				return false
			}
			v.showScenePlace(x, y)
			return true
		},
		Text: func(text string, _ g.Op) {
			l.dropPlace.hide()
			if strings.HasPrefix(text, sceneRowDragPrefix) {
				v.dropSceneRow(strings.TrimPrefix(text, sceneRowDragPrefix), l.dropAt[0], l.dropAt[1])
			}
		},
	})
	g.DragFrom(l.tree, g.Drag{
		Ops: g.OpMove | g.OpCopy,
		OnStart: func() bool {
			l.dragScene, l.dragLabel = "", ""
			l.dropPlace.hide()
			v.outlinePlace.hide()
			sel := l.tree.Selected()
			if len(sel) != 1 {
				return false
			}
			r, _ := sel[0].Data().(*ItemRow)
			if r == nil {
				return false
			}
			if l.components {
				return r.Component
			}
			// A classic row drags the same way: its text edit keeps the text before and undoes in one step.
			if v.sv == nil || (r.Kind != "item" && r.Kind != "use") {
				return false
			}
			pl := v.sv.byPath[r.Path]
			n := v.sv.nodeOf[pl]
			if n == nil || n == v.sv.node || v.ownFileOf(n) != v.rel() {
				return false
			}
			l.dragScene = r.Path
			l.dragLabel = r.Label
			return true
		},
		OnDone: func(g.Op) { l.dropPlace.hide(); l.dragScene, l.dragLabel = "", "" },
		Text: func() string {
			sel := l.tree.Selected()
			if len(sel) != 1 {
				return ""
			}
			r, _ := sel[0].Data().(*ItemRow)
			if r == nil {
				return ""
			}
			if l.components {
				if !r.Component {
					return ""
				}
				return componentDragPrefix + r.Path
			}
			if l.dragScene == "" {
				return ""
			}
			return sceneRowDragPrefix + l.dragScene
		},
	})
}

// dropSceneRow moves the dragged scene row to the row under the drop point and the zone of that
// row; a drop below the rows has no target and changes nothing.
func (v *Viewer) dropSceneRow(path string, x, y int) {
	l := &v.itemsUI
	if v.sv == nil {
		return
	}
	dragged := v.sv.nodeOf[v.sv.byPath[path]]
	row, _ := l.tree.CellAt(x, y)
	if dragged == nil || row == nil {
		return
	}
	r, _ := row.Data().(*ItemRow)
	if r == nil {
		return
	}
	b := row.Unwrap().GetBounds()
	v.moveSceneRow(dragged, v.sv.nodeOf[v.sv.byPath[r.Path]], editor.ZoneAt(y, int(b.Y), int(b.Height)))
}

// showScenePlace puts the placeholder where the scene row dragged over the Items tree would land.
func (v *Viewer) showScenePlace(x, y int) {
	l := &v.itemsUI
	if v.sv == nil {
		l.dropPlace.hide()
		return
	}
	row, _ := l.tree.CellAt(x, y)
	dragged := v.sv.nodeOf[v.sv.byPath[l.dragScene]]
	var r *ItemRow
	if row != nil {
		r, _ = row.Data().(*ItemRow)
	}
	var target *scene.Node
	if r != nil {
		target = v.sv.nodeOf[v.sv.byPath[r.Path]]
	}
	if dragged == nil || target == nil || v.ownFileOf(dragged) != v.rel() {
		l.dropPlace.hide()
		return
	}
	b := row.Unwrap().GetBounds()
	zone := editor.ZoneAt(y, int(b.Y), int(b.Height))
	_, _, rowNode, at, ok := sceneRowPlace(dragged, target, zone, v.sv.node)
	if !ok {
		l.dropPlace.hide()
		return
	}
	label := l.dragLabel
	if label == "" {
		label = dragged.Name
	}
	if zone == editor.DropInto {
		l.dropPlace.show(l.tree, row, v.openDropRow(row), label)
		return
	}
	var parent *g.Node
	if rowNode != nil {
		parent = v.itemRowOf(NodePath(v.sv.node, rowNode))
	}
	l.dropPlace.show(l.tree, parent, at, label)
}

// openDropRow loads and opens an Items row so a placeholder can sit under it; it returns the index
// after the last kid, not counting the placeholder already there.
func (v *Viewer) openDropRow(row *g.Node) int {
	l := &v.itemsUI
	if r, ok := row.Data().(*ItemRow); ok && r.Kids {
		if kids := row.Children(); len(kids) == 1 && kids[0].Data() == nil {
			l.syncing = true
			v.fillItemRow(row, r)
			l.syncing = false
		}
		l.open[r.Path] = true
	}
	row.SetExpanded(true)
	at := len(row.Children())
	if l.dropPlace.item != nil && !l.dropPlace.item.IsDisposed() && l.dropPlace.parent == row.Unwrap() {
		at--
	}
	return at
}

// takeComponentDrop puts the use of a dropped component where the pointer is; false for other text.
func (v *Viewer) takeComponentDrop(text string, x, y int) bool {
	if !strings.HasPrefix(text, componentDragPrefix) {
		return false
	}
	v.dropComponent(strings.TrimPrefix(text, componentDragPrefix), x, y)
	return true
}

// dropComponent is the canvas accepting a component dragged out of the browser: the use goes where the
// pointer was, and the new instance is selected.
func (v *Viewer) dropComponent(path string, x, y int) {
	v.dropComponentAt(path, v.dropPoint(x, y))
}

// dropComponentAt is dropComponent with the content point of the drop, nil when it cannot be known.
func (v *Viewer) dropComponentAt(path string, at *gfx.Point) {
	if v.componentOfPath(path) == nil || !v.ensureSceneElement() {
		return // a browser built for another library, or a document that cannot take a component
	}
	name := path
	if i := strings.LastIndexByte(name, '.'); i >= 0 {
		name = name[i+1:]
	}
	into, pos := v.sv.dropTarget(at)
	v.insertUseAt(into, "", path, name, pos)
}

// dropPoint is the content point of a view point of the canvas: where a drop put the pointer.
func (v *Viewer) dropPoint(x, y int) *gfx.Point {
	if v.view == nil || v.sv == nil {
		return nil
	}
	p := ViewToScene(v.view.Compositor().Camera(), gfx.Point{X: float64(x), Y: float64(y)})
	p.X -= v.sv.off.X
	p.Y -= v.sv.off.Y
	return &p
}
