//go:build darwin || linux || windows

package app

import (
	"math"
	"slices"
	"strconv"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/gfx"
	"github.com/haiodo/gowt/gfx/view"

	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/scene"
)

// scenePressPlan is what a press starts: a reorder of the selected flow kid, a move of the selected
// free item, or a selection. A reorder needs cur == hit so a selected container keeps moving.
func (v *Viewer) scenePressPlan(at gfx.Point, mods g.Mods, count int) (hit, move *scene.Placed, reorder *sceneReorder) {
	sv := v.sv
	_, cur := v.selectedScene()
	hit = sv.hitScene(at)
	if mods == (g.Mods{}) && count < 2 {
		if r := sv.reorderStart(hit); r != nil && cur == hit {
			return hit, nil, r
		}
	}
	// A press on the selected item moves it even under a child, so an item made of one instance
	// stays draggable; a node without a place moves the nearest ancestor, a second click enters it.
	zoom := 1.0
	if v.view != nil {
		zoom = v.view.Compositor().Camera().Zoom
	}
	if cur != nil && count < 2 && picksUp(cur, at, zoom) {
		move = sv.movable(cur)
		if move != nil {
			hit = move
		}
	}
	if hit != nil && move == nil {
		hit = sv.pick(hit, cur, count)
	}
	return hit, move, nil
}

// sceneEditAt is the node a double click at the content point at opens the title of: no node of a file
// this one mounts, and no part of an instance, which the use around it overrides instead.
func (v *Viewer) sceneEditAt(at gfx.Point, count int) (*scene.Placed, bool) {
	sv := v.sv
	if sv == nil || count < 2 {
		return nil, false
	}
	pl := sv.hitScene(at)
	n := sv.nodeOf[pl]
	if n == nil || v.ownFileOf(n) != v.rel() {
		return nil, false
	}
	if _, inst := sv.inst[pl]; inst {
		return nil, false
	}
	return pl, true
}

// picksUp reports whether a press at at grabs the selected pl: anywhere on its box, or on the frame
// drawn round it when it moves itself. A line one point high is under the pointer only at its frame.
func picksUp(pl *scene.Placed, at gfx.Point, zoom float64) bool {
	if pl.X <= at.X && at.X <= pl.X+pl.W && pl.Y <= at.Y && at.Y <= pl.Y+pl.H {
		return true
	}
	padding := selectorGrow / zoom
	return pl.Free && pl.X-padding <= at.X && at.X <= pl.X+pl.W+padding &&
		pl.Y-padding <= at.Y && at.Y <= pl.Y+pl.H+padding
}

// scenePointer selects with a click, moves a selected free item with a drag and pans elsewhere.
func (v *Viewer) scenePointer(p *view.Pointer) {
	sv := v.sv
	at := gfx.Point{X: p.Scene.X - sv.off.X, Y: p.Scene.Y - sv.off.Y}
	switch p.Kind {
	case view.PointerDown:
		if p.Button != 1 {
			return
		}
		// A link of a body is followed by a plain click; a modified one selects and pans as before.
		if p.Mods == (g.Mods{}) {
			if l, ok := sv.bodyLinkAt(at); ok {
				v.openBodyLink(l, at)
				return
			}
			// The second click on a written node opens its title, and the field takes the rest.
			if pl, ok := v.sceneEditAt(at, p.Count); ok {
				v.selectScene([]string{sv.pathOf[pl]})
				v.editSceneTitle(pl)
				return
			}
		}
		v.press = press{active: true, cam: v.view.Compositor().Camera(), pos: p.Pos, from: p.Pos}
		hit, move, reorder := v.scenePressPlan(at, p.Mods, p.Count)
		// A kid of a flow layout is dragged among its siblings: the press selects it, the drag writes the
		// order and no pan follows it. A second click goes into it.
		if reorder != nil {
			sv.reorder = reorder
			v.selectScene([]string{sv.pathOf[hit]})
			v.view.SetCursor(view.CursorGrabbing)
			return
		}
		// Ctrl draws a link, as Swift does: the line leaves the item under the pointer and the item it is
		// released on is the other end.
		if p.Mods.Ctrl && sv.linkable(hit) {
			sv.lineFrom, sv.lineTarget = hit, nil
			sv.line = &[2]gfx.Point{sv.contentToGfx(plCentre(hit)), sv.contentToGfx(at)}
			v.press = press{active: true, cam: v.view.Compositor().Camera(), pos: p.Pos, from: p.Pos}
			v.view.SetCursor(view.CursorCrosshair)
			v.drawSceneOverlay()
			return
		}
		switch {
		case move != nil:
			sv.drag = sceneDrag{pl: move, from: at, ox: move.X, oy: move.Y}
		case hit != nil:
			v.selectScene([]string{sv.pathOf[hit]})
			v.press.pan = true
		default:
			if len(v.selNodes) > 0 {
				v.selectScene(nil)
			}
			v.press.pan = true
		}
		if v.press.pan {
			v.view.SetCursor(view.CursorGrabbing)
		}
	case view.PointerMove:
		if !v.press.active || !p.Drag {
			// A hover: the hand says the text under it is a link, and the arrow says it is not.
			if _, ok := sv.bodyLinkAt(at); ok {
				v.view.SetCursor(view.CursorHand)
			} else {
				v.view.SetCursor(view.CursorArrow)
			}
			return
		}
		if sv.lineFrom != nil {
			sv.line = &[2]gfx.Point{sv.contentToGfx(plCentre(sv.lineFrom)), sv.contentToGfx(at)}
			sv.lineTarget = nil
			if t := sv.hitScene(at); sv.linkable(t) && t != sv.lineFrom && t.Parent == sv.lineFrom.Parent {
				sv.lineTarget = t
			}
			v.drawSceneOverlay()
			return
		}
		if r := sv.reorder; r != nil {
			r.index = reorderIndex(r.sibs, at, r.vert)
			r.moved = r.moved || math.Abs(p.Pos.X-v.press.pos.X)+math.Abs(p.Pos.Y-v.press.pos.Y) >= 1
			v.drawSceneOverlay()
			return
		}
		if v.press.pan {
			v.panView(p.Pos.X-v.press.pos.X, p.Pos.Y-v.press.pos.Y)
			v.press.pos = p.Pos
			return
		}
		if d := &sv.drag; d.pl != nil {
			dx, dy := at.X-d.from.X, at.Y-d.from.Y
			d.moved = d.moved || math.Abs(dx)+math.Abs(dy) >= 1
			pl := d.pl
			v.scene.Update(func(tx *gfx.Tx) {
				if sv.screen.MoveItem(tx, pl, d.ox+dx, d.oy+dy) {
					sv.moved = true
				}
			})
			v.drawSceneOverlay()
		}
	case view.PointerUp, view.PointerCancel:
		if !v.press.active {
			return
		}
		v.press = press{}
		v.view.SetCursor(view.CursorArrow)
		if from := sv.lineFrom; from != nil {
			to := sv.lineTarget
			sv.lineFrom, sv.lineTarget, sv.line = nil, nil, nil
			v.drawSceneOverlay()
			if p.Kind != view.PointerCancel && to != nil {
				v.insertSceneLink(from, to)
			}
			return
		}
		if r := sv.reorder; r != nil {
			sv.reorder = nil
			v.drawSceneOverlay()
			if p.Kind != view.PointerCancel && r.moved {
				v.reorderSceneNode(r)
			}
			return
		}
		d := sv.drag
		sv.drag = sceneDrag{}
		if d.pl == nil || !d.moved {
			return
		}
		if p.Kind == view.PointerCancel {
			v.realize()
			return
		}
		v.moveSceneNode(d.pl, at.X-d.from.X, at.Y-d.from.Y)
	}
}

// sceneRightClick selects the node under a right click when it is not selected, so the menu acts on it.
func (v *Viewer) sceneRightClick(at gfx.Point) {
	if !v.sceneMode() {
		return
	}
	hit := v.sv.hitScene(gfx.Point{X: at.X - v.sv.off.X, Y: at.Y - v.sv.off.Y})
	if hit == nil {
		return
	}
	_, cur := v.selectedScene()
	p := v.sv.pathOf[v.sv.pick(hit, cur, 1)]
	if !slices.Contains(v.selNodes, p) {
		v.selectScene([]string{p})
	}
}

// moveSceneNode writes the new pos of an item dragged by dx, dy (pos is y up, the canvas y down).
func (v *Viewer) moveSceneNode(pl *scene.Placed, dx, dy float64) {
	x, y := 0.0, 0.0
	if pr := pl.Prop("pos"); pr != nil {
		vals := pr.Values()
		if len(vals) == 2 {
			x, y = parseNum(vals[0]), parseNum(vals[1])
		}
	}
	nx, ny := math.Round(x+dx), math.Round(y-dy)
	if ref, ok := v.sv.inst[pl]; ok {
		v.setInstProp(ref, "pos", numText(nx), numText(ny))
		return
	}
	if e, ok := SetPropEdit(v.fileText(v.ownFileOf(pl.Src)), pl.Src, "pos", numText(nx), numText(ny)); ok {
		v.sceneEditIn(v.ownFileOf(pl.Src), pl.Src, e)
	}
}

// reorderStart is the reorder a press on pl starts: only a kid of a flow layout of this file
// changes places among its siblings, not one placed by pos and not a part of an instance.
func (sv *sceneView) reorderStart(pl *scene.Placed) *sceneReorder {
	if pl == nil || pl.Free || pl.Parent == nil || pl.Gfx == nil {
		return nil
	}
	n, parent := sv.nodeOf[pl], sv.nodeOf[pl.Parent]
	if n == nil || parent == nil || parent.Kind != scene.KItem || n.Pos.File != parent.Pos.File {
		return nil
	}
	if _, inst := sv.inst[pl]; inst {
		return nil
	}
	var sibs []*scene.Placed
	for _, k := range editor.SceneKids(parent) {
		if k != n {
			sibs = append(sibs, sv.byNode[k])
		}
	}
	if len(sibs) == 0 {
		return nil // no sibling to change places with: the press pans as before
	}
	r := &sceneReorder{pl: pl, parent: pl.Parent, sibs: sibs}
	if p := ownProp(parent, "auto-layout"); p != nil {
		vals := p.Values()
		r.vert = len(vals) > 0 && vals[0] == "column"
	}
	return r
}

// reorderIndex is where a kid dropped at p lands among sibs: how many of their boxes the pointer
// has passed, by the middle along the flow of the parent.
func reorderIndex(sibs []*scene.Placed, p gfx.Point, vert bool) int {
	n := 0
	for _, s := range sibs {
		if s == nil {
			continue
		}
		if vert && p.Y > s.Y+s.H/2 || !vert && p.X > s.X+s.W/2 {
			n++
		}
	}
	return n
}

// reorderSceneNode writes the order a reorder drag asks for, as one edit and one undo step.
func (v *Viewer) reorderSceneNode(r *sceneReorder) {
	n, parent := v.sv.nodeOf[r.pl], v.sv.nodeOf[r.parent]
	e, at, ok := MoveNodeToEdit(v.fileText(v.ownFileOf(n)), n, parent, r.index)
	if !ok || !v.sceneEditIn(v.ownFileOf(n), n, e) {
		return
	}
	v.selectMoved(at)
}

// setInstProp writes a property of a part of a component as an at override in the use around it; the
// component and the other instances stay as they are.
func (v *Viewer) setInstProp(ref instRef, name string, args ...string) bool {
	if ref.at == "" {
		v.setBanner("Not applied: the item has no unique name inside the instance, edit it in the use")
		return false
	}
	e, ok := AtPropEdit(v.fileText(v.ownFileOf(ref.use)), ref.use, ref.at, name, args...)
	return ok && v.sceneEditIn(v.ownFileOf(ref.use), ref.use, e)
}

// linkable reports whether a link can end at pl: only an item written in the element can, not a part of a
// component and not the box of the element itself.
func (sv *sceneView) linkable(pl *scene.Placed) bool {
	if pl == nil || pl.W <= 0 || pl.H <= 0 {
		return false
	}
	n := sv.nodeOf[pl]
	return n != nil && n.Kind == scene.KItem
}

// contentToGfx puts a point of the content where the selection picture expects it, which is the gfx scene
// and carries the offset of the padding.
func (sv *sceneView) contentToGfx(p gfx.Point) gfx.Point {
	return gfx.Point{X: p.X + sv.off.X, Y: p.Y + sv.off.Y}
}

// insertSceneLink writes a link from one item to the other, in the item that holds both of them: the file
// takes `link A B`, and the indexes only when a name is written twice among the children of that item.
func (v *Viewer) insertSceneLink(from, to *scene.Placed) {
	sv := v.sv
	a, b := sv.nodeOf[from], sv.nodeOf[to]
	if a == nil || b == nil || a.Parent == nil || a.Parent != b.Parent {
		return
	}
	owner := a.Parent
	cmd := CommandText("link", a.Name, b.Name)
	if i, j, ok := linkIndexes(owner, a, b); ok {
		cmd += " { " + CommandText("source-index", strconv.Itoa(i)) + "; " +
			CommandText("target-index", strconv.Itoa(j)) + " }"
	}
	v.insertAndSelect(owner, cmd, cmd)
}

// linkIndexes are the indexes a link carries when a name is written more than once among the children of
// owner: the place of a and of b among the children of that name. False when both names are unique there.
func linkIndexes(owner, a, b *scene.Node) (int, int, bool) {
	same := func(name string) []*scene.Node {
		var out []*scene.Node
		for _, c := range owner.Content {
			if c.Kind == scene.KItem && c.Key == name {
				out = append(out, c)
			}
		}
		return out
	}
	as, bs := same(a.Key), same(b.Key)
	if len(as) < 2 && len(bs) < 2 {
		return 0, 0, false
	}
	return slices.Index(as, a), slices.Index(bs, b), true
}
