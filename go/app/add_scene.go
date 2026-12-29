//go:build darwin || linux || windows

package app

import (
	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/look"
	"github.com/haiodo/tenniarb/go/editor"
	"github.com/haiodo/tenniarb/go/model"
	"github.com/haiodo/tenniarb/go/scene"
)

const createItemIcon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="2"/><path d="M12 7v10M7 12h10"/></svg>`
const createLinkIcon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M9 15l6-6M7 17l-1 1a4 4 0 0 1-6-6l4-4a4 4 0 0 1 5 0M17 7l1-1a4 4 0 0 1 6 6l-4 4a4 4 0 0 1-5 0" transform="translate(0 0) scale(.9)"/></svg>`
const createScreenIcon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="14" rx="2"/><path d="M12 7v8M8 11h8M8 21h8"/></svg>`
const drawRectangleIcon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="6" width="13" height="14" rx="1"/><path d="M12 14l7-7 3 3-7 7-4 1z"/></svg>`
const drawRectangleActiveIcon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="12" cy="12" r="11"/><rect x="5" y="7" width="9" height="10" rx="1"/><path d="M11 13l5-5 2 2-5 5-3 1z"/></svg>`

var createIcons = map[string]struct{ symbol, svg string }{
	"Frame": {"rectangle", `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 8h10v8H7z"/></svg>`},
	"Row":   {"rectangle.split.1x2", `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="5" width="18" height="14" rx="2"/><path d="M12 5v14"/></svg>`},
	"Text":  {"textformat", `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M3 5h18M12 5v14M8 19h8"/></svg>`},
	"Box":   {"square", `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="4" y="4" width="16" height="16" rx="2"/></svg>`},
}

func (v *Viewer) creationItems() []look.ToolbarItem {
	if v.session == nil || v.createMode == "" {
		return nil
	}
	if v.createMode == "scene-small" {
		return []look.ToolbarItem{{Title: "Add scene item", ID: "create-more", Symbol: "plus", Small: true, Enabled: v.createEnabled, OnClick: v.showCreateMore}}
	}
	if v.createMode == "scene" {
		items := make([]look.ToolbarItem, 0, len(SceneKinds))
		for _, k := range SceneKinds {
			kind := k.Name
			icon := createIcons[kind]
			items = append(items, look.ToolbarItem{Title: kind, ID: "create-" + kind, Symbol: icon.symbol, IconSVG: []byte(icon.svg), Enabled: v.createEnabled, Small: true, OnClick: func() { v.addSceneItem(kind) }})
		}
		return append(items, v.drawRectangleItem())
	}
	item := look.ToolbarItem{Title: "New Item", ID: "create-item", Symbol: "plus.square", IconSVG: []byte(createItemIcon), Enabled: v.createEnabled, Small: true, OnClick: func() {
		v.session.AddTopItem()
	}}
	if v.createMode == "classic" {
		return []look.ToolbarItem{item, {Title: "New Linked Item - Select an item to link", ID: "create-linked", Symbol: "link", IconSVG: []byte(createLinkIcon), Small: true, Enabled: v.createLinked, OnClick: func() { v.session.AddNewItem(false) }}, v.drawRectangleItem()}
	}
	return []look.ToolbarItem{item, {Title: "New Screen", ID: "create-screen", Symbol: "rectangle.badge.plus", IconSVG: []byte(createScreenIcon), Enabled: v.createEnabled, Small: true, OnClick: v.showCreateScreen}, v.drawRectangleItem()}
}

func (v *Viewer) drawRectangleItem() look.ToolbarItem {
	symbol := "square.and.pencil"
	icon := drawRectangleIcon
	if v.rectMode {
		symbol = "square.and.pencil.circle.fill"
		icon = drawRectangleActiveIcon
	}
	return look.ToolbarItem{Title: "Draw Rectangle - drag on canvas", ID: "draw-rectangle", Symbol: symbol, IconSVG: []byte(icon), Small: true, Enabled: v.createEnabled, OnClick: v.startRectangle}
}

func (v *Viewer) showCreateMore() {
	if v.createMore == nil {
		v.createMore = g.PopupMenu(v.win)
		v.createMore.Unwrap().SetDataKeyValue("gowt.id", "create-more-menu")
	}
	entries := v.addEntries()
	entries = append(entries, editor.Entry{Label: "Draw Rectangle", Run: v.startRectangle})
	fillMenu(v.createMore, entries)
	v.createMore.Show()
}

func (v *Viewer) showCreateScreen() {
	if v.createScreen == nil {
		v.createScreen = g.PopupMenu(v.win)
		v.createScreen.Unwrap().SetDataKeyValue("gowt.id", "create-screen-menu")
	}
	entries := v.screenSizeEntries()
	for i := range entries {
		run := entries[i].Run
		entries[i].Run = func() {
			v.creationTarget()
			run()
		}
	}
	fillMenu(v.createScreen, entries)
	v.createScreen.Show()
}

func (v *Viewer) creationTarget() bool {
	if v.session == nil || v.session.Readonly() || v.state.Current == nil {
		return false
	}
	if v.state.Current.Kind != model.KindRoot {
		return true
	}
	if len(v.state.Current.Elements) == 1 && !model.SceneElement(v.state.Current.Elements[0]) {
		v.selectElement(v.state.Current.Elements[0])
		return true
	}
	if v.win != nil {
		v.notice("Select a diagram before adding an item.")
	}
	return false
}

func (v *Viewer) syncCreationBar() {
	if v.session == nil || v.state.Current == nil || v.createLinked == nil {
		return
	}
	selected := v.session.Selection()
	v.createEnabled.Set(!v.session.Readonly())
	v.createLinked.Set(len(selected) > 0 && selected[0].Kind == model.ItemKindItem && !v.session.Readonly())
	mode := "classic"
	if v.sceneMode() {
		mode = "scene"
		if v.view != nil {
			if width, _ := v.view.Canvas().Size(); width < g.Scaled(480) {
				mode = "scene-small"
			}
		}
	} else if len(v.state.Current.Items) == 0 {
		mode = "empty"
	}
	if mode != v.createMode {
		v.createMode = mode
		v.toolbar()
	}
}

// SceneKinds are the nodes Add offers for a scene, with the lines each one starts as. A container
// takes a colour: an empty one with no fill draws nothing, and nothing on the canvas takes a drag.
var SceneKinds = []struct{ Name, Text string }{
	{"Frame", "width 200; height 120; auto-layout column; gap 8; padding 8; color #ffffff"},
	{"Row", "width 200; height 40; auto-layout row; gap 8; color #ffffff"},
	{"Text", `title "Text"; font-size 14`},
	{"Box", "width 100; height 100; color #ffffff"},
}

// sceneBody is the body a new node of kind starts with.
func sceneBody(kind string) string {
	for _, k := range SceneKinds {
		if k.Name == kind {
			return k.Text
		}
	}
	return ""
}

// addSceneItem writes a new kid of the named kind of the selected node, or of the element when nothing
// is selected, and starts renaming it in the item list.
func (v *Viewer) addSceneItem(kind string) {
	body := sceneBody(kind)
	switch {
	case body == "":
		uilog("addSceneItem %s: no such kind", kind)
		return
	case !v.ensureSceneElement():
		uilog("addSceneItem %s: the canvas is not a scene element", kind)
		return
	case v.sv == nil || v.sv.node == nil:
		uilog("addSceneItem %s: no scene on the canvas", kind)
		return
	}
	target := v.sv.node
	// A link has no children: an item written into its block is dropped from the tree and the canvas.
	if n, _ := v.selectedScene(); n != nil && n.Kind != scene.KLink {
		target = n
	}
	name := FreeName(target, kind)
	head := CommandText("item", name)
	if target == v.sv.node {
		// The kids of the element take their place from pos: without one the node lands at 0,0, over
		// whatever is there, and a node with no place of its own does not drag.
		x, y := v.freeSpot()
		body = CommandText("pos", numText(x), numText(y)) + "; " + body
	}
	v.selNodes = nil
	before := v.text
	v.insertAndSelect(target, head+" { "+body+" }", head)
	uilog("addSceneItem %s into %q: selected=%v edit=%v", kind, PathOf(v.state.Current), v.selNodes, v.text != before)
	if len(v.selNodes) == 1 {
		if row := v.itemRowOf(v.selNodes[0]); row != nil {
			v.activateItem(row)
		}
	}
}

// addEntries are the entries of the Add menu: the node kinds of a scene, and the classic items of a
// diagram. The "+" of the Items pane and Edit > Add offer them.
func (v *Viewer) addEntries() []editor.Entry {
	out := make([]editor.Entry, 0, len(SceneKinds)+4)
	if v.sceneMode() {
		for _, k := range SceneKinds {
			kind := k.Name
			out = append(out, editor.Entry{Label: kind, Run: func() { uilog("add entry %q", kind); v.addSceneItem(kind) }})
		}
		return out
	}
	itemRun := func(label string, add func(*editor.Session)) func() {
		return func() {
			if v.session == nil {
				uilog("add entry %q: no session", label)
				return
			}
			before := len(v.session.Element().Items)
			add(v.session)
			uilog("add entry %q: items %d -> %d", label, before, len(v.session.Element().Items))
		}
	}
	return append(out,
		editor.Entry{Label: "New Item", Run: itemRun("New Item", (*editor.Session).AddTopItem)},
		editor.Entry{Label: "New Linked Item", Run: itemRun("New Linked Item", func(s *editor.Session) { s.AddNewItem(false) })},
		editor.Entry{Label: "Linked Styled Item", Run: itemRun("Linked Styled Item", func(s *editor.Session) { s.AddNewItem(true) })})
}
