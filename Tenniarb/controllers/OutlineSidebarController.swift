//
//  OutlineSidebarController.swift
//  Tenniarb
//
//  Created by Assistant on 07/03/2026.
//  Copyright © 2026 Andrey Sobolev. All rights reserved.
//
//  Licensed under the Eclipse Public License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License. You may
//  obtain a copy of the License at https://www.eclipse.org/legal/epl-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//
//  See the License for the specific language governing permissions and
//  limitations under the License.

import Cocoa

@MainActor
class OutlineSidebarController: NSObject {
    weak var viewController: ViewController?

    private(set) var outlineView: NSOutlineView!
    private(set) var toolbar: NSSegmentedControl!
    private(set) var containerView: NSView!
    private(set) var itemsOutlineView: NSOutlineView!
    /// The switch of the Items pane: the drawn items, or the components to insert.
    private(set) var itemsModeControl: NSSegmentedControl!
    private var itemsModeCompact = false
    /// The picture of the component the pane has selected; shown in the components mode only.
    private var itemsPreview: NSImageView!
    private var itemsPreviewBox: NSView!

    private var outlineViewDelegate: OutlineViewControllerDelegate?
    private(set) var itemsDelegate: SceneItemsDelegate?

    func createView() -> NSView {
        let stackView = NSStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 0
        stackView.distribution = .fill
        self.containerView = stackView

        // Top toolbar box
        let toolbarBox = NSBox()
        toolbarBox.translatesAutoresizingMaskIntoConstraints = false
        toolbarBox.boxType = .custom
        toolbarBox.borderWidth = 0
        toolbarBox.titlePosition = .noTitle
        toolbarBox.fillColor = .clear
        stackView.addArrangedSubview(toolbarBox)
        toolbarBox.heightAnchor.constraint(equalToConstant: 30).isActive = true
        toolbarBox.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true

        // Toolbar segmented control
        let toolbarControl = NSSegmentedControl(
            labels: ["", ""],
            trackingMode: .momentary,
            target: self,
            action: #selector(toolbarAction(_:))
        )
        toolbarControl.segmentStyle = .texturedRounded
        toolbarControl.translatesAutoresizingMaskIntoConstraints = false
        if let addImg = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Element") {
            toolbarControl.setImage(addImg, forSegment: 0)
        }
        if let removeImg = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete Element") {
            toolbarControl.setImage(removeImg, forSegment: 1)
        }
        toolbarControl.setToolTip("New Element", forSegment: 0)
        toolbarControl.setToolTip("Delete Element", forSegment: 1)
        toolbarBox.contentView!.addSubview(toolbarControl)
        toolbarControl.trailingAnchor.constraint(equalTo: toolbarBox.contentView!.trailingAnchor).isActive = true
        toolbarControl.topAnchor.constraint(equalTo: toolbarBox.contentView!.topAnchor).isActive = true
        self.toolbar = toolbarControl

        let outlineScroll = NSScrollView()
        outlineScroll.translatesAutoresizingMaskIntoConstraints = false
        outlineScroll.hasVerticalScroller = true
        outlineScroll.hasHorizontalScroller = false
        outlineScroll.autohidesScrollers = true
        outlineScroll.borderType = .noBorder
        outlineScroll.drawsBackground = false
        outlineScroll.contentView.drawsBackground = false
        stackView.addArrangedSubview(outlineScroll)

        let outline = OutlineNSOutlineView(frame: .zero)
        outline.translatesAutoresizingMaskIntoConstraints = false
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "OutlineColumn"))
        col.title = "Element"
        col.width = 185
        col.minWidth = 140
        col.maxWidth = 300
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.backgroundColor = NSColor.clear
        outline.style = .plain
        outline.rowHeight = 22
        outline.intercellSpacing = NSSize(width: 0, height: 5)
        outline.indentationPerLevel = 10
        outlineScroll.documentView = outline

        self.outlineView = outline

        // The items of the scene on the canvas, under the elements: go/app/items.go, second level of
        // navigation.
        let itemsHeader = NSBox()
        itemsHeader.translatesAutoresizingMaskIntoConstraints = false
        itemsHeader.boxType = .custom
        itemsHeader.borderWidth = 0
        itemsHeader.titlePosition = .noTitle
        itemsHeader.fillColor = .clear
        stackView.addArrangedSubview(itemsHeader)
        itemsHeader.heightAnchor.constraint(equalToConstant: 22).isActive = true
        itemsHeader.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        let mode = NSSegmentedControl(
            labels: ["Items", "Components"], trackingMode: .selectOne, target: self,
            action: #selector(itemsModeChanged(_:)))
        mode.translatesAutoresizingMaskIntoConstraints = false
        mode.segmentStyle = .texturedRounded
        mode.controlSize = .small
        mode.font = NSFont.systemFont(ofSize: 11)
        mode.selectedSegment = 0
        mode.setToolTip("Items", forSegment: 0)
        mode.setToolTip("Components", forSegment: 1)
        mode.setAccessibilityLabel("Items and Components")
        itemsHeader.contentView!.addSubview(mode)
        mode.leadingAnchor.constraint(equalTo: itemsHeader.contentView!.leadingAnchor, constant: 6).isActive = true
        mode.trailingAnchor.constraint(equalTo: itemsHeader.contentView!.trailingAnchor, constant: -6).isActive = true
        mode.centerYAnchor.constraint(equalTo: itemsHeader.contentView!.centerYAnchor).isActive = true
        self.itemsModeControl = mode

        // The picture of the component picked in the browser, above the rows it was picked from.
        let previewBox = NSView()
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        previewBox.isHidden = true
        stackView.addArrangedSubview(previewBox)
        previewBox.heightAnchor.constraint(equalToConstant: 104).isActive = true
        previewBox.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        let preview = NSImageView()
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.imageScaling = .scaleProportionallyUpOrDown
        previewBox.addSubview(preview)
        preview.centerXAnchor.constraint(equalTo: previewBox.centerXAnchor).isActive = true
        preview.centerYAnchor.constraint(equalTo: previewBox.centerYAnchor).isActive = true
        preview.widthAnchor.constraint(equalToConstant: 160).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 100).isActive = true
        self.itemsPreviewBox = previewBox
        self.itemsPreview = preview

        let itemsScroll = NSScrollView()
        itemsScroll.translatesAutoresizingMaskIntoConstraints = false
        itemsScroll.hasVerticalScroller = true
        itemsScroll.hasHorizontalScroller = false
        itemsScroll.autohidesScrollers = true
        itemsScroll.borderType = .noBorder
        itemsScroll.drawsBackground = false
        itemsScroll.contentView.drawsBackground = false
        stackView.addArrangedSubview(itemsScroll)
        itemsScroll.heightAnchor.constraint(equalTo: stackView.heightAnchor, multiplier: 0.55, constant: -22).isActive = true
        itemsScroll.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true

        let items = SceneItemsOutlineView(frame: .zero)
        items.translatesAutoresizingMaskIntoConstraints = false
        let itemsCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(rawValue: "ItemsColumn"))
        itemsCol.title = "Item"
        itemsCol.width = 185
        items.addTableColumn(itemsCol)
        items.outlineTableColumn = itemsCol
        items.headerView = nil
        items.backgroundColor = NSColor.clear
        items.style = .plain
        items.rowHeight = 20
        items.intercellSpacing = NSSize(width: 0, height: 2)
        items.indentationPerLevel = 10
        itemsScroll.documentView = items
        self.itemsOutlineView = items

        return stackView
    }

    func layoutItemsMode() {
        guard let containerView, let itemsModeControl, containerView.bounds.width > 0 else { return }
        let compact = containerView.bounds.width < 190
        guard compact != itemsModeCompact else { return }
        itemsModeCompact = compact
        for (index, label, symbol) in [(0, "Items", "list.bullet"), (1, "Components", "square.grid.2x2")] {
            itemsModeControl.setLabel(compact ? "" : label, forSegment: index)
            itemsModeControl.setImage(compact ? NSImage(systemSymbolName: symbol, accessibilityDescription: label) : nil, forSegment: index)
        }
    }

    func setupDelegate() {
        guard let vc = viewController else { return }

        self.outlineViewDelegate = OutlineViewControllerDelegate(vc)
        outlineView.delegate = self.outlineViewDelegate
        outlineView.dataSource = self.outlineViewDelegate

        self.itemsDelegate = SceneItemsDelegate(vc, sidebar: self)
        itemsOutlineView.delegate = self.itemsDelegate
        itemsOutlineView.dataSource = self.itemsDelegate
        itemsOutlineView.target = self.itemsDelegate
        itemsOutlineView.doubleAction = #selector(SceneItemsDelegate.activateRow(_:))
        if let items = itemsOutlineView as? SceneItemsOutlineView {
            items.onReturn = { [weak itemsDelegate] in itemsDelegate?.activateSelected() }
            items.onMenu = { [weak itemsDelegate] row in itemsDelegate?.menu(forRowAt: row) }
        }
        itemsOutlineView.setDraggingSourceOperationMask(.copy, forLocal: true)
    }

    /// Lists the items of the scene on the canvas, or of the classic element the window shows when the
    /// canvas is nil.
    func showItems(_ canvas: SceneCanvasView?) {
        itemsDelegate?.show(canvas)
    }

    /// Selects the row of the canvas selection, as go/app's syncItems; the rows are read as they are.
    func syncItems() {
        itemsDelegate?.syncItems()
    }

    /// The rows the Items pane shows now; read by tests.
    var itemsRows: [SceneItemsDelegate.Row] { itemsDelegate?.rows ?? [] }

    /// Whether the pane lists the components to insert instead of the drawn items.
    var showsComponents: Bool { itemsDelegate?.components ?? false }

    /// Switches the pane between the drawn items and the components to insert, and reloads it.
    func setItemsMode(_ components: Bool) {
        guard let itemsDelegate, itemsDelegate.components != components else { return }
        itemsDelegate.setComponents(components)
        itemsModeControl.selectedSegment = components ? 1 : 0
        itemsPreviewBox.isHidden = !components
        showPreview(itemsDelegate.selectedComponentUsePath)
    }

    /// The picture of the built component at path, fitted into the pane; read by tests.
    func previewImage(path: String, size: NSSize = NSSize(width: 160, height: 100)) -> NSImage? {
        itemsDelegate?.previewImage(path: path, size: size)
    }

    /// Shows the component at path over the list; nil clears the picture.
    fileprivate func showPreview(_ path: String?) {
        guard showsComponents else {
            itemsPreview.image = nil
            return
        }
        if let path, let image = itemsDelegate?.previewImage(path: path) {
            itemsPreview.contentTintColor = nil
            itemsPreview.image = image
        } else {
            // A component of slots is empty until it is filled; the puzzle says what the row is.
            itemsPreview.contentTintColor = .tertiaryLabelColor
            itemsPreview.image =
                path == nil
                ? nil : NSImage(systemSymbolName: "puzzlepiece", accessibilityDescription: "component")
        }
    }

    @objc private func itemsModeChanged(_ sender: NSSegmentedControl) {
        setItemsMode(sender.selectedSegment == 1)
    }

    @objc private func toolbarAction(_ sender: NSSegmentedControl) {
        switch sender.selectedSegment {
        case 0:
            viewController?.handleAddElement()
        case 1:
            viewController?.handleRemoveElement()
        default:
            break
        }
    }

    // MARK: - Public API

    func reloadData() {
        outlineView?.reloadData()
    }

    func reloadItem(_ item: Any?, reloadChildren: Bool = false) {
        outlineView?.reloadItem(item, reloadChildren: reloadChildren)
    }

    func expandItem(_ item: Any?, expandChildren: Bool = false) {
        outlineView?.expandItem(item, expandChildren: expandChildren)
    }

    func selectRowIndexes(_ indexes: IndexSet, byExtendingSelection extend: Bool) {
        outlineView?.selectRowIndexes(indexes, byExtendingSelection: extend)
    }

    func selectedRow() -> Int {
        return outlineView?.selectedRow ?? -1
    }

    func item(atRow row: Int) -> Any? {
        return outlineView?.item(atRow: row)
    }

    func row(forItem item: Any) -> Int {
        return outlineView?.row(forItem: item) ?? -1
    }

    func beginUpdates() {
        outlineView?.beginUpdates()
    }

    func endUpdates() {
        outlineView?.endUpdates()
    }

    /// Selects the row of the element; reveal opens its parents and scrolls it into view, as the history
    /// does after a jump. A plain click and an outline selection leave the scroll where the user put it.
    func setSelectedElement(_ element: Element?, reveal: Bool = false) {
        guard let element, let outlineView else { return }
        if reveal {
            for parent in elementParents(of: element) {
                outlineView.expandItem(parent)
            }
        }
        let row = outlineView.row(forItem: element)
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet([row]), byExtendingSelection: false)
        if reveal {
            outlineView.scrollRowToVisible(row)
        }
    }

    /// The element's parents in the tree the outline lists, outermost first.
    private func elementParents(of element: Element) -> [Element] {
        guard let roots = viewController?.elementStore?.model.elements else { return [] }
        var path: [Element] = []
        func walk(_ elements: [Element]) -> Bool {
            for el in elements where el.kind == .Element {
                if el === element { return true }
                path.append(el)
                if walk(el.elements) { return true }
                path.removeLast()
            }
            return false
        }
        return walk(roots) ? path : []
    }
}

/// One command of the Items context menu, as go/app's editor.Entry: what it says, whether the row it
/// was built for allows it, and what it runs.
struct SceneItemsMenuEntry {
    let title: String
    var enabled = true
    var separator = false
    var submenu: [SceneItemsMenuEntry] = []
    var run: @MainActor () -> Void = {}

    static let division = SceneItemsMenuEntry(title: "", separator: true)

    init(
        title: String, enabled: Bool = true, separator: Bool = false,
        submenu: [SceneItemsMenuEntry] = [], run: @escaping @MainActor () -> Void = {}
    ) {
        self.title = title
        self.enabled = enabled
        self.separator = separator
        self.submenu = submenu
        self.run = run
    }
}

/// Where a use is defined: the file of the scene tree and the place in it, for Go to Component.
struct SceneComponentTarget: Equatable {
    let file: String
    let element: [String]
    let node: String
}

/// The place a use names, as go/app's goToComponentNode: the file that writes the definition and the
/// element and node in it; nil for a path that does not resolve. A root item has no element above it:
/// its path is from the file root, and the element that mounts the file draws it.
func sceneComponentTarget(of use: Scene.Node, in tree: Scene.Tree) -> SceneComponentTarget? {
    guard use.kind == .use, let parent = use.parent, let definition = try? tree.resolve(parent, use.path)
    else { return nil }
    var holder = definition
    while holder.kind != .element, holder.kind != .file, let up = holder.parent {
        holder = up
    }
    let element = holder.kind == .element ? holder : nil
    let from = element ?? tree.file(definition.pos.file)
    guard let from else { return nil }
    if definition.kind == .element || (definition.kind == .file && definition === from) {
        return SceneComponentTarget(
            file: definition.pos.file, element: element.map { CommentPaths.elementPath(of: $0) } ?? [], node: "")
    }
    return SceneComponentTarget(
        file: definition.pos.file, element: element.map { CommentPaths.elementPath(of: $0) } ?? [],
        node: CommentPaths.nodePath(of: definition, from: from))
}

/// The rows of the Items pane: the drawn items of the scene on the canvas, one row per item and the parts
/// of an instance under it, the items of a classic element, or the components a use can insert, grouped
/// by the branch they are defined in.
@MainActor
final class SceneItemsDelegate: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// What a row is: a drawn item, a heading of the browser, a component to insert, or the hint of an
    /// empty browser.
    enum Kind: String {
        case item, group, component, hint
    }

    /// One row: a drawn item and the rows under it, an item of a classic diagram, or a component to
    /// insert and the use path it writes.
    final class Row {
        let label: String
        let kind: Kind
        /// The index path from the root of the screen for a drawn item; empty otherwise.
        let path: [Int]
        /// The use path of a component row: what a double click inserts and a drag carries.
        let usePath: String
        var item: DiagramItem?
        var link: Scene.Node?
        var kids: [Row] = []

        var component: Bool { kind == .component }

        init(label: String, kind: Kind, path: [Int] = [], usePath: String = "") {
            self.label = label
            self.kind = kind
            self.path = path
            self.usePath = usePath
        }
    }

    /// The rows the pane shows now; read by tests.
    private(set) var rows: [Row] = []
    /// Whether the pane lists the components to insert instead of the drawn items.
    private(set) var components = false

    private weak var viewController: ViewController?
    private weak var sidebar: OutlineSidebarController?
    private weak var canvas: SceneCanvasView?
    private var previews: [String: NSImage] = [:]
    private var previewMisses = Set<String>()
    /// What the current rows show, as go/app's rowsSig.
    private var signature = ""
    /// The tree the rows and the pictures were read from: another tree is another picture.
    private weak var tree: Scene.Tree?
    /// Whether the pane is selecting rows itself: that selection does not act on the canvas.
    private var syncing = false

    init(_ viewController: ViewController, sidebar: OutlineSidebarController) {
        self.viewController = viewController
        self.sidebar = sidebar
        super.init()
    }

    /// Lists the items of the scene on the canvas, or of the classic element the window shows when the
    /// canvas is nil.
    func show(_ canvas: SceneCanvasView?) {
        // go/app keys its previews by the document version: another tree is another picture.
        if self.canvas !== canvas || tree !== canvas?.shownTree {
            previews.removeAll()
            previewMisses.removeAll()
        }
        // Another canvas shows other rows; the same canvas with another tree keeps them, as rowsSig.
        if self.canvas !== canvas { signature = "" }
        tree = canvas?.shownTree
        self.canvas = canvas
        refresh()
    }

    /// Switches between the drawn items and the browser, and rebuilds the rows.
    func setComponents(_ on: Bool) {
        components = on
        // The rows of the other mode are no rows of this one; the index would point at an unrelated item.
        sidebar?.itemsOutlineView?.deselectAll(nil)
        signature = ""
        refresh()
    }

    /// Rebuilds the rows when the pane shows something else, as go/app's rowsSig: a draw that only moves
    /// an item keeps the rows, their selection and their scroll.
    func refresh() {
        let keep = selectedComponentUsePath
        let next = builtRows()
        let sig = Self.signature(next)
        if sig == signature {
            Self.rebindLinks(rows, to: next)
            syncItems()
            return
        }
        signature = sig
        previews.removeAll()
        previewMisses.removeAll()
        rows = next
        let outline = sidebar?.itemsOutlineView
        outline?.reloadData()
        outline?.expandItem(nil, expandChildren: false)
        guard let outline else { return }
        if !components {
            syncItems()
            return
        }
        let picked =
            rows.firstIndex { $0.component && $0.usePath == keep }
            ?? rows.firstIndex { $0.component }
        if let picked {
            outline.selectRowIndexes(IndexSet(integer: picked), byExtendingSelection: false)
        } else {
            outline.deselectAll(nil)
            sidebar?.showPreview(nil)
        }
    }

    /// Points the kept link rows at the tree the canvas reads now: an edit makes new nodes, and Copy
    /// Link or a click on the row must name the tree the window shows.
    private static func rebindLinks(_ rows: [Row], to next: [Row]) {
        for (row, fresh) in zip(rows, next) {
            row.link = fresh.link
            rebindLinks(row.kids, to: fresh.kids)
        }
    }

    /// What the rows show, as go/app's rowsSig: a text edit of a classic document makes new items with
    /// the same names, so the item itself is part of it; a link is named by the ends in its label, since
    /// every scene edit makes new nodes.
    private static func signature(_ rows: [Row]) -> String {
        var text = ""
        func walk(_ rows: [Row]) {
            for row in rows {
                text += row.label
                text += "\u{1F}"
                text += row.kind.rawValue
                text += "\u{1F}"
                text += row.path.map(String.init).joined(separator: ".")
                text += "\u{1F}"
                text += row.usePath
                if let item = row.item {
                    text += "\u{1F}"
                    text += String(describing: ObjectIdentifier(item))
                }
                text += "\u{1E}"
                walk(row.kids)
            }
        }
        walk(rows)
        return text
    }

    /// Selects the row of the canvas selection, as go/app's syncItems: a scene link's chain, or the one
    /// classic item; another count clears the pane. The selection it makes does not act on the canvas.
    func syncItems() {
        guard !components, let outline = sidebar?.itemsOutlineView else { return }
        syncing = true
        defer { syncing = false }
        if canvas != nil {
            guard let selected = canvas?.selectedNode, selected.kind == .link else { return }
            func find(_ rows: [Row], _ node: Scene.Node) -> [Row]? {
                for row in rows {
                    if row.link === node { return [row] }
                    if let found = find(row.kids, node) { return [row] + found }
                }
                return nil
            }
            if let chain = find(rows, selected), let row = chain.last {
                for parent in chain.dropLast() { outline.expandItem(parent) }
                let index = outline.row(forItem: row)
                if index >= 0, outline.selectedRow != index {
                    outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                }
            }
            return
        }
        let items = viewController?.activeItems ?? []
        guard items.count == 1, let row = rows.first(where: { $0.item === items[0] }) else {
            if outline.selectedRow >= 0 { outline.deselectAll(nil) }
            return
        }
        let index = outline.row(forItem: row)
        if index >= 0, outline.selectedRow != index {
            outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    /// The use path of the selected component, nil for another row or none.
    var selectedComponentUsePath: String? {
        guard let outline = sidebar?.itemsOutlineView, outline.selectedRow >= 0,
            let row = outline.item(atRow: outline.selectedRow) as? Row, row.component
        else { return nil }
        return row.usePath
    }

    private func builtRows() -> [Row] {
        if components { return componentRows() }
        if let canvas { return Self.itemRows(canvas, nil) }
        return classicRows()
    }

    /// The items of the classic element the window shows, then its links, as go/app's DiagramRows.
    private func classicRows() -> [Row] {
        guard viewController?.document?.sceneTree == nil, let element = viewController?.selectedElement else { return [] }
        var items: [Row] = []
        var links: [Row] = []
        for item in element.items {
            let row = Row(label: Self.classicLabel(item), kind: .item)
            row.item = item
            if item.kind == .Link {
                links.append(row)
            } else {
                items.append(row)
            }
        }
        return items + links
    }

    /// The name of a classic row: the item name, or the ends of a link; go/app's DiagramRows.
    private static func classicLabel(_ item: DiagramItem) -> String {
        if let link = item as? LinkItem {
            return "\(link.source?.name ?? "?") -> \(link.target?.name ?? "?")"
        }
        return item.name.isEmpty ? "(no name)" : item.name
    }

    private static func itemRows(_ canvas: SceneCanvasView?, _ path: [Int]?) -> [Row] {
        var rows = (canvas?.itemRows(path) ?? []).map { row in
            let node = Row(label: row.label, kind: .item, path: row.path)
            node.kids = itemRows(canvas, row.path)
            return node
        }
        let pl = canvas?.placed(at: path)
        let owner = path == nil ? canvas?.screenNode : (canvas?.written(pl) == true ? pl?.src : nil)
        for link in owner?.content ?? [] where link.kind == .link {
            let row = Row(label: "\(link.from) - \(link.to)", kind: .item)
            row.link = link
            rows.append(row)
        }
        return rows
    }

    /// The components of the mounted libraries and of the document, under a heading when they are defined
    /// in a branch of one.
    private func componentRows() -> [Row] {
        guard let document = viewController?.document else { return [] }
        var out: [Row] = []
        var last = ""
        for c in document.components("", limit: 200) {
            if !c.group.isEmpty && c.group != last {
                out.append(Row(label: c.group, kind: .group))
            }
            last = c.group
            out.append(Row(label: c.name, kind: .component, usePath: c.path))
        }
        guard out.isEmpty else { return out }
        let hint =
            document.libraries().isEmpty
            ? "No component to insert: add a library with File > Add Library…"
            : "The libraries mount no component"
        return [Row(label: hint, kind: .hint)]
    }

    // MARK: - Preview

    /// The picture of the component at path, fitted into a size box; cached by path and size until the
    /// pane reloads. Nil when the component draws nothing.
    func previewImage(path: String, size: NSSize = NSSize(width: 160, height: 100)) -> NSImage? {
        guard let document = viewController?.document, let tree = document.sceneTree else { return nil }
        let key = "\(path)|\(Int(size.width))x\(Int(size.height))"
        if let hit = previews[key] { return hit }
        if previewMisses.contains(key) { return nil }
        guard let component = document.components("", limit: 200).first(where: { $0.path == path }),
            let image = ComponentPreview.image(tree: tree, node: component.node, size: size)
        else {
            previewMisses.insert(key)
            return nil
        }
        previews[key] = image
        return image
    }

    // MARK: - Activation

    /// A double click on a row, as the list sends it.
    @objc func activateRow(_ sender: Any?) {
        guard let outline = (sender as? NSOutlineView) ?? sidebar?.itemsOutlineView else { return }
        let index = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
        guard index >= 0, let row = outline.item(atRow: index) as? Row else { return }
        activate(row)
    }

    /// Return on the selected row.
    func activateSelected() {
        guard let outline = sidebar?.itemsOutlineView, outline.selectedRow >= 0,
            let row = outline.item(atRow: outline.selectedRow) as? Row
        else { return }
        activate(row)
    }

    /// A component row inserts its use where Insert Component… would; a classic item starts its rename;
    /// a heading, a hint, a link and a drawn scene item do nothing.
    func activate(_ row: Row) {
        if row.component {
            viewController?.insertComponentRow(path: row.usePath, name: row.label)
            return
        }
        if let item = row.item, item.kind != .Link {
            viewController?.renameClassicItem(item)
        }
    }

    // MARK: - Context menu

    /// The menu of the row under the pointer, as go/app's itemsEntries; nil for no row or no command.
    func menu(forRowAt index: Int) -> NSMenu? {
        guard index >= 0, let outline = sidebar?.itemsOutlineView,
            let row = outline.item(atRow: index) as? Row
        else { return nil }
        let entries = menuEntries(for: row)
        guard entries.contains(where: { !$0.separator }) else { return nil }
        menuActions = []
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(entries, to: menu)
        return menu
    }

    /// The commands of a row and whether it allows each of them, as go/app's rowEntries/itemsEntries.
    func menuEntries(for row: Row) -> [SceneItemsMenuEntry] {
        if row.component {
            return [
                SceneItemsMenuEntry(title: "Insert") { [weak self] in
                    self?.apply(row)
                    self?.activate(row)
                }
            ]
        }
        guard row.kind == .item else { return [] }
        if row.item != nil { return classicEntries(for: row) }
        if row.link != nil { return [copyLinkEntry(for: row)] }
        return sceneEntries(for: row)
    }

    /// The definition a use row names, for Go to Component; nil for another row or a path that is gone.
    func componentTarget(for row: Row) -> SceneComponentTarget? {
        guard let tree = viewController?.document?.sceneTree, let canvas,
            canvas.part(at: row.path) == nil, let node = canvas.placed(at: row.path)?.src
        else { return nil }
        return sceneComponentTarget(of: node, in: tree)
    }

    private func classicEntries(for row: Row) -> [SceneItemsMenuEntry] {
        guard viewController?.document != nil, viewController?.document?.sceneTree == nil else { return [] }
        return [
            classicEntry("Duplicate", row) { _, scene in scene.duplicateItem() },
            classicEntry("Delete", row) { _, scene in scene.removeItem() },
            .division,
            classicEntry("Copy Link", row) { _, scene in scene.copyLink(NSMenuItem()) },
        ]
    }

    private func classicEntry(
        _ title: String, _ row: Row, _ action: @escaping @MainActor (ViewController, SceneDrawView) -> Void
    ) -> SceneItemsMenuEntry {
        SceneItemsMenuEntry(title: title) { [weak self] in
            guard let self, let viewController = self.viewController, let scene = viewController.scene
            else { return }
            self.apply(row)
            action(viewController, scene)
        }
    }

    private func copyLinkEntry(for row: Row) -> SceneItemsMenuEntry {
        SceneItemsMenuEntry(title: "Copy Link") { [weak self] in
            guard let self else { return }
            self.apply(row)
            let place = self.canvas?.linkPlace
            SceneCanvasView.copyLink(
                document: self.viewController?.document, element: place?.element ?? [],
                node: place?.node ?? ""
            ) { [weak canvas = self.canvas] in canvas?.setMessage($0) }
        }
    }

    private func sceneEntries(for row: Row) -> [SceneItemsMenuEntry] {
        guard let canvas, let tree = viewController?.document?.sceneTree,
            let placed = canvas.placed(at: row.path), let node = placed.src
        else { return [] }
        let part = canvas.part(at: row.path) != nil
        let own = node.pos.file == tree.main?.pos.file
        let editable = canvas.written(placed) && own && node.parent != nil
        let text = editable ? tree.source(node.pos.file) : nil

        var groups: [[SceneItemsMenuEntry]] = []
        if node.kind == .use {
            let target = part ? nil : sceneComponentTarget(of: node, in: tree)
            groups.append([
                SceneItemsMenuEntry(title: "Go to Component", enabled: target != nil) { [weak self] in
                    guard let self, let target else { return }
                    self.apply(row)
                    self.viewController?.goToComponent(target)
                }
            ])
        }
        if canvas.screenNode?.mount != nil {
            // Go's insertFromMount leaves the mount and writes the use into the document element; that
            // route is not ported, so an insert here would land in the mounted file.
            groups.append([SceneItemsMenuEntry(title: "Insert Component", enabled: false)])
        }
        if editable, let text {
            let up = moveNodeEdit(text, node, -1) != nil
            let down = moveNodeEdit(text, node, 1) != nil
            let previous = moveNodeIntoEdit(text, node, -1) != nil
            let next = moveNodeIntoEdit(text, node, 1) != nil
            groups.append([
                SceneItemsMenuEntry(
                    title: "Move", enabled: up || down || previous || next,
                    submenu: [
                        command("Up", row, enabled: up) { $0.moveSceneNodeUp(nil) },
                        command("Down", row, enabled: down) { $0.moveSceneNodeDown(nil) },
                        .division,
                        command("Into Previous", row, enabled: previous) { $0.moveSceneNodeIntoPrevious(nil) },
                        command("Into Next", row, enabled: next) { $0.moveSceneNodeIntoNext(nil) },
                    ])
            ])
        }
        groups.append([
            SceneItemsMenuEntry(title: "Zoom to Item", enabled: placed.w > 0 && placed.h > 0) { [weak self] in
                self?.apply(row)
                self?.viewController?.zoomToSelectionAction(nil)
            }
        ])
        groups.append([
            SceneItemsMenuEntry(title: "Delete", enabled: editable) { [weak self] in
                self?.apply(row)
                self?.canvas?.delete(nil)
            }
        ])
        groups.append([copyLinkEntry(for: row)])
        return withSeparators(groups)
    }

    private func command(
        _ title: String, _ row: Row, enabled: Bool, _ action: @escaping @MainActor (ViewController) -> Void
    ) -> SceneItemsMenuEntry {
        SceneItemsMenuEntry(title: title, enabled: enabled) { [weak self] in
            guard let self, let viewController = self.viewController else { return }
            self.apply(row)
            action(viewController)
        }
    }

    /// The groups with a separator between the ones that have commands.
    private func withSeparators(_ groups: [[SceneItemsMenuEntry]]) -> [SceneItemsMenuEntry] {
        var out: [SceneItemsMenuEntry] = []
        for group in groups where !group.isEmpty {
            if !out.isEmpty { out.append(.division) }
            out += group
        }
        return out
    }

    /// Selects the row on the pane and on the canvas, as Go's activateItemRow before a command.
    func apply(_ row: Row) {
        if let outline = sidebar?.itemsOutlineView {
            let index = outline.row(forItem: row)
            if index >= 0, outline.selectedRow != index {
                outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            }
        }
        if let item = row.item {
            viewController?.scene.setActiveItem(item)
            viewController?.scene.revealActiveItem()  // Go's syncItems then revealItem of a row click
        } else if let link = row.link {
            canvas?.selectLink(link)
        } else if !row.path.isEmpty {
            viewController?.selectSceneItem(row.path)
        }
    }

    private var menuActions: [SceneItemsMenuEntry] = []

    private func add(_ entries: [SceneItemsMenuEntry], to menu: NSMenu) {
        for entry in entries {
            if entry.separator {
                menu.addItem(.separator())
                continue
            }
            if !entry.submenu.isEmpty {
                let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                item.isEnabled = entry.enabled
                let submenu = NSMenu(title: entry.title)
                submenu.autoenablesItems = false
                add(entry.submenu, to: submenu)
                item.submenu = submenu
                menu.addItem(item)
                continue
            }
            let item = NSMenuItem(title: entry.title, action: #selector(runMenuEntry(_:)), keyEquivalent: "")
            item.target = self
            item.isEnabled = entry.enabled
            item.tag = menuActions.count
            menuActions.append(entry)
            menu.addItem(item)
        }
    }

    @objc private func runMenuEntry(_ sender: NSMenuItem) {
        guard menuActions.indices.contains(sender.tag) else { return }
        menuActions[sender.tag].run()
    }

    // MARK: - Data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Row)?.kids.count ?? rows.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Row)?.kids[index] ?? rows[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !((item as? Row)?.kids.isEmpty ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        (item as? Row)?.label
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let row = item as? Row else { return false }
        return row.kind == .item || row.component
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier(rawValue: "SceneItemCell")
        var cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
        if cell == nil {
            let view = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 180, height: 20))
            view.identifier = identifier
            let icon = NSImageView()
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.contentTintColor = .secondaryLabelColor
            view.addSubview(icon)
            view.imageView = icon
            let text = NSTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.font = NSFont.menuFont(ofSize: 13)
            text.lineBreakMode = .byTruncatingTail
            view.addSubview(text)
            view.textField = text
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
                icon.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 14),
                icon.heightAnchor.constraint(equalToConstant: 14),
                text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
                text.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
            cell = view
        }
        let row = item as? Row
        let symbol = row?.item is LinkItem || row?.link != nil ? "chevron.right" : "doc"
        cell?.imageView?.image = row?.kind == .hint || row?.kind == .group ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        cell?.textField?.stringValue = row?.label ?? ""
        cell?.textField?.textColor = row?.kind == .group || row?.kind == .hint ? .secondaryLabelColor : .labelColor
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        OutlineNSTableRowView()
    }

    /// Rows of the browser carry their use path, which the canvas reads on a drop.
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard components, let row = item as? Row, row.component else { return nil }
        let pasteboard = NSPasteboardItem()
        pasteboard.setString(row.usePath, forType: .tenniarbComponent)
        pasteboard.setString(row.label, forType: .tenniarbComponentName)
        return pasteboard
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard let outline = notification.object as? NSOutlineView, outline.selectedRow >= 0,
            let row = outline.item(atRow: outline.selectedRow) as? Row
        else {
            sidebar?.showPreview(nil)
            return
        }
        guard row.component else {
            sidebar?.showPreview(nil)
            if !syncing { apply(row) }
            return
        }
        sidebar?.showPreview(row.usePath)
    }
}

/// The list of the Items pane: Return acts on a row as a double click does, and a right click asks the
/// delegate for the commands of the row under the pointer.
final class SceneItemsOutlineView: NSOutlineView {
    var onReturn: (() -> Void)?
    var onMenu: ((Int) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76, let onReturn {
            onReturn()
            return
        }
        super.keyDown(with: event)
    }
}

/// A component as the browser draws it: the piece fitted into the box, centered on a transparent
/// background. An item is its part of the element it sits in, an element whole (go/app/component_preview.go).
enum ComponentPreview {
    /// The screen the preview draws for node: the element or file it sits in built as the canvas builds it,
    /// with no classic values, as go/app/component_preview.go.
    @MainActor
    static func previewScreen(tree: Scene.Tree, node: Scene.Node) -> Scene.Screen? {
        var build = node
        if node.kind != .element && node.kind != .file {
            for p in sequence(first: node.parent, next: { $0?.parent }) {
                if let p, p.kind == .element || p.kind == .file {
                    build = p
                    break
                }
            }
        }
        return tree.buildElement(build, measurer: Scene.TextMeasurer(), eval: sceneEvalVars)
    }

    /// Where the component is drawn in its own element; nil when everything in it draws nothing.
    @MainActor
    static func image(tree: Scene.Tree, node: Scene.Node, size: NSSize = NSSize(width: 160, height: 100)) -> NSImage? {
        guard let screen = previewScreen(tree: tree, node: node), let piece = placed(screen.placed(), of: node)
        else { return nil }
        let box = bounds(piece)
        guard box.width > 0, box.height > 0 else { return nil }

        let scale = min(size.width / box.width, size.height / box.height, 1)
        let density = 2.0  // the image keeps its point size and stays sharp on a Retina screen
        let w = Int(size.width * density)
        let h = Int(size.height * density)
        guard w > 0, h > 0,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setShouldAntialias(true)
        ctx.scaleBy(x: density, y: density)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)  // the scene counts y down
        ctx.translateBy(
            x: (size.width - box.width * scale) / 2 - box.minX * scale,
            y: (size.height - box.height * scale) / 2 - box.minY * scale)
        ctx.scaleBy(x: scale, y: scale)
        ScenePainter(screen: screen).paint(under(piece, screen: screen), ctx)
        guard let cg = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cg, size: size)
    }

    /// Where n is drawn in the tree of placed nodes; nil when it is not drawn.
    private static func placed(_ root: Scene.Placed, of n: Scene.Node) -> Scene.Placed? {
        if root.src === n { return root }
        for k in root.kids {
            if let got = placed(k, of: n) { return got }
        }
        return nil
    }

    /// The box of pl and its drawn kids, in the coordinates of the screen.
    private static func bounds(_ pl: Scene.Placed) -> CGRect {
        var box = CGRect(x: pl.x, y: pl.y, width: pl.w, height: pl.h)
        for k in pl.kids {
            box = box.union(bounds(k))
        }
        return box
    }

    /// The piece under a stand-in root that draws nothing: ScenePainter skips the picture of the root it
    /// is given, and the piece has a picture of its own.
    private static func under(_ pl: Scene.Placed, screen: Scene.Screen) -> Scene.Placed {
        let r = Scene.RNode(kind: .item)
        screen.p.frames[ObjectIdentifier(r)] = Scene.LayoutNode()
        let root = Scene.Placed(src: nil, inst: false, free: true, parent: nil, x: 0, y: 0, w: pl.w, h: pl.h, r: r)
        root.kids = [pl]
        return root
    }
}
