//go:build darwin || linux || windows

package app

import (
	"runtime"
	"slices"

	g "github.com/haiodo/gowt"
	"github.com/haiodo/gowt/look"
)

// toolbar is the unified window toolbar: element, item pane and sidebar buttons, zoom, new item, inspector, and the
// Goto Item search.
func (v *Viewer) toolbar() {
	// macOS puts the inspector items in the window bar, where the Goto Item field has room; Windows and
	// Linux put them at the top of the panel, so there the field is a popover opened by this button.
	searchItem := look.ToolbarItem{Title: "Goto Item", ID: "goto", Symbol: "magnifyingglass", Inspector: true, Small: true, OnClick: v.showSearch}
	if runtime.GOOS == "darwin" {
		searchItem = look.ToolbarItem{Title: "Goto Item", ID: "goto-field", Inspector: true, Small: true, OnSearch: v.searchTo}
	}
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
		look.ToolbarItem{Title: "Reset Zoom", Text: v.zoomText, Small: true, OnClick: v.resetZoom},
		look.ToolbarItem{Title: "Comment Mode (C)", Symbol: "text.bubble", Small: true, ID: "comment-mode", OnClick: v.toggleCommentMode},
		look.ToolbarItem{Space: true, Inspector: true},
		searchItem,
		look.ToolbarItem{Title: "Hide Code", Symbol: "rectangle.bottomthird.inset.filled", Inspector: true, Small: true, OnClick: v.toggleCode},
		look.ToolbarItem{Title: "Hide Inspector", Symbol: "sidebar.right", Inspector: true, Small: true, OnClick: v.toggleInspector},
	)
	// The agent items sit next to the title, before the zoom controls.
	agents := v.agentItems()
	items = slices.Insert(items, len(leading)+1, agents...)
	// A pages export long enough to show progress gets the button after the zoom controls.
	if v.exporting.active {
		items = slices.Insert(items, len(leading)+4+len(agents), look.ToolbarItem{
			Title: "Export pages in progress; click for what is left", Text: v.exporting.text, Small: true,
			ID: "export-progress", OnClick: v.showExportProgress,
		})
	}
	look.SetToolbar(v.win, items...)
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

func sidebarMinWidth(itemWidth int) int         { return 92 + 3*itemWidth }
func sidebarMoreRight(itemWidth, slots int) int { return 92 + (slots+2)*itemWidth }

func sidebarToolbarSlots(width, itemWidth int) int {
	for n := 3; n > 0; n-- {
		if sidebarMoreRight(itemWidth, n) <= width+2 {
			return n
		}
	}
	return 0
}

func sidebarPlusFits(width, itemWidth int) bool {
	return width >= 288 && sidebarToolbarSlots(width, itemWidth) == 3 && sidebarMoreRight(itemWidth, 3) <= width+2
}

func sidebarToolbarVariant(width, itemWidth int) int {
	slots := sidebarToolbarSlots(width, itemWidth)
	if slots == 3 && !sidebarPlusFits(width, itemWidth) {
		return 4
	}
	return slots
}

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
		{Title: "New Element", Symbol: "plus", Sidebar: true, Plain: true, Small: true, ID: "new-element", OnClick: func() { v.addElement(v.state.Current) }},
		{Title: "Delete Element", Symbol: "minus", Sidebar: true, Plain: true, Small: true, ID: "delete-element", OnClick: v.removeElement},
		{Title: "Items", Symbol: "list.bullet", Sidebar: true, Plain: true, Small: true, ID: "toggle-items", OnClick: v.toggleItems},
	}
	more := look.ToolbarItem{Title: "More", Symbol: "ellipsis", Sidebar: true, Plain: true, Small: true, ID: "sidebar-more", OnClick: v.sidebarMore.Show}
	variant := sidebarToolbarVariant(width, itemWidth)
	v.sidebarVariant = variant
	items := []look.ToolbarItem{hide}
	switch variant {
	case 3:
		return append(items, actions...)
	case 4:
		return append(items, actions[0], actions[1], more)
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
