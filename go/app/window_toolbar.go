//go:build darwin || linux || windows

package app

import (
	"slices"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/look"
)

const resetZoomSVG = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21M9.5 9.5l1-1v5"/></svg>`

// toolbar is the unified window toolbar: element, item pane and sidebar buttons, zoom, new item, inspector, and the
// Goto Item search.
func (v *Viewer) toolbar() {
	searchItem := look.ToolbarItem{Title: "Goto Item", ID: "goto", Symbol: "magnifyingglass", Inspector: true, Small: true, OnClick: v.showSearch}
	itemWidth := v.measuredSidebarItemWidth()
	if v.sidebarMetric != itemWidth {
		v.sidebarMetric = itemWidth
		look.SetSidebarMinWidth(v.win, sidebarMinWidth(itemWidth))
	}
	width := 0
	if look.SidebarVisible(v.win) {
		width = look.SidebarWidth(v.win)
	}
	leading := v.sidebarToolbarItems(width, itemWidth)
	items := append(leading,
		look.ToolbarItem{Space: true},
		look.ToolbarItem{Title: "Zoom Out", Symbol: "minus.magnifyingglass", Small: true, OnClick: func() { v.zoomBy(1 / ZoomStep) }},
		look.ToolbarItem{Title: "Zoom In", Symbol: "plus.magnifyingglass", Small: true, OnClick: func() { v.zoomBy(ZoomStep) }},
		look.ToolbarItem{Title: "Fit to Window", Symbol: "arrow.up.left.and.arrow.down.right", Small: true, OnClick: v.fitCommand},
		look.ToolbarItem{Title: "Reset Zoom", Symbol: "1.magnifyingglass", IconSVG: []byte(resetZoomSVG), Small: true, OnClick: v.resetZoom},
		look.ToolbarItem{Title: "Comment Mode (C)", Symbol: "text.bubble", Small: true, ID: "comment-mode", OnClick: v.toggleCommentMode},
		look.ToolbarItem{Space: true, Inspector: true},
		searchItem,
		look.ToolbarItem{Title: "Hide Code", Symbol: "rectangle.bottomthird.inset.filled", Inspector: true, Small: true, OnClick: v.toggleCode},
		look.ToolbarItem{Title: "Hide Inspector", Symbol: "sidebar.right", Inspector: true, Small: true, OnClick: v.toggleInspector},
	)
	// The agent items sit next to the title, before the zoom controls.
	agents := v.agentItems()
	items = slices.Insert(items, len(leading)+1, agents...)
	creation := v.creationItems()
	items = slices.Insert(items, len(leading)+1+len(agents), creation...)
	// A pages export long enough to show progress gets the button after the zoom controls.
	if v.exporting.active {
		items = slices.Insert(items, len(leading)+4+len(agents)+len(creation), look.ToolbarItem{
			Title: "Export pages in progress; click for what is left", Text: v.exporting.text, Small: true,
			ID: "export-progress", OnClick: v.showExportProgress,
		})
	}
	look.SetToolbar(v.win, items...)
	v.sizeDocumentTitle()
	v.syncInspectorInset()
	v.scheduleSidebarRecheck()
}

// measuredSidebarItemWidth uses the current native measurement, with 36 points before layout and off macOS.
func (v *Viewer) measuredSidebarItemWidth() int {
	if width := look.ToolbarItemWidth(v.win, "toggle-sidebar"); width > 0 {
		return width
	}
	return 36
}

// sidebarRequiredWidth leaves room for the leading item, the visible actions and the native
// trailing padding.
func sidebarRequiredWidth(itemWidth, actions int) int { return 92 + (actions+2)*itemWidth + 4 }

func sidebarMinWidth(itemWidth int) int { return sidebarRequiredWidth(itemWidth, 1) }

func sidebarToolbarSlots(width, itemWidth int) int {
	for n := 3; n > 0; n-- {
		if sidebarRequiredWidth(itemWidth, n) <= width+2 {
			return n
		}
	}
	return 0
}

func sidebarToolbarVariant(width, itemWidth int) int { return sidebarToolbarSlots(width, itemWidth) }

func (v *Viewer) updateSidebarToolbar() {
	if v.win == nil || v.win.Unwrap().IsDisposed() {
		return
	}
	itemWidth := v.measuredSidebarItemWidth()
	width := 0
	if look.SidebarVisible(v.win) {
		width = look.SidebarWidth(v.win)
	}
	variant := sidebarToolbarVariant(width, itemWidth)
	if itemWidth == v.sidebarMetric && variant == v.sidebarVariant {
		v.syncInspectorInset()
		return
	}
	v.toolbar()
}

// scheduleSidebarRecheck picks up the native frame created by the first SetToolbar; stable metrics stop the chain.
func (v *Viewer) scheduleSidebarRecheck() {
	if v.sidebarRecheck {
		return
	}
	v.sidebarRecheck = true
	v.app.Async(func() {
		v.sidebarRecheck = false
		v.updateSidebarToolbar()
	})
}

func (v *Viewer) sidebarToolbarItems(width, itemWidth int) []look.ToolbarItem {
	if v.sidebarMore == nil {
		v.sidebarMore = g.PopupMenu(v.win)
		v.sidebarMore.Item("New Element", func() { v.addElement(v.state.Current) })
		v.sidebarMore.Item("Delete Element", v.removeElement)
		v.sidebarMore.Item("Items", v.toggleItems)
	}
	hide := look.ToolbarItem{Title: "Hide Sidebar", Symbol: "sidebar.left", Sidebar: true, SidebarLead: true, Plain: true, Small: true, ID: "toggle-sidebar", OnClick: v.toggleSidebar}
	actions := []look.ToolbarItem{
		{Title: "New Element", Symbol: "plus", SidebarTrailing: true, Plain: true, Small: true, ID: "new-element", OnClick: func() { v.addElement(v.state.Current) }},
		{Title: "Delete Element", Symbol: "minus", SidebarTrailing: true, Plain: true, Small: true, ID: "delete-element", OnClick: v.removeElement},
		{Title: "Items", Symbol: "list.bullet", SidebarTrailing: true, Plain: true, Small: true, ID: "toggle-items", OnClick: v.toggleItems},
	}
	more := look.ToolbarItem{Title: "More", Symbol: "ellipsis", SidebarTrailing: true, Plain: true, Small: true, ID: "sidebar-more", OnClick: v.sidebarMore.Show}
	variant := sidebarToolbarVariant(width, itemWidth)
	v.sidebarVariant = variant
	items := []look.ToolbarItem{hide}
	switch variant {
	case 3:
		return append(items, actions...)
	case 2:
		return append(items, actions[0], more)
	case 1:
		return append(items, more)
	default:
		return items
	}
}

func (v *Viewer) toggleSidebar() { look.SetSidebarVisible(v.win, !look.SidebarVisible(v.win)) }

func (v *Viewer) toggleInspector() { look.SetInspectorVisible(v.win, !look.InspectorVisible(v.win)) }

func (v *Viewer) toggleCode() { look.SetBottomPanelVisible(v.win, !look.BottomPanelVisible(v.win)) }

func (v *Viewer) fitCommand() {
	if _, _, ok := v.contentSize(); ok {
		v.fitView()
	}
}

// contentSize is the size of what the canvas shows, padding included.
func (v *Viewer) contentSize() (w, h float64, ok bool) {
	if v.sv == nil {
		return 0, 0, false
	}
	return v.sv.w, v.sv.h, true
}
