//go:build darwin || linux || windows

package app

import (
	"math"

	"github.com/haiodo/gowt/gfx"

	"github.com/haiodo/tenniarb/go/classic"
	"github.com/haiodo/tenniarb/go/geometry"
	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

// previewClassic draws what the session previews in a classic diagram: the dragged items where the drop
// will write them, the rubber band, and the line of a link being drawn.
func (v *Viewer) previewClassic() {
	sv := v.sv
	sv.band, sv.line = nil, nil
	if v.session == nil {
		return
	}
	if b := v.session.Band(); b != nil {
		r := v.smap.RectToGfx(*b)
		sv.band = &r
		return
	}
	if v.session.DrawingLine() {
		if a, b, ok := v.linePreview(); ok {
			sv.line = &[2]gfx.Point{a, b}
		}
		return
	}
	if v.dragAt == v.press.scene {
		return
	}
	v.scene.Update(func(tx *gfx.Tx) { v.dragPreview(v.press.scene, v.dragAt, tx) })
}

// linePreview is the line a link is drawn along, in gfx scene coordinates: from the edge of the source box
// to the edge of the item under the pointer, or to the pointer itself.
func (v *Viewer) linePreview() (gfx.Point, gfx.Point, bool) {
	sel := v.session.Selection()
	if len(sel) == 0 {
		return gfx.Point{}, gfx.Point{}, false
	}
	from, ok := v.drawnRect(sel[0])
	if !ok {
		return gfx.Point{}, gfx.Point{}, false
	}
	mid := gfx.Point{X: from.Min.X + from.W()/2, Y: from.Min.Y + from.H()/2}
	end := v.smap.ToGfx(geometry.Point{X: v.dragAt.X, Y: v.dragAt.Y})
	var target gfx.Rect
	if t := v.session.LineTarget(); t != nil {
		if r, ok := v.drawnRect(t); ok {
			target = r
			end = gfx.Point{X: r.Min.X + r.W()/2, Y: r.Min.Y + r.H()/2}
		}
	}
	if p, ok := crossBoxPoint(mid, end, from); ok {
		mid = p
	}
	if target.W() > 0 {
		if p, ok := crossBoxPoint(mid, end, target); ok {
			end = p
		}
	}
	return mid, end, true
}

// crossBoxPoint is where the segment mid-end leaves the box: the nearest edge crossing, and false when the
// segment does not meet it.
func crossBoxPoint(mid, end gfx.Point, r gfx.Rect) (gfx.Point, bool) {
	edges := [4][2]gfx.Point{
		{{X: r.Min.X, Y: r.Min.Y}, {X: r.Max.X, Y: r.Min.Y}},
		{{X: r.Min.X, Y: r.Min.Y}, {X: r.Min.X, Y: r.Max.Y}},
		{{X: r.Min.X, Y: r.Max.Y}, {X: r.Max.X, Y: r.Max.Y}},
		{{X: r.Max.X, Y: r.Min.Y}, {X: r.Max.X, Y: r.Max.Y}},
	}
	for _, e := range edges {
		if p, ok := crossSegments(mid, end, e[0], e[1]); ok {
			return p, true
		}
	}
	return gfx.Point{}, false
}

// crossSegments is the point where two segments meet, false when they do not.
func crossSegments(a, b, c, d gfx.Point) (gfx.Point, bool) {
	rx, ry := b.X-a.X, b.Y-a.Y
	sx, sy := d.X-c.X, d.Y-c.Y
	den := rx*sy - ry*sx
	if den == 0 {
		return gfx.Point{}, false
	}
	t := ((c.X-a.X)*sy - (c.Y-a.Y)*sx) / den
	u := ((c.X-a.X)*ry - (c.Y-a.Y)*rx) / den
	if t < 0 || t > 1 || u < 0 || u > 1 {
		return gfx.Point{}, false
	}
	return gfx.Point{X: a.X + t*rx, Y: a.Y + t*ry}, true
}

// dragPreview moves the drawn items or a lone link's control point by the pointer from to to, both in
// session coordinates: each lands where the drop rounds it, so the commit writes the picture there.
func (v *Viewer) dragPreview(from, to geometry.Point, tx *gfx.Tx) {
	sv := v.sv
	items := v.sessionItems()
	dx, dy := to.X-from.X, to.Y-from.Y
	if len(items) == 1 && items[0].IsLink() {
		// Only a lone link joins the drag: the drop adds the pointer to its pos, so the control point
		// moves by the rounded delta with the scene's y.
		link := items[0]
		x := dragRound(link.X+dx) - link.X
		y := dragRound(link.Y+dy) - link.Y
		if sv.screen.MoveLink(tx, sv.classicLinks[link], x, -y) {
			sv.moved = true
		}
		return
	}
	if sv.dragBase == nil {
		// The drawn place of an item moves with the pointer, so the start is kept once per press.
		sv.dragBase = map[*scene.Placed]gfx.Point{}
		for _, it := range items {
			if pl := v.classicPlaced(it); pl != nil {
				sv.dragBase[pl] = gfx.Point{X: pl.X, Y: pl.Y}
			}
		}
	}
	for _, it := range items {
		if it.Kind != model.ItemKindItem {
			continue
		}
		pl := v.classicPlaced(it)
		if pl == nil || pl.Gfx == nil {
			continue
		}
		base := sv.dragBase[pl]
		x, y := dragRound(it.X+dx), dragRound(it.Y+dy)
		if sv.screen.MoveItem(tx, pl, base.X+x-it.X, base.Y-(y-it.Y)) {
			sv.moved = true
		}
	}
}

// dragRound is the editor's roundCoord: the preview must land on the position the drop commits.
func dragRound(v float64) float64 { return math.Round(v*100) / 100 }

// classicPlaced is where the scene draws the classic item it of the element on the canvas.
func (v *Viewer) classicPlaced(it *model.DiagramItem) *scene.Placed {
	if v.sv == nil || v.state.Current == nil {
		return nil
	}
	for _, pl := range v.sv.byPath {
		if pl.Src != nil && classicItemAt(v.state.Current, pl.Src) == it {
			return pl
		}
	}
	return nil
}

// classicItemAt is the model item of a drawn classic item: both keep file order, so the n-th drawn item
// of its parent is the n-th item of the element, a mounted element's file included.
func classicItemAt(e *model.Element, n *scene.Node) *model.DiagramItem { return classic.ItemAt(e, n) }

// classicLinkAt is the model link of a drawn classic link, told from the two ends it joins.
func classicLinkAt(e *model.Element, n *scene.Node) *model.DiagramItem { return classic.LinkAt(e, n) }

// classicNamed is where the scene draws the classic item with the model name name, the way a comment or a
// mark names an item.
func (v *Viewer) classicNamed(name string) *scene.Placed {
	if v.state.Current == nil {
		return nil
	}
	for _, it := range v.state.Current.Items {
		if it.Name == name && !it.IsLink() {
			return v.classicPlaced(it)
		}
	}
	return nil
}

// selectedScene is the first selected scene node and where it is drawn (nil when not drawn). A part of
// a component has no node of its own: nil and where it is drawn, see selectedInst.
func (v *Viewer) selectedScene() (*scene.Node, *scene.Placed) {
	if !v.sceneMode() || len(v.selNodes) == 0 {
		return nil, nil
	}
	if _, ok := v.selectedInst(); ok {
		return nil, v.sv.byPath[v.selNodes[0]]
	}
	n := NodeAt(v.sv.node, v.selNodes[0])
	if n == nil {
		return nil, nil
	}
	return n, v.sv.byNode[n]
}

// selectedInst is the first selected node when it is a part of a component.
func (v *Viewer) selectedInst() (instRef, bool) {
	if !v.sceneMode() || len(v.selNodes) == 0 {
		return instRef{}, false
	}
	pl := v.sv.byPath[v.selNodes[0]]
	ref, ok := v.sv.inst[pl]
	return ref, pl != nil && ok
}

// shownNode is the node the inspector describes: the selected one, for a part of a component the node it
// is drawn from.
func (v *Viewer) shownNode() *scene.Node {
	n, pl := v.selectedScene()
	if n == nil && pl != nil {
		return pl.Src
	}
	return n
}

// goToComponent shows the element that defines the component the selected use takes: the library is a
// mount of this document or of its entry, so the window moves to it instead of opening it on its own.
func (v *Viewer) goToComponent() { v.goToComponentNode(v.shownNode()) }

// goToComponentNode is goToComponent for a node taken from a row of the Items tree, which the canvas
// selection need not follow.
func (v *Viewer) goToComponentNode(n *scene.Node) {
	if n == nil || n.Kind != scene.KUse || v.stree == nil {
		return
	}
	comp, err := v.stree.Resolve(n.Parent, n.Path)
	if err != nil {
		v.setBanner(err.Error())
		return
	}
	if comp == nil || comp.Pos.File == "" {
		v.setBanner("the component " + n.Path + " has no file of its own")
		return
	}
	w := v
	if !w.showMount(comp.Pos.File) {
		// The library is mounted above this document, by the entry it was opened in: the window of the file
		// that writes the mounting element is the one that shows the component.
		if w = v.mountWindow(comp.Pos.File); w == nil || !w.showMount(comp.Pos.File) {
			v.setBanner("the component is in " + comp.Pos.File + ", which this document does not mount")
			return
		}
		w.raise()
		v.sh.active = w
	}
	if c := w.componentNode(comp); c != nil {
		w.selectComponent(c)
	}
}

// componentNode is comp as the tree of this window has it: the trees share the files, not the nodes, so the
// component is found by the place its name is written.
func (v *Viewer) componentNode(comp *scene.Node) *scene.Node {
	if v.stree == nil {
		return nil
	}
	return v.stree.NodeNamedAt(comp.Pos.File, comp.NameArg.Start)
}

// selectComponent selects the node a component is defined in, once the window shows the element that
// mounts its file, and scrolls it into view.
func (v *Viewer) selectComponent(comp *scene.Node) {
	if v.sv == nil || comp == nil {
		return
	}
	for path, pl := range v.sv.byPath {
		if pl.Src == comp {
			v.selectScene([]string{path})
			v.revealScene()
			return
		}
	}
}

// editingPath is the path of the item whose text is being edited, so its frame turns green as Swift's
// SelectorBox does.
func (v *Viewer) editingPath() string {
	if v.session == nil || v.sv == nil {
		return ""
	}
	it := v.session.Editing()
	if it == nil {
		return ""
	}
	for p, pl := range v.sv.byPath {
		if pl.Src != nil && classicItemAt(v.state.Current, pl.Src) == it {
			return p
		}
	}
	return ""
}

// dropStaleSelection forgets the selected paths that name nothing after a change.
func (v *Viewer) dropStaleSelection() {
	kept := v.selNodes[:0:0]
	for _, p := range v.selNodes {
		if NodeAt(v.sv.node, p) != nil || v.sv.byPath[p] != nil {
			kept = append(kept, p)
		}
	}
	v.selNodes = kept
}

// The selector frame of the Swift app (SelectorBox): the box of the item grown by 5 points, rounded by 9,
// stroked by a dash of 5 on and 5 off with a glow of its own colour. Blue, or green over the item that is
// being edited.
const (
	selectorGrow  = 5
	selectorRound = 9
	selectorBlur  = 5
)

var (
	selectorBlue  = gfx.RGB(0, 0, 255)
	selectorGreen = gfx.RGB(0, 255, 0)
)

// selectorPath is the rounded rectangle of Swift's SelectorBox, its arcs the addArc of the corners.
func selectorPath(r gfx.Rect, radius float64) *gfx.Path {
	radius = math.Min(radius, math.Min(r.W(), r.H())/2)
	p := &gfx.Path{}
	p.MoveTo((r.Min.X+r.Max.X)/2, r.Min.Y)
	p.ArcTo(r.Max.X, r.Min.Y, r.Max.X, r.Max.Y, radius)
	p.ArcTo(r.Max.X, r.Max.Y, r.Min.X, r.Max.Y, radius)
	p.ArcTo(r.Min.X, r.Max.Y, r.Min.X, r.Min.Y, radius)
	p.ArcTo(r.Min.X, r.Min.Y, r.Max.X, r.Min.Y, radius)
	p.Close()
	return p
}

// selectorStroke is the dashed glow of the selector frame, the one of Swift's SelectorBox.draw.
func selectorStroke(r *gfx.Recorder, path *gfx.Path, color gfx.Color, scale float64) {
	r.StrokeShadowPath(path, gfx.StrokeStyle{Width: scale, MiterLimit: 10, Dash: []float64{5 * scale, 5 * scale}, DashPhase: 5 * scale},
		color, gfx.Shadow{Blur: selectorBlur, Color: color, Screen: true})
}

// selectionPicture records the frames of the selected paths in the gfx scene, so a pan moves them
// with the content. green is the path of the item being edited; the lines of a drag come after.
func (sv *sceneView) selectionPicture(sel []string, green string, links ...*gfx.Path) *gfx.Picture {
	r := gfx.NewRecorder()
	scale := sv.selectionScale
	if scale <= 0 {
		scale = 1
	}
	for _, p := range sel {
		pl := sv.byPath[p]
		if pl == nil {
			continue
		}
		c := selectorBlue
		if p == green {
			c = selectorGreen
		}
		grow := selectorGrow * scale
		box := gfx.R(pl.X+sv.off.X-grow, pl.Y+sv.off.Y-grow, pl.W+2*grow, pl.H+2*grow)
		selectorStroke(r, selectorPath(box, selectorRound*scale), c, scale)
	}
	for _, path := range links {
		selectorStroke(r, path, selectorBlue, scale)
	}
	if sv.band != nil {
		selectorStroke(r, selectorPath(*sv.band, 0), selectorBlue, scale)
	}
	if sv.handles != nil {
		color := gfx.RGB(153, 153, 153)
		if sv.handleDark {
			color = gfx.RGB(176, 176, 176)
		}
		for i, p := range resizeHandleCenters(*sv.handles, 1/scale) {
			c := color
			if sv.handleHover == i+1 {
				c = gfx.RGB(85, 85, 85)
				if sv.handleDark {
					c = gfx.RGB(128, 128, 128)
				}
			}
			s := sv.handleSize
			width := 1.5 * scale
			half := (s - width) / 2
			sx, sy := -1.0, -1.0
			if i == 1 || i == 2 {
				sx = 1
			}
			if i == 2 || i == 3 {
				sy = 1
			}
			path := &gfx.Path{}
			path.MoveTo(p.X-sx*half, p.Y+sy*half)
			path.LineTo(p.X+sx*half, p.Y+sy*half)
			path.LineTo(p.X+sx*half, p.Y-sy*half)
			r.StrokePath(path, gfx.StrokeStyle{Width: width, MiterLimit: 10}, c)
		}
		if sv.resizeLabel != "" {
			font := gfx.Font{Size: sv.handleSize * 1.5}
			metrics := gfx.DefaultMeasurer.MeasureText(sv.resizeLabel, font)
			pad := sv.handleSize / 4
			x, y := sv.resizeLabelAt.X, sv.resizeLabelAt.Y
			r.FillRRect(gfx.R(x-pad, y-metrics.Ascent-pad, metrics.Width+2*pad, metrics.Ascent+metrics.Descent+2*pad), pad, gfx.RGB(255, 255, 255))
			r.Text(sv.resizeLabel, x, y, font, selectorBlue)
		}
	}
	if p, ok := sv.reorderLine(); ok {
		path := &gfx.Path{}
		path.MoveTo(p[0].X, p[0].Y)
		path.LineTo(p[1].X, p[1].Y)
		r.StrokePath(path, gfx.StrokeStyle{Width: 2 * scale, MiterLimit: 10}, selectorBlue)
	}
	if sv.line != nil {
		p := &gfx.Path{}
		p.MoveTo(sv.line[0].X, sv.line[0].Y)
		p.LineTo(sv.line[1].X, sv.line[1].Y)
		r.StrokeShadowPath(p, gfx.StrokeStyle{Width: scale, MiterLimit: 10}, selectorBlue,
			gfx.Shadow{Blur: selectorBlur, Color: selectorBlue, Screen: true})
	}
	if sv.drawHintAt != nil {
		label := "Drag on canvas to draw a rectangle - Esc to cancel"
		font := gfx.Font{Size: 12 * scale}
		m := gfx.DefaultMeasurer.MeasureText(label, font)
		pad := 4 * scale
		x, y := sv.drawHintAt.X, sv.drawHintAt.Y
		r.FillRRect(gfx.R(x-pad, y-m.Ascent-pad, m.Width+2*pad, m.Ascent+m.Descent+2*pad), pad, gfx.RGB(255, 255, 255))
		r.Text(label, x, y, font, selectorBlue)
	}
	return r.Finish()
}

// reorderLine is where the kid of a reorder drag lands: a line across the flow of its parent, in
// the coordinates of the gfx scene. False before the pointer moved or when no sibling has a box.
func (sv *sceneView) reorderLine() ([2]gfx.Point, bool) {
	r := sv.reorder
	if r == nil || !r.moved || r.parent == nil {
		return [2]gfx.Point{}, false
	}
	// the leading edge of the sibling at the index, else the trailing edge of the last one before it
	at, found := 0.0, false
	for i, s := range r.sibs {
		if s == nil || s.W <= 0 || s.H <= 0 {
			continue
		}
		if i >= r.index {
			at, found = s.Y, true
			if !r.vert {
				at = s.X
			}
			break
		}
		at, found = s.Y+s.H, true
		if !r.vert {
			at = s.X + s.W
		}
	}
	if !found {
		return [2]gfx.Point{}, false
	}
	par := r.parent
	if r.vert {
		x := par.X + sv.off.X
		return [2]gfx.Point{{X: x, Y: at + sv.off.Y}, {X: x + par.W, Y: at + sv.off.Y}}, true
	}
	y := par.Y + sv.off.Y
	return [2]gfx.Point{{X: at + sv.off.X, Y: y}, {X: at + sv.off.X, Y: y + par.H}}, true
}
