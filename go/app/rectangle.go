//go:build darwin || linux || windows

package app

import (
	"math"
	"slices"
	"strings"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/gfx"
	"github.com/haiodo/gowt/gfx/view"
	"github.com/haiodo/tenniarb/go/scene"
)

type rectangleResize struct {
	active, moved    bool
	start, startView gfx.Point
	corner, opposite gfx.Point
	pl               *scene.Placed
	original         *sceneView
	preview          *sceneView
}

type resizeProp struct {
	name string
	args []string
}

const (
	resizeHandleSize = 8.0
	resizeHandleGap  = 2.0
	resizeHandleHit  = 7.0
)

func rectangleCorners(r gfx.Rect) [4]gfx.Point {
	return [4]gfx.Point{r.Min, {X: r.Max.X, Y: r.Min.Y}, r.Max, {X: r.Min.X, Y: r.Max.Y}}
}

func resizeHandleCenters(r gfx.Rect, zoom float64) [4]gfx.Point {
	d := (selectorGrow + resizeHandleGap + resizeHandleSize/2) / zoom
	return rectangleCorners(gfx.R(r.Min.X-d, r.Min.Y-d, r.W()+2*d, r.H()+2*d))
}

func (v *Viewer) resizableSelection() *scene.Placed {
	if v.session == nil || v.session.Readonly() || v.sv == nil {
		return nil
	}
	paths := v.canvasSelection()
	if len(paths) != 1 {
		return nil
	}
	pl := v.sv.byPath[paths[0]]
	if pl == nil || pl.W <= 0 || pl.H <= 0 {
		return nil
	}
	if v.sceneMode() {
		n := v.sv.nodeOf[pl]
		_, instance := v.sv.inst[pl]
		if n == nil || n.Kind != scene.KItem || instance || v.ownFileOf(n) != v.rel() {
			return nil
		}
	}
	for p := pl; p != nil; p = p.Parent {
		if p.Prop("rotate") != nil {
			return nil
		}
	}
	return pl
}

func (v *Viewer) resizePointer(p *view.Pointer) bool {
	d := &v.resizeRect
	if !d.active {
		if p.Kind != view.PointerDown || p.Button != 1 || p.Mods != (g.Mods{}) {
			return false
		}
		pl := v.resizableSelection()
		if pl == nil {
			return false
		}
		r := gfx.R(pl.X+v.sv.off.X, pl.Y+v.sv.off.Y, pl.W, pl.H)
		corners := rectangleCorners(r)
		zoom := v.view.Compositor().Camera().Zoom
		for i, handle := range resizeHandleCenters(r, zoom) {
			if math.Hypot(p.Scene.X-handle.X, p.Scene.Y-handle.Y)*zoom <= resizeHandleHit {
				*d = rectangleResize{active: true, start: p.Scene, startView: p.Pos, corner: corners[i], opposite: corners[(i+2)%4], pl: pl, original: v.sv}
				return true
			}
		}
		return false
	}
	corner := gfx.Point{X: d.corner.X + p.Scene.X - d.start.X, Y: d.corner.Y + p.Scene.Y - d.start.Y}
	r := rectangleBounds(d.opposite, corner)
	switch p.Kind {
	case view.PointerMove:
		if p.Drag && (d.moved || math.Hypot(p.Pos.X-d.startView.X, p.Pos.Y-d.startView.Y) >= 3) {
			d.moved = true
			v.previewResize(r)
		}
	case view.PointerUp, view.PointerCancel:
		moved, pl := d.moved, d.pl
		v.restoreResizePreview()
		*d = rectangleResize{}
		v.drawSceneOverlay()
		if p.Kind == view.PointerCancel || !moved || r.W() <= 0 || r.H() <= 0 {
			return true
		}
		widthChanged := math.Abs(r.W()-pl.W) > 0.0001
		heightChanged := math.Abs(r.H()-pl.H) > 0.0001
		if !v.sceneMode() {
			v.session.ResizeRectangle(v.smap.RectToScene(r), widthChanged, heightChanged)
		} else {
			v.resizeSceneRectangle(pl, r, widthChanged, heightChanged)
		}
	}
	return true
}

func (v *Viewer) previewResize(r gfx.Rect) {
	d := &v.resizeRect
	original, pl := d.original, d.pl
	width, height := r.W(), r.H()
	if width <= 0 || height <= 0 {
		return
	}
	preview := &scene.ResizePreview{Node: pl.Src}
	if math.Abs(width-pl.W) > 0.0001 {
		preview.Width = &width
	}
	if math.Abs(height-pl.H) > 0.0001 {
		preview.Height = &height
	}
	if original.classic || pl.Free {
		x, y := r.Min.X-original.off.X, original.off.Y-r.Min.Y
		if !original.classic && pl.Parent != nil && pl.Parent != original.placed {
			x -= pl.Parent.X
			y += pl.Parent.Y
		}
		preview.X, preview.Y = &x, &y
	}
	sv := newSceneView(original.el, original.node)
	sv.classic = original.classic
	opts := v.sceneOptions(original.el)
	opts.ResizePreview = preview
	var err error
	v.scene.Update(func(tx *gfx.Tx) {
		if d.preview != nil {
			tx.Remove(d.preview.root)
		} else {
			tx.Remove(original.root)
		}
		sv.root = gfx.NewNode(1)
		tx.Add(nil, sv.root)
		sv.screen, err = v.stree.BuildElement(tx, sv.root, sv.node, opts)
		if err != nil {
			tx.Remove(sv.root)
			tx.Add(nil, original.root)
			return
		}
		sv.placed = sv.screen.Placed()
		sv.off = original.off
		tx.Move(sv.root, sv.off.X, sv.off.Y)
	})
	if err != nil {
		d.preview = nil
		v.sv = original
		v.syncMap(original)
		*d = rectangleResize{}
		v.setBanner(err.Error())
		v.drawSceneOverlay()
		return
	}
	sv.index(sv.placed)
	if placed := sv.byNode[pl.Src]; placed != nil {
		sv.resizeLabel = numText(placed.W) + " x " + numText(placed.H)
	}
	d.preview = sv
	v.sv = sv
	v.syncMap(sv)
	v.drawSceneOverlay()
}

func (v *Viewer) restoreResizePreview() {
	d := &v.resizeRect
	if d.preview == nil || d.original == nil {
		return
	}
	v.scene.Update(func(tx *gfx.Tx) {
		tx.Remove(d.preview.root)
		tx.Add(nil, d.original.root)
	})
	v.sv = d.original
	v.syncMap(v.sv)
	d.preview = nil
}

func (v *Viewer) resizeSceneRectangle(pl *scene.Placed, r gfx.Rect, widthChanged, heightChanged bool) {
	n := v.sv.nodeOf[pl]
	if n == nil {
		return
	}
	x, y := r.Min.X-v.sv.off.X, v.sv.off.Y-r.Min.Y
	if pl.Parent != nil && pl.Parent != v.sv.placed {
		x -= pl.Parent.X
		y += pl.Parent.Y
	}
	file := v.ownFileOf(n)
	text := v.fileText(file)
	var values []resizeProp
	if pl.Free && (math.Abs(r.Min.X-(pl.X+v.sv.off.X)) > 0.0001 || math.Abs(r.Min.Y-(pl.Y+v.sv.off.Y)) > 0.0001) {
		values = append(values, resizeProp{"pos", []string{numText(x), numText(y)}})
	}
	if widthChanged {
		values = append(values, resizeProp{"width", []string{numText(r.W())}})
	}
	if heightChanged {
		values = append(values, resizeProp{"height", []string{numText(r.H())}})
	}
	if len(values) == 0 {
		return
	}
	var edits []TextEdit
	var missing []string
	for _, value := range values {
		if ownProp(n, value.name) == nil {
			missing = append(missing, CommandText(value.name, value.args...))
			continue
		}
		e, _ := SetPropEdit(text, n, value.name, value.args...)
		edits = append(edits, e)
	}
	if len(missing) > 0 {
		edits = append(edits, InsertEdit(text, n, strings.Join(missing, "; ")))
	}
	slices.SortFunc(edits, func(a, b TextEdit) int { return b.Start - a.Start })
	body := text[n.Range.Start:n.Range.End]
	for _, e := range edits {
		a, b := e.Start-n.Range.Start, e.End-n.Range.Start
		if a < 0 || b > len(body) || a > b {
			return
		}
		body = body[:a] + e.New + body[b:]
	}
	v.sceneEditIn(file, n, TextEdit{Start: n.Range.Start, End: n.Range.End, New: body})
}

func (v *Viewer) startRectangle() {
	if v.rectMode {
		v.cancelRectangle()
		return
	}
	if v.session == nil || v.session.Readonly() || v.sv == nil || v.view == nil {
		return
	}
	if v.cm.mode {
		v.setCommentMode(false)
	}
	if !v.sceneMode() {
		v.creationTarget()
	}
	v.rectMode = true
	v.view.SetCursor(view.CursorCrosshair)
	v.view.Canvas().Unwrap().SetFocus()
	v.drawSceneOverlay()
	v.toolbar()
}

func (v *Viewer) cancelRectangle() {
	active := v.rectMode
	v.rectMode, v.rectDrawing = false, false
	if v.sv != nil {
		v.sv.band = nil
	}
	v.drawSceneOverlay()
	if v.view != nil {
		v.view.SetCursor(view.CursorArrow)
	}
	if active {
		v.toolbar()
	}
}

func rectangleBounds(a, b gfx.Point) gfx.Rect {
	return gfx.R(math.Min(a.X, b.X), math.Min(a.Y, b.Y), math.Abs(b.X-a.X), math.Abs(b.Y-a.Y))
}

func (v *Viewer) rectanglePointer(p *view.Pointer) bool {
	if !v.rectMode {
		return false
	}
	if v.sv == nil || v.view == nil {
		v.cancelRectangle()
		return true
	}
	switch p.Kind {
	case view.PointerDown:
		if p.Button != 1 {
			return true
		}
		if !v.sceneMode() && len(v.session.Hit(v.smap.ToScene(p.Scene))) > 0 {
			return true
		}
		v.rectDrawing, v.rectStart, v.rectStartView = true, p.Scene, p.Pos
	case view.PointerMove:
		if v.rectDrawing && p.Drag {
			r := rectangleBounds(v.rectStart, p.Scene)
			v.sv.band = &r
			v.drawSceneOverlay()
		}
	case view.PointerUp, view.PointerCancel:
		if !v.rectDrawing {
			return true
		}
		start, startView := v.rectStart, v.rectStartView
		v.rectDrawing = false
		v.sv.band = nil
		v.drawSceneOverlay()
		if p.Kind == view.PointerCancel {
			v.cancelRectangle()
			return true
		}
		if math.Hypot(p.Pos.X-startView.X, p.Pos.Y-startView.Y) < 3 {
			return true
		}
		r := rectangleBounds(start, p.Scene)
		v.cancelRectangle()
		if r.W() <= 0 || r.H() <= 0 {
			v.setBanner("Draw Rectangle needs a non-zero width and height")
			return true
		}
		if !v.sceneMode() {
			count := len(v.session.Element().Items)
			banner := v.banner.Text()
			v.session.AddRectangle(v.smap.RectToScene(r))
			if len(v.session.Element().Items) == count && v.banner.Text() == banner {
				message := "Draw Rectangle could not add an item to this diagram"
				if banner != "" {
					message = banner + "\n" + message
				}
				v.setBanner(message)
			}
			return true
		}
		v.insertRectangle(start, r)
	}
	return true
}

func (v *Viewer) insertRectangle(start gfx.Point, r gfx.Rect) {
	sv := v.sv
	at := gfx.Point{X: start.X - sv.off.X, Y: start.Y - sv.off.Y}
	target, _ := sv.dropTarget(&at)
	x, y := r.Min.X-sv.off.X, sv.off.Y-r.Min.Y
	var extra string
	if target != nil {
		pl := sv.byNode[target]
		_, instance := sv.inst[pl]
		if pl == nil || pl.Prop("auto-layout") == nil || instance || v.ownFileOf(target) != v.rel() {
			v.setBanner("Draw Rectangle needs empty canvas or a container")
			return
		}
		x -= pl.X
		y += pl.Y
		extra = "; absolute yes"
	} else {
		target = sv.node
	}
	name := FreeName(target, "Rectangle")
	head := CommandText("item", name)
	cmd := head + " { " + strings.Join([]string{
		CommandText("pos", numText(x), numText(y)),
		CommandText("width", numText(r.W())), CommandText("height", numText(r.H())),
		"color #d9e8ff" + extra,
	}, "; ") + " }"
	v.selNodes = nil
	v.insertAndSelect(target, cmd, head)
}
