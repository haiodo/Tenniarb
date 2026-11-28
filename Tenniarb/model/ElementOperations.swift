//
//  ModelActions.swift
//  Tenniarb
//
//  Created by Andrey Sobolev on 29/01/2018.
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
import Tenn

nonisolated(unsafe) var DEBUG_OPERATION_TRACKING = false

public enum ModelEventKind {
    case Structure
    case Layout
    /// Every element of the model was replaced in place: the rows and the shown element are new objects.
    case Replace
}

public enum ModelEventOperation {
    case Append
    case Remove
    case Update
}

public class ModelEvent: @unchecked Sendable {
    let kind: ModelEventKind
    var element: Element
    var items: [DiagramItem: ModelEventOperation] = [:]
    var elements: [Element: ModelEventOperation] = [:]

    init(kind: ModelEventKind, element: Element) {
        self.kind = kind
        self.element = element
    }
    init(kind: ModelEventKind, element: Element, items: [DiagramItem]) {
        self.kind = kind
        self.element = element
    }
}

public class ElementOperation: @unchecked Sendable {
    var store: ElementModelStore
    var isUndoCalled: Bool = true
    var name: String {
        get {
            return "Unnamed"
        }
    }

    init(_ store: ElementModelStore) {
        self.store = store
    }
    func apply() {
    }
    func undo() {
    }

    func getNotifier() -> Element {
        return store.model
    }
    func getEventKind() -> ModelEventKind {
        return .Structure
    }
    func collect(_ items: inout [DiagramItem: ModelEventOperation]) {
    }
    func collect(_ elements: inout [Element: ModelEventOperation]) {
    }
}

/*
    A composite operation for Element inside changes.
*/
public class CompositeOperation: ElementOperation, @unchecked Sendable {
    var operations: [ElementOperation]
    var notifier: Element

    init(_ store: ElementModelStore, _ notifier: Element, _ ops: ElementOperation...) {
        self.operations = ops
        self.notifier = notifier
        super.init(store)
    }

    init(_ store: ElementModelStore, _ notifier: Element, _ ops: [ElementOperation]) {
        self.operations = ops
        self.notifier = notifier
        super.init(store)
    }

    func add(_ ops: ElementOperation...) {
        self.operations.append(contentsOf: ops)
    }

    override func getEventKind() -> ModelEventKind {
        // Check if all operations are add operations, when it is add.

        if self.operations.count == 0 {
            return super.getEventKind()
        }
        let kind = self.operations[0].getEventKind()
        for op in self.operations {
            if kind != op.getEventKind() {
                // If not same, return Structure.
                return super.getEventKind()
            }
        }
        return kind
    }

    override var name: String {
        get {
            var r = ""
            for op in self.operations {
                r.append(op.name + ",")
            }
            if r.count > 0 {
                r.removeLast()
            }
            return r
        }
    }

    override func apply() {
        for op in self.operations {
            op.apply()
            op.isUndoCalled = false
        }
    }
    override func undo() {
        for op in self.operations.reversed() {
            op.undo()
            op.isUndoCalled = true
        }
    }
    override func getNotifier() -> Element {
        return self.notifier
    }
    override func collect(_ items: inout [DiagramItem: ModelEventOperation]) {
        for op in self.operations {
            op.collect(&items)
        }
    }
    override func collect(_ elements: inout [Element: ModelEventOperation]) {
        for op in self.operations {
            op.collect(&elements)
        }
    }
}

@MainActor
public protocol IElementModelListener {
    func notifyChanges(_ event: ModelEvent)
}

public class ElementModelStore: @unchecked Sendable {
    public let model: ElementModel

    @MainActor public var onUpdate: [IElementModelListener] = []
    public var modified: Bool = false
    public var executionContext = ExecutionContext()

    private let internalGroup: DispatchGroup = DispatchGroup()

    init(_ model: ElementModel) {
        self.model = model
    }

    @MainActor func execute(_ action: ElementOperation, _ undoManager: UndoManager?, _ refresh: @escaping @MainActor () -> Void) {
        self.internalGroup.enter()
        defer {
            self.internalGroup.leave()
        }
        if let manager = undoManager {
            manager.registerUndo(
                withTarget: self,
                handler: { (ae: ElementModelStore) -> Void in
                    ae.execute(action, manager, refresh)
                })
        }

        if DEBUG_OPERATION_TRACKING {
            Swift.debugPrint("Calling operation:", action.name, " state:", action.isUndoCalled)
        }

        if !action.isUndoCalled {
            action.undo()
            action.isUndoCalled = true
        } else {
            action.apply()
            action.isUndoCalled = false
        }

        let evt = ModelEvent(kind: action.getEventKind(), element: action.getNotifier())
        action.collect(&evt.items)
        action.collect(&evt.elements)

        let executionContext = self.executionContext
        Task.detached(priority: .background) {
            // Do calculation in background
            executionContext.notifyChanges(evt)

            await MainActor.run {
                self.modified(evt)
                refresh()
            }
        }
    }

    @MainActor public func updateName(
        item: DiagramItem, _ newName: String, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        execute(UpdateName(self, item.parent!, item, old: item.name, new: newName), undoManager, refresh)
    }

    @MainActor public func updateName(
        element: Element, _ newName: String, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        execute(UpdateElementName(self, element, old: element.name, new: newName), undoManager, refresh)
    }

    @MainActor public func updatePosition(
        item: DiagramItem, newPos: CGPoint, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        execute(self.createUpdatePosition(item: item, newPos: newPos), undoManager, refresh)
    }

    public func createUpdatePosition(item: DiagramItem, newPos: CGPoint) -> ElementOperation {
        return UpdatePosition(self, item.parent!, item, old: CGPoint(x: item.x, y: item.y), new: newPos)
    }

    public func createUpdateOrder(item: DiagramItem, newPos: Int?) -> [ElementOperation] {
        var ops: [ElementOperation] = []
        ops.append(RemoveItem(self, item.parent!, item))
        ops.append(AddItem(self, item.parent!, item, at: newPos))
        return ops
    }

    @MainActor public func compositeOperation(
        notifier: Element, undoManaget: UndoManager?, refresh: @escaping @MainActor () -> Void,
        _ operations: [ElementOperation]
    ) {
        let composite = CompositeOperation(self, notifier, operations)
        execute(composite, undoManaget, refresh)
    }

    @MainActor public func add(
        _ parent: Element, _ child: Element, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void, index: Int? = nil
    ) {
        execute(AddElement(self, parent, child, index: index), undoManager, refresh)
    }

    @MainActor public func addElements(
        _ parent: Element, _ childs: [Element], undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void, index: Int? = nil
    ) {
        var ops: [ElementOperation] = []
        for el in childs {
            ops.append(AddElement(self, parent, el, index: nil))
        }
        compositeOperation(notifier: parent, undoManaget: undoManager, refresh: refresh, ops)
    }

    @MainActor public func move(
        _ element: Element, _ newParent: Element, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void, index: Int
    ) {

        let op = CompositeOperation(self, element)

        op.add(RemoveElement(self, element.parent!, element))
        op.add(AddElement(self, newParent, element, index: index))

        execute(op, undoManager, refresh)
    }

    @MainActor public func remove(_ parent: Element, _ child: Element, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void)
    {
        execute(RemoveElement(self, parent, child), undoManager, refresh)
    }

    @MainActor public func add(_ element: Element, _ item: DiagramItem, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void)
    {
        execute(AddItem(self, element, item), undoManager, refresh)
    }

    @MainActor public func add(
        _ element: Element, _ items: [DiagramItem], undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        let ops = items.map({ (itm) in AddItem(self, element, itm) })
        let op = CompositeOperation(self, element, ops)
        execute(op, undoManager, refresh)
    }

    @MainActor public func add(
        _ element: Element, source: DiagramItem, target: DiagramItem, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void,
        props: [TennNode] = []
    ) {
        //TODO: Need do via command\

        let op = CompositeOperation(self, element)

        let link = LinkItem(kind: .Link, name: "", source: source, target: target)
        link.properties.append(contentsOf: props)

        if !element.items.contains(source) {
            op.add(AddItem(self, element, source))
        }

        if !element.items.contains(target) {
            op.add(AddItem(self, element, target))
        }

        op.add(AddItem(self, element, link))

        execute(op, undoManager, refresh)
    }

    @MainActor public func remove(
        _ element: Element, item: DiagramItem, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        let op = CompositeOperation(self, element)
        let items = element.getRelatedItems(item)

        for item in items {
            op.add(RemoveItem(self, element, item))
        }
        execute(op, undoManager, refresh)
    }

    @MainActor public func remove(
        _ element: Element, items deleteItems: [DiagramItem], undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        let op = CompositeOperation(self, element)

        var items: [DiagramItem] = []

        for itm in deleteItems {
            let itmRels = element.getRelatedItems(itm)
            for rel in itmRels {
                if !items.contains(rel) {
                    items.append(rel)
                }
            }
        }

        for item in items {
            op.add(RemoveItem(self, element, item))
        }
        execute(op, undoManager, refresh)
    }

    func makeNonModified() {
        modified = false
    }

    @MainActor func modified(_ event: ModelEvent) {
        modified = true
        for op in onUpdate {
            op.notifyChanges(event)
        }
    }

    @MainActor func setProperties(_ element: Element, _ node: TennNode, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void)
    {
        execute(ComplexUpdateElement(self, element, old: element.toTennAsProps(), new: node), undoManager, refresh)
    }

    @MainActor func setProperties(
        _ element: Element, _ item: DiagramItem, _ node: TennNode, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        execute(ComplexUpdateItem(self, element, item, old: item.toTennAsProps(), new: node), undoManager, refresh)
    }

    func createProperties(_ element: Element, _ item: DiagramItem, _ node: TennNode) -> ElementOperation {
        return ComplexUpdateItem(self, element, item, old: item.toTennAsProps(), new: node)
    }

    /// Swaps the content of the model for snapshot as one undo step: the two trees never share an
    /// object, so an operation the history keeps for either one still edits the tree it was made on.
    /// The snapshot is not used after the call.
    @MainActor public func replaceContent(
        with snapshot: ElementModel, undoManager: UndoManager?, refresh: @escaping @MainActor () -> Void
    ) {
        execute(ReplaceContent(self, snapshot.elements, snapshot.properties), undoManager, refresh)
    }
}

class AbstractUpdateValue<ValueType>: ElementOperation, @unchecked Sendable {
    let element: Element
    let item: DiagramItem
    let oldValue: ValueType
    let newValue: ValueType

    init(_ store: ElementModelStore, _ element: Element, _ item: DiagramItem, old: ValueType, new: ValueType) {
        self.element = element
        self.item = item
        self.oldValue = old
        self.newValue = new

        super.init(store)
    }

    func apply(_ value: ValueType) {
    }

    override func apply() {
        self.apply(newValue)
        super.apply()
    }
    override func undo() {
        self.apply(oldValue)
        super.undo()
    }
    override func collect(_ items: inout [DiagramItem: ModelEventOperation]) {
        items[item] = .Update
    }
    override func getNotifier() -> Element {
        return element
    }
}

class AbstractUpdateElementValue<ValueType>: ElementOperation, @unchecked Sendable {
    let element: Element

    let oldValue: ValueType
    let newValue: ValueType

    init(_ store: ElementModelStore, _ element: Element, old: ValueType, new: ValueType) {
        self.element = element
        self.oldValue = old
        self.newValue = new

        super.init(store)
    }

    func apply(_ value: ValueType) {
    }

    override func apply() {
        self.apply(newValue)
        super.apply()
    }
    override func undo() {
        self.apply(oldValue)
        super.undo()
    }
    override func getNotifier() -> Element {
        return element
    }
}

class UpdatePosition: AbstractUpdateValue<CGPoint>, @unchecked Sendable {
    override var name: String {
        get {
            return "UpdatePosition: \(self.item.name) OLD:( \(self.oldValue.x), \(self.oldValue.y)"
                + "NEW:( \(self.newValue.x), \(self.newValue.y) "
        }
    }

    override func apply(_ value: CGPoint) {
        self.item.x = value.x
        self.item.y = value.y
    }
}

class UpdateName: AbstractUpdateValue<String>, @unchecked Sendable {
    override var name: String { get { return "UpdateName" } }

    override func apply(_ value: String) {
        self.item.name = value
    }
}

class ComplexUpdateItem: AbstractUpdateValue<TennNode>, @unchecked Sendable {
    override var name: String { get { return "UpdateItem" } }

    override func apply(_ value: TennNode) {
        self.item.fromTennProps(value)
    }
}

class ComplexUpdateElement: AbstractUpdateElementValue<TennNode>, @unchecked Sendable {
    private let oldItems: [DiagramItem]
    private let oldElements: [Element]

    override init(_ store: ElementModelStore, _ element: Element, old: TennNode, new: TennNode) {
        oldItems = element.items
        oldElements = element.elements
        super.init(store, element, old: old, new: new)
    }

    override var name: String { get { return "UpdateElement" } }

    override func apply(_ value: TennNode) {
        self.element.fromTennProps(value)
    }

    override func undo() {
        super.undo()
        element.items = oldItems
        element.elements = oldElements
    }
}

class UpdateElementName: AbstractUpdateElementValue<String>, @unchecked Sendable {
    override var name: String { get { return "UpdateElementName" } }

    override func apply(_ value: String) {
        self.element.name = value
    }
}

class AddElement: ElementOperation, @unchecked Sendable {
    let parent: Element
    let child: Element
    let index: Int?
    init(_ store: ElementModelStore, _ element: Element, _ child: Element, index: Int? = nil) {
        self.parent = element
        self.child = child
        self.index = index
        super.init(store)
    }

    override var name: String { get { return "AddElement" } }
    override func apply() {
        if let idx = index, idx == -1 {
            self.parent.add(child)
        } else {
            self.parent.add(child, at: index)
        }
    }
    override func undo() {
        _ = self.parent.remove(child)
    }
    override func getNotifier() -> Element {
        return self.parent
    }
    override func collect(_ elements: inout [Element: ModelEventOperation]) {
        if !isUndoCalled {
            elements[child] = .Append
        } else {
            elements[child] = .Remove
        }
    }

}

class AddItem: ElementOperation, @unchecked Sendable {
    let parent: Element
    let item: DiagramItem
    let at: Int?
    init(_ store: ElementModelStore, _ element: Element, _ item: DiagramItem, at: Int? = nil) {
        self.parent = element
        self.item = item
        self.at = at
        super.init(store)
    }
    override var name: String { get { return "AddItem" } }
    override func apply() {
        self.parent.add(item, at: at)
    }
    override func undo() {
        _ = self.parent.remove(item)
    }
    override func getNotifier() -> Element {
        return self.parent
    }
    override func collect(_ items: inout [DiagramItem: ModelEventOperation]) {
        if !isUndoCalled {
            items[item] = .Append
        } else {
            items[item] = .Remove
        }
    }
}

class RemoveElement: ElementOperation, @unchecked Sendable {
    let parent: Element
    let child: Element
    var removeIndex: Int = -1
    init(_ store: ElementModelStore, _ element: Element, _ child: Element) {
        self.parent = element
        self.child = child
        super.init(store)
    }
    override var name: String { get { return "RemoveElement" } }
    override func apply() {
        self.removeIndex = self.parent.remove(child)
    }
    override func undo() {
        self.parent.add(child, at: removeIndex)
    }
    override func getNotifier() -> Element {
        return self.parent
    }
    override func collect(_ elements: inout [Element: ModelEventOperation]) {
        if !isUndoCalled {
            elements[child] = .Remove
        } else {
            elements[child] = .Append
        }
    }
}

class RemoveItem: ElementOperation, @unchecked Sendable {
    let parent: Element
    let child: DiagramItem
    var removeIndex: Int = -1
    init(_ store: ElementModelStore, _ element: Element, _ child: DiagramItem) {
        self.parent = element
        self.child = child
        super.init(store)
    }
    override var name: String { get { return "RemoveItem" } }
    override func apply() {
        self.removeIndex = self.parent.remove(child)
    }
    override func undo() {
        self.parent.add(child, at: removeIndex)
    }
    override func getNotifier() -> Element {
        return self.parent
    }
    override func collect(_ items: inout [DiagramItem: ModelEventOperation]) {
        if !isUndoCalled {
            items[child] = .Remove
        } else {
            items[child] = .Append
        }
    }
}

class ReplaceContent: ElementOperation, @unchecked Sendable {
    // shortcut: every revert keeps two full trees until its undo is cleared; drop the captured tree
    // when a document holds many edits.
    private let before: [Element]
    private let beforeProperties: ModelProperties
    private let after: [Element]
    private let afterProperties: ModelProperties

    init(_ store: ElementModelStore, _ elements: [Element], _ properties: ModelProperties) {
        self.before = store.model.elements
        self.beforeProperties = store.model.properties
        self.after = elements
        self.afterProperties = properties
        super.init(store)
    }

    override var name: String { get { return "ReplaceContent" } }
    override func apply() {
        install(after, afterProperties)
    }
    override func undo() {
        install(before, beforeProperties)
    }

    /// Puts a tree of the two in the model: its elements become the top rows, and everything under them
    /// takes the live model root, which itself stays the same object.
    private func install(_ elements: [Element], _ properties: ModelProperties) {
        let model = store.model
        for e in elements {
            e.parent = model
            adopt(e, model)
        }
        model.elements = elements
        model.properties = properties
    }

    /// Puts an element and what it holds in the live model: the scope of the element and its children,
    /// and the parent of every item, as go/model's put.
    private func adopt(_ element: Element, _ model: ElementModel) {
        element.model = model
        for item in element.items {
            item.parent = element
        }
        for child in element.elements {
            child.parent = element
            adopt(child, model)
        }
    }

    override func getEventKind() -> ModelEventKind { .Replace }
}
