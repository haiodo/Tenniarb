//
//  EditorViewController.swift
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
class EditorViewController: NSObject {
    weak var viewController: ViewController?

    private(set) var sceneView: SceneDrawView!
    private(set) var sceneCanvas: SceneCanvasScrollView!
    private(set) var titleField: NSTextField!
    private(set) var zoomLabel: NSTextField!
    private(set) var containerView: NSView!
    private(set) var exportSegments: NSSegmentedCell!

    private var exportMgr = ExportManager()
    private var creationBar: NSStackView!
    private var creationMode = ""
    private var creationCollapsed = false
    private var zoomCollapsed = false
    private weak var titleBar: NSBox?
    private weak var fullZoom: NSStackView?
    private weak var compactZoom: NSPopUpButton?
    private weak var commentButton: NSButton?
    private weak var fitButton: NSButton?
    private weak var codeButton: NSButton?
    private weak var helpControl: NSSegmentedControl?
    private weak var extraControl: NSSegmentedControl?
    private weak var exportControl: NSSegmentedControl?
    private weak var compactMore: NSPopUpButton?

    func createView() -> NSView {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.alignment = .centerX
        stackView.spacing = 0
        stackView.distribution = .fill
        stackView.translatesAutoresizingMaskIntoConstraints = false
        self.containerView = stackView

        let titleBar = createTitleBar()
        stackView.addArrangedSubview(titleBar)
        titleBar.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true

        let scene = SceneDrawView(frame: .zero)
        scene.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(scene)

        scene.setContentHuggingPriority(.defaultLow, for: .vertical)
        scene.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        let sceneWidthConstraint = scene.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -5)
        sceneWidthConstraint.priority = .defaultHigh
        sceneWidthConstraint.isActive = true

        self.sceneView = scene
        scene.onRectangleModeChange = { [weak self] active in self?.rectangleModeChanged(active) }
        scene.onCommentModeChange = { [weak self] active in self?.commentButton?.state = active ? .on : .off }

        // A scene document takes the place of the classic canvas, which keeps its own interaction.
        let canvas = SceneCanvasScrollView()
        canvas.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(canvas)
        canvas.setContentHuggingPriority(.defaultLow, for: .vertical)
        canvas.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let canvasWidthConstraint = canvas.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -5)
        canvasWidthConstraint.priority = .defaultHigh
        canvasWidthConstraint.isActive = true
        canvas.isHidden = true
        canvas.canvas.onZoomChange = { [weak self] percentage in
            self?.viewController?.updateZoomLabel(percentage)
        }
        self.sceneCanvas = canvas
        canvas.canvas.onRectangleModeChange = { [weak self] active in self?.rectangleModeChanged(active) }
        canvas.canvas.onCommentModeChange = { [weak self] active in self?.commentButton?.state = active ? .on : .off }

        refreshCreationBar()

        return stackView
    }

    /// The scene canvas when it is the shown editor; the classic canvas answers nil.
    var shownCanvas: SceneCanvasView? {
        guard let canvas = sceneCanvas, !canvas.isHidden else { return nil }
        return canvas.canvas
    }

    /// Shows another element of the scene on the canvas, as a click in the outline does.
    func showSceneElement(_ path: [Int]?) {
        sceneCanvas?.canvas.cancelRectangle()
        sceneCanvas?.canvas.showElement(path)
        refreshCreationBar()
    }

    /// Shows the scene canvas of a scene document, or the classic canvas for anything else.
    func showScene(_ tree: Scene.Tree?) {
        sceneCanvas?.isHidden = tree == nil
        sceneView?.isHidden = tree != nil
        sceneCanvas?.canvas.document = viewController?.document
        sceneCanvas?.show(tree)
        fitButton?.isHidden = tree == nil
        codeButton?.isHidden = tree == nil
        compactZoom?.item(withTitle: "Zoom to Fit")?.isEnabled = tree != nil
        refreshCreationBar()
        layoutCreationBar()
    }

    func refreshCreationBar() {
        guard let creationBar, let controller = viewController else { return }
        let mode = controller.document?.sceneTree != nil ? "scene" : (controller.canCreateFirstScreen ? "empty" : "classic")
        if creationMode == mode {
            if creationCollapsed, let popup = creationBar.arrangedSubviews.first as? NSPopUpButton {
                if mode == "classic" { popup.item(withTitle: "New Linked Item")?.isEnabled = controller.activeItems.first?.kind == .Item }
                if mode == "scene" { popup.isEnabled = sceneCanvas?.canvas.screen?.classic == false }
                return
            }
            if mode != "scene", let button = creationBar.arrangedSubviews.first as? NSButton {
                button.isEnabled = controller.selectedElement != nil || controller.canCreateFirstScreen
            }
            if mode == "classic", creationBar.arrangedSubviews.count > 1, let button = creationBar.arrangedSubviews[1] as? NSButton {
                button.isEnabled = controller.activeItems.first?.kind == .Item
            }
            if mode == "scene" {
                for case let button as NSButton in creationBar.arrangedSubviews {
                    button.isEnabled = sceneCanvas?.canvas.screen?.classic == false
                }
            }
            return
        }
        creationMode = mode
        for view in creationBar.arrangedSubviews { creationBar.removeArrangedSubview(view); view.removeFromSuperview() }
        if creationCollapsed {
            let popup = NSPopUpButton(frame: .zero, pullsDown: true)
            popup.menu?.autoenablesItems = false
            popup.addItem(withTitle: "Add")
            let active = shownCanvas?.drawingRectangle ?? sceneView.drawingRectangle
            popup.item(at: 0)?.image = NSImage(systemSymbolName: active ? "square.and.pencil.circle.fill" : "plus", accessibilityDescription: "Add")
            popup.imagePosition = .imageOnly
            popup.isBordered = false
            popup.widthAnchor.constraint(equalToConstant: 26).isActive = true
            popup.toolTip = "Add"
            popup.setAccessibilityLabel("Add")
            if mode == "scene" {
                for kind in ViewController.sceneAddKinds { popup.addItem(withTitle: kind.title) }
                popup.isEnabled = sceneCanvas?.canvas.screen?.classic == false
            } else {
                popup.addItem(withTitle: "New Item")
                if mode == "empty" {
                    let screen = NSMenuItem(title: "New Screen", action: nil, keyEquivalent: "")
                    let sizes = NSMenu()
                    for (name, width, height) in ViewController.screenSizes {
                        let item = NSMenuItem(title: "\(name) \(width) x \(height)", action: #selector(createScreenMenu(_:)), keyEquivalent: "")
                        item.target = self
                        item.tag = sizes.items.count
                        sizes.addItem(item)
                    }
                    screen.submenu = sizes
                    popup.menu?.addItem(screen)
                } else {
                    popup.addItem(withTitle: "New Linked Item")
                    popup.lastItem?.isEnabled = controller.activeItems.first?.kind == .Item
                }
            }
            popup.addItem(withTitle: "Draw Rectangle")
            popup.target = self
            popup.action = #selector(createCompact(_:))
            creationBar.addArrangedSubview(popup)
            return
        }
        if mode == "scene" {
            for (index, kind) in ViewController.sceneAddKinds.enumerated() {
                let button = NSButton(title: kind.title, target: self, action: #selector(addSceneKind(_:)))
                button.tag = index
                button.image = NSImage(systemSymbolName: ["rectangle", "rectangle.split.1x2", "textformat", "square"][index], accessibilityDescription: kind.title)
                button.imagePosition = .imageOnly
                button.isBordered = false
                button.widthAnchor.constraint(equalToConstant: 26).isActive = true
                button.toolTip = kind.title
                button.setAccessibilityLabel(kind.title)
                button.isEnabled = sceneCanvas?.canvas.screen?.classic == false
                creationBar.addArrangedSubview(button)
            }
            addRectangleButton()
            return
        }
        let add = NSButton(title: "New Item", target: self, action: #selector(addClassicItem(_:)))
        add.image = NSImage(systemSymbolName: "plus.square", accessibilityDescription: "New Item")
        add.imagePosition = .imageOnly
        add.isBordered = false
        add.widthAnchor.constraint(equalToConstant: 26).isActive = true
        add.toolTip = "New Item"
        add.setAccessibilityLabel("New Item")
        add.isEnabled = controller.selectedElement != nil || controller.canCreateFirstScreen
        creationBar.addArrangedSubview(add)
        if controller.canCreateFirstScreen {
            let popup = NSPopUpButton(frame: .zero, pullsDown: true)
            popup.addItem(withTitle: "New Screen")
            popup.item(at: 0)?.image = NSImage(systemSymbolName: "rectangle.badge.plus", accessibilityDescription: "New Screen")
            popup.imagePosition = .imageOnly
            popup.isBordered = false
            popup.widthAnchor.constraint(equalToConstant: 26).isActive = true
            popup.toolTip = "New Screen"
            popup.setAccessibilityLabel("New Screen")
            for (name, width, height) in ViewController.screenSizes {
                popup.addItem(withTitle: "\(name) \(width) x \(height)")
            }
            popup.target = self
            popup.action = #selector(createScreen(_:))
            creationBar.addArrangedSubview(popup)
        } else {
            let linked = NSButton(title: "New Linked Item", target: self, action: #selector(addLinkedItem(_:)))
            linked.image = NSImage(systemSymbolName: "link", accessibilityDescription: "New Linked Item")
            linked.imagePosition = .imageOnly
            linked.isBordered = false
            linked.widthAnchor.constraint(equalToConstant: 26).isActive = true
            linked.setAccessibilityLabel("New Linked Item")
            linked.isEnabled = controller.activeItems.first?.kind == .Item
            linked.toolTip = "Select an item to add a linked item"
            creationBar.addArrangedSubview(linked)
        }
        addRectangleButton()
    }

    private func addRectangleButton() {
        let button = NSButton(title: "Draw Rectangle", target: self, action: #selector(startRectangle(_:)))
        let active = shownCanvas?.drawingRectangle ?? sceneView.drawingRectangle
        button.image = NSImage(systemSymbolName: active ? "square.and.pencil.circle.fill" : "square.and.pencil", accessibilityDescription: "Draw Rectangle")
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.toolTip = "Draw Rectangle: drag on canvas; Esc cancels"
        button.setAccessibilityLabel("Draw Rectangle")
        button.isEnabled = viewController?.document?.sceneTree == nil || sceneCanvas?.canvas.screen?.classic == false
        creationBar.addArrangedSubview(button)
    }

    @objc private func startRectangle(_ sender: Any?) {
        guard let controller = viewController else { return }
        if let canvas = shownCanvas {
            guard canvas.screen?.classic == false else { return }
            if canvas.drawingRectangle { canvas.cancelRectangle(); return }
            canvas.setCommentMode(false)
            canvas.drawingRectangle = true
            NSCursor.crosshair.set()
            canvas.window?.makeFirstResponder(canvas)
        } else {
            if sceneView.drawingRectangle { sceneView.cancelRectangle(); return }
            if controller.selectedElement == nil, controller.canCreateFirstScreen {
                controller.onElementSelected(controller.elementStore?.model.elements.first)
            }
            guard controller.selectedElement != nil else { return }
            sceneView.setCommentMode(false)
            sceneView.drawingRectangle = true
            NSCursor.crosshair.set()
            sceneView.window?.makeFirstResponder(sceneView)
        }
    }

    private func rectangleModeChanged(_ active: Bool) {
        let hint = SceneCanvasView.rectangleHint
        let canvas = shownCanvas
        if active {
            if let canvas { canvas.setMessage(hint) } else { sceneView.setMessage(hint) }
        } else if let canvas {
            if canvas.message == hint { canvas.setMessage(nil) }
        } else if sceneView.message == hint {
            sceneView.setMessage(nil)
        }
        let symbol = active ? "square.and.pencil.circle.fill" : "square.and.pencil"
        if let button = creationBar?.arrangedSubviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Draw Rectangle" }) {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Draw Rectangle")
        }
        if let popup = creationBar?.arrangedSubviews.first as? NSPopUpButton {
            popup.item(withTitle: "Draw Rectangle")?.state = active ? .on : .off
            popup.item(at: 0)?.image = NSImage(systemSymbolName: active ? "square.and.pencil.circle.fill" : "plus", accessibilityDescription: "Add")
        }
    }

    func layoutCreationBar() {
        guard let titleBar, titleBar.bounds.width > 0 else { return }
        let isScene = viewController?.document?.sceneTree != nil
        let collapsed = titleBar.bounds.width < (isScene ? 520 : 370)
        let zoomCompact = titleBar.bounds.width < (isScene ? 560 : 460)
        let moreCompact = titleBar.bounds.width < 330
        helpControl?.isHidden = moreCompact
        extraControl?.isHidden = moreCompact
        exportControl?.isHidden = moreCompact
        compactMore?.isHidden = !moreCompact
        if zoomCompact != zoomCollapsed {
            zoomCollapsed = zoomCompact
            fullZoom?.isHidden = zoomCompact
            compactZoom?.isHidden = !zoomCompact
        }
        if collapsed != creationCollapsed {
            creationCollapsed = collapsed
            creationMode = ""
            refreshCreationBar()
        }
    }

    @objc private func createScreenMenu(_ item: NSMenuItem) {
        viewController?.createFirstScreen(item.tag)
    }

    @objc private func createCompact(_ popup: NSPopUpButton) {
        let index = popup.indexOfSelectedItem - 1
        if popup.selectedItem?.title == "Draw Rectangle" {
            startRectangle(nil)
            return
        }
        if creationMode == "scene" {
            viewController?.addSceneKindAt(index)
        } else if index == 0 {
            addClassicItem()
        } else if creationMode == "classic", index == 1 {
            guard viewController?.activeItems.first?.kind == .Item else { return }
            viewController?.scene?.addNewItem()
        }
    }

    @objc private func addLinkedItem(_ sender: NSButton) {
        guard viewController?.activeItems.first?.kind == .Item else { return }
        viewController?.scene?.addNewItem()
    }

    @objc private func addSceneKind(_ button: NSButton) {
        viewController?.addSceneKindAt(button.tag)
    }

    @objc private func addClassicItem(_ button: NSButton) {
        addClassicItem()
    }

    private func addClassicItem() {
        guard let controller = viewController else { return }
        if controller.selectedElement == nil, controller.canCreateFirstScreen {
            controller.onElementSelected(controller.elementStore?.model.elements.first)
        }
        guard controller.selectedElement != nil else { return }
        controller.scene?.addTopItem()
    }

    @objc private func createScreen(_ popup: NSPopUpButton) {
        let index = popup.indexOfSelectedItem - 1
        popup.selectItem(at: 0)
        guard ViewController.screenSizes.indices.contains(index) else { return }
        viewController?.createFirstScreen(index)
    }

    private func createTitleBar() -> NSBox {
        let titleBar = NSBox()
        self.titleBar = titleBar
        titleBar.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(titleBarResized(_:)), name: NSView.frameDidChangeNotification, object: titleBar)
        titleBar.translatesAutoresizingMaskIntoConstraints = false
        titleBar.boxType = .custom
        titleBar.borderWidth = 0
        titleBar.titlePosition = .noTitle
        titleBar.fillColor = .clear

        // Disable autoresizing mask for content view to avoid constraint conflicts
        titleBar.contentView?.translatesAutoresizingMaskIntoConstraints = false

        let heightConstraint = titleBar.heightAnchor.constraint(equalToConstant: 34)
        heightConstraint.priority = NSLayoutConstraint.Priority(999)
        heightConstraint.isActive = true

        // Add constraints for content view to fill the box
        if let contentView = titleBar.contentView {
            NSLayoutConstraint.activate([
                contentView.leadingAnchor.constraint(equalTo: titleBar.leadingAnchor),
                contentView.trailingAnchor.constraint(equalTo: titleBar.trailingAnchor),
                contentView.topAnchor.constraint(equalTo: titleBar.topAnchor),
                contentView.bottomAnchor.constraint(equalTo: titleBar.bottomAnchor),
            ])
        }

        let titleField = NSTextField(string: "Window title")
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.isBordered = false
        titleField.isEditable = false
        titleField.isSelectable = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.font = NSFont.systemFont(ofSize: 15)
        titleField.textColor = NSColor.labelColor
        titleField.cell?.lineBreakMode = .byTruncatingTail
        titleField.cell?.isScrollable = false
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleBar.contentView!.addSubview(titleField)
        self.titleField = titleField

        NSLayoutConstraint.activate([
            titleField.leadingAnchor.constraint(equalTo: titleBar.contentView!.leadingAnchor, constant: 15),
            titleField.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),
        ])

        creationBar = NSStackView()
        creationBar.orientation = .horizontal
        creationBar.alignment = .centerY
        creationBar.spacing = 2
        creationBar.translatesAutoresizingMaskIntoConstraints = false
        let creationGroup = toolbarGroup(creationBar)
        titleBar.contentView!.addSubview(creationGroup)

        let zoomStack = NSStackView()
        zoomStack.orientation = .horizontal
        zoomStack.alignment = .centerY
        zoomStack.translatesAutoresizingMaskIntoConstraints = false
        let fullZoom = createZoomControls()
        zoomStack.addArrangedSubview(fullZoom)
        self.fullZoom = fullZoom
        let compactZoom = NSPopUpButton(frame: .zero, pullsDown: true)
        compactZoom.addItems(withTitles: ["Zoom", "Zoom Out", "Zoom In", "Zoom to Fit", "Reset Zoom"])
        compactZoom.menu?.autoenablesItems = false
        compactZoom.item(withTitle: "Zoom to Fit")?.isEnabled = false
        compactZoom.item(at: 0)?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Zoom")
        compactZoom.imagePosition = .imageOnly
        compactZoom.isBordered = false
        compactZoom.toolTip = "Zoom"
        compactZoom.setAccessibilityLabel("Zoom")
        compactZoom.widthAnchor.constraint(equalToConstant: 26).isActive = true
        compactZoom.target = self
        compactZoom.action = #selector(compactZoomAction(_:))
        compactZoom.isHidden = true
        zoomStack.addArrangedSubview(compactZoom)
        self.compactZoom = compactZoom
        fullZoom.isHidden = zoomCollapsed
        compactZoom.isHidden = !zoomCollapsed
        let zoomGroup = toolbarGroup(zoomStack)
        titleBar.contentView!.addSubview(zoomGroup)

        let comment = NSButton()
        comment.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Comments")
        comment.target = self
        comment.action = #selector(toggleComment(_:))
        comment.translatesAutoresizingMaskIntoConstraints = false
        comment.isBordered = false
        comment.setButtonType(.pushOnPushOff)
        comment.toolTip = "Comments (C)"
        comment.setAccessibilityLabel("Comments")
        comment.widthAnchor.constraint(equalToConstant: 26).isActive = true
        titleBar.contentView!.addSubview(comment)
        commentButton = comment

        let code = NSButton()
        code.image = NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "Toggle Code")
        code.imagePosition = .imageOnly
        code.isBordered = false
        code.toolTip = "Toggle Code"
        code.setAccessibilityLabel("Toggle Code")
        code.target = self
        code.action = #selector(toggleCode(_:))
        code.translatesAutoresizingMaskIntoConstraints = false
        code.widthAnchor.constraint(equalToConstant: 26).isActive = true
        code.isHidden = true
        titleBar.contentView!.addSubview(code)
        codeButton = code

        let extraSeg = createExtraButtons()
        extraControl = extraSeg

        let helpSeg = createHelpButton()
        helpControl = helpSeg

        let exportControl = createExportButton()
        self.exportControl = exportControl
        let more = NSPopUpButton(frame: .zero, pullsDown: true)
        more.addItems(withTitles: ["More", "Help", "New Item", "Delete Item", "Export"])
        more.item(at: 0)?.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "More")
        more.imagePosition = .imageOnly
        more.isBordered = false
        more.toolTip = "More"
        more.setAccessibilityLabel("More")
        more.widthAnchor.constraint(equalToConstant: 26).isActive = true
        more.target = self
        more.action = #selector(compactMoreAction(_:))
        more.isHidden = true
        compactMore = more
        let trailing = NSStackView(views: [helpSeg, exportControl, extraSeg, more])
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = 2
        trailing.translatesAutoresizingMaskIntoConstraints = false
        titleBar.contentView!.addSubview(trailing)

        // Layout
        // Lower priority for spacing constraints to avoid conflicts during initial layout with zero width
        let spacingPriority = NSLayoutConstraint.Priority(999)

        let zoomLeading = zoomGroup.leadingAnchor.constraint(greaterThanOrEqualTo: creationGroup.trailingAnchor, constant: 6)
        zoomLeading.priority = spacingPriority

        let helpLeading = trailing.leadingAnchor.constraint(greaterThanOrEqualTo: code.trailingAnchor, constant: 6)
        helpLeading.priority = spacingPriority

        NSLayoutConstraint.activate([
            creationGroup.leadingAnchor.constraint(equalTo: titleField.trailingAnchor, constant: 6),
            creationGroup.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),
            zoomLeading,
            zoomGroup.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),

            comment.leadingAnchor.constraint(greaterThanOrEqualTo: zoomGroup.trailingAnchor, constant: 6),
            comment.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),
            code.leadingAnchor.constraint(greaterThanOrEqualTo: comment.trailingAnchor, constant: 2),
            code.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),

            helpLeading,
            trailing.trailingAnchor.constraint(equalTo: titleBar.contentView!.trailingAnchor, constant: -10),
            trailing.centerYAnchor.constraint(equalTo: titleBar.contentView!.centerYAnchor),
        ])

        return titleBar
    }

    private func toolbarGroup(_ content: NSView) -> NSBox {
        let box = NSBox()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.cornerRadius = 13
        box.fillColor = .clear
        box.contentViewMargins = .zero
        box.contentView!.addSubview(content)
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 28),
            content.leadingAnchor.constraint(equalTo: box.contentView!.leadingAnchor, constant: 2),
            content.trailingAnchor.constraint(equalTo: box.contentView!.trailingAnchor, constant: -2),
            content.centerYAnchor.constraint(equalTo: box.contentView!.centerYAnchor),
        ])
        return box
    }

    @objc private func toggleComment(_ sender: Any?) {
        if let canvas = shownCanvas {
            canvas.setCommentMode(!canvas.commentMode)
            commentButton?.state = canvas.commentMode ? .on : .off
            canvas.window?.makeFirstResponder(canvas)
        } else {
            sceneView.setCommentMode(!sceneView.commentMode)
            commentButton?.state = sceneView.commentMode ? .on : .off
            sceneView.window?.makeFirstResponder(sceneView)
        }
    }

    @objc private func toggleCode(_ sender: Any?) {
        viewController?.toggleSceneCode(nil)
    }

    @objc private func compactZoomAction(_ sender: NSPopUpButton) {
        switch sender.indexOfSelectedItem {
        case 1: zoomOutAction(nil)
        case 2: zoomInAction(nil)
        case 3: viewController?.zoomToFitAction(nil)
        case 4: resetZoomAction(nil)
        default: break
        }
    }

    @objc private func titleBarResized(_ notification: Notification) {
        layoutCreationBar()
    }

    private func createZoomControls() -> NSStackView {
        let zoomStack = NSStackView()
        zoomStack.translatesAutoresizingMaskIntoConstraints = false
        zoomStack.orientation = .horizontal
        zoomStack.spacing = 2
        zoomStack.alignment = .centerY
        zoomStack.distribution = .fill

        let zoomOutButton = NSButton()
        zoomOutButton.isBordered = false
        zoomOutButton.image = NSImage(systemSymbolName: "minus.magnifyingglass", accessibilityDescription: "Zoom Out")
        zoomOutButton.toolTip = "Zoom Out"
        zoomOutButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        zoomOutButton.imagePosition = .imageOnly
        zoomOutButton.target = self
        zoomOutButton.action = #selector(zoomOutAction(_:))
        zoomStack.addArrangedSubview(zoomOutButton)

        let zoomLabel = NSTextField()
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomLabel.isEditable = false
        zoomLabel.isSelectable = false
        zoomLabel.isBordered = false
        zoomLabel.drawsBackground = false
        zoomLabel.alignment = .center
        zoomLabel.font = NSFont.systemFont(ofSize: 11)
        zoomLabel.textColor = NSColor.labelColor
        zoomLabel.stringValue = "100%"
        let widthConstraint = zoomLabel.widthAnchor.constraint(equalToConstant: 40)
        widthConstraint.priority = .defaultHigh
        widthConstraint.isActive = true
        zoomStack.addArrangedSubview(zoomLabel)
        self.zoomLabel = zoomLabel

        let zoomInButton = NSButton()
        zoomInButton.isBordered = false
        zoomInButton.image = NSImage(systemSymbolName: "plus.magnifyingglass", accessibilityDescription: "Zoom In")
        zoomInButton.toolTip = "Zoom In"
        zoomInButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        zoomInButton.imagePosition = .imageOnly
        zoomInButton.target = self
        zoomInButton.action = #selector(zoomInAction(_:))
        zoomStack.addArrangedSubview(zoomInButton)

        let fit = NSButton()
        fit.isBordered = false
        fit.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Zoom to Fit")
        fit.imagePosition = .imageOnly
        fit.toolTip = "Zoom to Fit"
        fit.setAccessibilityLabel("Zoom to Fit")
        fit.widthAnchor.constraint(equalToConstant: 26).isActive = true
        fit.target = self
        fit.action = #selector(zoomToFitAction(_:))
        fit.isHidden = true
        zoomStack.addArrangedSubview(fit)
        fitButton = fit

        let resetZoomButton = NSButton()
        resetZoomButton.isBordered = false
        resetZoomButton.image = NSImage(systemSymbolName: "1.magnifyingglass", accessibilityDescription: "Reset Zoom")
        resetZoomButton.imagePosition = .imageOnly
        resetZoomButton.toolTip = "Reset Zoom"
        resetZoomButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        resetZoomButton.target = self
        resetZoomButton.action = #selector(resetZoomAction(_:))
        zoomStack.addArrangedSubview(resetZoomButton)

        return zoomStack
    }

    @objc private func zoomToFitAction(_ sender: Any?) {
        viewController?.zoomToFitAction(nil)
    }

    private func createExtraButtons() -> NSSegmentedControl {
        let extraSeg = NSSegmentedControl(
            labels: ["", ""],
            trackingMode: .momentary,
            target: self,
            action: #selector(extraSegmentAction(_:))
        )
        extraSeg.segmentStyle = .texturedRounded
        extraSeg.controlSize = .regular
        extraSeg.translatesAutoresizingMaskIntoConstraints = false
        extraSeg.setWidth(20, forSegment: 0)
        extraSeg.setWidth(20, forSegment: 1)
        if let addImg = NSImage(named: NSImage.addTemplateName) { extraSeg.setImage(addImg, forSegment: 0) }
        if let remImg = NSImage(named: NSImage.removeTemplateName) { extraSeg.setImage(remImg, forSegment: 1) }
        return extraSeg
    }

    private func createHelpButton() -> NSSegmentedControl {
        let helpSeg = NSSegmentedControl(
            labels: [""],
            trackingMode: .momentary,
            target: self,
            action: #selector(showHelp(_:))
        )
        helpSeg.segmentStyle = .texturedRounded
        helpSeg.controlSize = .regular
        helpSeg.translatesAutoresizingMaskIntoConstraints = false
        helpSeg.setWidth(20, forSegment: 0)
        if let bookmarkImg = NSImage(named: NSImage.bookmarksTemplateName) {
            helpSeg.setImage(bookmarkImg, forSegment: 0)
        }
        return helpSeg
    }

    private func createExportButton() -> NSSegmentedControl {
        let exportControl = NSSegmentedControl(
            labels: [""],
            trackingMode: .momentary,
            target: nil,
            action: nil
        )
        exportControl.segmentStyle = .texturedRounded
        exportControl.controlSize = .regular
        exportControl.translatesAutoresizingMaskIntoConstraints = false
        exportControl.setWidth(20, forSegment: 0)
        if let shareImg = NSImage(named: NSImage.shareTemplateName) {
            exportControl.setImage(shareImg, forSegment: 0)
        }
        self.exportSegments = exportControl.cell as? NSSegmentedCell
        return exportControl
    }

    func setupExportMenu(viewController: ViewController) {
        exportMgr.setViewController(viewController)
        let exportMenu = exportMgr.createMenu()
        exportSegments?.setMenu(exportMenu, forSegment: 0)
        compactMore?.item(withTitle: "Export")?.submenu = exportMenu.copy() as? NSMenu
    }

    func onLoad(_ viewController: ViewController) {
        sceneView?.onLoad(viewController)
    }

    func onAppear() {
        sceneView?.onAppear()
    }

    func setModel(_ store: ElementModelStore) {
        sceneView?.setModel(store: store)
    }

    func setActiveElement(_ element: Element) {
        sceneView?.setActiveElement(element)
    }

    func scheduleRedraw() {
        sceneView?.scheduleRedraw()
        sceneCanvas?.canvas.needsDisplay = true
    }

    // MARK: - Actions

    @objc private func zoomOutAction(_ sender: Any?) {
        if let canvas = shownCanvas {
            canvas.zoomOut(nil)
            return
        }
        sceneView?.zoomOut(nil)
    }

    @objc private func zoomInAction(_ sender: Any?) {
        if let canvas = shownCanvas {
            canvas.zoomIn(nil)
            return
        }
        sceneView?.zoomIn(nil)
    }

    @objc private func resetZoomAction(_ sender: Any?) {
        if let canvas = shownCanvas {
            canvas.resetZoom(nil)
            return
        }
        sceneView?.resetZoom(nil)
    }

    @objc private func extraSegmentAction(_ sender: NSSegmentedControl) {
        changeItem(sender.selectedSegment)
    }

    @objc private func compactMoreAction(_ sender: NSPopUpButton) {
        if sender.indexOfSelectedItem == 1 { showHelp(nil); return }
        guard sender.indexOfSelectedItem < 4 else { return }
        changeItem(sender.indexOfSelectedItem - 2)
    }

    private func changeItem(_ action: Int) {
        if viewController?.refuseSceneTextEdit("adding or removing an item") == true { return }
        switch action {
        case 0:
            viewController?.scene?.addNewItem()
        case 1:
            viewController?.scene?.removeItem()
        default:
            break
        }
    }

    @objc private func showHelp(_ sender: Any?) {
        viewController?.showHelp(nil)
    }

    func updateZoomLabel(_ percentage: Int) {
        zoomLabel?.stringValue = "\(percentage)%"
    }

    func updateTitle(_ title: String) {
        titleField?.stringValue = title
    }

    // MARK: - Scene Proxy Methods

    var activeItems: [DiagramItem] {
        return sceneView?.activeItems ?? []
    }

    func addNewItem() {
        sceneView?.addNewItem()
    }

    func removeItem() {
        sceneView?.removeItem()
    }

    func duplicateItem() {
        sceneView?.duplicateItem()
    }

    func addTopItem() {
        sceneView?.addTopItem()
    }

    func selectAllItems() {
        sceneView?.selectAllItems()
    }

    func selectNoneItems() {
        sceneView?.selectNoneItems()
    }

    func selectAllByKind(kind: ItemKind) {
        sceneView?.selectAllByKind(kind: kind)
    }

    func setActiveItem(_ item: DiagramItem?) {
        sceneView?.setActiveItem(item)
    }

    func centerItem(_ item: DiagramItem, _ offset: CGFloat) {
        sceneView?.centerItem(item, offset)
    }

    func editTitle(_ item: DiagramItem, _ type: Int) {
        // Use raw value or convert as needed
        // For now just call with Name as default
        sceneView?.editTitle(item, .Name)
    }

    func getSelectionBounds() -> NSRect {
        return sceneView?.getSelectionBounds() ?? .zero
    }

    func pasteAsItem(_ sender: NSMenuItem) {
        sceneView?.pasteAsItem(sender)
    }

    func pasteAsItemSet(_ sender: NSMenuItem) {
        sceneView?.pasteAsItemSet(sender)
    }
}
