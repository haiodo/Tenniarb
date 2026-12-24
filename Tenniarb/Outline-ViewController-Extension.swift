//
//  OutlineViewController.swift
//  Tenniarb
//
//  Created by Andrey Sobolev on 06/01/2018.
//  Copyright © 2018 Andrey Sobolev. All rights reserved.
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
import Foundation

class OutlineTextFieldCell: NSTextFieldCell {
    static let myTextColor: NSColor = NSColor(red: 253 / 255, green: 246 / 255, blue: 227 / 255, alpha: 1.0)

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, event: event)
        textObj.textColor = NSColor.black
        textObj.backgroundColor = NSColor.white
    }
    override func select(
        withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int
    ) {
        super.select(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        textObj.textColor = NSColor.black
        textObj.backgroundColor = NSColor.white
    }

}
class OutlineNSTableRowView: NSTableRowView {
    // Use default system selection drawing for content, with a subdued background.
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

class OutlineNSOutlineView: NSOutlineView, NSMenuItemValidation, NSMenuDelegate {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let action = menuItem.action {
            let el = item(atRow: selectedRow) as? Element
            let readOnly = (delegate as? OutlineViewControllerDelegate)?.controller.isSceneTextDocument == true

            if action == #selector(cut) {
                return el != nil && !readOnly
            } else if action == #selector(copy(_:)) {
                return el != nil
            } else if action == #selector(cut(_:)) {
                return el != nil && !readOnly
            } else if action == #selector(paste(_:)) {
                return ClipboardUtils.canPaste() && !readOnly
            }
        }

        if let menuDelegate = delegate as? NSMenuItemValidation {
            return menuDelegate.validateMenuItem(menuItem)
        }
        return true
    }
    @objc func cut(_ sender: NSObject) {
        if let delegate = self.delegate as? OutlineViewControllerDelegate,
            delegate.controller.refuseSceneTextEdit("cutting an element")
        {
            return
        }
        self.copy(sender)
        if let delegate = self.delegate as? OutlineViewControllerDelegate {
            delegate.controller.handleRemoveElement()
        }

    }

    @objc func copy(_ sender: NSObject) {
        if let el = item(atRow: selectedRow) as? Element {
            ClipboardUtils.copy(el.toTenn())
        }
    }

    @objc func paste(_ sender: NSObject) {
        if let delegate = self.delegate as? OutlineViewControllerDelegate,
            delegate.controller.refuseSceneTextEdit("pasting an element")
        {
            return
        }
        if let delegate = self.delegate as? OutlineViewControllerDelegate,
            let root = item(atRow: selectedRow) as? Element
        {
            ClipboardUtils.paste { node in
                let elModel = Element.parseTenn(node: node)
                if elModel.elements.count > 0 {
                    delegate.controller.elementStore?.addElements(
                        root, elModel.elements, undoManager: self.undoManager,
                        refresh: { () -> Void in
                            DispatchQueue.main.async(execute: {
                                if root.kind == .Root {
                                    self.reloadData()
                                } else {
                                    self.reloadItem(root, reloadChildren: true)
                                    self.expandItem(root)
                                }
                            })
                        })
                }
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        if let delegate = self.delegate as? OutlineViewControllerDelegate {
            if delegate.keyDown(for: event, self) {
                return
            }
        }
        super.keyDown(with: event)
    }

    /// The context menu opens on the row under the cursor, so its actions and their validation name that
    /// row, not the one selected before; a click below the rows leaves none selected.
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else {
            deselectAll(nil)
        }
        return super.menu(for: event)
    }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            editColumn(0, row: self.selectedRow, with: nil, select: true)
            return
        }
        super.mouseDown(with: event)
    }
    override func editColumn(_ column: Int, row: Int, with event: NSEvent?, select: Bool) {
        // Allow editing on double-click (event is nil) or Enter key press
        if event == nil || event?.characters == "\u{0D}" {
            // For view-based outline, manually make the textField first responder
            if let rowView = self.rowView(atRow: row, makeIfNecessary: false),
                let cellView = rowView.view(atColumn: column) as? NSTableCellView,
                let textField = cellView.textField,
                textField.acceptsFirstResponder
            {
                if self.window?.makeFirstResponder(textField) == true && select {
                    textField.selectText(nil)
                }
                return
            }
            super.editColumn(column, row: row, with: event, select: select)
        }
    }
}

@MainActor
class OutlineViewControllerDelegate: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuItemValidation {
    let controller: ViewController
    var draggingItem: Element? = nil

    init(_ controller: ViewController) {
        self.controller = controller
        controller.worldTree.registerForDraggedTypes([NSPasteboard.PasteboardType.string])
        super.init()
        controller.worldTree.menu = createMenu()
    }

    func outlineView(_ outlineView: NSOutlineView, shouldEdit tableColumn: NSTableColumn?, item: Any) -> Bool {
        return true
    }

    func control(_ control: NSControl, textShouldBeginEditing fieldEditor: NSText) -> Bool {
        return true
    }

    func keyDown(for event: NSEvent, _ outline: OutlineNSOutlineView) -> Bool {
        if event.keyCode == 48, event.modifierFlags.intersection([.shift, .control, .command, .option, .function]).isEmpty {
            controller.addOutlineItem()
            return true
        }
        if event.characters == "\u{0D}" {
            let selectedIndex = controller.worldTree.selectedRow

            if let _ = controller.worldTree.item(atRow: selectedIndex) as? Element {
                outline.editColumn(0, row: selectedIndex, with: event, select: true)
                return true
            }
        }
        return false
    }
    @objc func addElementAction(_ sender: NSMenuItem) {
        controller.handleAddElement()
    }

    @objc func duplicateElementAction(_ sender: NSMenuItem) {
        if controller.isSceneTextDocument {
            controller.duplicateSceneRowFromOutline()
        } else {
            controller.duplicateOutlineElement()
        }
    }

    @objc func deleteElementAction(_ sender: NSMenuItem) {
        controller.handleRemoveElement()
    }

    @objc func renameElementAction(_ sender: NSMenuItem) {
        guard let el = controller.worldTree.item(atRow: controller.worldTree.selectedRow) as? Element else { return }
        controller.renameElement(el)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let selectedIndex = controller.worldTree.selectedRow

        if menuItem.action == #selector(duplicateElementAction) {
            let element = controller.worldTree.item(atRow: selectedIndex) as? Element
            return controller.isSceneTextDocument ? element != nil : element?.parent != nil
        }
        if let el = controller.worldTree.item(atRow: selectedIndex) as? Element {
            if menuItem.action == #selector(renameElementAction) {
                return el.kind != .Root  // the root element of a diagram has no name of its own
            }
            if el.kind == .Root && menuItem.action == #selector(deleteElementAction) {
                return false
            }
            return true
        }
        return true
    }

    func createMenu() -> NSMenu? {
        let menu = NSMenu()
        let addAction = NSMenuItem(
            title: "New element", action: #selector(addElementAction), keyEquivalent: "")
        addAction.target = self

        let renameAction = NSMenuItem(
            title: "Rename", action: #selector(renameElementAction), keyEquivalent: "")
        renameAction.target = self

        let duplicateAction = NSMenuItem(
            title: "Duplicate", action: #selector(duplicateElementAction), keyEquivalent: "")

        duplicateAction.target = self

        let deleteAction = NSMenuItem(
            title: "Delete", action: #selector(deleteElementAction), keyEquivalent: "")
        deleteAction.target = self
        menu.addItem(addAction)
        menu.addItem(renameAction)
        menu.addItem(duplicateAction)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(deleteAction)
        return menu
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        // Elements and diagram items
        if let el = item as? Element {
            var count = 0
            for e in el.elements {
                if e.kind == .Element {
                    count += 1
                }
            }
            return count
        }
        // Root has only elements
        if let es = controller.elementStore {
            return es.model.elements.count
        }
        return 0
    }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let el = item as? Element {
            var i = 0
            for e in el.elements {
                if e.kind == .Element {
                    if i == index {
                        return e
                    }
                    i += 1
                }
            }
            if el.elements.count <= index {
                return ""
            }
            return el.elements[index]
        }

        if let es = controller.elementStore {
            return es.model.elements[index]
        }
        return ""
    }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        if let el = item as? Element {
            return el.elements.count > 0
        }

        return false
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        //1
        if let el = item as? Element {
            return el.name
        }
        return nil
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor viewForTableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let el = item as? Element {
            let identifier = NSUserInterfaceItemIdentifier(rawValue: "ItemCell")

            // Reuse existing cell or create new one
            var cellView = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView

            if cellView == nil {
                let view = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 200, height: 22))
                view.identifier = identifier

                // Image on the left
                let imageView = NSImageView(frame: .zero)
                imageView.translatesAutoresizingMaskIntoConstraints = false
                imageView.tag = 0
                imageView.imageScaling = .scaleProportionallyDown
                view.addSubview(imageView)
                view.imageView = imageView

                // Editable text field
                let textField = NSTextField(frame: .zero)
                textField.translatesAutoresizingMaskIntoConstraints = false
                textField.isBordered = false
                textField.focusRingType = .none
                textField.drawsBackground = false
                textField.backgroundColor = NSColor.clear
                textField.font = NSFont.menuFont(ofSize: 14)
                textField.isEditable = true
                textField.isSelectable = true
                textField.usesSingleLineMode = true
                textField.lineBreakMode = .byTruncatingTail
                textField.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)

                // Configure cell for editing
                let cell = OutlineTextFieldCell()
                cell.usesSingleLineMode = true
                cell.lineBreakMode = .byTruncatingTail
                cell.truncatesLastVisibleLine = true
                cell.isEditable = true
                cell.isSelectable = true
                textField.cell = cell

                textField.target = self.controller
                textField.action = #selector(ViewController.outlineTextChanged(_:))
                view.addSubview(textField)
                view.textField = textField

                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 0),
                    imageView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 20),
                    imageView.heightAnchor.constraint(equalToConstant: 20),

                    textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 4),
                    textField.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                    textField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                ])

                cellView = view
            }

            // Populate cell content
            if let tf = cellView?.textField {
                tf.stringValue = el.name
                tf.isEditable = true
                tf.isSelectable = true
            }

            if let imageField = cellView?.imageView {
                imageField.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
                imageField.contentTintColor = .secondaryLabelColor
            }
            return cellView
        }
        return nil
    }
    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        return OutlineNSTableRowView()
    }

    @objc func outlineViewSelectionDidChange(_ notification: Notification) {
        let selectedIndex = controller.worldTree.selectedRow

        if let el = controller.worldTree.item(atRow: selectedIndex) as? Element {
            self.controller.onElementSelected(el)
        } else {
            self.controller.onElementSelected(controller.elementStore?.model)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        if controller.isSceneTextDocument { return nil }

        let pp = NSPasteboardItem()

        // working as expected here
        if let fi = item as? Element {
            if fi.kind == .Root {
                return nil
            }
            draggingItem = fi
            pp.setString(fi.toTennStr(), forType: NSPasteboard.PasteboardType.string)
        }

        return pp
    }

    func isParentOf(_ rootElement: Element, _ element: Element) -> Bool {
        var e: Element? = element

        while e != nil {
            if e == rootElement {
                return true
            }
            e = e!.parent
        }
        return false
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        if controller.isSceneTextDocument { return [] }

        if let element = item as? Element, let dragItem = self.draggingItem {
            // Check if not moving item into one of its parents.

            if self.isParentOf(dragItem, element) {
                return NSDragOperation.copy
            }
        }

        return NSDragOperation.move
        //
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        if controller.isSceneTextDocument {
            draggingItem = nil
            return false
        }

        if let dragItem = self.draggingItem {
            if let element = item as? Element {
                // Check if not moving item into one of its parents.

                if self.isParentOf(dragItem, element) {
                    // Do copy of element diagram only
                    let diCopy = dragItem.clone(cloneItems: true, cloneElement: false)

                    controller.elementStore?.add(
                        element, diCopy, undoManager: controller.undoManager,
                        refresh: { () in self.controller.worldTree.reloadItem(element) }, index: index)

                } else {
                    // Do move of element
                    controller.elementStore?.move(
                        dragItem, element, undoManager: controller.undoManager, refresh: { () in self.controller.worldTree.reloadData() },
                        index: index)
                }
            } else {
                controller.elementStore?.move(
                    dragItem, controller.elementStore!.model, undoManager: controller.undoManager,
                    refresh: { () in self.controller.worldTree.reloadData() }, index: index)
            }
        }

        draggingItem = nil
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, persistentObjectForItem item: Any?) -> Any? {
        guard let root = controller.elementStore?.model, var element = item as? Element else { return nil }
        var path: [[String: Any]] = []
        while element !== root {
            guard let parent = element.parent else { return nil }
            let siblings = parent.elements.filter { $0.kind == .Element && $0.name == element.name }
            guard let ordinal = siblings.firstIndex(where: { $0 === element }) else { return nil }
            path.append(["name": element.name, "ordinal": ordinal])
            element = parent
        }
        return path.isEmpty ? nil : Array(path.reversed())
    }

    func outlineView(_ outlineView: NSOutlineView, itemForPersistentObject object: Any) -> Any? {
        guard let root = controller.elementStore?.model, let path = object as? [[String: Any]], !path.isEmpty else { return nil }
        var element: Element = root
        for component in path {
            guard let name = component["name"] as? String, let ordinal = component["ordinal"] as? Int, ordinal >= 0 else { return nil }
            let siblings = element.elements.filter { $0.kind == .Element && $0.name == name }
            guard siblings.indices.contains(ordinal) else { return nil }
            element = siblings[ordinal]
        }
        return element
    }
}
