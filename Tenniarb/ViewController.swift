//
//  ViewController.swift
//  Tenniarb
//
//  Created by Andrey Sobolev on 26/05/2017.
//  Copyright © 2017 Andrey Sobolev. All rights reserved.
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
import Tenn
import UniformTypeIdentifiers

private final class PaneSplitView: NSSplitView {
    override func drawDivider(in rect: NSRect) {}
}

class ViewController: NSViewController, IElementModelListener, NSMenuItemValidation, NSSplitViewDelegate, NSTextViewDelegate {

    override func viewDidLayout() {
        super.viewDidLayout()
        adjustSidebarForWindow()
        outlineSidebarController?.layoutItemsMode()
        editorViewController?.layoutCreationBar()
    }

    private func adjustSidebarForWindow() {
        guard !adjustingSidebar else { return }
        adjustingSidebar = true
        defer { adjustingSidebar = false }
        if let split = mainSplitView, split.arrangedSubviews.count > 2 {
            let width = split.bounds.width
            if width < 850 {
                let current = split.arrangedSubviews[0].frame.width
                if savedSidebarWidth == nil { savedSidebarWidth = current }
                let maximum = max(150, width - InspectorController.width - 270)
                if current > maximum + 1 { split.setPosition(maximum, ofDividerAt: 0) }
                if current < 149 { split.setPosition(150, ofDividerAt: 0) }
            } else if width >= 850, let saved = savedSidebarWidth {
                savedSidebarWidth = nil
                split.setPosition(saved, ofDividerAt: 0)
            }
        }
    }

    @IBOutlet weak var scene: SceneDrawView!

    @IBOutlet weak var worldTree: NSOutlineView!

    @IBOutlet var textView: NSTextView!

    var elementStore: ElementModelStore?

    /// The tree of the document in this window; nil for a classic one.
    private var sceneTree: Scene.Tree?

    /// The elements of this document live in scene text, which a save writes: an edit through the classic
    /// model would be lost, so the outline and the canvas write that text instead.
    var isSceneTextDocument: Bool { document?.sceneText != nil }

    private var sceneCodeVisible = true
    private var sceneCodeTimer: DispatchWorkItem?
    private var sceneCodeNode: Scene.Node?
    private var sceneCodeSource = ""
    /// The own text of the node the panel was filled from: a change of it is undo or redo, not an echo.
    private var sceneCodeModelText = ""
    private var sceneCodeApplying = false
    private var sceneCodeSelection: [Int]?

    /// The document this window shows, for the scene canvas to write its edits through.
    weak var document: Document?

    /// The comments of the document this window shows, and the pins of its element on the canvas.
    private var commentsController: CommentsController?
    /// The file the comments controller was made for, so Save As makes a new one.
    private var commentsForURL: URL?

    /// Compare mode of the window, while it is on, and the report rows it puts in the outline.
    private var compareController: CompareController?
    private var compareOutlineSource: CompareOutlineSource?

    /// The sheet of Insert Component…, held while it is open.
    private var componentPicker: ComponentPickerController?
    /// What the slot menu that follows Insert Component… writes and where.
    private var pendingComponent: Scene.Component?
    private var pendingInto: Scene.Node?
    private var pendingSlots: [String] = []
    private weak var pendingCanvas: SceneCanvasView?
    private var pendingCanvasNode: Scene.Node?

    var selectedElement: Element?

    var activeItems: [DiagramItem] = []

    /// The selections Back and Forward walk in this window, and whether one is being shown again.
    private(set) var navigation = NavigateHistory()
    private var restoringNavigation = false

    var updateScheduled: Int = 0
    var updateKindScheduled: ModelEventKind = .Layout
    /// Bumped when the model is replaced: an update scheduled for the tree before it is dropped.
    private var modelGeneration = 0

    var updateElements: [Element] = []

    var itemIndex = 0

    var outlineViewDelegate: OutlineViewControllerDelegate?
    var textViewDelegate: TextPropertiesDelegate?

    var updatingProperties: Bool = false

    @IBOutlet weak var toolsSegmentedControl: NSSegmentedControl!

    var searchBox: SearchBoxViewController?

    var operationBox: OperationController?



    // MARK: - Component Controllers
    var outlineSidebarController: OutlineSidebarController!
    var editorViewController: EditorViewController!
    var propertiesPanelController: PropertiesPanelController!
    var inspectorController: InspectorController!
    @IBAction func clickExtraButton(_ sender: NSSegmentedCell) {
        guard !refuseSceneTextEdit() else { return }
        switch sender.selectedSegment {
        case 0:
            self.scene.addNewItem()
        case 1:
            self.scene.removeItem()
        default: break;
        }
    }

    @IBOutlet weak var windowTitle: NSTextField!

    weak var zoomLabel: NSTextField!

    @IBAction func outlineTextChanged(_ sender: Any) {
        guard let newValue = (sender as? NSTextField)?.stringValue, let active = selectedElement else { return }
        let selectedRow = self.worldTree.selectedRow
        guard let item = self.worldTree.item(atRow: selectedRow) as? Element, item == active, item.name != newValue else {
            return
        }
        if isSceneTextDocument {
            renameSceneRow(item, to: newValue)
            return
        }
        self.elementStore?.updateName(element: item, newValue, undoManager: self.undoManager, refresh: { () -> Void in })
    }

    override func loadView() {
        // Build UI programmatically using component controllers
        let initialFrame = NSRect(x: 0, y: 0, width: 944, height: 764)
        let root = NSView(frame: initialFrame)
        root.wantsLayer = true
        self.view = root

        // Visual effect background
        let vfx = NSVisualEffectView(frame: initialFrame)
        vfx.translatesAutoresizingMaskIntoConstraints = false
        vfx.blendingMode = .withinWindow
        vfx.material = .windowBackground
        vfx.state = .followsWindowActiveState
        root.addSubview(vfx)

        NSLayoutConstraint.activate([
            vfx.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            vfx.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            vfx.topAnchor.constraint(equalTo: root.topAnchor),
            vfx.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        // Main split view (left: outline, right: editor)
        // Use constraints with proper frame to avoid zero-size issues
        let splitView = PaneSplitView(frame: initialFrame)
        splitView.translatesAutoresizingMaskIntoConstraints = false
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        vfx.addSubview(splitView)

        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: vfx.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: vfx.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: vfx.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: vfx.bottomAnchor),
        ])

        // Create component controllers
        outlineSidebarController = OutlineSidebarController()
        outlineSidebarController.viewController = self
        let leftPanel = outlineSidebarController.createView()
        splitView.addArrangedSubview(leftPanel)

        // Right split view (editor + properties)
        let rightSplitView = PaneSplitView()
        rightSplitView.translatesAutoresizingMaskIntoConstraints = false
        rightSplitView.isVertical = false
        rightSplitView.dividerStyle = .thin
        splitView.addArrangedSubview(rightSplitView)

        // The inspector of a scene: the third column, next to the editor and the code.
        inspectorController = InspectorController()
        let inspectorPanel = inspectorController.createView()
        let inspectorContent = NSStackView()
        inspectorContent.orientation = .vertical
        inspectorContent.alignment = .centerX
        inspectorContent.spacing = 0
        inspectorContent.translatesAutoresizingMaskIntoConstraints = false
        let header = inspectorHeader()
        inspectorContent.addArrangedSubview(header)
        inspectorContent.addArrangedSubview(inspectorPanel)
        header.widthAnchor.constraint(equalTo: inspectorContent.widthAnchor).isActive = true
        inspectorPanel.widthAnchor.constraint(equalTo: inspectorContent.widthAnchor).isActive = true
        let inspectorCard = workspaceCard(inspectorContent, background: .windowBackgroundColor)
        splitView.addArrangedSubview(inspectorCard)

        // Configure split view behavior
        splitView.delegate = self
        mainSplitView = splitView
        self.editorSplitView = rightSplitView

        editorViewController = EditorViewController()
        editorViewController.viewController = self
        let editorPanel = editorViewController.createView()
        rightSplitView.addArrangedSubview(workspaceCard(editorPanel, background: .textBackgroundColor))

        propertiesPanelController = PropertiesPanelController()
        propertiesPanelController.viewController = self
        let propertiesPanel = propertiesPanelController.createView()
        let codeCard = workspaceCard(propertiesPanel, background: .windowBackgroundColor)
        self.codeCard = codeCard
        rightSplitView.addArrangedSubview(codeCard)

        // Set holding priorities
        rightSplitView.setHoldingPriority(NSLayoutConstraint.Priority(1), forSubviewAt: 0)
        rightSplitView.setHoldingPriority(NSLayoutConstraint.Priority(1), forSubviewAt: 1)

        // Wire up legacy properties for compatibility
        self.scene = editorViewController.sceneView
        self.windowTitle = editorViewController.titleField
        self.toolsSegmentedControl = outlineSidebarController.toolbar
        self.worldTree = outlineSidebarController.outlineView
        self.textView = propertiesPanelController.textView
        self.zoomLabel = editorViewController.zoomLabel

        // Set initial split positions
        DispatchQueue.main.async {
            splitView.setPosition(264, ofDividerAt: 0)
            if splitView.arrangedSubviews.count > 2 {
                splitView.setPosition(
                    splitView.bounds.width - InspectorController.width - splitView.dividerThickness,
                    ofDividerAt: 1)
            }
            let totalHeight = rightSplitView.bounds.height
            if totalHeight > 0 {
                let textScrollHeight: CGFloat = 127
                rightSplitView.setPosition(totalHeight - textScrollHeight - rightSplitView.dividerThickness, ofDividerAt: 0)
            }
        }
    }

    // MARK: - NSSplitViewDelegate Methods

    // Properties to hold references to the split views
    private var mainSplitView: NSSplitView?
    private var editorSplitView: NSSplitView?
    private weak var codeCard: NSView?
    private var savedSidebarWidth: CGFloat?
    private var adjustingSidebar = false
    private var inspectorHidden = false
    private var savedInspectorWidth: CGFloat = InspectorController.width
    private weak var inspectorSearchButton: NSButton?
    private weak var inspectorCodeButton: NSButton?

    private func inspectorHeader() -> NSView {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let search = NSButton()
        let code = NSButton()
        let inspector = NSButton()
        search.target = self
        search.action = #selector(showSearchBox(_:))
        code.target = self
        code.action = #selector(toggleSceneCode(_:))
        inspector.target = self
        inspector.action = #selector(toggleInspector(_:))
        for (button, label, symbol) in [(search, "Search", "magnifyingglass"), (code, "Toggle Code", "rectangle.bottomthird.inset.filled"),
                                        (inspector, "Toggle Inspector", "sidebar.right")] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        }
        inspectorSearchButton = search
        inspectorCodeButton = code
        let controls = NSStackView(views: [search, code, inspector])
        controls.orientation = .horizontal
        controls.spacing = 2
        controls.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -6),
            controls.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        return header
    }

    @objc private func toggleInspector(_ sender: Any?) {
        guard let split = mainSplitView, split.arrangedSubviews.count > 2 else { return }
        if !inspectorHidden { savedInspectorWidth = split.arrangedSubviews[2].frame.width }
        inspectorHidden.toggle()
        inspectorController.containerView.isHidden = inspectorHidden
        inspectorSearchButton?.isHidden = inspectorHidden
        inspectorCodeButton?.isHidden = inspectorHidden
        split.setPosition(split.bounds.width - (inspectorHidden ? 44 : savedInspectorWidth), ofDividerAt: 1)
    }

    private func workspaceCard(_ content: NSView, background: NSColor) -> NSView {
        let wrapper = NSView()
        let card = NSBox()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.boxType = .custom
        card.titlePosition = .noTitle
        card.borderType = .lineBorder
        card.borderWidth = 1
        card.borderColor = .separatorColor
        card.cornerRadius = 9
        card.fillColor = background
        card.contentViewMargins = .zero
        wrapper.addSubview(card)
        content.translatesAutoresizingMaskIntoConstraints = false
        card.contentView!.addSubview(content)
        let trailing = card.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -4)
        trailing.priority = .defaultHigh
        let bottom = card.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -4)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 4),
            trailing,
            card.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 4),
            bottom,
            content.leadingAnchor.constraint(equalTo: card.contentView!.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: card.contentView!.trailingAnchor),
            content.topAnchor.constraint(equalTo: card.contentView!.topAnchor),
            content.bottomAnchor.constraint(equalTo: card.contentView!.bottomAnchor),
        ])
        return wrapper
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        return false  // Prevent collapsing of subviews
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int)
        -> CGFloat
    {
        if splitView == mainSplitView {
            // No collapsing of any pane: the inspector is the last one, so its right edge follows the
            // window. However, keep it from becoming the widest thing in the window.
            if dividerIndex == 0 { return 150 }
            return splitView.bounds.width - InspectorController.maxWidth
        } else if splitView == editorSplitView {
            // Minimum height for editor area (bottom part)
            return 200
        }
        return proposedMinimumPosition
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int)
        -> CGFloat
    {
        if splitView == mainSplitView {
            // Maximum left panel width, and the room the inspector keeps at the last divider
            if dividerIndex == 0 { return 400 }
            return splitView.bounds.width - (inspectorHidden ? 44 : InspectorController.minWidth)
        } else if splitView == editorSplitView {
            // Maximum height for editor area, leaving at least 50px for text
            return splitView.frame.height - 50
        }
        return proposedMaximumPosition
    }

    /// The inspector keeps its width when the window resizes; the middle column takes the room.
    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool {
        splitView != mainSplitView || view === editorSplitView
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard notification.object as? NSSplitView === mainSplitView else { return }
        adjustSidebarForWindow()
        outlineSidebarController?.layoutItemsMode()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        // Setup component controllers
        outlineSidebarController.setupDelegate()
        propertiesPanelController.setupDelegate(self)
        editorViewController.onLoad(self)
        editorViewController.setupExportMenu(viewController: self)
        inspectorController.attach(canvas: editorViewController.sceneCanvas?.canvas, document: document)
        editorViewController.showScene(sceneTree)
        inspectorSearchButton?.isEnabled = sceneTree == nil
        reloadSceneItems()
        installComments()
        installNavigationHistory()

        // Legacy delegate setup for compatibility
        self.outlineViewDelegate = OutlineViewControllerDelegate(self)
        worldTree.delegate = self.outlineViewDelegate
        worldTree.dataSource = self.outlineViewDelegate

        self.textViewDelegate = TextPropertiesDelegate(self, self.textView!)
        if sceneTree != nil {
            textView.delegate = self
            refreshSceneCode()
        }

        // Set up zoom level callback to update the label
        scene.onZoomChanged = { [weak self] percentage in
            self?.updateZoomLabel(percentage)
        }

        if elementStore != nil && self.scene != nil {
            setElementModel(elementStore: elementStore!)
        }

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(darkModeChanged), name: NSNotification.Name(rawValue: "AppleInterfaceThemeChangedNotification"),
            object: nil)
    }
    deinit {
        // Unregister distributed notifications
        DistributedNotificationCenter.default().removeObserver(self)
    }

    override func viewDidAppear() {
        editorViewController?.onAppear()
    }

    @objc func darkModeChanged(_ notif: NSNotification) {
        DispatchQueue.main.asyncAfter(
            deadline: .now() + 0.2,
            execute: {
                self.scene.scheduleRedraw()
                self.editorViewController?.sceneCanvas?.canvas.needsDisplay = true
                if let delegate = self.textViewDelegate {
                    delegate.highlight()
                }
            })
    }

    @IBAction func elementToolbarAction(_ sender: NSSegmentedCell) {
        switch sender.selectedSegment {
        case 0:  // This is add of new element.
            handleAddElement()
        case 1:  // This is remove of selected element.
            handleRemoveElement()
        case 2:  // This is options for selected element.
            handleElementOptions()
        default:
            break
        }
    }

    // Wrapper for programmatic segmented controls:
    // Programmatic NSSegmentedControl will send the control as sender, so forward to existing IBAction (which expects NSSegmentedCell).
    @objc func leftToolbarAction(_ sender: NSSegmentedControl) {
        if let cell = sender.cell as? NSSegmentedCell {
            elementToolbarAction(cell)
        }
    }

    // Wrapper for the top-right segmented control that forwards to the existing IBAction signature.
    @objc func extraSegmentAction(_ sender: NSSegmentedControl) {
        if let cell = sender.cell as? NSSegmentedCell {
            clickExtraButton(cell)
        }
    }

    fileprivate func hideSearchBox() {
        hideView(searchBox)
        searchBox = nil
    }

    fileprivate func hideView(_ controller: NSViewController?) {
        if let c = controller {
            if c.view.window != nil {
                dismiss(c)
            }
        }
    }
    func hideOperationBox() {
        hideView(operationBox)
        operationBox = nil
    }

    @IBAction func pasteAsItem(_ sender: NSMenuItem) {
        scene?.pasteAsItem(sender)
    }
    @IBAction func pasteAsItemSet(_ sender: NSMenuItem) {
        scene?.pasteAsItemSet(sender)
    }

    @IBAction func selectAllItemsKind(_ sender: NSMenuItem) {
        scene.selectAllByKind(kind: ItemKind.Item)
    }

    @IBAction func selectAllLinks(_ sender: NSMenuItem) {
        scene.selectAllByKind(kind: ItemKind.Link)
    }

    @IBAction func showSearchBox(_ sender: Any?) {
        if let active = self.selectedElement {
            hideSearchBox()

            // Instantiate programmatically (no storyboard)
            let sb = SearchBoxViewController()
            sb.setElement(active)

            sb.parentView = self.view

            // Avoid retaining self in closure strongly
            sb.closeAction = { [weak self] in self?.hideSearchBox() }
            sb.setActive = { [weak self] (item) in
                guard let self = self else { return }
                self.scene.setActiveItem(item)
                self.scene.centerItem(item, 120)
            }

            // Reasonable default size for the popover
            sb.preferredContentSize = NSSize(width: 400, height: 180)

            self.searchBox = sb

            self.present(sb, asPopoverRelativeTo: self.view.frame, of: self.view, preferredEdge: .maxX, behavior: .transient)
        }
    }

    @IBAction func showOperationBox(_ sender: NSMenuItem) {
        showOperationBox()
    }
    func showOperationBox() {
        if self.activeItems.count > 0, let element = self.selectedElement, let store = self.elementStore {
            hideOperationBox()

            // Instantiate OperationController programmatically
            let operations = OperationController()
            operations.setController(self)
            operations.setStore(store)
            operations.setElement(element)
            operations.setItems(self.activeItems)
            operations.preferredContentSize = NSSize(width: 300, height: 50)

            self.operationBox = operations

            let bounds = self.scene.getSelectionBounds()
            self.present(
                operations, asPopoverRelativeTo: NSRect(origin: bounds.origin, size: bounds.size),
                of: self.scene, preferredEdge: .minY, behavior: .transient)
        }
    }

    @objc func showHelp(_ sender: Any?) {
        // Show help in a separate window (programmatic)
        let helpController = HelpController()
        let helpWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false)
        helpWindow.contentViewController = helpController
        let wc = NSWindowController(window: helpWindow)
        wc.showWindow(self)
    }

    @objc func zoomOutAction(_ sender: NSButton) {
        if let canvas = editorViewController?.shownCanvas {
            canvas.zoomOut(nil)
            return
        }
        scene?.zoomOut(nil)
    }

    @objc func zoomInAction(_ sender: NSButton) {
        if let canvas = editorViewController?.shownCanvas {
            canvas.zoomIn(nil)
            return
        }
        scene?.zoomIn(nil)
    }

    @objc func resetZoomAction(_ sender: NSButton) {
        if let canvas = editorViewController?.shownCanvas {
            canvas.resetZoom(nil)
            return
        }
        scene?.resetZoom(nil)
    }

    @objc func zoomToFitAction(_ sender: Any?) {
        if let canvas = editorViewController?.shownCanvas { canvas.zoomToFit(nil) } else { scene?.zoomToFit() }
    }

    @objc func zoomToSelectionAction(_ sender: Any?) {
        editorViewController?.shownCanvas?.zoomToSelection(nil)
    }

    func updateZoomLabel(_ percentage: Int) {
        zoomLabel?.stringValue = "\(percentage)%"
    }

    @IBAction func selectAllItems(_ sender: NSMenuItem) {
        guard let responder = self.view.window?.firstResponder else {
            return
        }
        if responder == self.scene {
            self.scene.selectAllItems()
            return
        } else if responder == self.textView {
            self.textView.selectAll(sender)
            return
        }
        super.selectAll(sender)
    }

    @IBAction func selectNoneItems(_ sender: NSMenuItem) {
        guard let responder = self.view.window?.firstResponder else {
            return
        }
        if responder == self.scene {
            self.scene.selectNoneItems()
        } else if responder == self.textView {
            self.textView.setSelectedRange(NSRange(location: 0, length: 0))
        }
    }

    @IBAction func editTitle(_ sender: NSMenuItem) {
        if let active = self.scene?.activeItems.first {
            scene.setActiveItem(active)
            scene?.editTitle(active, .Name)
        }
    }
    @IBAction func editBody(_ sender: NSMenuItem) {
        if let active = self.scene?.activeItems.first {
            scene.setActiveItem(active)
            scene?.editTitle(active, .Body)
        }
    }

    @IBAction func editValue(_ sender: NSMenuItem) {
        if let active = self.scene?.activeItems.first {
            scene.setActiveItem(active)
            scene?.editTitle(active, .Value)
        }
    }

    @IBAction func quickEdit(_ sender: NSMenuItem) {
        showOperationBox()
    }

    /// Edit > Add in a scene: the node kinds and the lines each one starts as, as go/app's SceneKinds.
    static let sceneAddKinds: [(title: String, body: String)] = [
        ("Frame", "width 200; height 120; auto-layout column; gap 8; padding 8; color #ffffff"),
        ("Row", "width 200; height 40; auto-layout row; gap 8; color #ffffff"),
        ("Text", #"title "Text"; font-size 14"#),
        ("Box", "width 100; height 100; color #ffffff"),
    ]

    static let screenSizes = [
        ("Desktop", 1440, 900), ("Laptop", 1280, 800), ("Tablet", 834, 1194), ("Phone", 390, 844),
    ]

    var canCreateFirstScreen: Bool {
        guard document?.isClassicDiagram == true, let model = elementStore?.model,
            model.items.isEmpty, model.elements.count == 1, let element = model.elements.first,
            (selectedElement == nil || selectedElement === element), element.items.isEmpty, element.elements.isEmpty
        else { return false }
        return true
    }

    func createFirstScreen(_ index: Int) {
        guard canCreateFirstScreen, Self.screenSizes.indices.contains(index), let document,
            let store = elementStore, let element = store.model.elements.first else { return }
        if selectedElement == nil { onElementSelected(element) }
        let (_, width, height) = Self.screenSizes[index]
        let item = DiagramItem(kind: .Item, name: "Screen")
        item.properties.append(TennNode.newCommand("pos", TennNode.newIntNode(0), TennNode.newIntNode(0)))
        item.properties.append(TennNode.newCommand("width", TennNode.newIntNode(width)))
        item.properties.append(TennNode.newCommand("height", TennNode.newIntNode(height)))
        item.properties.append(TennNode.newCommand("auto-layout", TennNode.newIdent("column")))
        item.properties.append(TennNode.newCommand("color", TennNode.newIdent("#ffffff")))
        store.add(element, item, undoManager: document.undoManager, refresh: {})
        document.synchronizeClassicScene()
        guard let canvas = editorViewController?.sceneCanvas?.canvas,
            let node = canvas.screenNode?.content.first(where: { $0.name == "Screen" }) else { return }
        canvas.selectSource(at: node.range.start, file: node.pos.file)
    }

    @IBAction func addLinkedItem(_ sender: NSMenuItem) {
        scene?.addNewItem()
    }

    @IBAction func addLinkedStyledItem(_ sender: NSMenuItem) {
        scene?.addNewItem(copyProps: true)
    }

    @IBAction func addFreeItem(_ sender: NSMenuItem) {
        scene?.addTopItem()
    }

    /// Edit > Add of a scene: the kind of the menu item, by tag, as go/app's addEntries.
    @objc func addSceneKind(_ sender: NSMenuItem) {
        addSceneKindAt(sender.tag)
    }

    func addSceneKindAt(_ index: Int) {
        guard ViewController.sceneAddKinds.indices.contains(index) else { return }
        let kind = ViewController.sceneAddKinds[index]
        addSceneNode(kind: kind.title, body: kind.body)
    }

    func addOutlineItem() {
        guard let document, worldTree.selectedRow >= 0,
            let selected = worldTree.item(atRow: worldTree.selectedRow) as? Element,
            selected === selectedElement else { return }
        if let file = document.fileURL, !FileManager.default.isWritableFile(atPath: file.path) { return }
        if sceneTree != nil {
            guard selectedSceneElementNode != nil else { return }
            let before = document.sceneText
            let kind = ViewController.sceneAddKinds[0]
            addSceneNode(kind: kind.title, body: kind.body, forceScreen: true)
            if document.sceneText != before, let canvas = editorViewController?.shownCanvas {
                canvas.window?.makeFirstResponder(canvas)
            }
        } else {
            guard scene.element === selected, scene.store != nil else { return }
            scene.addTopItem()
            scene.window?.makeFirstResponder(scene)
        }
    }

    /// The node a new item goes into: the selected item or use, else the element the canvas shows. A part
    /// of an instance is not a target: its use defines the component for every instance.
    static func sceneAddTarget(selected: Scene.Node?, isPart: Bool, screen: Scene.Node) -> Scene.Node {
        guard !isPart, let selected, selected.kind == .item || selected.kind == .use else { return screen }
        return selected
    }

    /// Writes a new item of kind as a child of the selected item, use or element, as go/app's addSceneItem:
    /// only a child of the element gets a free place, one undo step.
    private func addSceneNode(kind: String, body: String, forceScreen: Bool = false) {
        guard let document, let canvas = editorViewController?.sceneCanvas?.canvas, let screen = canvas.screenNode
        else { return }
        guard screen.kind == .element else {
            canvas.setMessage("Choose a scene element first.")
            return
        }
        guard canvas.screen?.classic != true else {
            canvas.setMessage("Screens and components go into a scene element: this element is classic.")
            return
        }
        let target = forceScreen ? screen : ViewController.sceneAddTarget(
            selected: canvas.selectedNode, isPart: canvas.part(at: canvas.selection) != nil, screen: screen)
        let spot = target === screen ? canvas.freeSpot() : nil
        do {
            let offset = try document.insertSceneItem(kind, body: body, into: target, spot: spot)
            canvas.setMessage(nil)
            canvas.selectSource(at: offset, file: (target.mount ?? target).pos.file)
            canvas.revealSelection()
            reloadSceneItems()
        } catch {
            canvas.setMessage(error.localizedDescription)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let action = menuItem.action {

            if action == #selector(addSceneKind(_:)) {
                menuItem.isHidden = sceneTree == nil
                return sceneTree != nil && editorViewController?.sceneCanvas?.canvas.screen?.classic != true
            }
            if action == #selector(addFreeItem(_:)) || action == #selector(addLinkedItem(_:))
                || action == #selector(addLinkedStyledItem(_:))
            {
                menuItem.isHidden = sceneTree != nil
                return sceneTree == nil
            }
            if action == #selector(moveSceneNodeUp(_:)) || action == #selector(moveSceneNodeDown(_:)) {
                return movableSceneNode != nil || selectedSceneElementNode != nil
            }
            if action == #selector(moveSceneNodeIntoPrevious(_:)) || action == #selector(moveSceneNodeIntoNext(_:)) {
                return movableSceneNode != nil
            }
            if action == #selector(renameSelection(_:)) {
                guard sceneTree != nil else { return selectedElement.map { $0.kind != .Root } ?? false }
                guard let canvas = editorViewController?.sceneCanvas?.canvas else { return false }
                return canvas.selectedNode != nil || canvas.screenNode != nil
            }
            if action == #selector(exportSelectionPNG(_:)) || action == #selector(exportSelectionPNGAtScale(_:)) {
                return canExportSelection
            }
            if action == #selector(exportSVG(_:)) {
                return sceneTree != nil
            }
            if action == #selector(toggleSceneCode(_:)) {
                menuItem.state = sceneCodeVisible ? .on : .off
                return true
            }
            if action == #selector(exportPagesPNG(_:)) || action == #selector(exportPagesPDF(_:)) {
                return document != nil && selectedElement != nil
            }
            if action == #selector(selectAllItems(_:)) {
                if self.view.window?.firstResponder == self.scene {
                    return true
                }
            }
            if action == #selector(importPenFile(_:)) {
                return true
            }
            if action == #selector(self.showSearchBox(_:)) {
                return sceneTree == nil
            }
            if action == #selector(navigateBack(_:)) {
                return navigation.can(-1, valid: navigationValid)
            }
            if action == #selector(navigateForward(_:)) {
                return navigation.can(1, valid: navigationValid)
            }
            if action == #selector(self.showCommentList(_:)) {
                return commentsForDocument() != nil
            }
            if action == #selector(self.toggleShowResolvedComments(_:)) {
                guard let comments = commentsForDocument() else { return false }
                menuItem.state = comments.showResolved ? .on : .off
                return true
            }
            if action == #selector(self.toggleCompare(_:)) {
                menuItem.state = compareController?.isOn == true ? .on : .off
                return document != nil
            }
            if action == #selector(self.revertCompareNode(_:)) {
                guard compareController?.isOn == true, let node = compareMenuRow()?.node else { return false }
                return node.status != nil
            }
            if action == #selector(self.showCompareNode(_:)) {
                return compareController?.isOn == true && compareMenuRow()?.node != nil
            }
            if action == #selector(self.stopCompare(_:)) {
                return compareController?.isOn == true
            }
            if action == #selector(selectAllLinks) || action == #selector(selectAllItemsKind) {
                return true
            }
            if action == #selector(self.zoomToFitAction(_:)) {
                return editorViewController?.shownCanvas != nil || (!isSceneTextDocument && selectedElement != nil)
            }
            if action == #selector(self.zoomToSelectionAction(_:)) {
                return editorViewController?.shownCanvas != nil
            }
            if action == #selector(self.editTitle(_:)) || action == #selector(self.editBody(_:)) || action == #selector(self.editValue(_:))
                || action == #selector(self.showOperationBox(_:))
            {
                return !self.scene.activeItems.isEmpty
            }
            if action == #selector(duplicateItem) {
                if isSceneTextDocument { return canDuplicateSceneElement }
                switch findTarget() {
                case .WorldTree:
                    return true
                case .SceneView:
                    return !self.scene.activeItems.isEmpty
                default:
                    break
                }
            }
            if action == #selector(inheritItem) {
                if isSceneTextDocument { return false }
                switch findTarget() {
                case .WorldTree:
                    return true
                case .SceneView:
                    return !self.scene.activeItems.isEmpty
                default:
                    break
                }
            }
        }
        return false
    }

    enum FindTargetResult {
        case Unknown
        case WorldTree
        case SceneView
    }

    fileprivate func findTarget() -> FindTargetResult {
        var target: FindTargetResult = .Unknown
        if let responder = self.view.window?.firstResponder {
            if responder == self.worldTree {
                target = .WorldTree
            } else if responder == self.scene {
                target = .SceneView
            } else {
                // Check if first responsed has super view of worldTree
                if let view = responder as? NSView {

                    var p: NSView? = view
                    while p != nil {
                        if p == self.worldTree {
                            target = .WorldTree
                            break
                        }
                        p = p?.superview
                    }
                }

            }
        }
        return target
    }

    @IBAction public func duplicateItem(_ sender: NSMenuItem) {
        if isSceneTextDocument {
            guard canDuplicateSceneElement else { return }
            duplicateSceneElement()
            return
        }
        switch findTarget() {
        case .WorldTree:
            duplicateOutlineElement()
        case .SceneView:
            scene?.duplicateItem()
        default:
            break
        }
    }

    /// Duplicates the selected outline row, whatever has focus: the classic element and its items are
    /// cloned into its parent as one undo step.
    func duplicateOutlineElement() {
        guard let active = worldTree.item(atRow: worldTree.selectedRow) as? Element,
            let parent = active.parent
        else { return }
        let elementCopy = active.clone()
        elementStore?.add(
            parent, elementCopy, undoManager: self.undoManager,
            refresh: { () -> Void in
                DispatchQueue.main.async(execute: {
                    if parent.kind == .Root {
                        self.worldTree.reloadData()
                    } else {
                        self.worldTree.reloadItem(parent, reloadChildren: true)
                        self.worldTree.expandItem(parent)
                    }
                })
            })
    }

    @IBAction public func inheritItem(_ sender: NSMenuItem) {
        guard !refuseSceneTextEdit() else { return }
        switch findTarget() {
        case .WorldTree, .SceneView:
            if let active = self.selectedElement {
                let elementCopy = active.clone()

                let refs = Element.prepareItemRefs(elementCopy.items)

                for itm in elementCopy.items {
                    // Make clean propertirs
                    itm.properties = ModelProperties()

                    // Calculate index of item
                    let cmd = TennNode.newCommand(PersistenceStyleKind.Inherit.name, TennNode.newStrNode("../\(itm.name)"))
                    if let ind = refs[itm] {
                        cmd.add(TennNode.newIntNode(ind))
                    }
                    itm.properties.append(cmd)
                }

                self.elementStore?.add(
                    active, elementCopy, undoManager: self.undoManager,
                    refresh: { () -> Void in
                        DispatchQueue.main.async(execute: {
                            if active.parent!.kind == .Root {
                                self.worldTree.reloadData()
                            } else {
                                self.worldTree.reloadItem(active.parent!, reloadChildren: true)
                                self.worldTree.expandItem(active.parent!)
                            }
                        })
                    })
            }
        default:
            break
        }
    }

    /// Refuses an edit that goes through the classic model of a scene-text document: a change there would
    /// be dropped by the next save. The outline and the canvas write the scene text instead.
    @discardableResult
    func refuseSceneTextEdit(_ what: String = "editing the diagram items") -> Bool {
        guard isSceneTextDocument else { return false }
        linkMessage("This document is saved from its scene text: \(what) is not available here.")
        return true
    }

    public func handleAddElement() {
        if isSceneTextDocument {
            addSceneElement()
            return
        }
        let newEl = Element(name: "Unnamed element: " + String(itemIndex))
        self.itemIndex += 1
        var active: Element?
        if let sel = self.selectedElement {
            active = sel
        } else {
            // Add root item
            active = self.elementStore?.model
        }
        if let act = active {
            self.elementStore?.add(
                act, newEl, undoManager: self.undoManager,
                refresh: { () -> Void in
                    DispatchQueue.main.async(execute: {
                        if act.kind == .Root {
                            self.worldTree.reloadData()
                        } else {
                            self.worldTree.reloadItem(act, reloadChildren: true)
                            self.worldTree.expandItem(act)
                        }
                    })
                })
        }

    }
    public func handleRemoveElement() {
        if isSceneTextDocument {
            removeSceneElement()
            return
        }
        if let active = self.selectedElement {
            if let parent = active.parent {
                //                _ = parent.remove(active)

                if parent.kind == .Root {
                    selectedElement = nil
                } else {
                    selectedElement = parent
                }

                self.elementStore?.remove(
                    parent, active, undoManager: self.undoManager,
                    refresh: { () -> Void in
                        DispatchQueue.main.async(execute: {
                            if parent.kind == .Root {
                                self.worldTree.reloadData()
                            } else {
                                self.worldTree.reloadItem(parent, reloadChildren: true)
                                self.worldTree.expandItem(parent)
                            }
                        })
                    })
            }
        }
    }

    /// Element > New element of a scene-text document: the text gains an element under the selected row,
    /// or at the end of the file, one undo step, and the new row is shown and selected.
    private func addSceneElement() {
        guard let document else { return }
        let canvas = editorViewController?.sceneCanvas?.canvas
        do {
            let path = try document.addSceneElement(under: selectedSceneElementNode)
            canvas?.setMessage(nil)
            editorViewController?.showSceneElement(path)
            reloadSceneItems()
            reloadOutline()
        } catch {
            canvas?.setMessage(error.localizedDescription)
        }
    }

    /// Element > Delete of a scene-text document: the text loses the element with its children, one undo
    /// step, and the nearest parent row is shown; the file root has no row.
    private func removeSceneElement() {
        guard let document, let node = selectedSceneElementNode else { return }
        let canvas = editorViewController?.sceneCanvas?.canvas
        do {
            let parent = try document.deleteSceneElement(node)
            canvas?.setMessage(nil)
            if parent == nil {
                selectedElement = nil
                worldTree.deselectAll(nil)
            }
            editorViewController?.showSceneElement(parent)
            reloadSceneItems()
            reloadOutline()
        } catch {
            canvas?.setMessage(error.localizedDescription)
        }
    }

    /// Element > Duplicate of a scene-text document: the text of the element goes at the end of its
    /// parent, one undo step, and the copy is shown and selected.
    private func duplicateSceneElement() {
        guard let node = selectedSceneElementNode else { return }
        duplicateSceneElement(node)
    }

    /// Duplicate of the element node: the text goes at the end of its parent, one undo step, and the copy
    /// is shown and selected.
    private func duplicateSceneElement(_ node: Scene.Node) {
        guard let document else { return }
        let canvas = editorViewController?.sceneCanvas?.canvas
        do {
            let path = try document.duplicateSceneElement(node)
            canvas?.setMessage(nil)
            editorViewController?.showSceneElement(path)
            reloadSceneItems()
            reloadOutline()
        } catch {
            canvas?.setMessage(error.localizedDescription)
        }
    }

    /// Duplicate from the outline context menu: the selected row, which menu(for:) sets to the row under
    /// the cursor.
    func duplicateSceneRowFromOutline() {
        guard isSceneTextDocument, let element = worldTree.item(atRow: worldTree.selectedRow) as? Element,
            let node = sceneElementNode(element)
        else { return }
        duplicateSceneElement(node)
    }
    private func handleElementOptions() {

    }

    override var representedObject: Any? {
        didSet {
            // Update the view, if already loaded.
        }
    }

    override func present(
        _ viewController: NSViewController, asPopoverRelativeTo positioningRect: NSRect, of positioningView: NSView,
        preferredEdge: NSRectEdge, behavior: NSPopover.Behavior
    ) {

        if let vc = viewController as? SourcePopoverViewController {
            if let active = self.selectedElement {
                vc.setElement(element: active)

                super.present(
                    viewController, asPopoverRelativeTo: positioningRect, of: positioningView, preferredEdge: preferredEdge,
                    behavior: behavior)
                return
            }
        }

        if let vc = viewController as? SyncViewController {
            if let active = self.selectedElement {
                vc.setElement(element: active)
                vc.setViewController(self)

                super.present(
                    viewController, asPopoverRelativeTo: positioningRect, of: positioningView, preferredEdge: preferredEdge,
                    behavior: behavior)
                return
            }
        }

        super.present(
            viewController, asPopoverRelativeTo: positioningRect, of: positioningView, preferredEdge: preferredEdge, behavior: behavior)
    }

    func onElementSelected(_ element: Element?) {
        if selectedElement != element {
            scene?.cancelRectangle()
            self.selectedElement = element
            self.activeItems = []
            self.editorViewController?.refreshCreationBar()
            self.inspectorController?.showClassic(items: [], element: element)

            if let el = element {
                self.scene.setActiveElement(el)
                self.refreshCommentPins()
                if sceneTree != nil, let path = document?.sceneElementPath(of: el) {
                    editorViewController?.showSceneElement(path)
                }
                reloadSceneItems()

                self.updateTextProperties()
                self.navigationSync()
            }
        }
    }

    /// Shows the place a link names in this window, as go/app's gotoLink: the element, its node, and a
    /// line for what the file does not have.
    func showLink(element: [String], node: String) {
        guard isViewLoaded, let document else { return }
        if let window = view.window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
        guard let target = LinkOpen.target(in: document, element: element, node: node) else {
            linkMessage("No element \(element.joined(separator: ".")) in this file.")
            return
        }
        if let path = target.elementPath {
            editorViewController?.showSceneElement(path)
            if let element = document.sceneElement(at: path) {
                outlineSidebarController?.setSelectedElement(element, reveal: true)
            }
            reloadSceneItems()
            guard !node.isEmpty else { return }
            let canvas = editorViewController?.sceneCanvas?.canvas
            canvas?.setMessage(nil)
            if canvas?.selectNode(node) == true {
                canvas?.revealSelection()
            } else {
                linkMessage("No node \(node) in the element \(element.joined(separator: ".")).")
            }
            return
        }
        guard let selected = target.element else { return }
        onElementSelected(selected)
        outlineSidebarController?.setSelectedElement(selected, reveal: true)
        guard !node.isEmpty else { return }
        if let item = target.item {
            scene?.setActiveItem(item)
        } else {
            linkMessage("No node \(node) in the element \(element.joined(separator: ".")).")
        }
    }

    /// Go to Component of a use row: shows the place the definition is written and selects it, as
    /// go/app's goToComponentNode. A root item has no element path: the element that mounts its file
    /// draws it, so this window shows that element; a place this document does not show is reported.
    @MainActor
    func goToComponent(_ target: SceneComponentTarget) {
        guard let document, let tree = document.sceneTree else { return }
        if target.element.isEmpty {
            let file = tree.file(target.file)
            if let file, let node = CommentPaths.node(at: target.node, from: file),
                let path = sceneMountPath(of: file, in: tree)
            {
                editorViewController?.showSceneElement(path)
                reloadSceneItems()
                selectSceneSource(node)
                return
            }
            if target.file == tree.main?.pos.file {
                linkMessage(
                    "The component is at the root of \(target.file), which no screen of this document shows.")
                return
            }
        }
        if target.file == tree.main?.pos.file {
            showLink(element: target.element, node: target.node)
            editorViewController?.sceneCanvas?.canvas.revealSelection()
            return
        }
        let url = tree.root.appendingPathComponent(target.file)
        guard FileManager.default.fileExists(atPath: url.path) else {
            linkMessage("The component is written in \(target.file), which this document does not mount.")
            return
        }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] opened, _, error in
            MainActor.assumeIsolated {
                guard let opened = opened as? Document else {
                    self?.linkMessage(
                        "Could not open \(target.file): \(error?.localizedDescription ?? "not a document").")
                    return
                }
                opened.showWindows()
                opened.vc?.showLink(element: target.element, node: target.node)
                opened.vc?.editorViewController?.sceneCanvas?.canvas.revealSelection()
            }
        }
    }

    /// The element of this document that mounts a file, as go/app's showMount: its path from the root;
    /// nil when no element mounts the file.
    private func sceneMountPath(of file: Scene.Node, in tree: Scene.Tree) -> [Int]? {
        var found: [Int]?
        func walk(_ nodes: [Scene.Node], _ path: [Int]) {
            for (i, n) in nodes.enumerated() {
                if found != nil { return }
                if n.mount === file {
                    found = path + [i]
                    return
                }
                walk(n.elems, path + [i])
            }
        }
        walk(tree.main?.elems ?? [], [])
        return found
    }

    /// Selects the drawn node a definition expands to, as go/app's selectComponent: by identity, since
    /// two files can hold a node at the same offset.
    private func selectSceneSource(_ node: Scene.Node) {
        guard let canvas = editorViewController?.sceneCanvas?.canvas, let root = canvas.placed else { return }
        var found: [Int]?
        func walk(_ pl: Scene.Placed, _ path: [Int]) {
            if found != nil { return }
            for (i, k) in pl.kids.enumerated() {
                if k.src === node {
                    found = path + [i]
                    return
                }
                walk(k, path + [i])
            }
        }
        walk(root, [])
        canvas.select(found)
        if found != nil { canvas.revealSelection() }
    }

    /// Says what a link could not show or copy; a classic window has no banner, so it asks.
    func linkMessage(_ text: String, title: String = "Open Link") {
        if sceneTree != nil {
            editorViewController?.sceneCanvas?.canvas.setMessage(text)
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    func updateTextProperties() {
        guard document?.sceneTree == nil else { return }
        inspectorController?.refresh()
        if let element = self.selectedElement, let delegate = self.textViewDelegate {
            DispatchQueue.main.async(execute: {
                delegate.setTextValue(element, self.activeItems.first)
            })
        }
    }

    func updateWindowTitle() {
        var value = (self.elementStore?.model.modelName ?? "Unnamed model")
        if value.hasSuffix(".tenn") {
            value = String(value[value.startIndex..<value.index(value.endIndex, offsetBy: -5)])
        }
        if self.elementStore?.modified ?? false {
            value += "*"
        }
        self.title = value
        self.windowTitle.stringValue = value
        // A Save As names another file: the report of the old one is not this document any more.
        if let compare = compareController, compare.isOn, !compare.isCurrent() {
            closeCompare()
        }
    }

    /// Puts the canvas of a scene document in the window, or the classic one when tree is nil.
    func setSceneTree(_ tree: Scene.Tree?) {
        sceneTree = tree
        inspectorSearchButton?.isEnabled = tree == nil
        if isViewLoaded {
            textViewDelegate?.changes += 1
            textView.delegate = tree == nil ? textViewDelegate : self
            if tree == nil {
                sceneCodeTimer?.cancel()
                sceneCodeNode = nil
                textView.isEditable = true
            }
            codeCard?.isHidden = !sceneCodeVisible
            if tree == nil, let delegate = textViewDelegate {
                delegate.setTextValue(delegate.element, delegate.diagramItem, force: true)
            }
            editorViewController?.showScene(tree)
            reloadSceneItems()
            inspectorController?.refresh()
            refreshCompare()
            refreshSceneCode()
        }
    }

    @objc func toggleSceneCode(_ sender: Any?) {
        sceneCodeVisible.toggle()
        codeCard?.isHidden = !sceneCodeVisible
        if sceneCodeVisible { refreshSceneCode() }
    }

    private func refreshSceneCode() {
        guard sceneTree != nil, !sceneCodeApplying, let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        let node = canvas.selectedNode ?? canvas.screenNode
        guard let node, let tree = sceneTree, let source = tree.source(node.pos.file) else {
            sceneCodeTimer?.cancel()
            sceneCodeNode = nil
            sceneCodeSource = ""
            sceneCodeModelText = ""
            textView.string = ""
            textView.isEditable = false
            return
        }
        let isPart = canvas.part(at: canvas.selection) != nil
        // The panel with the keyboard keeps its draft while the model says what the panel was filled
        // from: an echo does not replace it, an undo or redo (another own text) does.
        if sceneCodeNode === node, textView.isEditable, sceneCodeSelection == canvas.selection,
            textView.window?.firstResponder === textView, Scene.ownText(source, node: node) == sceneCodeModelText
        {
            return
        }
        if sceneCodeNode === node && sceneCodeSelection == canvas.selection
            && sceneCodeSource.utf8.elementsEqual(source.utf8)
        {
            return
        }
        sceneCodeTimer?.cancel()
        sceneCodeNode = node
        sceneCodeSelection = canvas.selection
        sceneCodeSource = source
        sceneCodeModelText = Scene.ownText(source, node: node)
        if isPart, let placed = canvas.placed(at: canvas.selection) {
            let head = node.kind == .use ? commandText("use", node.path, "as", node.name) : commandText("item", node.name)
            let lines = placed.props().map { prop in
                "  " + commandText(prop.name, prop.val ?? prop.args.map { $0.getIdentText() ?? $0.toStr(0, false) })
            }
            textView.string = ([head + " {"] + lines + ["}"]).joined(separator: "\n")
        } else {
            textView.string = Scene.ownText(source, node: node)
        }
        textView.isEditable =
            node.kind != .file && node.pos.file == tree.main?.pos.file
            && !isPart
    }

    func textDidChange(_ notification: Notification) {
        guard notification.object as? NSTextView === textView, sceneTree != nil, textView.isEditable,
            let node = sceneCodeNode, let document
        else { return }
        sceneCodeTimer?.cancel()
        let source = sceneCodeSource
        let panel = textView.string
        let selectionPath = sceneCodeSelection
        let work = DispatchWorkItem { [weak self, weak node, weak document] in
            guard let self, let node, let document, self.document === document, self.sceneCodeNode === node,
                self.textView.string.utf8.elementsEqual(panel.utf8), let current = document.sceneText,
                current.utf8.elementsEqual(source.utf8), let tree = self.sceneTree,
                let canvas = self.editorViewController?.sceneCanvas?.canvas,
                (canvas.selectedNode ?? canvas.screenNode) === node,
                canvas.selection == selectionPath,
                canvas.part(at: canvas.selection) == nil, node.pos.file == tree.main?.pos.file
            else { return }
            guard !panel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                let edit = Scene.replaceOwnEdit(source, node: node, panel: panel)
            else {
                canvas.setMessage("Not applied: invalid or empty code")
                return
            }
            guard !Array(source.utf8)[edit.start..<edit.end].elementsEqual(edit.new.utf8) else { return }
            let selection = self.textView.selectedRange()
            self.sceneCodeApplying = true
            var refresh = false
            defer {
                self.sceneCodeApplying = false
                if refresh { self.refreshSceneCode() }
            }
            do {
                try document.applySceneEdits([edit], in: node.pos.file)
                if canvas.selection == nil && node !== canvas.screenNode && node.kind != .element {
                    canvas.selectSource(at: node.range.start, file: node.pos.file)
                }
                guard let next = canvas.selectedNode ?? canvas.screenNode,
                    next.range.start == node.range.start && next.pos.file == node.pos.file
                else {
                    self.sceneCodeNode = nil
                    refresh = true
                    return
                }
                self.sceneCodeNode = next
                self.sceneCodeSelection = canvas.selection
                let nextSource = self.sceneTree?.source(next.pos.file) ?? ""
                self.sceneCodeSource = nextSource
                self.sceneCodeModelText = Scene.ownText(nextSource, node: next)
                self.textView.string = panel
                self.textView.setSelectedRange(selection)
                canvas.setMessage(nil)
            } catch {
                canvas.setMessage(error.localizedDescription)
            }
        }
        sceneCodeTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: - Compare with Git

    /// View > Compare with Git: the file against its last commit, over the outline and the canvas.
    @objc func toggleCompare(_ sender: Any?) {
        guard isViewLoaded else { return }
        if compareController?.isOn == true {
            closeCompare()
            return
        }
        guard let document else { return }
        let compare = CompareController(document: document)
        if !compare.start() {
            closeCompare()
            setCompareMessage(compare.message)
            return
        }
        compareController = compare
        showCompare()
    }

    /// Swaps the element outline for the rows of the report and frames the changed nodes.
    private func showCompare() {
        guard let compare = compareController else { return }
        worldTree.menu = compareMenu()  // the element actions do not act on report rows
        let source = CompareOutlineSource(compare: compare)
        source.onSelect = { [weak self] row in self?.selectCompare(row) }
        compareOutlineSource = source
        worldTree.dataSource = source
        worldTree.delegate = source
        worldTree.reloadData()
        for row in source.topRows {
            worldTree.expandItem(row, expandChildren: true)
        }
        setCompareMessage(nil)
        paintCompare()
    }

    /// The menu of a compare row, as compareEntries of go/app: revert, show, stop.
    private func compareMenu() -> NSMenu {
        let menu = NSMenu()
        for (title, action) in [
            ("Revert to \(Diff.revHead)", #selector(revertCompareNode(_:))),
            ("Show on Canvas", #selector(showCompareNode(_:))),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let stop = NSMenuItem(title: "Stop Comparison", action: #selector(stopCompare(_:)), keyEquivalent: "")
        stop.target = self
        menu.addItem(stop)
        return menu
    }

    /// The compare row a menu acts on: the one under a right click, else the single selected one.
    private func compareMenuRow() -> CompareController.Row? {
        if worldTree.clickedRow >= 0 {
            return worldTree.item(atRow: worldTree.clickedRow) as? CompareController.Row
        }
        guard worldTree.selectedRowIndexes.count == 1 else { return nil }
        return worldTree.item(atRow: worldTree.selectedRow) as? CompareController.Row
    }

    /// Writes the node of the row as HEAD has it; a node that cannot go back says why on the canvas.
    @objc private func revertCompareNode(_ sender: Any?) {
        guard let compare = compareController, let node = compareMenuRow()?.node else { return }
        if let message = compare.revert(path: node.path) {
            setCompareMessage(message)
        }
    }

    @objc private func showCompareNode(_ sender: Any?) {
        guard let row = compareMenuRow() else { return }
        selectCompare(row)
    }

    @objc private func stopCompare(_ sender: Any?) {
        closeCompare()
    }

    /// Compares the text again after an edit, or leaves the mode when the document is no longer the one
    /// the comparison was started on.
    private func refreshCompare() {
        guard let compare = compareController else { return }
        compare.refresh()
        guard compare.isOn else {
            closeCompare()
            return
        }
        compareOutlineSource?.reload()
        worldTree.reloadData()
        if let source = compareOutlineSource {
            for row in source.topRows {
                worldTree.expandItem(row, expandChildren: true)
            }
        }
        paintCompare()
    }

    /// Puts the summary and the frames of the report on the canvas, or the reason it could not be read.
    /// A classic window has no report layer: the summary goes in its banner, and an error replaces it.
    private func paintCompare() {
        guard let compare = compareController else { return }
        if let canvas = editorViewController?.shownCanvas {
            canvas.setCompareFrames(compare.frames())
            canvas.setCompareNote(compare.summary())
            canvas.setMessage(compare.message)
            return
        }
        setCompareMessage(compare.message ?? compare.summary())
    }

    /// A line over the canvas: a file the reload could not read, as go/app's banner.
    func showBanner(_ text: String?) {
        setCompareMessage(text)
    }

    /// A line over the canvas the window shows: the scene banner, or the classic one.
    private func setCompareMessage(_ text: String?) {
        if let canvas = editorViewController?.shownCanvas {
            canvas.setMessage(text)
            return
        }
        editorViewController?.sceneView?.setMessage(text)
    }

    /// Leaves compare mode and puts the element outline and the canvas back as they were.
    private func closeCompare() {
        guard compareController != nil else { return }
        compareController?.close()
        compareController = nil
        compareOutlineSource = nil
        if isViewLoaded {
            worldTree.menu = outlineViewDelegate?.createMenu()
            worldTree.dataSource = outlineViewDelegate
            worldTree.delegate = outlineViewDelegate
            worldTree.reloadData()
            editorViewController?.sceneCanvas?.canvas.setCompareFrames([])
            editorViewController?.sceneCanvas?.canvas.setCompareNote(nil)
            setCompareMessage(nil)
        }
    }

    /// Shows the element and the node a report row names in the version on the canvas; a node the new
    /// version no longer has leaves its element shown.
    private func selectCompare(_ row: CompareController.Row) {
        guard let node = row.node, !node.element.isEmpty else { return }
        guard sceneTree != nil else {
            selectCompareClassic(node)
            return
        }
        guard let path = elementIndexPath(node.element) else { return }
        editorViewController?.showSceneElement(path)
        reloadSceneItems()
        if let current = node.new {
            let canvas = editorViewController?.sceneCanvas?.canvas
            if current.kind == .link {
                canvas?.selectLink(in: current.pos.file, at: current.range.start)
                reloadSceneItems()
            } else {
                canvas?.selectSource(at: current.range.start, file: current.pos.file)
            }
            canvas?.revealSelection()
        }
    }

    /// Shows the element and the item or link a report row names in a classic diagram, through the path
    /// Link > Open Link uses; a node the working version no longer has leaves its element selected.
    private func selectCompareClassic(_ node: Diff.Node) {
        guard let document,
            let target = LinkOpen.target(in: document, element: node.element.components(separatedBy: "/"), node: node.sel),
            let element = target.element
        else { return }
        onElementSelected(element)
        outlineSidebarController?.setSelectedElement(element)
        if let item = target.item {
            scene?.setActiveItem(item)
            return
        }
        guard let current = node.new, current.kind == .link else { return }
        let link = element.items.compactMap { $0 as? LinkItem }.first {
            $0.source?.name == current.from && $0.target?.name == current.to
        }
        if let link { scene?.setActiveItem(link) }
    }

    /// The outline path of an element the comparison names by its names from the file root; #n picks
    /// the repeated sibling an element path counts.
    private func elementIndexPath(_ namePath: String) -> [Int]? {
        guard let main = sceneTree?.main else { return nil }
        var nodes = main.elems
        var path: [Int] = []
        for raw in namePath.components(separatedBy: "/") {
            let (name, repeatIndex) = Self.pathSegment(raw)
            var seen = 0
            var found: Int?
            for (i, n) in nodes.enumerated() where n.name == name {
                if seen == repeatIndex {
                    found = i
                    break
                }
                seen += 1
            }
            guard let i = found else { return nil }
            path.append(i)
            nodes = nodes[i].elems
        }
        return path.isEmpty ? nil : path
    }

    /// A path segment with the #n a repeated name among siblings gets, as Diff writes it.
    private static func pathSegment(_ text: String) -> (name: String, repeatIndex: Int) {
        guard let hash = text.lastIndex(of: "#"), let n = Int(text[text.index(after: hash)...]) else {
            return (text, 0)
        }
        return (String(text[..<hash]), n)
    }

    /// Add Library…: a file of components becomes an element of the document that mounts it, and Insert
    /// Component offers what it holds (go/app/outline_scene.go addLibrary).
    @objc func addLibrary(_ sender: Any?) {
        guard let window = view.window, let document, document.sceneTree != nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Add Library"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "tenn") ?? .data]
        panel.directoryURL = document.fileURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                guard let self, let document = self.document else { return }
                do {
                    try document.addLibrary(at: url)
                    self.reloadSceneItems()
                } catch {
                    self.editorViewController?.sceneCanvas?.canvas.setMessage(error.localizedDescription)
                }
            }
        }
    }

    /// File > Import Pen File…: the .pen files become .tenn beside the first of them and that output
    /// opens (go/app/import_pen.go importPenDialog).
    @objc func importPenFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Import Pen File"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pen") ?? .data]
        panel.directoryURL = document?.fileURL?.deletingLastPathComponent()
        panel.begin { [weak self] response in
            guard response == .OK, let self else { return }
            let paths = panel.urls.map(\.path)
            // Converting reads whole files; the window stays as it was until the job is done.
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try Self.importPen(paths: paths) }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let report):
                        self.showPenImport(report)
                    case .failure(let error):
                        self.showPenImport("Import failed", "\(error)")
                    }
                }
            }
        }
    }

    /// Converts paths and writes their .tenn beside the first of them; main is the output of that first
    /// file, notes what the import left out (go/app/import_pen.go penImport).
    nonisolated static func importPen(paths: [String]) throws -> (main: String, notes: [String], count: Int) {
        guard let first = paths.first else { throw PenImportFailure(message: "no .pen file chosen") }
        let url = URL(fileURLWithPath: first).standardizedFileURL
        let result = try PenImport.convert(paths: paths)
        try result.write(to: url.deletingLastPathComponent().path)
        guard let file = result.files.first(where: { $0.path == url.path }) else {
            throw PenImportFailure(message: "\(first): no output written")
        }
        let notes = penNotes(file)
        return (url.deletingLastPathComponent().appendingPathComponent(file.name + ".tenn").path, notes.lines, notes.count)
    }

    /// The warnings and unsupported features of an import, warnings first and features by name; past
    /// the limit the last line is how many more there are (go/app/import_pen.go penNotes).
    nonisolated static func penNotes(_ f: PenImport.File, limit: Int = 8) -> (lines: [String], count: Int) {
        var lines = f.warnings
        for key in f.unsupported.keys.sorted() {
            lines.append("\(key) (\(f.unsupported[key] ?? 0))")
        }
        let count = lines.count
        if count > limit {
            lines = Array(lines.prefix(limit)) + ["and \(count - limit) more"]
        }
        return (lines, count)
    }

    /// Says what the import left out, then opens what it wrote.
    private func showPenImport(_ report: (main: String, notes: [String], count: Int)) {
        if report.count > 0 {
            showPenImport(
                "Imported with notes", "\(report.count) notes:\n\n\(report.notes.joined(separator: "\n"))")
        }
        openPenImport(report.main)
    }

    private func showPenImport(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    /// Opens the .tenn of the import; a window that already shows it comes to the front.
    private func openPenImport(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if let document = NSDocumentController.shared.document(for: url) {
            document.showWindows()
            return
        }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] _, _, error in
            guard let error else { return }
            self?.showPenImport("Import failed", "\(error)")
        }
    }

    /// Puts the rows of the outline back after an edit that added, removed, renamed or moved an element:
    /// the row at keep, else the row of the element the canvas shows. A row whose path is gone is not
    /// left selected.
    func reloadOutline(keep: [Int]? = nil) {
        guard let model = elementStore?.model else { return }
        worldTree.reloadData()
        if PreferenceConstants.preference.autoExpand {
            expandItems(model.elements, PreferenceConstants.preference.autoExpandLevel)
        }
        var row = -1
        if let keep, let el = document?.sceneElement(at: keep) {
            row = outlineRow(of: el)
        }
        if row < 0, let path = editorViewController?.sceneCanvas?.canvas.elementPath,
            let el = document?.sceneElement(at: path)
        {
            row = outlineRow(of: el)
        }
        if row >= 0 {
            worldTree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            worldTree.deselectAll(nil)
        }
    }

    /// The row of element, with the rows above it expanded so a nested row has a row number at all.
    private func outlineRow(of element: Element) -> Int {
        func parents(_ elements: [Element], _ above: [Element]) -> [Element]? {
            for el in elements {
                if el === element { return above }
                if let found = parents(el.elements, above + [el]) { return found }
            }
            return nil
        }
        if let above = parents(elementStore?.model.elements ?? [], []) {
            for row in above {
                worldTree.expandItem(row, expandChildren: false)
            }
        }
        return worldTree.row(forItem: element)
    }

    /// Insert Component…: the components of the mounted libraries and of the document, a sheet to pick
    /// one, and a use written where the selection says (go/app/outline_scene.go showComponentPicker).
    @objc func insertComponent(_ sender: Any?) {
        guard let window = view.window, let document, document.sceneTree != nil,
            let canvas = editorViewController?.sceneCanvas?.canvas, let canvasNode = canvas.screenNode
        else { return }
        guard !document.components("", limit: 1).isEmpty else {
            canvas.setMessage("No component to insert: add a library with File > Add Library…")
            return
        }
        let picker = ComponentPickerController(
            provider: { [weak document] q in document?.components(q, limit: 200) ?? [] },
            onPick: { [weak self] component in
                self?.componentPicker = nil
                self?.insert(component, canvas: canvas, canvasNode: canvasNode)
            })
        componentPicker = picker
        picker.present(asSheetFor: window)
    }

    /// Writes the use of component where InsertTarget says, or offers its slots when the selected
    /// instance has named ones.
    private func insert(_ component: Scene.Component, canvas: SceneCanvasView, canvasNode: Scene.Node) {
        guard let tree = document?.sceneTree else { return }
        let (into, slots) = insertTarget(tree, canvas.selectedNode)
        if let into, !slots.isEmpty {
            pendingComponent = component
            pendingInto = into
            pendingSlots = slots
            pendingCanvas = canvas
            pendingCanvasNode = canvasNode
            let menu = NSMenu()
            for (i, slot) in slots.enumerated() {
                let item = NSMenuItem(
                    title: slot.isEmpty ? "Into the default slot" : "Into slot \(slot)",
                    action: #selector(pickSlot(_:)), keyEquivalent: "")
                item.tag = i
                item.target = self
                menu.addItem(item)
            }
            menu.addItem(.separator())
            let free = NSMenuItem(title: "On the canvas", action: #selector(pickSlot(_:)), keyEquivalent: "")
            free.tag = -1
            free.target = self
            menu.addItem(free)
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        write(component, into: into, slot: "", canvas: canvas, canvasNode: canvasNode)
    }

    @objc private func pickSlot(_ sender: NSMenuItem) {
        guard let component = pendingComponent, let canvas = pendingCanvas, let canvasNode = pendingCanvasNode
        else { return }
        let onCanvas = sender.tag < 0
        let slot = onCanvas || !pendingSlots.indices.contains(sender.tag) ? "" : pendingSlots[sender.tag]
        write(component, into: onCanvas ? nil : pendingInto, slot: slot, canvas: canvas, canvasNode: canvasNode)
    }

    /// Writes the use through the document and selects what was written.
    private func write(
        _ component: Scene.Component, into: Scene.Node?, slot: String, canvas: SceneCanvasView,
        canvasNode: Scene.Node
    ) {
        guard let document else { return }
        do {
            let offset = try document.insertComponent(
                path: component.path, name: component.name, into: into, slot: slot, canvas: canvasNode,
                spot: canvas.freeSpot())
            canvas.setMessage(nil)
            let target = into ?? canvasNode
            canvas.selectSource(at: offset, file: (target.mount ?? target).pos.file)
            reloadSceneItems()
        } catch {
            canvas.setMessage(error.localizedDescription)
        }
    }

    /// Selects a drawn item of the scene, as a row of the Items pane does.
    func selectSceneItem(_ path: [Int]) {
        editorViewController?.sceneCanvas?.canvas.select(path)
    }

    /// The node the Element > Move actions act on: written in the scene under a parent, not a part of an
    /// instance.
    private var movableSceneNode: Scene.Node? {
        guard sceneTree != nil, let canvas = editorViewController?.sceneCanvas?.canvas,
            let node = canvas.selectedNode, node.parent != nil,
            canvas.part(at: canvas.selection) == nil
        else { return nil }
        return node
    }

    /// The scene node the selected outline row names; nil for a classic document, no row, or a row the
    /// tree no longer holds.
    private var selectedSceneElementNode: Scene.Node? {
        guard sceneTree != nil, let element = selectedElement else { return nil }
        return sceneElementNode(element)
    }

    /// Whether Duplicate takes the outline row of a scene-text document: only with the tree focused, as
    /// Go's cmdDuplicate takes the scene node when the canvas has it and the element from the tree.
    var canDuplicateSceneElement: Bool {
        isSceneTextDocument && findTarget() == .WorldTree && selectedSceneElementNode != nil
    }

    /// Element > Move Up/Down: the node changes places with the sibling before or after it, as one undo
    /// step, and the selection follows it (go/app/scenemove.go moveNodeBy). With no node selected, the row
    /// of the outline moves among the elements of its parent, as go/app's moveElement.
    @objc func moveSceneNodeUp(_ sender: Any?) { moveSceneNode(-1, into: false) }
    @objc func moveSceneNodeDown(_ sender: Any?) { moveSceneNode(1, into: false) }

    /// Element > Move Left/Right: the node becomes the last kid of the sibling before it or the first
    /// kid of the one after it, as one undo step (go/app/scenemove.go moveNodeInto).
    @objc func moveSceneNodeIntoPrevious(_ sender: Any?) { moveSceneNode(-1, into: true) }
    @objc func moveSceneNodeIntoNext(_ sender: Any?) { moveSceneNode(1, into: true) }

    private func moveSceneNode(_ delta: Int, into: Bool) {
        guard let document, let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        if let node = movableSceneNode, let text = sceneTree?.source(node.pos.file) {
            let moved = into ? moveNodeIntoEdit(text, node, delta) : moveNodeEdit(text, node, delta)
            guard let moved else { return }
            do {
                try document.applySceneEdit(moved.edit, in: node.pos.file)
            } catch {
                canvas.setMessage(error.localizedDescription)
                return
            }
            canvas.setMessage(nil)
            reloadSceneItems()
            canvas.selectSource(at: moved.at, file: node.pos.file)
            return
        }
        if canvas.selectedNode != nil {
            // A node on the canvas is selected: Move belongs to it, not to the row behind it.
            return
        }
        guard !into, isSceneTextDocument, let node = selectedSceneElementNode else { return }
        do {
            guard let path = try document.moveSceneElement(node, by: delta) else { return }
            canvas.setMessage(nil)
            editorViewController?.showSceneElement(path)
            reloadSceneItems()
            reloadOutline()
        } catch {
            canvas.setMessage(error.localizedDescription)
        }
    }

    // MARK: - Rename

    /// The answer to the question about the references of a rename, as Go's Yes/No/Cancel.
    enum RenameAnswer {
        case yes
        case no
        case cancel
    }

    /// Asks for the new name; nil when the dialog is cancelled. A test answers here instead of the dialog.
    var renamePrompt: ((_ old: String) -> String?)?
    /// Asks whether the references follow, as Go's confirmRename; nil opens the dialog. Not asked when
    /// there are none.
    var renameConfirm: ((_ plan: Scene.RenamePlan) -> RenameAnswer)?

    /// Element > Rename (Cmd+Shift+R): the node the canvas selected, else the element it shows.
    @objc func renameSelection(_ sender: Any?) {
        guard sceneTree != nil, let canvas = editorViewController?.sceneCanvas?.canvas else {
            if let element = selectedElement {
                renameElement(element)
            }
            return
        }
        if let node = canvas.selectedNode {
            renameSceneNode(node)
        } else if let node = canvas.screenNode {
            renameSceneNode(node, row: shownElementRow(canvas))
        }
    }

    /// Renames an element of the outline: a classic document through the model, a scene through its text.
    func renameElement(_ element: Element) {
        guard sceneTree != nil else {
            renameClassicElement(element)
            return
        }
        if let node = sceneElementNode(element) {
            renameSceneNode(node, row: element)
        }
    }

    /// The name typed into an outline row of a scene: the text takes it, with the references the plan
    /// names, and the row shows the name the text holds when the edit is refused or cancelled.
    private func renameSceneRow(_ element: Element, to name: String) {
        if let node = sceneElementNode(element) {
            renameSceneNode(node, to: name, row: element)
        }
        reloadOutline()
    }

    /// Renames a node of the scene as go/app/rename_ui.go renameNodeTo: the plan names the references, the
    /// question asks about them, and the name and the references go in as one undo step.
    func renameSceneNode(_ node: Scene.Node, row: Element? = nil) {
        let old = node.name
        guard let name = askName(old)?.trimmingCharacters(in: .whitespacesAndNewlines), name != old else {
            return
        }
        renameSceneNode(node, to: name, row: row)
    }

    /// Renames a node to name, the name the row was edited to: the references follow as the question about
    /// them says, and the name and the references go in as one undo step.
    func renameSceneNode(_ node: Scene.Node, to name: String, row: Element? = nil) {
        guard let tree = sceneTree, let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        guard node.pos.file == tree.main?.pos.file || document?.hasOpenOwner(of: node.pos.file) == true else {
            canvas.setMessage("\(node.pos.file) is a mounted file: open it to edit it")
            return
        }
        let old = node.name
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard new != old else { return }
        let oldPath = CommentPaths.nodePath(of: node, from: canvas.screenNode)
        let oldElement: [String] =
            node.kind == .element
            ? CommentPaths.elementPath(of: node) : canvas.screenNode.map(CommentPaths.elementPath(of:)) ?? []
        let plan: Scene.RenamePlan
        restoringNavigation = true
        do {
            plan = try tree.planRename(node, new)
            let answer = askReferences(plan)
            guard answer != .cancel else {
                restoringNavigation = false
                return
            }
            try applyRename(plan, update: answer == .yes)
        } catch {
            restoringNavigation = false
            canvas.setMessage((error as? Scene.RenameError)?.message ?? error.localizedDescription)
            return
        }
        restoringNavigation = false
        navigationRenamed(wasElement: node.kind == .element, element: oldElement, node: oldPath, name: plan.name)
        canvas.setMessage(nil)
        if let row, row.name != plan.name {
            row.name = plan.name
            reloadOutline()
        }
        reloadSceneItems()
        selectRenamed(oldPath, plan.name, canvas)
    }

    /// The classic rename: the model names the element, and a diagram has nothing that names it by path.
    private func renameClassicElement(_ element: Element) {
        guard element.parent != nil,
            let name = askName(element.name)?.trimmingCharacters(in: .whitespacesAndNewlines),
            name != element.name
        else { return }
        guard !name.isEmpty else {
            renameMessage("The name cannot be empty.")
            return
        }
        let old = classicElementPath(element)
        elementStore?.updateName(element: element, name, undoManager: undoManager, refresh: {})
        var now = old
        now[now.count - 1] = element.name
        navigation.elementRenamed(from: old, to: now)
        navigationSync()
    }

    /// Renames a classic item from the Items pane, as Go's Return on an item row: one model edit with
    /// its undo step.
    func renameClassicItem(_ item: DiagramItem) {
        guard item.parent != nil,
            let name = askName(item.name)?.trimmingCharacters(in: .whitespacesAndNewlines),
            name != item.name
        else { return }
        guard !name.isEmpty else {
            renameMessage("The name cannot be empty.")
            return
        }
        elementStore?.updateName(item: item, name, undoManager: undoManager, refresh: {})
    }

    /// Says why a rename was refused; a classic window has no banner over a canvas.
    private func renameMessage(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    /// The node of the element an outline row names; nil when the tree no longer holds it.
    private func sceneElementNode(_ element: Element) -> Scene.Node? {
        document?.sceneNode(of: element)
    }

    /// The outline row of the element the canvas shows; the first element of the file when it shows none.
    private func shownElementRow(_ canvas: SceneCanvasView) -> Element? {
        let path =
            canvas.elementPath
            ?? sceneTree?.main?.elems.firstIndex(where: { $0.kind == .element }).map { [$0] }
        guard let path else { return nil }
        return document?.sceneElement(at: path)
    }

    /// Puts the plan in the text: its own name and, when update, the references, as one undo step. All
    /// edits of the plan in one file go through the document, which routes a mounted file to its open
    /// window; a name that references in several files hold is refused whole (11b).
    private func applyRename(_ plan: Scene.RenamePlan, update: Bool) throws {
        guard let document else { return }
        let edits = plan.edits(update: update)
        guard let file = edits.first?.file else { return }
        if let other = edits.first(where: { $0.file != file }) {
            throw Scene.RenameError(
                message: "Not renamed: the name is used in \(file) and \(other.file); renaming across files is not ported")
        }
        // applySceneEdits edits the text from the end, so the offsets of the earlier edits stay valid.
        try document.applySceneEdits(Array(edits.map(\.edit).reversed()), in: file)
    }

    /// Selects the node again at its new name's place in the text; a renamed element stays shown as it is.
    private func selectRenamed(_ oldPath: String, _ name: String, _ canvas: SceneCanvasView) {
        guard !oldPath.isEmpty, let shown = canvas.screenNode else { return }
        let cut = oldPath.lastIndex(of: ".")
        let parent = cut.map { String(oldPath[...$0]) } ?? ""
        guard let node = CommentPaths.node(at: parent + normalizeName(name), from: shown) else { return }
        canvas.selectSource(at: node.range.start, file: node.pos.file)
    }

    /// The new name from a box, or nil when the dialog is cancelled.
    private func askName(_ old: String) -> String? {
        if let renamePrompt { return renamePrompt(old) }
        let alert = NSAlert()
        alert.messageText = "Rename"
        alert.informativeText = "The new name of \(String(reflecting: old)):"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = old
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    /// Whether the references follow, as Go's confirmRename: no references, no question.
    private func askReferences(_ plan: Scene.RenamePlan) -> RenameAnswer {
        guard !plan.refs.isEmpty else { return .yes }
        if let renameConfirm { return renameConfirm(plan) }
        let alert = NSAlert()
        alert.messageText = "Rename to \(String(reflecting: plan.name))"
        alert.informativeText = """
            \(plan.refs.count) references name it:

            \(refLines(plan.refs, 10))

            Yes: rename and update \(plan.refs.count) references.
            No: rename only; the references keep the old name and stop working.
            Cancel: keep the old name.
            """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Yes")
        alert.addButton(withTitle: "No")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .yes
        case .alertSecondButtonReturn: return .no
        default: return .cancel
        }
    }

    /// The places that name the node as go/app/rename.go refLines lists them: file:line and the line.
    private func refLines(_ refs: [Scene.Ref], _ limit: Int) -> String {
        var out: [String] = []
        for (i, r) in refs.enumerated() {
            if i == limit {
                out.append("and \(refs.count - limit) more")
                break
            }
            let text = sceneTree?.source(r.file) ?? ""
            let bytes = Array(text.utf8)
            let start = lineStart(text, r.arg.start)
            let end = bytes[start...].firstIndex(of: 0x0A) ?? bytes.count
            let line = bytes[..<start].reduce(1) { $1 == 0x0A ? $0 + 1 : $0 }
            var body = String(decoding: bytes[start..<end], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
            if body.count > 70 { body = String(body.prefix(70)) + "..." }
            out.append("\(r.file):\(line)  \(body)")
        }
        return out.joined(separator: "\n")
    }

    /// A row of the component browser of the Items pane: the component goes where Insert Component… would
    /// put it, at the canvas selection or a free spot, and is selected.
    func insertComponentRow(path: String, name: String) {
        guard let document,
            let component = document.components("", limit: 200).first(where: { $0.path == path }),
            let canvas = editorViewController?.sceneCanvas?.canvas, let canvasNode = canvas.screenNode
        else { return }
        insert(component, canvas: canvas, canvasNode: canvasNode)
    }

    /// A component dropped on the canvas at a point of the scene: the use takes that spot, and the new
    /// instance is selected. False for a path the document no longer offers.
    @discardableResult
    func dropComponent(path: String, at point: Scene.Point) -> Bool {
        guard let document,
            let component = document.components("", limit: 200).first(where: { $0.path == path }),
            let canvas = editorViewController?.sceneCanvas?.canvas, let canvasNode = canvas.screenNode
        else { return false }
        do {
            let offset = try document.insertComponent(
                path: component.path, name: component.name, into: nil, slot: "", canvas: canvasNode,
                spot: (point.x, point.y))
            canvas.setMessage(nil)
            canvas.selectSource(at: offset, file: (canvasNode.mount ?? canvasNode).pos.file)
            reloadSceneItems()
            return true
        } catch {
            canvas.setMessage(error.localizedDescription)
            return false
        }
    }

    /// Points both canvases at the comments of the document: pins, new threads and new comments.
    private func installComments() {
        if let canvas = editorViewController?.sceneCanvas?.canvas {
            canvas.onPinClick = { [weak self] id in self?.showCommentThread(id) }
            canvas.onAddComment = { [weak self] text, anchor in self?.addComment(text: text, anchor: anchor) }
        }
        scene.onPinClick = { [weak self] id in self?.showCommentThread(id) }
        scene.onAddComment = { [weak self] text, anchor in self?.addComment(text: text, anchor: anchor) }
        refreshCommentPins()
    }

    /// The comments of the document: its file names them; a document without a file has an empty store.
    func commentsForDocument() -> CommentsController? {
        let url = document?.fileURL
        if let commentsController, commentsForURL == url { return commentsController }
        let comments = CommentsController(url: url)
        commentsForURL = url
        comments.onChange = { [weak self] in self?.refreshCommentPins() }
        commentsController = comments
        return comments
    }

    /// Places the pins of the comments of the element the canvas shows, as go/app placePins.
    private func refreshCommentPins() {
        if sceneTree == nil {
            scene.commentUnavailable = document?.fileURL == nil ? "Save the file to comment on it." : nil
            guard let element = scene.element, let comments = commentsForDocument() else {
                scene.setCommentPins([])
                return
            }
            // A classic anchor is measured from the model origin, as go/app's SceneMap, so the element
            // origin is (0, 0) even when the drawn items sit elsewhere.
            let boxes = scene.commentItemBoxes
            let placed = comments.pins(
                element: classicElementPath(element), box: { boxes[$0] }, origin: .zero,
                showResolved: comments.showResolved)
            // Go's classic path writes a node point y down from its box and a point without a node y up
            // from the element origin; the canvas draws both y up.
            scene.setCommentPins(
                placed.map { pin in
                    let node = comments.comment(pin.id)?.anchor.node ?? ""
                    return CommentPin(
                        id: pin.id, number: pin.number,
                        point: CGPoint(x: pin.point.x, y: node.isEmpty ? pin.point.y : -pin.point.y),
                        detached: pin.detached, resolved: pin.resolved)
                })
            return
        }
        guard let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        // A scene without a file cannot write comments; the canvas says so instead of asking for the text.
        canvas.commentUnavailable = document?.fileURL == nil ? "Save the file to comment on it." : nil
        guard let comments = commentsForDocument(), let element = canvas.screenNode else {
            canvas.setCommentPins([])
            return
        }
        let names = CommentPaths.elementPath(of: element)
        let boxes = canvas.commentBoxes()
        canvas.setCommentPins(
            comments.pins(element: names, box: { boxes[$0] }, origin: .zero, showResolved: comments.showResolved))
    }

    /// View > Comments…: the comments of the document over the window; a row shows its place and opens
    /// its thread (go/app comments_thread.go showCommentList).
    @objc func showCommentList(_ sender: Any?) {
        guard isViewLoaded, let window = view.window, let comments = commentsForDocument() else { return }
        window.makeKeyAndOrderFront(nil)
        comments.presentList(from: window) { [weak self] id in
            self?.jumpToComment(id)
        }
    }

    /// Shows the place of a comment and opens its thread, as go/app jumpToComment.
    func jumpToComment(_ id: String) {
        guard let comments = commentsForDocument(), let target = comments.jumpTarget(id: id), let document else {
            return
        }
        guard let place = LinkOpen.target(in: document, element: target.element, node: target.node) else {
            linkMessage("No element \(target.element.joined(separator: ".")) in this file.")
            return
        }
        if let path = place.elementPath {
            editorViewController?.showSceneElement(path)
            reloadSceneItems()
        }
        if sceneTree == nil {
            guard let selected = place.element else { return }
            onElementSelected(selected)
            outlineSidebarController?.setSelectedElement(selected)
            if !target.node.isEmpty {
                if let item = place.item {
                    scene.setActiveItem(item)
                } else {
                    linkMessage("No node \(target.node) in the element \(target.element.joined(separator: ".")).")
                }
            }
            showCommentThread(id)
            return
        }
        guard !target.node.isEmpty else {
            showCommentThread(id)
            return
        }
        let canvas = editorViewController?.sceneCanvas?.canvas
        canvas?.setMessage(nil)
        if canvas?.selectNode(target.node) == true {
            canvas?.revealSelection()
        } else {
            linkMessage("No node \(target.node) in the element \(target.element.joined(separator: ".")).")
        }
        showCommentThread(id)
    }

    /// View > Show Resolved Comments: resolved pins stay on the canvas and in the list.
    @objc func toggleShowResolvedComments(_ sender: Any?) {
        guard let comments = commentsForDocument() else { return }
        comments.setShowResolved(!comments.showResolved)
    }

    private func showCommentThread(_ id: String) {
        guard let comments = commentsForDocument() else { return }
        if sceneTree == nil {
            let at = scene.commentPins.first { $0.id == id }.map { scene.viewPoint(scene.pinCenter($0)) }
            let rect = NSRect(
                x: at?.x ?? scene.bounds.midX, y: at?.y ?? scene.bounds.midY, width: 1, height: 1)
            comments.showThread(id: id, from: rect, of: scene)
            return
        }
        guard let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        let at = canvas.commentPins.first { $0.id == id }.map { canvas.viewPoint(canvas.pinCenter($0)) }
        let rect = NSRect(x: at?.x ?? canvas.bounds.midX, y: at?.y ?? canvas.bounds.midY, width: 1, height: 1)
        comments.showThread(id: id, from: rect, of: canvas)
    }

    /// Says why a comment cannot be written on the canvas the window shows; nil clears it.
    private func setCommentMessage(_ text: String?) {
        if sceneTree == nil {
            scene.setMessage(text)
        } else {
            editorViewController?.sceneCanvas?.canvas.setMessage(text)
        }
    }

    private func addComment(text: String, anchor: Comments.Anchor) {
        guard let comments = commentsForDocument() else { return }
        do {
            try comments.addComment(text: text, anchor: anchor)
            setCommentMessage(nil)
        } catch {
            setCommentMessage(error.localizedDescription)
        }
    }

    /// Lists the items of the element the scene canvas shows.
    func reloadSceneItems() {
        if sceneTree == nil {
            outlineSidebarController?.showItems(nil)
        } else {
            outlineSidebarController?.showItems(editorViewController?.sceneCanvas?.canvas)
        }
        refreshCommentPins()
    }

    // MARK: - Back and Forward

    @objc func navigateBack(_ sender: Any?) { navigate(-1) }

    @objc func navigateForward(_ sender: Any?) { navigate(1) }

    /// Shows the nearest entry in direction that still resolves, without recording it, as go/app's navGo.
    private func navigate(_ direction: Int) {
        guard !restoringNavigation, let entry = navigation.move(direction, valid: navigationValid) else { return }
        restoringNavigation = true
        showNavigationEntry(entry)
        restoringNavigation = false
        navigationSync()
    }

    /// Puts the place an entry names on the canvas: the element and the node, or the classic items. The
    /// history also brings the place into view, as go/app's revealScene/revealItem; a click does not.
    private func showNavigationEntry(_ entry: NavigationEntry) {
        if let tree = sceneTree, let place = NavigateResolve.scene(entry, in: tree) {
            editorViewController?.showSceneElement(place.path)
            let canvas = editorViewController?.sceneCanvas?.canvas
            if place.nodes.isEmpty {
                canvas?.select(nil)
            } else if let node = place.nodes.first {
                if node.kind == .link {
                    canvas?.selectLink(node)
                } else {
                    canvas?.selectSource(at: node.range.start, file: node.pos.file)
                }
            }
            canvas?.revealSelection()
            if let element = document?.sceneElement(at: place.path) {
                outlineSidebarController?.setSelectedElement(element, reveal: true)
            }
            reloadSceneItems()
            return
        }
        guard let model = elementStore?.model, let place = NavigateResolve.classic(entry, in: model) else { return }
        onElementSelected(place.element)
        outlineSidebarController?.setSelectedElement(place.element, reveal: true)
        scene?.setActiveItems(place.items)
        scene?.revealActiveItem()
    }

    /// What is selected now in the form the history keeps; nil for a document that shows no element.
    private func currentNavigationEntry() -> NavigationEntry? {
        if sceneTree != nil {
            guard let canvas = editorViewController?.sceneCanvas?.canvas, let shown = canvas.screenNode,
                shown.kind == .element
            else { return nil }
            guard canvas.selectedNode?.kind != .link else { return nil }
            var entry = NavigationEntry(element: CommentPaths.elementPath(of: shown))
            guard !entry.element.isEmpty else { return nil }
            if let node = canvas.selectedNode {
                let path = CommentPaths.nodePath(of: node, from: shown)
                if !path.isEmpty { entry.nodes = [path] }
            }
            return entry
        }
        guard let element = selectedElement, element.parent != nil else { return nil }
        return NavigationEntry(
            element: classicElementPath(element),
            items: activeItems.filter { !($0 is LinkItem) }.map { classicItemName($0, in: element) })
    }

    /// What a classic window shows, kept across a model replacement: the selection by names, and the
    /// camera of the shown element, which lives on the element object.
    struct ClassicViewState {
        var entry: NavigationEntry?
        var ox: Double
        var oy: Double
        var zoom: CGFloat
    }

    func captureClassicView() -> ClassicViewState {
        let shown = scene?.element
        return ClassicViewState(
            entry: currentNavigationEntry(), ox: shown?.ox ?? 0, oy: shown?.oy ?? 0, zoom: scene?.zoomLevel ?? 1)
    }

    /// Puts the window back on the same place after the model was replaced in place: the element is
    /// found by its names, and the camera, zoom and shown items stay where they were.
    func restoreClassicView(_ state: ClassicViewState) {
        guard let model = elementStore?.model else { return }
        let place = state.entry.flatMap { NavigateResolve.classicShowing($0, in: model) }
        let element = place?.element ?? model
        selectedElement = element
        activeItems = []
        scene?.showActiveElement(element)
        if let items = place?.items, !items.isEmpty {
            scene?.setActiveItems(items)
        } else {
            scene?.setActiveItems([])
        }
        activeItems = place?.items ?? []
        if place != nil {
            element.ox = state.ox
            element.oy = state.oy
            scene?.zoomLevel = state.zoom
        }
        scene?.needsDisplay = true
        inspectorController?.showClassic(items: activeItems, element: element)
        updateTextProperties()
        refreshCommentPins()
        outlineSidebarController?.setSelectedElement(element)
        reloadSceneItems()
        let row = worldTree.row(forItem: element)
        if row >= 0 {
            worldTree.selectRowIndexes(IndexSet([row]), byExtendingSelection: false)
        }
        navigationSync()
        updateWindowTitle()
    }

    /// Whether an entry still resolves in the document; one that fails is skipped, not removed.
    private func navigationValid(_ entry: NavigationEntry) -> Bool {
        if let tree = sceneTree {
            return NavigateResolve.scene(entry, in: tree) != nil
        }
        guard let model = elementStore?.model else { return false }
        return NavigateResolve.classic(entry, in: model) != nil
    }

    /// Records the selection as an entry unless one is being restored, and shows which of Back and Forward
    /// can go; go/app's navSync.
    private func navigationSync() {
        if !restoringNavigation, let entry = currentNavigationEntry() {
            navigation.push(entry)
        }
        updateNavigationMenu()
    }

    /// Follows the canvas selection; its one handler is the inspector's, which keeps its half.
    private func installNavigationHistory() {
        guard let canvas = editorViewController?.sceneCanvas?.canvas else { return }
        let inspector = canvas.onSelectionChange
        canvas.onSelectionChange = { [weak self] in
            inspector?()
            self?.navigationSync()
            self?.refreshSceneCode()
        }
        canvas.onLinkSelectionChange = { [weak self] in self?.reloadSceneItems() }
        canvas.onLinkSelectionCleared = { [weak self] in
            guard let outline = self?.outlineSidebarController?.itemsOutlineView, outline.selectedRow >= 0,
                let row = outline.item(atRow: outline.selectedRow) as? SceneItemsDelegate.Row, row.link != nil
            else { return }
            outline.deselectAll(nil)
        }
        navigationSync()
    }

    /// Shows which of Back and Forward can go in the Navigate menu, as go/app's navSync sets its items.
    private func updateNavigationMenu() {
        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "Navigate" })
        else { return }
        let back = navigation.can(-1, valid: navigationValid)
        let forward = navigation.can(1, valid: navigationValid)
        for item in menu.items {
            if item.action == #selector(navigateBack(_:)) {
                item.isEnabled = back
            } else if item.action == #selector(navigateForward(_:)) {
                item.isEnabled = forward
            }
        }
    }

    /// Rewrites the history after a rename, as go/app's afterElementRename and afterNodeRename. An element
    /// rename moves the element names of the entries; a node rename the paths of it and below it.
    private func navigationRenamed(wasElement: Bool, element: [String], node: String, name: String) {
        if wasElement {
            guard !element.isEmpty else { return }
            var now = element
            now[now.count - 1] = name
            navigation.elementRenamed(from: element, to: now)
            navigationSync()
            return
        }
        guard !node.isEmpty else { return }
        guard let cut = node.lastIndex(of: ".") else {
            navigation.nodeRenamed(in: element, from: node, to: normalizeName(name))
            return
        }
        navigation.nodeRenamed(in: element, from: node, to: String(node[..<cut]) + "." + normalizeName(name))
    }

    public func setElementModel(elementStore: ElementModelStore) {

        if let es = self.elementStore, es.model == elementStore.model {
            return
        }
        // Another tree comes in: an update queued for the old one names rows that are gone.
        modelGeneration += 1
        updateScheduled = 0
        updateElements.removeAll()
        // Unregister from previous store listeners if needed
        if let old = self.elementStore {
            old.onUpdate.removeAll(where: { ($0 as AnyObject) === (self as AnyObject) })
        }
        self.elementStore = elementStore

        if let um = self.undoManager {
            um.removeAllActions()
        }
        if self.scene == nil {
            return
        }
        // Cleanup Undo stack
        if let um = self.undoManager {
            um.removeAllActions()
        }

        // Register as listener if not already present (avoid duplicates)
        if !(elementStore.onUpdate.contains(where: { ($0 as AnyObject) === (self as AnyObject) })) {
            elementStore.onUpdate.append(self)
        }

        scene.setModel(store: self.elementStore!)
        scene.onSelection.removeAll()
        scene.onSelection.append({ (element) -> Void in
            self.activeItems = element
            self.editorViewController?.refreshCreationBar()
            self.inspectorController?.showClassic(items: element, element: self.selectedElement)
            self.updateTextProperties()
            self.navigationSync()
            self.refreshCommentPins()
            self.outlineSidebarController?.syncItems()
        })

        scene.setActiveElement(elementStore.model)
        refreshCommentPins()
        inspectorController?.showClassic(items: scene.activeItems, element: self.selectedElement)

        worldTree.reloadData()
        worldTree.autosaveName = "tenniarb.worldTree"
        worldTree.autosaveExpandedItems = true
        // Expand all top level elements

        self.updateWindowTitle()

        if PreferenceConstants.preference.autoExpand {
            self.expandItems(elementStore.model.elements, PreferenceConstants.preference.autoExpandLevel)
        }
    }

    func expandItems(_ elements: [Element], _ level: Int) {
        for e in elements {
            worldTree.expandItem(e, expandChildren: false)
            if level > 0 {
                expandItems(e.elements, level - 1)
            }
        }
    }

    func notifyChanges(_ evt: ModelEvent) {
        editorViewController?.refreshCreationBar()
        if document?.sceneTree == nil {
            inspectorController?.refresh()
            if isViewLoaded, evt.kind != .Replace { reloadSceneItems() }
            // A scene rewrites its text through setSceneTree; a classic edit refreshes the report here,
            // or the next revert works from a report that has moved on.
            if compareController?.isOn == true {
                refreshCompare()
            }
        }
        if self.updatingProperties {
            self.updateWindowTitle()
            return
        }
        if evt.kind == .Replace {
            // Every row is a new object: the rows are read again here, and the selection by names comes
            // back from the refresh that runs after the listeners. An update queued for the tree before
            // this one names rows that are gone.
            modelGeneration += 1
            updateScheduled = 0
            updateElements.removeAll()
            worldTree.reloadData()
            updateWindowTitle()
            return
        }
        //TODO: Add optimizations based on particular element

        self.updateElements.append(evt.element)
        if self.updateScheduled == 0 || (self.updateKindScheduled == .Layout && evt.kind == .Structure) {
            self.updateKindScheduled = evt.kind
            self.updateScheduled = 1
            let generation = modelGeneration

            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.2,
                execute: {

                    guard generation == self.modelGeneration else { return }
                    self.worldTree.beginUpdates()

                    // Check if operation added some items and in this case select it.
                    var selectionUpdated = false
                    for (el, kind) in evt.elements {
                        if kind == .Append {
                            if self.selectedElement != el {
                                self.onElementSelected(el)
                                selectionUpdated = true
                            }
                        }
                    }
                    if !selectionUpdated {
                        if self.selectedElement != evt.element {
                            self.onElementSelected(evt.element)
                        }
                    }
                    for el in self.updateElements {
                        self.worldTree.reloadItem(el, reloadChildren: true)
                    }
                    self.updateElements.removeAll()

                    self.worldTree.endUpdates()

                    if let sel = self.selectedElement {
                        let childIndex = self.worldTree.row(forItem: sel)
                        self.worldTree.selectRowIndexes(
                            IndexSet.init(arrayLiteral: childIndex),
                            byExtendingSelection: false)
                    }

                    self.updateScheduled = 0

                    self.updateWindowTitle()
                })
        }
    }

    func mergeProperties(_ node: TennNode) {
        updatingProperties = true
        // setProperties takes an optional manager: there is no undo stack until the window
        // is key, and force-unwrapping here crashed the edit.
        if let active = activeItems.first {
            if let element = self.selectedElement {
                self.elementStore?.setProperties(element, active, node, undoManager: undoManager, refresh: { () -> Void in })
            }
        } else if let element = self.selectedElement {
            self.elementStore?.setProperties(element, node, undoManager: undoManager, refresh: { () -> Void in })
        }
        updatingProperties = false
    }
}
