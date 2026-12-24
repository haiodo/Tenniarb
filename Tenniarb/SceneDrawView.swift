//
//  SceneDrawView.swift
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
import CoreImage
import CoreText
import Tenn
import UniformTypeIdentifiers

enum SceneMode {
    case Normal  // A usual selection mode
    case Editing  // Title editing mode
    case Dragging  // Dragging mode
    case DiagramMove
    case LineDrawing  // Line dragging mode
    case Selection  // Selection with shift key
}

enum EditingMode {
    case Name  // edvarng of name/title
    case Body  // editing of body, shift + enter
    case Value  // A custom edit field selection
}

public class NSOptionsPopup: NSView {
    public override func draw(_ dirtyRect: NSRect) {
        // Do not Draw background
    }
}

public class PopupEditField: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    var shiftKeyDown = false

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func selectAll(_ sender: Any?) {
    }

    override public func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(NSEvent.ModifierFlags.shift) {
            shiftKeyDown = true
        }
        super.keyDown(with: event)
    }
    public override func flagsChanged(with event: NSEvent) {
        if event.modifierFlags.contains(NSEvent.ModifierFlags.shift) {
            shiftKeyDown = true
        } else {
            shiftKeyDown = false
        }
        super.flagsChanged(with: event)
    }
}

class EditTitleDelegate: NSObject, NSTextFieldDelegate, NSTextDelegate {
    var view: SceneDrawView?
    init(_ view: SceneDrawView) {
        self.view = view
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let view = view else {
            return false
        }

        if commandSelector == #selector(NSView.cancelOperation(_:)) {
            view.commitTitleEditing(nil)
            return true
        }
        if commandSelector == #selector(NSView.insertNewline(_:)) {
            if view.editBox?.shiftKeyDown ?? false {
                // Just shift click
                let loc = textView.selectedRange().location
                let insertPart = "\n"

                let str = NSAttributedString(
                    string: insertPart,
                    attributes: [NSAttributedString.Key.font: textView.font ?? NSFont.systemFont(ofSize: 12)]
                )
                textView.textStorage?.insert(str, at: loc)
                return true
            }
            view.commitTitleEditing(textView)
            return true
        }
        // TODO: Resize both text and drawed item to fit value smoothly.

        return false
    }
}

@MainActor
class SceneDrawView: NSView, IElementModelListener, NSMenuItemValidation {
    //    let background = CGColor(red: 253/255, green: 246/255, blue: 227/255, alpha:1)
    var store: ElementModelStore?

    var element: Element?

    var activeItems: [DiagramItem] = [] {
        didSet { if activeItems != oldValue && resizingRectangle == nil { clearResizeHover() } }
    }
    private weak var inspectorItem: DiagramItem?
    private var inspectorSize: CGSize?
    private weak var pendingLinkedReveal: DiagramItem?

    var dragElements: [DiagramItem] = []
    var onRectangleModeChange: ((Bool) -> Void)?
    var drawingRectangle = false {
        didSet {
            if drawingRectangle { clearResizeHover() }
            window?.invalidateCursorRects(for: self)
            onRectangleModeChange?(drawingRectangle)
        }
    }
    private var rectangleStart: CGPoint?
    private var rectangleCurrent: CGPoint?
    private var rectanglePointer: CGPoint?
    private var rectangleOffset = CGPoint.zero
    private var rectangleMoved = false
    private var resizingRectangle: (item: DiagramItem, original: CGRect)?

    private(set) var hoveredResizeHandle: Int?
    private var resizeTrackingArea: NSTrackingArea?

    private func clearResizeHover() {
        guard hoveredResizeHandle != nil else { return }
        hoveredResizeHandle = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let resizeTrackingArea { removeTrackingArea(resizeTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        resizeTrackingArea = area
    }

    override func mouseExited(with event: NSEvent) {
        if resizingRectangle == nil { clearResizeHover() }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if drawingRectangle { addCursorRect(bounds, cursor: .crosshair) }
    }

    func cancelRectangle() {
        guard drawingRectangle || rectangleStart != nil else { return }
        restoreClassicResizePreview()
        drawingRectangle = false
        rectangleStart = nil
        rectangleCurrent = nil
        resizingRectangle = nil
        clearResizeHover()
        NSCursor.arrow.set()
        needsDisplay = true
    }

    var dragMap: [DiagramItem: CGPoint] = [:]
    private var dragDelta = CGPoint.zero
    private var dragPassedThreshold = false

    var lineToPoint: CGPoint?
    var lineTarget: DiagramItem?

    var createIndex: Int = 1

    var x: CGFloat = 0
    var y: CGFloat = 0

    var mode: SceneMode = .Normal

    var spaceKeyDown = false

    var editBox: PopupEditField? = nil
    var editBoxItem: Drawable? = nil
    var editBoxDelegate: EditTitleDelegate?

    var pivotPoint: CGPoint = CGPoint(x: 0, y: 0)

    var styleManager: StyleManager?

    var selectionStart: CGPoint = CGPoint(x: 0, y: 0)

    var editingMode: EditingMode = .Name

    var clickCounter = 0

    var viewController: ViewController?
    nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?

    var zoomLevel: CGFloat = 1 {
        didSet {
            scene?.selectionZoom = max(zoomLevel, 0.0001)
            scene?.updateActiveElements(activeItems)
            needsDisplay = true
            onZoomChanged?(Int(zoomLevel * 100))
        }
    }

    var onZoomChanged: ((Int) -> Void)?

    var ox: CGFloat {
        set {
            if let active = element {
                active.ox = Double(newValue)
            }
        }
        get {
            if let active = element {
                return CGFloat(active.ox)
            }
            return 0
        }
    }
    var oy: CGFloat {
        set {
            if let active = element {
                active.oy = Double(newValue)
            }
        }
        get {
            if let active = element {
                return CGFloat(active.oy)
            }
            return 0
        }
    }

    var mouseDownState = false

    var onSelection: [([DiagramItem]) -> Void] = []

    /// The pins of the comments of the shown element, in the coordinates of the diagram.
    private(set) var commentPins: [CommentPin] = []
    /// Why Add Comment… cannot write here; the menu says it instead of asking for the text.
    var commentUnavailable: String?
    /// The point of the diagram the context menu was opened at, for the comment it adds.
    private var commentPoint: CGPoint?
    /// Called with the id of the comment whose pin a click lands on.
    var onPinClick: ((String) -> Void)?
    /// Called with the text of a new comment and the anchor of the place it was asked at.
    var onAddComment: ((String, Comments.Anchor) -> Void)?
    /// Asks for the text of a new comment; nil shows the sheet over the window. A test answers instead.
    var commentPrompt: ((@escaping (String) -> Void) -> Void)?
    /// Whether a plain click places a comment instead of selecting; C toggles it and Esc leaves.
    private(set) var commentMode = false
    var onCommentModeChange: ((Bool) -> Void)?
    /// The cursor the canvas showed before the comment mode, put back when it leaves.
    private var cursorBeforeCommentMode: NSCursor?
    /// A press a pin or the comment mode took: its release must not select or drag.
    private var commentPress = false
    /// A line of text over the canvas, as a refused comment writes it; nil clears it.
    private(set) var message: String?

    var scene: DrawableScene?

    var drawScheduled: Bool = false

    var lastInvalidRect: CGRect? = nil

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.commonInit()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        self.commonInit()
    }

    private func commonInit() {
        self.allowedTouchTypes = [.direct, .indirect]
    }

    var prevTouch: NSTouch? = nil

    var popupView: NSView?
    var popupItem: DiagramItem?
    var scaleFactor: CGFloat = 1

    @objc override func touchesBegan(with event: NSEvent) {
        let wloc = event.locationInWindow
        let vp = self.convert(wloc, from: nil)

        if self.mode == .Editing || self.mode == .LineDrawing || self.mode == .Dragging || self.mode == .DiagramMove {
            return
        }
        let touches = event.touches(matching: NSTouch.Phase.touching, in: self)
        if touches.count == 2 && self.bounds.contains(vp) {
            prevTouch = touches.first
            NSCursor.closedHand.set()
        }
    }

    func scheduleRedraw() {
        scheduleRedraw(invalidRect: nil)
    }

    fileprivate func scheduleRedraw(invalidRect: CGRect?) {
        if !self.drawScheduled {
            drawScheduled = true
            lastInvalidRect = invalidRect
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.01,
                execute: {
                    if let rect = self.lastInvalidRect {
                        self.setNeedsDisplay(rect)
                    } else {
                        self.needsDisplay = true
                    }
                    self.lastInvalidRect = nil
                    self.drawScheduled = false
                })
        } else {
            lastInvalidRect = nil
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if self.mode == .Editing || self.mode == .LineDrawing || self.mode == .Dragging {
            return
        }

        hidePopup()

        let dx = event.deltaX * 3
        let dy = event.deltaY * 3
        self.ox += dx
        self.oy -= dy

        scheduleRedraw()

    }

    @objc override func touchesMoved(with event: NSEvent) {
        if self.mode == .Editing || self.mode == .LineDrawing || self.mode == .Dragging {
            return
        }
        let wloc = event.locationInWindow
        let vp = self.convert(wloc, from: nil)

        let touches = event.touches(matching: NSTouch.Phase.touching, in: self)
        if touches.count == 2 && self.bounds.contains(vp) {
            hidePopup()
            if prevTouch == nil {
                prevTouch = touches.first
                return
            }
            var touch: NSTouch? = nil
            var diffTouch: NSTouch? = nil
            for t in touches {
                if t.identity.isEqual(prevTouch?.identity) {
                    touch = t
                    break
                } else {
                    diffTouch = t
                }
            }
            if touch != nil {
                guard let prevTouchValue = prevTouch else { return }
                let np1 = prevTouchValue.normalizedPosition
                let np2 = touch!.normalizedPosition

                let dx = (np2.x - np1.x) * prevTouchValue.deviceSize.width * 3
                let dy = (np2.y - np1.y) * prevTouchValue.deviceSize.height * 3
                self.ox += dx
                self.oy += dy

                scheduleRedraw()
            }
            if touch != nil {
                prevTouch = touch
            } else {
                prevTouch = diffTouch
            }
        }
    }

    @objc override func touchesEnded(with event: NSEvent) {
        prevTouch = nil
        if self.mode == .Normal {
            NSCursor.arrow.set()
        }
    }

    override var mouseDownCanMoveWindow: Bool {
        get {
            return false
        }
    }

    func onLoad(_ vc: ViewController) {
        styleManager = StyleManager(scene: self)
        self.viewController = vc

        if let win = vc.view.window {
            self.scaleFactor = win.backingScaleFactor
        }

        // Block-based observer on main queue — UserDefaults.didChangeNotification
        // is posted on background threads by the system; routing via .main ensures
        // MainActor-isolated handlers (Swift 6 strict concurrency) are safe.
        // Note: weak self is captured but `notif` is intentionally not — it would be
        // a non-Sendable value crossing into the MainActor closure under Swift 6.
        self.defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.defaultsChanged()
            }
        }
    }

    deinit {
        // Capture observer through a nonisolated read; NSObjectProtocol token is opaque
        // and safe to remove from any thread.
        let obs = self.defaultsObserver
        if let obs = obs {
            NotificationCenter.default.removeObserver(obs)
        }
        NotificationCenter.default.removeObserver(self)
    }

    func onAppear() {
        if let win = self.window {
            self.scaleFactor = win.backingScaleFactor
        }
    }

    @MainActor func defaultsChanged() {
        // Observer registered on .main queue, so always invoked on main thread.
        if PreferenceConstants.isInitializing {
            return
        }
        if self.element != nil {
            self.buildScene()
            self.scheduleRedraw()
        }
    }

    func notifyChanges(_ evt: ModelEvent) {

        // We should be smart anought to not rebuild all drawable scene every time
        if evt.items.count > 0 {
            var removedItems: [DiagramItem] = []
            for (k, v) in evt.items {
                if v == .Remove {
                    if self.activeItems.contains(k) {
                        removedItems.append(k)
                    }
                }
            }
            if removedItems.count > 0 {
                let newActive = self.activeItems.filter({ e in !removedItems.contains(e) })
                setActiveItems(newActive, force: true)
            }
        }
        if evt.kind == .Structure {
            self.buildScene()
            scheduleRedraw()
        } else {
            scheduleRedraw()
        }
    }

    public func setModel(store: ElementModelStore) {
        if let um = self.undoManager {
            um.removeAllActions()
        }

        if self.store?.model != store.model {
            // Unregister from previous store to avoid duplicate notifications
            if let oldStore = self.store {
                oldStore.onUpdate.removeAll(where: { ($0 as AnyObject) === (self as AnyObject) })
            }
            self.store = store
            // Register only if not already present
            if !(self.store!.onUpdate.contains(where: { ($0 as AnyObject) === (self as AnyObject) })) {
                self.store!.onUpdate.append(self)
            }
        }
        zoomLevel = 1
    }

    public func setActiveElement(_ elementModel: Element) {

        if self.element == elementModel {
            return
        }
        if commentMode {
            setCommentMode(false)
        }
        if self.popupView != nil {
            self.popupView?.removeFromSuperview()
            self.popupView = nil
        }
        // Discard any editing during switch
        self.commitTitleEditing(nil)

        self.element = elementModel
        self.activeItems.removeAll()
        self.store?.executionContext.setScaleFactor(self.scaleFactor)
        // Center diagram to fit all items
        self.store?.executionContext.setElement(elementModel)

        if self.scene != nil {
            self.scene?.activeElements.removeAll()
            self.scene?.editingMode = false
        }
        self.buildScene()

        if let bounds = scene?.getBounds() {
            self.ox = -1 * bounds.midX
            self.oy = -1 * bounds.midY
        }
        self.pivotPoint = CGPoint(x: 0, y: 0)
        zoomLevel = 1
        needsDisplay = true
    }

    /// Shows the element of the live model after the model was replaced in place: the same object is
    /// rebuilt, another one switches as setActiveElement does.
    func showActiveElement(_ elementModel: Element) {
        if self.element === elementModel {
            buildScene()
            needsDisplay = true
            return
        }
        setActiveElement(elementModel)
    }

    func centerItem(_ item: DiagramItem, _ offset: CGFloat) {

        if let dr = self.scene?.drawables[item] {
            let bounds = dr.getBounds()
            self.ox = -1 * bounds.midX
            self.oy = -1 * bounds.midY - offset
        }
    }

    /// Centres the first active item when its box is not all on the view, keeping the zoom, as go/app's
    /// revealItem: the history asks for it, a click does not.
    func revealActiveItem(minimal: Bool = false) {
        guard let item = activeItems.first, let dr = scene?.drawables[item] else { return }
        let box = dr.getBounds()
        let a = viewPoint(CGPoint(x: box.minX, y: box.minY))
        let b = viewPoint(CGPoint(x: box.maxX, y: box.maxY))
        let minX = min(a.x, b.x)
        let minY = min(a.y, b.y)
        let maxX = max(a.x, b.x)
        let maxY = max(a.y, b.y)
        guard minX < bounds.minX || minY < bounds.minY || maxX > bounds.maxX || maxY > bounds.maxY else { return }
        if minimal {
            let left = bounds.minX - minX + 15
            let right = bounds.maxX - maxX - 15
            let bottom = bounds.minY - minY + 15
            let top = bounds.maxY - maxY - 15
            let dx = minX < bounds.minX ? left : (maxX > bounds.maxX ? right : 0)
            let dy = maxY > bounds.maxY ? top : (minY < bounds.minY ? bottom : 0)
            ox += dx / zoomLevel
            oy += dy / zoomLevel
            needsDisplay = true
            return
        }
        ox = -box.midX
        oy = -box.midY
        needsDisplay = true
    }

    var count = 0;
    func animate() {
        if let fps = element?.properties.get("animation"), let delay = fps.getFloat(1) {
            //Swift.debugPrint("Animate: \(delay) count:\(count)")
            count += 1
            if self.mode == .Normal {
                self.store!.executionContext.updateAll({
                    DispatchQueue.main.asyncAfter(
                        deadline: DispatchTime.now() + Double(delay),
                        execute: {
                            self.buildScene()
                            self.needsDisplay = true
                        })
                })
            } else {
                DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + Double(delay), execute: self.animate)
            }
        }
    }
    private func buildScene() {
        // We need preserve selection of previous scene

        if let vc = self.viewController, let win = vc.view.window {
            self.scaleFactor = win.backingScaleFactor
        }

        var oldActiveItem: [DiagramItem] = []
        var oldEditMode: Bool = false
        if let oldScene = self.scene {
            oldActiveItem = oldScene.activeElements
            oldEditMode = oldScene.editingMode
        }

        let darkMode = PreferenceConstants.preference.isDiagramDarkMode()

        let scene = DrawableScene(
            self.element!, darkMode: darkMode, executionContext: self.store!.executionContext,
            scaleFactor: self.scaleFactor)
        scene.selectionZoom = max(zoomLevel, 0.0001)

        if oldActiveItem.count > 0 {
            scene.updateActiveElements(oldActiveItem)
            scene.editingMode = oldEditMode
        }

        if let fps = element?.properties.get("animation"), let delay = fps.getFloat(1) {
            DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + Double(delay), execute: self.animate)
        }

        self.scene = scene
    }

    public func setActiveItem(_ element: DiagramItem?, immideateDraw: Bool = false) {
        var els: [DiagramItem] = []
        if let act = element {
            els.append(act)
        }

        self.setActiveItems(els, immideateDraw: immideateDraw)
    }

    func changeItemProps(_ property: String, _ values: TennNode...) {
        self.changeItemProps(property, values)
    }
    func changeItemProps(_ property: String, _ values: [TennNode]) {
        guard let itm = self.activeItems.first, activeItems.count == 1 else {
            return
        }

        let newItemProps = itm.toTennAsProps(.BlockExpr)
        var changed = false
        if let itmProp = newItemProps.getNamedElement(property) {
            // Property exists, we need to replace value
            itmProp.children?.removeAll()
            itmProp.add(TennNode.newIdent(property))
            itmProp.add(values)
            changed = true
        } else {
            // Just add new property
            let cmd = TennNode.newCommand(property)
            cmd.add(values)
            newItemProps.add(cmd)
            changed = true
        }

        if changed {
            self.store?.setProperties(self.element!, itm, newItemProps, undoManager: self.undoManager, refresh: self.scheduleRedraw)
        }
    }

    let itemDisplayVariants = ["■ rect", "□ no-fill", "● circle", "❐ stack", "≣ text"]
    let linkDisplayVariants = ["– solid", "→ arrow", "↔︎ arrows", "← arrow-source"]
    let lineStyleDisplayVariants = ["– solid", "⤍ dashed", "⤑ dotted"]

    @objc func displayMenuAction(_ sender: NSMenuItem) {
        let val = sender.title
        let value = val.suffix(from: val.index(val.startIndex, offsetBy: 2))
        changeItemProps("display", TennNode.newIdent(String(value)))
    }

    func createMenu(selector: Selector, items: [String]) -> NSMenu {
        let menu = NSMenu()
        for i in items {
            menu.addItem(NSMenuItem(title: i, action: selector, keyEquivalent: ""))
        }
        return menu
    }
    @objc func fontMenuAction(_ sender: NSMenuItem) {
        let value = sender.title
        changeItemProps("font-size", TennNode.newIdent(value))
    }

    @objc func layoutMenuAction(_ sender: NSMenuItem) {
        let value = sender.title
        let svalue = value.split(separator: " ")
        let vars = svalue.map({ (e) in return TennNode.newIdent(String(e)) })
        changeItemProps("layout", vars)
    }

    @objc func bodyFontMenuAction(_ sender: NSMenuItem) {
        let value = sender.title
        changeItemProps("font-size", TennNode.newIdent(value))
    }

    @objc func markerMenuAction(_ sender: NSMenuItem) {
        let value = sender.title
        changeItemProps("marker", TennNode.newStrNode(value))
    }
    @objc func lineWidthAction(_ sender: NSMenuItem) {
        let value = sender.title
        changeItemProps("line-width", TennNode.newIdent(value))
    }

    @objc func heightAction(_ sender: NSMenuItem) {
        let value = sender.title
        changeItemProps("height", TennNode.newIdent(value))
    }

    @objc func commandAction(_ sender: NSMenuItem) {
        let value = sender.title
        var split = value.split(separator: " ")
        if split.count >= 2 {
            let cmd = split.removeFirst()
            let nodes = split.map({ (it) -> TennNode in TennNode.newIdent(String(it)) })
            changeItemProps(String(cmd), nodes)
        }
    }

    @objc func colorMenuAction(_ sender: NSMenuItem) {
        let value = String(sender.title.dropFirst(1))
        changeItemProps("color", TennNode.newIdent(value))
    }
    @objc func borderColorMenuAction(_ sender: NSMenuItem) {
        let value = String(sender.title.dropFirst(1))
        changeItemProps("border-color", TennNode.newIdent(value))
    }
    @objc func textColorMenuAction(_ sender: NSMenuItem) {
        let value = String(sender.title.dropFirst(1))
        changeItemProps("text-color", TennNode.newIdent(value))
    }

    @objc func lineStyleMenuAction(_ sender: NSMenuItem) {
        let val = sender.title
        let value = val.suffix(from: val.index(val.startIndex, offsetBy: 2))
        changeItemProps("line-style", TennNode.newIdent(String(value)))
    }

    @objc func segmentAction(_ sender: NSSegmentedCell) {
        guard let act = self.activeItems.first, activeItems.count == 1, let popup = self.popupView else {
            return
        }

        if act.kind == .Item {
            switch sender.selectedSegment {
            case 0:
                self.addNewItem()
                return
            case 3:
                self.removeItem()
            default:
                break
            }
        } else {
            switch sender.selectedSegment {
            case 1:
                self.removeItem()
            default:
                break
            }
        }
        // If there is menu defined
        var menuOrigin = popup.frame.origin
        for i in 0..<sender.selectedSegment {
            menuOrigin.x += sender.width(forSegment: i)
        }
        menuOrigin.y -= 2
        if let menu = sender.menu(forSegment: sender.selectedSegment) {
            menu.popUp(positioning: nil, at: menuOrigin, in: self)
        }
    }

    fileprivate func createMarkerMenus() -> NSMenu {
        let menu = NSMenu()
        let smiles = menu.addItem(withTitle: "😀 Emoji", action: nil, keyEquivalent: "")
        smiles.submenu = createMenu(
            selector: #selector(markerMenuAction(_:)),
            items: ["😀", "😛", "😱", "😵", "😷", "🐶", "🐱", "🐭", "🐰", "🦊", "🌻", "🌧", "🌎", "🔥", "❄️", "💦", "☂️"])

        let numbers = menu.addItem(withTitle: "🔢 Numbers", action: nil, keyEquivalent: "")
        numbers.submenu = createMenu(
            selector: #selector(markerMenuAction(_:)), items: ["0️⃣", "1️⃣", "2️⃣", "3️⃣", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟"])

        let objects = menu.addItem(withTitle: "🖥 Objects", action: nil, keyEquivalent: "")
        objects.submenu = createMenu(
            selector: #selector(markerMenuAction(_:)), items: ["⌚️", "🖥", "🖨", "⌛️", "⏰", "⚒", "🧲", "💣", "🔒", "✂️", "🧸", "🎁"])

        let symbols = menu.addItem(withTitle: "🔠 Symbols", action: nil, keyEquivalent: "")
        symbols.submenu = createMenu(
            selector: #selector(markerMenuAction(_:)),
            items: ["🆗", "🆖", "#️⃣", "🔤", "ℹ️", "🚻", "🔃", "➕", "➖", "➗", "✖️", "♾", "💲", "✔️", "♠️", "♣️", "♥️", "♦️"])

        return menu
    }

    fileprivate func createFontMenu() -> NSMenu {
        return createMenu(
            selector: #selector(fontMenuAction(_:)),
            items: ["8", "10", "12", "14", "16", "18", "20", "22", "26", "32", "36"])
    }

    fileprivate func createLayoutMenu() -> NSMenu {
        return createMenu(
            selector: #selector(layoutMenuAction(_:)),
            items: ["left", "right", "center", "top", "top right", "bottom", "bottom right"])
    }

    fileprivate func createDisplayMenu(_ item: Bool) -> NSMenu {
        return createMenu(
            selector: #selector(displayMenuAction(_:)),
            items: item ? itemDisplayVariants : linkDisplayVariants)
    }

    fileprivate func createColorMenu() -> NSMenu {
        return createMenu(
            selector: #selector(colorMenuAction(_:)),
            items: ["🔴red", "🟢green", "🔵blue", "🟡yellow", "🟠orange", "🟤brown", "⚫️black", "🟣purple"])
    }

    fileprivate func createBorderColorMenu() -> NSMenu {
        return createMenu(
            selector: #selector(borderColorMenuAction(_:)),
            items: ["🔴red", "🟢green", "🔵blue", "🟡yellow", "🟠orange", "🟤brown", "⚫️black", "🟣purple"])
    }

    fileprivate func createTextColorMenu() -> NSMenu {
        return createMenu(
            selector: #selector(textColorMenuAction(_:)),
            items: ["🔴red", "🟢green", "🔵blue", "🟡yellow", "🟠orange", "🟤brown", "⚫️black", "🟣purple"])
    }

    fileprivate func createLineWidthMenu() -> NSMenu {
        return createMenu(
            selector: #selector(lineWidthAction(_:)),
            items: ["0.3", "0.5", "1", "1.5", "2", "5"])
    }

    fileprivate func createLineStyleMenu() -> NSMenu {
        return createMenu(
            selector: #selector(lineStyleMenuAction(_:)),
            items: lineStyleDisplayVariants)
    }

    fileprivate func showPopup() {
        if self.popupView != nil {
            self.popupView?.removeFromSuperview()
            self.popupView = nil
        }

        if !PreferenceConstants.preference.uiQuickPanelOnTop {
            return
        }

        if self.mode == .Editing {
            return
        }

        guard let act = self.activeItems.first, activeItems.count == 1, let dr = scene?.drawables[act] else {
            return
        }
        let bounds = dr.getSelectorBounds()
        let origin = CGPoint(x: scene!.offset.x + bounds.origin.x + 15, y: scene!.offset.y + bounds.origin.y + bounds.height + 10)

        let segments = NSSegmentedControl()  //frame: CGRect(x: 0, y: 0, width: 300, height: 48))

        segments.segmentStyle = .rounded
        segments.segmentCount = 10

        //        segments.action = #selector(segmentAction(_:))

        var segm = -1
        if act.kind == .Item {
            segm += 1
            segments.setLabel("✑", forSegment: segm)

            let menu = createMarkerMenus()

            segments.setMenu(
                menu,
                forSegment: segm)
            if #available(OSX 10.13, *) {
                segments.setShowsMenuIndicator(true, forSegment: segm)

            }
            segments.setWidth(36, forSegment: segm)

            segm += 1
            segments.setLabel("Ƭ", forSegment: segm)
            segments.setMenu(
                createFontMenu(),
                forSegment: segm)
            if #available(OSX 10.13, *) {
                segments.setShowsMenuIndicator(true, forSegment: segm)

            }
            segments.setWidth(36, forSegment: segm)

        }

        segm += 1
        //        segments.setLabel("Display", forSegment: segm)
        //        segments.setImage(NSImage(named: NSImage.flowViewTemplateName ), forSegment: segm)
        segments.setLabel("❑", forSegment: segm)
        segments.setImageScaling(.scaleProportionallyUpOrDown, forSegment: segm)

        segments.setMenu(
            createDisplayMenu(act.kind == .Item),
            forSegment: segm)

        if #available(OSX 10.13, *) {
            segments.setShowsMenuIndicator(true, forSegment: segm)
        }
        segments.setWidth(36, forSegment: segm)

        if act.kind == .Item {
            segm += 1
            segments.setLabel("🔴", forSegment: segm)
            segments.setMenu(
                createColorMenu(),
                forSegment: segm)
            if #available(OSX 10.13, *) {
                segments.setShowsMenuIndicator(true, forSegment: segm)

            }
            segments.setWidth(36, forSegment: segm)
        }

        // Border style
        segm += 1
        segments.setLabel("⊞", forSegment: segm)
        segments.setMenu(
            createLineStyleMenu(),
            forSegment: segm)
        if #available(OSX 10.13, *) {
            segments.setShowsMenuIndicator(true, forSegment: segm)

        }
        segments.setWidth(36, forSegment: segm)

        segm += 1
        segments.setLabel("〰", forSegment: segm)
        segments.setMenu(
            createLineWidthMenu(),
            forSegment: segm)
        if #available(OSX 10.13, *) {
            segments.setShowsMenuIndicator(true, forSegment: segm)

        }
        segments.setWidth(36, forSegment: segm)

        segments.segmentCount = segm + 1

        segments.trackingMode = .momentary
        var popup: NSView?

        segments.frame = NSRect(origin: NSPoint(x: 0, y: 0), size: segments.fittingSize)

        popup = NSOptionsPopup(frame: NSRect(origin: origin, size: segments.fittingSize))

        self.popupView = popup
        popup!.addSubview(segments)

        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: -5, height: -5)
        shadow.shadowBlurRadius = 10
        shadow.shadowColor = NSColor(red: 0, green: 0, blue: 0, alpha: 0.7)
        popup!.shadow = shadow

        segments.allowedTouchTypes = []
        popupItem = act

        popup!.allowedTouchTypes = []
        popup?.frame = NSRect(origin: origin, size: segments.bounds.size)

        DispatchQueue.main.asyncAfter(
            deadline: .now() + 0.2,
            execute: { [weak self] in
                guard let self = self else { return }
                if self.popupView != nil && self.popupView == popup {
                    if let popupView = popup {
                        self.addSubview(popupView)
                    }
                }
            })
    }

    fileprivate func hidePopup() {
        if self.popupView != nil {
            self.popupView?.removeFromSuperview()
            self.popupView = nil
            self.popupItem = nil
            self.window?.becomeFirstResponder()
        }
    }

    public func setActiveItems(_ items: [DiagramItem], immideateDraw: Bool = false, force: Bool = false) {
        if items.count == 0 && self.activeItems.count == 0 {
            return
        }
        hidePopup()
        // We need to update pivot point
        if let act = items.first {
            var offset = CGFloat(100.0)
            if let dr = scene?.drawables[act] {
                offset = CGFloat(dr.getBounds().width + 10)
            }
            self.pivotPoint = CGPoint(x: act.x + offset, y: act.y)
        }

        if !force && activeItems.elementsEqual(items) {
            // No need to select same list
            return
        }
        activeItems = items

        for f in onSelection {
            f(items)
        }

        // We need to rebuild scene as active element is changed
        scene?.updateActiveElements(items)

        showPopup()

        if immideateDraw {
            needsDisplay = true
        } else {
            scheduleRedraw()
        }
    }

    fileprivate func commitTitleEditing(_ textView: NSTextView?) {
        guard let textBox = self.editBox else {
            return
        }
        if let active = self.activeItems.first {
            if let tv = textView {
                let textValue = tv.string
                switch self.editingMode {
                case .Name:
                    self.store?.updateName(item: active, textValue, undoManager: self.undoManager, refresh: scheduleRedraw)
                case .Body:
                    self.setBody(active, textValue)
                    break
                case .Value:
                    self.setValue(active, textValue)
                    break;
                }
            }
        }

        self.setNormalMode()
        textBox.removeFromSuperview()
        self.editBox = nil
        self.editBoxItem = nil
        self.scene?.editBoxBounds = nil
        self.scene?.editingMode = false
        self.window?.makeFirstResponder(self)
        scheduleRedraw()
    }

    func getSelectionBounds() -> CGRect {
        var finalBounds: CGRect?
        for itm in self.activeItems {
            if let dr = self.scene?.drawables[itm] {
                let deBounds = dr.getBounds()
                let bounds = CGRect(
                    x: deBounds.origin.x + scene!.offset.x,
                    y: deBounds.origin.y + scene!.offset.y,
                    width: deBounds.width,
                    height: deBounds.height
                )
                if finalBounds == nil {
                    finalBounds = bounds
                } else {
                    finalBounds = finalBounds?.union(bounds)
                }
            }
        }
        if let fb = finalBounds {
            return CGRect(
                x: fb.origin.x * zoomLevel, y: fb.origin.y * zoomLevel, width: fb.width * zoomLevel, height: fb.height * zoomLevel)
        }
        return self.frame
    }

    func getEditBoxBounds(item: Drawable, _ zoomLevel: CGFloat) -> CGRect {
        var deBounds = self.editBoxItem!.getSelectorBounds()
        if let link = item as? DrawableLine {
            deBounds = link.getLabelBounds()
        }
        let bounds = CGRect(
            x: (deBounds.origin.x + scene!.offset.x) * zoomLevel,
            y: (deBounds.origin.y + scene!.offset.y) * zoomLevel,
            width: max(deBounds.width, 100) * zoomLevel,
            height: max(deBounds.height, 20) * zoomLevel
        )

        return bounds
    }

    static func getBodyText(_ item: DiagramItem, _ bodyStyle: DrawableStyle?, _ textValue: inout String) {
        if let bodyNode = item.properties.get("body") {
            // Body may carry custom properties like width, height, color, font-size, so parse it as is.
            if let bodyBlock = bodyNode.getChild(1) {
                if bodyBlock.kind == .BlockExpr {
                    if let style = bodyStyle {
                        style.parseStyle(bodyBlock, [:])
                    }

                    if let bodyText = bodyBlock.getNamedElement("text"), let txtNode = bodyText.getChild(1) {
                        if let txt = getString(txtNode, [:]) {
                            textValue = txt
                        }
                    }
                } else if let txt = getString(bodyBlock, [:]) {
                    textValue = txt
                }
            }
        }
    }
    static func findFieldName(_ item: DiagramItem) -> String {
        var fieldName = "value"
        if let field = item.properties.get(PersistenceStyleKind.FieldName.name), let customFieldName = field.getIdent(1) {
            fieldName = customFieldName
        }
        return fieldName
    }
    static func getCustomText(_ item: DiagramItem, _ bodyStyle: DrawableStyle?, _ textValue: inout String) {
        let fieldName = findFieldName(item)

        if let bodyNode = item.properties.get(fieldName) {
            // Body may carry custom properties like width, height, color, font-size, so parse it as is.
            if let bodyBlock = bodyNode.getChild(1) {
                if let txt = getString(bodyBlock, [:]) {
                    textValue = txt
                }
            }
        }
    }

    func getBody(_ item: DiagramItem, _ style: DrawableStyle) -> (String, CGFloat) {
        let bodyStyle = style.copy()
        bodyStyle.fontSize -= 2  // Make a bit smaller for body
        var textValue = ""

        SceneDrawView.getBodyText(item, bodyStyle, &textValue)
        return (prepareBodyText(textValue), bodyStyle.fontSize)
    }
    func getCustomField(_ item: DiagramItem, _ style: DrawableStyle) -> (String, CGFloat)? {
        let bodyStyle = style.copy()
        bodyStyle.fontSize -= 2  // Make a bit smaller for body
        var textValue = ""

        SceneDrawView.getCustomText(item, bodyStyle, &textValue)
        return (prepareBodyText(textValue), bodyStyle.fontSize)
    }
    fileprivate func setBody(_ item: DiagramItem, _ body: String) {
        let newProps = item.toTennAsProps(.BlockExpr)
        if let bodyNode = newProps.getNamedElement("body") {
            if let bodyBlock = bodyNode.getChild(1) {
                if bodyBlock.kind == .BlockExpr {
                    if let bodyText = bodyBlock.getNamedElement("text") {
                        bodyText.children?.removeAll()
                        bodyText.add(TennNode.newIdent("text"))
                        bodyText.add(TennNode.newMarkdownNode(body))
                    }
                } else {
                    // just replace existing text
                    bodyNode.children?.removeAll()
                    bodyNode.add(TennNode.newIdent("body"))
                    bodyNode.add(TennNode.newMarkdownNode(body))
                }
            }
        } else {
            let cmd = TennNode.newCommand("body")
            if body.contains("\n") || body.contains("\\n") {
                cmd.add(TennNode.newMarkdownNode(body))
            } else {
                cmd.add(TennNode.newStrNode(body))
            }
            newProps.add(cmd)
        }
        self.store?.setProperties(self.element!, item, newProps, undoManager: self.undoManager, refresh: self.scheduleRedraw)
    }

    private static func detectSymbolType(pattern value: String) -> (TennNodeKind, TennTokenType) {
        var skipFirst = false
        if !value.isEmpty && value.hasPrefix("-") {
            skipFirst = true
        }
        var dot = false
        var i = 0
        for c in value {
            if skipFirst {
                skipFirst = false
                continue
            }
            if c == "." {
                if i == 0 || dot {
                    return (.Ident, .symbol)
                }
                dot = true
                continue
            }
            if c == " " || c == "\n" || c == "\t" {
                return (.StringLit, .stringLit)
            }
            if !CharacterSet.decimalDigits.contains(c.unicodeScalars.first!) {
                return (.Ident, .symbol)
            }
            i += 1
        }
        if dot {
            return (.FloatLit, .floatLit)
        }
        return (.IntLit, .intLit)
    }

    fileprivate func setValue(_ item: DiagramItem, _ value: String) {
        let fieldName = SceneDrawView.findFieldName(item)
        let newProps = item.toTennAsProps(.BlockExpr)
        let (nType, tType) = SceneDrawView.detectSymbolType(pattern: value)

        if let bodyNode = newProps.getNamedElement(fieldName) {
            // just replace existing text
            bodyNode.children?.removeAll()
            bodyNode.add(TennNode.newIdent(fieldName))

            // Try detect field type
            bodyNode.add(TennNode(kind: nType, tok: TennToken(type: tType, literal: value)))
        } else {
            let cmd = TennNode.newCommand(fieldName)
            cmd.add(TennNode(kind: nType, tok: TennToken(type: tType, literal: value)))
            newProps.add(cmd)
        }
        self.store?.setProperties(self.element!, item, newProps, undoManager: self.undoManager, refresh: self.scheduleRedraw)
    }

    public func editTitle(_ active: DiagramItem, _ editMode: EditingMode) {
        self.mode = .Editing
        self.editingMode = editMode

        guard let de = scene?.drawables[active] else {
            return
        }

        hidePopup()

        if editBox != nil {
            editBox!.removeFromSuperview()
        }
        self.editBoxItem = de

        let bounds = getEditBoxBounds(item: de, self.zoomLevel)
        editBox = PopupEditField(frame: bounds)
        scene?.editBoxBounds = getEditBoxBounds(item: de, 1)
        scene?.editingMode = true

        editBox?.wantsLayer = true
        let textFieldLayer = CALayer()
        editBox?.layer = textFieldLayer
        editBox?.layer?.backgroundColor = scene?.sceneStyle.defaultItemStyle.color
        editBox?.layer?.borderColor = scene?.sceneStyle.defaultItemStyle.borderColor
        editBox?.layer?.borderWidth = 0.5
        editBox?.layer?.cornerRadius = 8

        if self.editBoxDelegate == nil {
            self.editBoxDelegate = EditTitleDelegate(self)
        }

        let style = active.kind == .Item ? self.scene!.sceneStyle.defaultItemStyle.copy() : self.scene!.sceneStyle.defaultLineStyle.copy()
        style.parseStyle(active.properties, [:])

        editBox?.delegate = self.editBoxDelegate
        switch self.editingMode {
        case .Name:
            editBox?.stringValue = active.name
            editBox?.font = NSFont.systemFont(ofSize: style.fontSize * zoomLevel)
        case .Body:
            let (text, fontSize) = self.getBody(active, style)
            editBox?.stringValue = text
            editBox?.font = NSFont.systemFont(ofSize: fontSize * zoomLevel)
        case .Value:
            if let (text, fontSize) = self.getCustomField(active, style) {
                editBox?.stringValue = text
                editBox?.font = NSFont.systemFont(ofSize: fontSize * zoomLevel)
            } else {
                mode = .Normal
                return
            }
        }

        editBox?.drawsBackground = true
        editBox?.isBordered = true
        editBox?.focusRingType = .none

        self.addSubview(editBox!)

        self.window?.makeFirstResponder(editBox!)

        scheduleRedraw()
    }

    fileprivate func setNormalMode() {
        self.mode = .Normal
        scene?.editingMode = false
        self.editBoxItem = nil
        needsDisplay = true
    }

    func addTopItem() {
        // Add top element
        let newEl = DiagramItem(kind: .Item, name: "Untitled \(createIndex)")
        self.createIndex += 1

        newEl.x = pivotPoint.x
        newEl.y = pivotPoint.y
        self.store?.add(self.element!, newEl, undoManager: self.undoManager, refresh: self.scheduleRedraw)

        self.setActiveItem(newEl)
        scheduleRedraw()
    }

    func addNewItem(copyProps: Bool = false) {
        guard let active = self.activeItems.first else {
            self.addTopItem()
            return
        }
        if active.kind == .Item {
            // Create and add to activeEl
            let newEl = DiagramItem(kind: .Item, name: "Untitled \(createIndex)")
            self.createIndex += 1

            let drawn = scene?.drawables[active]
            let width = active.properties.get("width")?.getFloat(1).map(CGFloat.init)
                ?? drawn?.getBounds().width ?? 100
            newEl.x = active.x + width + 10
            newEl.y = active.y

            if copyProps {
                // Copy parent properties
                for p in active.properties {
                    newEl.properties.append(p.clone())
                }
            }

            self.store?.add(self.element!, source: active, target: newEl, undoManager: self.undoManager, refresh: self.scheduleRedraw)
            self.setActiveItem(newEl)
            pendingLinkedReveal = newEl
            scheduleRedraw()
        }
    }

    @objc func duplicateItem() {
        guard let curElement = self.element else {
            return
        }
        var items: [DiagramItem] = []
        var oldNewItems: [DiagramItem: DiagramItem] = [:]
        var links: [DiagramItem] = []

        let offsetx = CGFloat(75)
        let offsety = CGFloat(0)
        var processedLinks: [String] = []
        for active in self.activeItems {
            if active.kind == .Item {
                // Create and add to activeEl
                let newEl = DiagramItem(kind: .Item, name: active.name)
                newEl.description = active.description
                oldNewItems[active] = newEl

                newEl.x = active.x + offsetx
                newEl.y = active.y + offsety

                // Copy parent properties
                for p in active.properties {
                    newEl.properties.append(p.clone())
                }

                items.append(newEl)
            } else if active.kind == .Link {
                if processedLinks.contains(active.id.uuidString) {
                    continue
                }
                processedLinks.append(active.id.uuidString)
                let li = active.clone()
                links.append(li)
                items.append(li)
            }

            for itm in curElement.getRelatedItems(active, source: false) {
                if itm.kind == .Link {
                    if processedLinks.contains(itm.id.uuidString) {
                        continue
                    }
                    processedLinks.append(itm.id.uuidString)
                    let li = itm.clone()
                    links.append(li)
                    items.append(li)
                }
            }

        }
        for li in links {
            if let lli = li as? LinkItem {
                if let src = lli.source, let newItm = oldNewItems[src] {
                    lli.source = newItm
                }
                if let dst = lli.target, let newItm = oldNewItems[dst] {
                    lli.target = newItm
                }
            }
        }

        if items.count > 0 {
            self.store?.add(curElement, items, undoManager: self.undoManager, refresh: self.scheduleRedraw)
            self.setActiveItems(items)
            scheduleRedraw()
        }
    }

    func showAlert(question: String, _ button1: String = "Yes", _ button2: String = "Cancel", _ text: String = "") -> Bool {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = text
        alert.alertStyle = .warning
        alert.addButton(withTitle: button1)
        alert.addButton(withTitle: button2)
        return alert.runModal() == .alertFirstButtonReturn
    }

    func removeItem() {
        // Backspace character
        if self.activeItems.count > 0 {
            self.store?.remove(self.element!, items: self.activeItems, undoManager: self.undoManager, refresh: self.scheduleRedraw)
            scheduleRedraw()
        }
    }

    @IBAction override public func moveUp(_ sender: Any?) {
        ox += 0
        oy -= 200
        scheduleRedraw()
    }
    @IBAction override public func moveDown(_ sender: Any?) {
        ox += 0
        oy -= -200
        scheduleRedraw()
    }

    @IBAction override public func moveLeft(_ sender: Any?) {
        ox += 200
        oy -= 0
        scheduleRedraw()
    }

    @IBAction override public func moveRight(_ sender: Any?) {
        ox += -200
        oy -= 0
        scheduleRedraw()
    }

    @IBAction func selectAllItems(_ sender: NSMenuItem) {
        if self.mode == .Normal {
            selectAllItems()
        } else if self.mode == .Editing, let eb = self.editBox {
            eb.selectAll(sender)
        }
    }

    @IBAction func selectNoneItems(_ sender: NSMenuItem) {
        if self.mode == .Normal {
            selectNoneItems()
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, drawingRectangle || rectangleStart != nil {
            cancelRectangle()
            return
        }
        if self.mode == .Editing {
            return
        }
        if self.commentMode, event.keyCode == 53 {
            setCommentMode(false)
            return
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.isDisjoint(with: [.command, .control, .option]),
            event.charactersIgnoringModifiers?.lowercased() == "c"
        {
            setCommentMode(!self.commentMode)
            return
        }
        if event.characters == "\t" {
            addNewItem(copyProps: event.modifierFlags.contains(.option))
            return
        }
        if event.characters == "x" {
            removeItem()
            return
        }

        if let sk = event.specialKey, let sc = self.scene {
            let isShiftPressed = event.modifierFlags.contains(.shift)
            let isCommandPressed = event.modifierFlags.contains(.command)

            // Handle resize with Shift or Command modifier (only for arrow keys)
            let isArrowKey = sk == .leftArrow || sk == .rightArrow || sk == .upArrow || sk == .downArrow
            if isArrowKey && (isShiftPressed || isCommandPressed) && self.activeItems.count == 1,
                let active = self.activeItems.first
            {
                handleResizeItem(
                    item: active, specialKey: sk, scene: sc,
                    isFromCenter: isCommandPressed)
                return
            }

            var ops: [ElementOperation] = []
            for active in self.activeItems {
                switch sk {
                case NSEvent.SpecialKey.leftArrow:
                    var x = roundf(Float(active.x - sc.sceneStyle.gridSpan.x))
                    x = x - Float(Int(x) % Int(sc.sceneStyle.gridSpan.x))
                    let y = active.y
                    let newPos = CGPoint(x: CGFloat(x), y: CGFloat(y))
                    ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
                case NSEvent.SpecialKey.rightArrow:
                    var x = roundf(Float(active.x + sc.sceneStyle.gridSpan.x))
                    x = x - Float(Int(x) % Int(sc.sceneStyle.gridSpan.x))
                    let y = active.y
                    let newPos = CGPoint(x: CGFloat(x), y: CGFloat(y))
                    ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
                case NSEvent.SpecialKey.upArrow:
                    let x = active.x
                    var y = roundf(Float(active.y + sc.sceneStyle.gridSpan.y))
                    y = y - Float(Int(y) % Int(sc.sceneStyle.gridSpan.y))
                    let newPos = CGPoint(x: CGFloat(x), y: CGFloat(y))
                    ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
                case NSEvent.SpecialKey.downArrow:
                    let x = active.x
                    var y = roundf(Float(active.y - sc.sceneStyle.gridSpan.y))
                    y = y - Float(Int(y) % Int(sc.sceneStyle.gridSpan.y))
                    let newPos = CGPoint(x: CGFloat(x), y: CGFloat(y))
                    ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
                default:
                    break;
                }
            }
            if ops.count > 0 {
                store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
                //                self.setActiveItems(self.activeItems)
                scheduleRedraw()
                return
            }
        }
        super.keyDown(with: event)
    }

    private func restoreClassicResizePreview() {
        guard let resize = resizingRectangle else { return }
        previewClassicResize(resize.item, resize.original)
    }

    private func previewClassicResize(_ item: DiagramItem, _ box: CGRect) {
        guard let scene else { return }
        switch scene.drawables[item] {
        case let drawable as RoundBox: drawable.setPath(box)
        case let drawable as CircleBox: drawable.setPath(box)
        case let drawable as EmptyBox: drawable.setPath(box)
        default: return
        }
        _ = scene.updateLayout([item: box.origin])
        scene.updateActiveElements(activeItems)
    }

    private func resizeClassicRectangle(_ item: DiagramItem, _ original: CGRect, _ box: CGRect) {
        guard let element, let store else { return }
        let props = item.toTennAsProps(.BlockExpr)
        var changed = false
        for (name, value, old) in [("width", box.width, original.width), ("height", box.height, original.height)] {
            guard abs(value - old) > 0.0001 else { continue }
            changed = true
            if let command = props.getNamedElement(name) {
                command.children?.removeAll()
                command.add(TennNode.newIdent(name))
                command.add(TennNode.newFloatNode(Element.roundPos(value)))
            } else {
                props.add(TennNode.newCommand(name, TennNode.newFloatNode(Element.roundPos(value))))
            }
        }
        var ops: [ElementOperation] = []
        if changed { ops.append(store.createProperties(element, item, props)) }
        if abs(box.minX - original.minX) > 0.0001 || abs(box.maxY - original.maxY) > 0.0001 {
            ops.append(store.createUpdatePosition(item: item, newPos: CGPoint(
                x: Element.roundPos(box.minX), y: Element.roundPos(box.maxY))))
        }
        guard !ops.isEmpty else { return }
        store.compositeOperation(notifier: element, undoManaget: undoManager, refresh: scheduleRedraw, ops)
        scheduleRedraw()
    }

    private func handleResizeItem(item: DiagramItem, specialKey: NSEvent.SpecialKey, scene: DrawableScene, isFromCenter: Bool) {
        // Get current width and height from properties or drawable bounds
        let propWidth = item.properties.get(PersistenceStyleKind.Width.name)?.getFloat(1)
        let propHeight = item.properties.get(PersistenceStyleKind.Height.name)?.getFloat(1)

        // If not set in properties, get from drawable bounds (adjusted for shadows/lineWidth)
        let currentWidth: Float
        let currentHeight: Float
        if let dr = scene.drawables[item] {
            var bounds = dr.getSelectorBounds()
            // For RoundBox, subtract lineWidth to get content size (see ElementScene.swift:1743)
            if let roundBox = dr as? RoundBox {
                let lineWidth = roundBox.style.lineWidth
                bounds = bounds.insetBy(dx: lineWidth, dy: lineWidth)
            }
            // For CircleBox, getShadowRect adds shadow but no lineWidth inset (ElementScene.swift:2701)
            // Note: CircleBox bounds includes shadow, but it's typically small (4-8 points)
            currentWidth = propWidth ?? Float(bounds.width)
            currentHeight = propHeight ?? Float(bounds.height)
        } else {
            currentWidth = propWidth ?? 100
            currentHeight = propHeight ?? 50
        }

        let gridSpanX = Float(scene.sceneStyle.gridSpan.x)
        let gridSpanY = Float(scene.sceneStyle.gridSpan.y)

        var newWidth = currentWidth
        var newHeight = currentHeight
        var newX = item.x
        var newY = item.y

        switch specialKey {
        case NSEvent.SpecialKey.leftArrow:
            // Decrease width
            newWidth = max(10, currentWidth - gridSpanX)
            if isFromCenter {
                newX = item.x + CGFloat((currentWidth - newWidth) / 2)
            }
        case NSEvent.SpecialKey.rightArrow:
            // Increase width
            newWidth = currentWidth + gridSpanX
            if isFromCenter {
                newX = item.x - CGFloat((newWidth - currentWidth) / 2)
            }
        case NSEvent.SpecialKey.upArrow:
            // Decrease height
            newHeight = max(10, currentHeight - gridSpanY)
            if isFromCenter {
                newY = item.y - CGFloat((currentHeight - newHeight) / 2)
            }
        case NSEvent.SpecialKey.downArrow:
            // Increase height (in macOS Y grows upward)
            newHeight = currentHeight + gridSpanY
            if isFromCenter {
                newY = item.y + CGFloat((newHeight - currentHeight) / 2)
            }
        default:
            return
        }

        // Create operations for resize
        var ops: [ElementOperation] = []

        // Update only the changed dimension property
        let newProps = item.toTennAsProps(.BlockExpr)
        let widthChanged = newWidth != currentWidth
        let heightChanged = newHeight != currentHeight

        // Update width only if it changed
        if widthChanged {
            if let widthProp = newProps.getNamedElement(PersistenceStyleKind.Width.name) {
                widthProp.children?.removeAll()
                widthProp.add(TennNode.newIdent(PersistenceStyleKind.Width.name))
                widthProp.add(TennNode.newFloatNode(Double(newWidth)))
            } else {
                let cmd = TennNode.newCommand(PersistenceStyleKind.Width.name)
                cmd.add(TennNode.newFloatNode(Double(newWidth)))
                newProps.add(cmd)
            }
        }

        // Update height only if it changed
        if heightChanged {
            if let heightProp = newProps.getNamedElement(PersistenceStyleKind.Height.name) {
                heightProp.children?.removeAll()
                heightProp.add(TennNode.newIdent(PersistenceStyleKind.Height.name))
                heightProp.add(TennNode.newFloatNode(Double(newHeight)))
            } else {
                let cmd = TennNode.newCommand(PersistenceStyleKind.Height.name)
                cmd.add(TennNode.newFloatNode(Double(newHeight)))
                newProps.add(cmd)
            }
        }

        // Only add properties operation if something actually changed
        if widthChanged || heightChanged {
            ops.append(store!.createProperties(self.element!, item, newProps))
        }

        // Update position if resizing from center (always update when isFromCenter is true)
        if isFromCenter {
            let newPos = CGPoint(x: newX, y: newY)
            ops.append(store!.createUpdatePosition(item: item, newPos: newPos))
        }

        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.characters == " " {
            spaceKeyDown = false
            if mode == .DiagramMove {
                mode = .Normal
                NSCursor.arrow.set()
            }
        }
        super.keyUp(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        // Track space key state
        if event.keyCode == 49 {  // Space key
            let isSpacePressed = event.modifierFlags.contains(.function)
            if isSpacePressed && !spaceKeyDown {
                spaceKeyDown = true
            } else if !isSpacePressed && spaceKeyDown {
                spaceKeyDown = false
                if mode == .DiagramMove {
                    mode = .Normal
                    NSCursor.arrow.set()
                }
            }
        }
        super.flagsChanged(with: event)
    }

    public func getActiveItemBounds() -> CGRect? {
        if let active = self.activeItems.first, let drawable = scene?.drawables[active] {
            let drBounds = drawable.getBounds()
            let off = CGPoint(x: self.ox + bounds.midX, y: self.oy + bounds.midY)
            return CGRect(x: drBounds.minX + off.x, y: drBounds.minY + off.y, width: drBounds.width, height: drBounds.height)
        }
        return nil
    }

    private func showPopover(bounds: CGRect) {
        let controller = NSViewController()
        controller.view = NSView(frame: CGRect(x: CGFloat(0), y: CGFloat(0), width: CGFloat(100), height: CGFloat(50)))
        controller.view.autoresizesSubviews = true

        let popover = NSPopover()
        popover.contentViewController = controller
        popover.contentSize = controller.view.frame.size

        popover.behavior = .transient
        popover.animates = false

        // let txt = NSTextField(frame: NSMakeRect(100,50,50,22))
        let txt = NSTextField(frame: controller.view.frame)
        txt.stringValue = "Hello world"
        txt.textColor = NSColor.black.withAlphaComponent(0.95)
        controller.view.addSubview(txt)
        txt.sizeToFit()
        popover.show(relativeTo: bounds, of: self, preferredEdge: NSRectEdge.maxY)
    }

    public func findElement(x: CGFloat, y: CGFloat, allowAll: Bool = false) -> [ItemDrawable] {
        let point = CGPoint(x: x, y: y)
        return self.scene?.find(point, allowAll: allowAll) ?? []
    }

    // MARK: - Comments

    /// A line of text over the canvas, as a comment the store refused writes it; nil clears it, leaving
    /// the banner of the comment mode when it is on.
    func setMessage(_ text: String?) {
        message = text ?? (commentMode ? SceneCanvasView.commentHint : nil)
        needsDisplay = true
    }

    /// Puts the pins of the comments of the shown element over the picture.
    func setCommentPins(_ pins: [CommentPin]) {
        commentPins = pins
        needsDisplay = true
    }

    /// The boxes of the items a comment can name, by item name, in the coordinates of a comment: y down
    /// from the top left, as go/app classicNamed and PlacePins read them. A link and an unnamed item have
    /// no box, and the first item of a repeated name wins.
    var commentItemBoxes: [String: CGRect] {
        var boxes: [String: CGRect] = [:]
        guard let element, let scene else { return boxes }
        for item in element.items where item.kind != .Link && !item.name.isEmpty {
            guard boxes[item.name] == nil, let b = scene.drawables[item]?.getBounds() else { continue }
            boxes[item.name] = CGRect(x: b.minX, y: -b.maxY, width: b.width, height: b.height)
        }
        return boxes
    }

    /// The smallest drawn item under a point of the diagram, as go/app itemAt: links and unnamed items
    /// place no anchor.
    private func itemAt(_ p: CGPoint) -> (name: String, box: CGRect)? {
        guard let element, let scene else { return nil }
        var best: (name: String, box: CGRect)?
        for item in element.items where item.kind != .Link && !item.name.isEmpty {
            guard let box = scene.drawables[item]?.getBounds() else { continue }
            guard p.x >= box.minX, p.x <= box.maxX, p.y >= box.minY, p.y <= box.maxY else { continue }
            if best == nil || box.width * box.height < best!.box.width * best!.box.height {
                best = (item.name, box)
            }
        }
        return best
    }

    /// The anchor of a click at a point of the diagram, as go/app anchorAt: the smallest item under it,
    /// the point from the top left of its box, or the element origin when the click lands on nothing. A
    /// node point is y down, as go/app AnchorAt takes it from the gfx box; a point without a node is the
    /// click of the editor scene, y up, as go/app smap.ToScene returns it.
    func anchor(at p: CGPoint) -> Comments.Anchor {
        let names = element.map { classicElementPath($0) } ?? []
        guard let hit = itemAt(p) else {
            return Comments.Anchor(element: names, node: "", point: Comments.Point(x: p.x, y: p.y))
        }
        return Comments.Anchor(
            element: names, node: hit.name,
            point: Comments.Point(x: p.x - hit.box.minX, y: hit.box.maxY - p.y))
    }

    /// Where a point of the diagram lands in the view, the inverse of updateMousePosition.
    func viewPoint(_ p: CGPoint) -> NSPoint {
        let sceneBounds = zoomBounds()
        return NSPoint(
            x: (p.x + ox + sceneBounds.midX) * zoomLevel,
            y: (p.y + oy + sceneBounds.midY) * zoomLevel)
    }

    /// The centre of a pin's marker in the diagram: above-right of the anchor so it does not hide the
    /// item, a view size that grows with the zoom, as go/app pinView. The pins are in the diagram, y up.
    func pinCenter(_ pin: CommentPin) -> CGPoint {
        let r = CommentPin.radius / max(zoomLevel, 0.0001)
        return CGPoint(x: pin.point.x + r * 0.6, y: pin.point.y + r * 0.6)
    }

    /// The pin a click at a point of the diagram lands on; the one drawn last wins, as go/app PinAtView.
    func pin(at p: CGPoint) -> CommentPin? {
        let q = viewPoint(p)
        for pin in commentPins.reversed() {
            let c = viewPoint(pinCenter(pin))
            let dx = q.x - c.x
            let dy = q.y - c.y
            if dx * dx + dy * dy <= CommentPin.radius * CommentPin.radius { return pin }
        }
        return nil
    }

    /// Enters or leaves the mode where a plain click places a comment, as go/app setCommentMode.
    func setCommentMode(_ on: Bool) {
        if on { cancelRectangle(); clearResizeHover() }
        guard on != commentMode else { return }
        if on, let reason = commentUnavailable {
            setMessage(reason)
            return
        }
        commentMode = on
        onCommentModeChange?(on)
        if on {
            cursorBeforeCommentMode = NSCursor.current
            NSCursor.crosshair.set()
        } else {
            (cursorBeforeCommentMode ?? .arrow).set()
            cursorBeforeCommentMode = nil
        }
        setMessage(on ? SceneCanvasView.commentHint : nil)
    }

    /// Writes a comment at a point of the diagram through the window controller's callback.
    func addComment(text: String, at p: CGPoint) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onAddComment?(text, anchor(at: p))
    }

    /// Asks for the text of a comment at p, then writes it through onAddComment.
    private func askComment(at p: CGPoint) {
        if let commentPrompt {
            commentPrompt { [weak self] text in self?.addComment(text: text, at: p) }
            return
        }
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Add Comment"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Comment"
        alert.accessoryView = field
        alert.addButton(withTitle: "Post")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard response == .alertFirstButtonReturn else { return }
                self?.addComment(text: field.stringValue, at: p)
            }
        }
    }

    /// Add Comment… of the menu: explains a document without a file, else asks for the text at the click.
    @objc private func commentFromMenu(_ sender: Any?) {
        if let reason = commentUnavailable {
            setMessage(reason)
            return
        }
        guard let p = commentPoint else { return }
        askComment(at: p)
    }

    override func mouseUp(with event: NSEvent) {
        if let start = rectangleStart, let end = rectangleCurrent {
            rectangleStart = nil
            rectangleCurrent = nil
            let box = rectangleBetween(start, end)
            if resizingRectangle != nil { restoreClassicResizePreview() }
            if rectangleMoved, box.width >= 1, box.height >= 1 {
                if let resize = resizingRectangle {
                    resizeClassicRectangle(resize.item, resize.original, box)
                } else if drawingRectangle, let element, let store {
                    var name = "Rectangle"
                    var suffix = 2
                    while element.items.contains(where: { $0.name == name }) {
                        name = "Rectangle_\(suffix)"
                        suffix += 1
                    }
                    let item = DiagramItem(kind: .Item, name: name)
                    item.x = CGFloat(Element.roundPos(box.minX))
                    item.y = CGFloat(Element.roundPos(box.maxY))
                    item.properties.append(TennNode.newCommand("width", TennNode.newFloatNode(Element.roundPos(box.width))))
                    item.properties.append(TennNode.newCommand("height", TennNode.newFloatNode(Element.roundPos(box.height))))
                    item.properties.append(TennNode.newCommand("color", TennNode.newIdent("#d9e8ff")))
                    store.add(element, item, undoManager: undoManager, refresh: scheduleRedraw)
                    setActiveItem(item)
                }
            }
            if resizingRectangle != nil || rectangleMoved && box.width >= 1 && box.height >= 1 {
                drawingRectangle = false
                if resizingRectangle == nil { NSCursor.arrow.set() }
            }
            resizingRectangle = nil
            mouseMoved(with: event)
            needsDisplay = true
            return
        }
        if commentPress {
            commentPress = false
            return
        }
        self.updateMousePosition(event)
        if self.mode == .Editing {
            // No dragging allowed until editing is not done
            return
        }
        if self.mode == .Selection {
            self.mode = .Normal

            if !event.modifierFlags.contains(NSEvent.ModifierFlags.shift) {
                setActiveItems(self.dragElements)
            }
            self.dragElements.removeAll()
            self.scene?.selectionBox = nil
            self.scene?.updateActiveElements(self.activeItems)

            for f in onSelection {
                f(self.activeItems)
            }

            scheduleRedraw()
            showPopup()
            return
        }

        if self.mode == .LineDrawing {
            if let source = self.dragElements.first, let target = self.lineTarget {
                // Create a new line if not yet pressent between elements

                //TennNode.newCommand("display", TennNode.newStrNode("arrow"))
                store?.add(element!, source: source, target: target, undoManager: self.undoManager, refresh: self.scheduleRedraw, props: [])
            }

            scene?.removeLineTo()
            self.lineToPoint = nil
            self.lineTarget = nil
            scheduleRedraw()
        } else {
            // A click remains a click until the pointer moves three screen points.
            if !dragPassedThreshold {
                let drawables = findElement(x: self.x, y: self.y)
                if drawables.count == 0 {
                    self.setActiveItem(nil)
                    self.scene?.selectionBox = nil
                }
                dragMap.removeAll()
                dragElements.removeAll()
                mouseDownState = false
                showPopup()
                self.mode = .Normal
                return
            }

            var ops: [ElementOperation] = []

            for de in self.dragElements {
                if let newPos = self.dragMap.removeValue(forKey: de) {
                    let pos = newPos
                    if pos.x != de.x || pos.y != de.y {
                        ops.append(store!.createUpdatePosition(item: de, newPos: newPos))
                    }
                }
            }
            if ops.count > 0 {
                store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
                self.setActiveItems(self.dragElements)
                scheduleRedraw()
            }
        }

        self.mouseDownState = false
        for de in self.dragElements {
            self.dragMap.removeValue(forKey: de)
        }
        self.dragElements.removeAll()

        self.mode = .Normal
        NSCursor.arrow.set()
        showPopup()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)  // the C key reaches the canvas
        self.updateMousePosition(event)

        let rectanglePoint = CGPoint(x: x, y: y)
        if drawingRectangle {
            guard findElement(x: x, y: y).isEmpty else { cancelRectangle(); return }
            rectangleStart = rectanglePoint
            rectangleCurrent = rectanglePoint
            rectanglePointer = rectanglePoint
            rectangleOffset = .zero
            rectangleMoved = false
            return
        }
        if !commentMode, !event.modifierFlags.contains(.control), activeItems.count == 1,
            let item = activeItems.first, item.kind == .Item, item.properties.get("rotate") == nil,
            let drawable = scene?.drawables[item] as? ItemDrawable,
            drawable is RoundBox || drawable is CircleBox || drawable is EmptyBox {
            let box = drawable.getSelectorBounds()
            let corners = [box.origin, CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]
            let view = convert(event.locationInWindow, from: nil)
            let viewBox = rectangleBetween(viewPoint(box.origin), viewPoint(CGPoint(x: box.maxX, y: box.maxY)))
            if let index = resizeHandleIndex(viewBox, at: view) {
                hoveredResizeHandle = index
                resizeHandleCursor(index, flipped: isFlipped).set()
                rectangleStart = corners[3 - index]
                rectangleCurrent = corners[index]
                rectanglePointer = rectanglePoint
                rectangleOffset = CGPoint(x: corners[index].x - rectanglePoint.x, y: corners[index].y - rectanglePoint.y)
                rectangleMoved = false
                resizingRectangle = (item, box)
                return
            }
        }

        dragDelta = .zero
        dragPassedThreshold = false
        self.commentPress = false

        if self.mode == .Editing {
            // No dragging allowed until editing is not done
            self.commitTitleEditing(nil)
        }

        let clickPoint = CGPoint(x: self.x, y: self.y)
        if let pin = self.pin(at: clickPoint) {
            self.commentPress = true
            onPinClick?(pin.id)
            return
        }
        if self.commentMode, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            self.commentPress = true
            askComment(at: clickPoint)  // no selection and no drag: the click only places a comment
            return
        }

        self.mouseDownState = true

        self.dragMap.removeAll()
        self.dragElements.removeAll()

        if event.modifierFlags.contains(NSEvent.ModifierFlags.shift) {
            self.selectionStart = CGPoint(x: self.x, y: self.y)
            self.mode = .Selection
            // Copy current selection
            self.dragElements = self.activeItems
            //Deselect all
            self.setActiveItem(nil)
            scene?.updateActiveElements(self.activeItems)
            return
        }

        var drawables = findElement(x: self.x, y: self.y)

        var result: [ItemDrawable] = []
        let point = CGPoint(x: self.x, y: self.y)

        if event.clickCount == 1 {
            for active in self.activeItems {
                if let activeDr = scene?.drawables[active] {
                    let margin = activeDr is DrawableLine ? 0 : 5 / max(zoomLevel, 0.0001)
                    let hitBounds = activeDr is DrawableLine ? activeDr.getBounds() : activeDr.getSelectorBounds()
                    if hitBounds.insetBy(dx: -margin, dy: -margin).contains(point) {
                        if let ln = activeDr as? DrawableLine {
                            if ln.find(point) {
                                if let act = activeDr as? ItemDrawable {
                                    result.append(act)
                                }
                            }
                        } else {
                            if let act = activeDr as? ItemDrawable {
                                result.append(act)
                            }
                        }
                    }
                }
            }
        }
        if event.clickCount == 2 && drawables.count == 1 {
            self.editTitle(drawables[0].item!, .Name)
            return
        }

        if result.count > 0 {
            drawables = result
        }

        if drawables.count == 0 {
            // Enter diagram panning mode when clicking on empty space
            self.mode = .DiagramMove
            NSCursor.closedHand.set()
            self.pivotPoint = CGPoint(x: self.x, y: self.y)
            return
        }

        if event.modifierFlags.contains(NSEvent.ModifierFlags.command) {
            // This is selection operation
            guard let dr = drawables.first else {
                return
            }
            guard let itm = dr.item else {
                return
            }
            if self.activeItems.contains(itm) {
                if let index = self.activeItems.firstIndex(of: itm) {
                    self.activeItems.remove(at: index)
                }
            } else {
                self.activeItems.append(itm)
            }
            setActiveItems(self.activeItems, force: true)
            return
        } else {
            var itemsToSelect: [DiagramItem] = []
            for newDrawable in drawables {
                if let newItem = newDrawable.item, !self.activeItems.contains(newItem) {
                    itemsToSelect.append(newItem)
                }
            }
            if itemsToSelect.count > 0 {
                self.clickCounter += 1;
                let pos: Int = clickCounter % itemsToSelect.count
                let itm = itemsToSelect[pos]
                self.setActiveItem(itm)
                scene?.updateActiveElements(self.activeItems)
            }
        }

        self.dragElements.append(contentsOf: self.activeItems)

        if event.modifierFlags.contains(NSEvent.ModifierFlags.option) && self.dragElements.count == 1 {
            // Add all outgoing items and all outgoing items.
            var itemsToCheck: [DiagramItem] = [self.activeItems[0]]
            while itemsToCheck.count > 0 {
                let item = itemsToCheck.removeFirst()
                for itm in self.element!.items {
                    // Need to check if item is Link and source or target is our client
                    if itm.kind == .Link, let lData = itm as? LinkItem, let source = lData.source, let target = lData.target {
                        if source.id == item.id {
                            // we found target item
                            if !self.dragElements.contains(target) {
                                self.dragElements.append(target)
                                itemsToCheck.append(target)
                            }
                        }
                    }
                }
            }
            self.setActiveItems(dragElements)

        }

        if event.modifierFlags.contains(NSEvent.ModifierFlags.control) && self.dragElements.count == 1 {
            self.mode = .LineDrawing
            self.lineToPoint = CGPoint(x: self.x, y: self.y)
        } else {
            self.mode = .Dragging
            NSCursor.closedHand.set()
            for de in self.dragElements {
                self.dragMap[de] = CGPoint(x: de.x, y: de.y)
            }
        }
    }

    override var acceptsFirstResponder: Bool {
        get {
            return true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if rectangleStart != nil {
            updateMousePosition(event)
            if let down = rectanglePointer, hypot(x - down.x, y - down.y) * zoomLevel >= 3 { rectangleMoved = true }
            rectangleCurrent = CGPoint(x: x + rectangleOffset.x, y: y + rectangleOffset.y)
            if rectangleMoved, let resize = resizingRectangle, let start = rectangleStart, let end = rectangleCurrent {
                let box = rectangleBetween(start, end)
                if box.width >= 1, box.height >= 1 {
                    previewClassicResize(resize.item, box)
                }
            }
            needsDisplay = true
            return
        }
        if self.commentPress {
            return
        }
        self.hidePopup()
        self.updateMousePosition(event)

        if self.mode == .Selection {
            let minX = min(self.selectionStart.x, self.x)
            let minY = min(self.selectionStart.y, self.y)
            let width = abs(self.selectionStart.x - self.x)
            let height = abs(self.selectionStart.y - self.y)
            let selBox = CGRect(x: minX, y: minY, width: width, height: height)
            scene?.selectionBox = selBox

            self.activeItems.removeAll()
            if let drv = scene?.drawables {
                for (it, d) in drv {
                    let db = d.getBounds()
                    if selBox.intersects(db) && d.isSelectable() {
                        self.activeItems.append(it)
                    }
                }
            }

            scene?.updateActiveElements(self.activeItems)

            scheduleRedraw()
            return
        }

        if self.dragElements.count > 0 {
            var delta = CGPoint(x: event.deltaX, y: event.deltaY)
            if self.mode != .LineDrawing {
                dragDelta.x += delta.x
                dragDelta.y += delta.y
                if !dragPassedThreshold {
                    guard hypot(dragDelta.x, dragDelta.y) >= 3 else { return }
                    dragPassedThreshold = true
                    delta = dragDelta
                }
            }
            var newPositions: [DiagramItem: CGPoint] = [:]

            for de in dragElements {
                if self.mode == .LineDrawing {
                    self.lineToPoint = CGPoint(x: self.x, y: self.y)
                    if let linePoint = self.lineToPoint {
                        self.lineTarget = scene?.updateLineTo(de, linePoint)
                    }

                    scheduleRedraw()
                } else {
                    if let pos = self.dragMap[de], de.kind == .Item || self.dragElements.count == 1, let dde = self.scene?.drawables[de] {
                        let newPos = CGPoint(x: pos.x + delta.x / zoomLevel, y: pos.y - delta.y / zoomLevel)
                        self.dragMap[de] = newPos

                        var viewPos = CGPoint(x: newPos.x, y: newPos.y)

                        if let box = dde as? RoundBox {
                            viewPos.y -= box.bounds.height
                        }
                        if let box = dde as? CircleBox {
                            viewPos.y -= box.bounds.height
                        }
                        if let box = dde as? EmptyBox {
                            viewPos.y -= box.bounds.height
                        }
                        newPositions[de] = viewPos
                    }
                }
            }
            if newPositions.count > 0 {
                //TODO: Pass a list of drag items and sibling drag items,
                // Also do not add sibling drag items to direct list, and use separate one, to not select after finish of
                // Operation.
                let dirtyRegion = self.scene!.updateLayout(newPositions)

                let sceneBounds = zoomBounds()

                let p = CGPoint(
                    x: (self.ox + sceneBounds.midX + dirtyRegion.origin.x) * zoomLevel,
                    y: (self.oy + sceneBounds.midY + dirtyRegion.origin.y) * zoomLevel)
                let newDirty = CGRect(
                    origin: p, size: CGSize(width: dirtyRegion.size.width * zoomLevel, height: dirtyRegion.size.height * zoomLevel))
                scheduleRedraw(invalidRect: newDirty.insetBy(dx: -20, dy: -20))
            }
        } else {
            dragDelta.x += event.deltaX
            dragDelta.y += event.deltaY
            if hypot(dragDelta.x, dragDelta.y) >= 3 { dragPassedThreshold = true }
            ox += event.deltaX / zoomLevel
            oy -= event.deltaY / zoomLevel

            scheduleRedraw()
        }
    }

    override func magnify(with event: NSEvent) {
        if self.mode == .Editing || self.mode == .LineDrawing || self.mode == .Dragging {
            return
        }

        hidePopup()

        // Get mouse location in view coordinates before zoom
        let mouseLocation = self.convert(event.locationInWindow, from: nil)

        // Convert to scene coordinates before zoom change
        let sceneBounds = zoomBounds()
        let sceneMouseX = (mouseLocation.x / zoomLevel) - sceneBounds.midX - ox
        let sceneMouseY = (mouseLocation.y / zoomLevel) - sceneBounds.midY - oy

        // Apply zoom with limits
        let zoomFactor = 1.0 + event.magnification
        let newZoomLevel = zoomLevel * zoomFactor

        // Limit zoom range (0.1x to 10x)
        if newZoomLevel < 0.1 || newZoomLevel > 10.0 {
            return
        }

        zoomLevel = newZoomLevel

        // Adjust offset to keep mouse position stable
        let newSceneBounds = zoomBounds()
        ox = (mouseLocation.x / zoomLevel) - newSceneBounds.midX - sceneMouseX
        oy = (mouseLocation.y / zoomLevel) - newSceneBounds.midY - sceneMouseY

        scheduleRedraw()
    }

    func zoomBounds() -> CGRect {
        return CGRect(
            x: bounds.origin.x / zoomLevel,
            y: bounds.origin.y / zoomLevel,
            width: bounds.width / zoomLevel,
            height: bounds.height / zoomLevel)
    }

    func updateMousePosition(_ event: NSEvent) {
        let wloc = event.locationInWindow

        let vp = self.convert(wloc, from: nil)

        let sceneBounds = zoomBounds()

        let pos = CGPoint(x: (vp.x / zoomLevel) - sceneBounds.midX - ox, y: (vp.y / zoomLevel) - sceneBounds.midY - oy)

        self.x = pos.x
        self.y = pos.y
    }

    override func mouseMoved(with event: NSEvent) {
        if self.mode == .Editing {
            return
        }
        self.updateMousePosition(event)
        if resizingRectangle == nil {
            var index: Int?
            if !drawingRectangle, !commentMode, !spaceKeyDown, !event.modifierFlags.contains(.control),
                activeItems.count == 1, let item = activeItems.first, item.kind == .Item,
                item.properties.get("rotate") == nil, let drawable = scene?.drawables[item] as? ItemDrawable,
                drawable is RoundBox || drawable is CircleBox || drawable is EmptyBox {
                let box = drawable.getSelectorBounds()
                let viewBox = rectangleBetween(viewPoint(box.origin), viewPoint(CGPoint(x: box.maxX, y: box.maxY)))
                index = resizeHandleIndex(viewBox, at: convert(event.locationInWindow, from: nil))
            }
            if index != hoveredResizeHandle {
                hoveredResizeHandle = index
                if let index { resizeHandleCursor(index, flipped: isFlipped).set() }
                else if !drawingRectangle && !commentMode { NSCursor.arrow.set() }
                needsDisplay = true
            }
        }

        // Show open hand cursor when space is held and hovering over empty space
        if spaceKeyDown && self.mode == .Normal {
            let drawables = findElement(x: self.x, y: self.y)
            if drawables.count == 0 {
                NSCursor.openHand.set()
            }
        }

        // Process hide of popup if we go out to much

        if let act = self.popupItem, let dr = scene?.drawables[act], let popupView = self.popupView {
            let bounds = dr.getSelectorBounds()
            let popupBounds = popupView.bounds
            var rect = bounds
            rect.size = CGSize(width: max(rect.width, popupBounds.width), height: rect.height + popupBounds.height)
            rect = rect.insetBy(dx: -30, dy: -30)
            let p = CGPoint(x: self.x, y: self.y)

            if !rect.contains(p) {
                hidePopup()
            }

            return
        }
    }

    override func viewWillStartLiveResize() {
        if self.mode == .Editing {
            commitTitleEditing(nil)
        }
    }

    fileprivate func drawRulers(_ scene: DrawableScene, _ context: CGContext) {
        let ycount = 20
        let xcount = 30

        let sceneBounds = zoomBounds()

        var leftBoxes: [Int] = []
        var rightBoxes: [Int] = []

        var topBoxes: [Int] = []
        var bottomBoxes: [Int] = []

        for _ in 0...ycount {
            leftBoxes.append(0)
            rightBoxes.append(0)
        }

        for _ in 0...xcount {
            topBoxes.append(0)
            bottomBoxes.append(0)
        }

        let ystep = sceneBounds.height / CGFloat(ycount)
        let xstep = sceneBounds.width / CGFloat(xcount)

        for d in scene.drawables.values {
            let db = d.getBounds()

            let x = db.minX + scene.offset.x
            let y = db.minY + scene.offset.y

            if x + db.width < 0 {
                var ypos = Int((y + db.height / 2) / ystep)
                if ypos > ycount {
                    ypos = ycount
                }
                if ypos < 0 {
                    ypos = 0
                }
                leftBoxes[ypos] += 1
            }
            if x > sceneBounds.width {
                var ypos = Int((y + db.height / 2) / ystep)
                if ypos > ycount {
                    ypos = ycount
                }
                if ypos < 0 {
                    ypos = 0
                }
                rightBoxes[ypos] += 1
            }
            if y + db.height < 0 {
                var xpos = Int((x + db.width / 2) / xstep)
                if xpos >= xcount {
                    xpos = xcount
                    rightBoxes[0] += 1
                } else if xpos <= 0 {
                    xpos = 0
                    leftBoxes[0] += 1
                } else {
                    bottomBoxes[xpos] += 1
                }
            }
            if y > sceneBounds.height {
                var xpos = Int((x + db.width / 2) / xstep)
                if xpos >= xcount {
                    xpos = xcount
                    rightBoxes[ycount] += 1
                } else if xpos <= 0 {
                    xpos = 0
                    leftBoxes[ycount] += 1
                } else {
                    topBoxes[xpos] += 1
                }
            }
        }

        if PreferenceConstants.preference.darkMode {
            context.setStrokeColor(CGColor(red: 227 / 255.0, green: 157 / 255.0, blue: 68 / 255.0, alpha: 1))
            context.setFillColor(CGColor(red: 227 / 255.0, green: 157 / 255.0, blue: 68 / 255.0, alpha: 1))
            context.setShadow(offset: CGSize(width: 3, height: -3), blur: 5.0)
        } else {
            context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.setShadow(offset: CGSize(width: 3, height: -3), blur: 5.0)
        }

        var needDraw = false
        for i in 0...ycount {
            var c = leftBoxes[i]
            var newy = ystep * CGFloat(i) + 2
            let cx = CGFloat(0.2)
            if c > 0 {
                if c > 50 {
                    c = 50
                }
                if i == ycount {
                    newy = newy - CGFloat(c) * cx - 7
                }
                context.addEllipse(in: CGRect(x: CGFloat(2), y: newy, width: 5 + CGFloat(c) * cx, height: 5 + CGFloat(c) * cx))
                needDraw = true
            }

            var cr = rightBoxes[i]
            if cr > 0 {
                if cr > 50 {
                    cr = 50
                }
                if i == ycount {
                    newy = sceneBounds.height - CGFloat(cr) * cx - 7
                }
                context.addEllipse(
                    in: CGRect(
                        x: sceneBounds.width - 7 - CGFloat(cr) * cx, y: newy, width: 5 + CGFloat(cr) * cx, height: 5 + CGFloat(cr) * cx))
                needDraw = true
            }
        }

        for i in 0...xcount {
            var c = bottomBoxes[i]
            var newx = xstep * CGFloat(i) + 2
            let cy = CGFloat(0.2)
            if c > 0 {
                if c > 50 {
                    c = 50
                }
                if i == xcount {
                    newx = newx - CGFloat(c) * cy - 7
                }
                context.addEllipse(in: CGRect(x: newx, y: CGFloat(2), width: 5 + CGFloat(c) * cy, height: 5 + CGFloat(c) * cy))
                needDraw = true
            }

            var cr = topBoxes[i]
            if cr > 0 {
                if cr > 50 {
                    cr = 50
                }
                if i == xcount {
                    newx = newx - CGFloat(cr) * cy - 7
                }
                context.addEllipse(
                    in: CGRect(
                        x: newx, y: sceneBounds.height - 7 - CGFloat(cr) * cy, width: 5 + CGFloat(cr) * cy, height: 5 + CGFloat(cr) * cy))
                needDraw = true
            }
        }
        if needDraw {
            context.drawPath(using: .fillStroke)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if self.element == nil {
            return
        }

        // Check if apperance changed

        let nDarkMode = PreferenceConstants.preference.isDiagramDarkMode()
        if self.scene?.darkMode != nDarkMode {
            buildScene()
        }
        //        let now = Date()
        if let context = NSGraphicsContext.current?.cgContext, let scene = self.scene {
            context.clip(to: self.bounds)
            context.saveGState()
            // Draw background
            var color = PreferenceConstants.preference.getBackground()

            if PreferenceConstants.preference.uiTransparentBackground {
                color = color.copy(alpha: 0.1)!
            }

            context.setFillColor(color)

            context.setShouldAntialias(true)
            context.fill(self.bounds)

            let sceneBounds = zoomBounds()

            let sceneDirtyRect = CGRect(
                x: dirtyRect.origin.x / zoomLevel,
                y: dirtyRect.origin.y / zoomLevel,
                width: dirtyRect.width / zoomLevel,
                height: dirtyRect.height / zoomLevel)

            scene.offset = CGPoint(x: self.ox + sceneBounds.midX, y: self.oy + sceneBounds.midY)

            let sceneDirty = CGRect(
                origin: CGPoint(x: sceneDirtyRect.origin.x - scene.offset.x, y: sceneDirtyRect.origin.y - scene.offset.y),
                size: sceneDirtyRect.size
            )

            context.saveGState()

            context.scaleBy(x: zoomLevel, y: zoomLevel)

            scene.layout(sceneBounds, sceneDirty)
            if let pending = pendingLinkedReveal, pending === activeItems.first, scene.drawables[pending] != nil {
                pendingLinkedReveal = nil
                DispatchQueue.main.async { [weak self, weak pending] in
                    guard let self, pending === self.activeItems.first else { return }
                    self.revealActiveItem(minimal: true)
                }
            }
            let item = activeItems.count == 1 ? activeItems.first : nil
            let size = item.flatMap { scene.drawables[$0]?.getBounds().size }
            if item !== inspectorItem || size != inspectorSize {
                inspectorItem = item
                inspectorSize = size
                DispatchQueue.main.async { [weak self] in self?.viewController?.inspectorController?.refresh() }
            }
            scene.draw(context: context)

            drawRulers(scene, context)

            context.restoreGState()
            context.restoreGState()
        }
        drawPins()
        drawMessage()
        if let item = activeItems.count == 1 ? activeItems.first : nil, item.kind == .Item,
            item.properties.get("rotate") == nil, let drawable = scene?.drawables[item] as? ItemDrawable,
            drawable is RoundBox || drawable is CircleBox || drawable is EmptyBox {
            let box = drawable.getSelectorBounds()
            let viewBox = rectangleBetween(viewPoint(box.origin), viewPoint(CGPoint(x: box.maxX, y: box.maxY)))
            drawResizeHandles(viewBox, hovered: hoveredResizeHandle)
        }
        if resizingRectangle == nil, let start = rectangleStart, let end = rectangleCurrent {
            NSColor.systemBlue.setStroke()
            NSBezierPath(rect: rectangleBetween(viewPoint(start), viewPoint(end))).stroke()
        }
        if let resize = resizingRectangle, rectangleMoved,
            let box = scene?.drawables[resize.item]?.getSelectorBounds() {
            let viewBox = rectangleBetween(viewPoint(box.origin), viewPoint(CGPoint(x: box.maxX, y: box.maxY)))
            drawResizeLabel(box.size, around: viewBox, inside: visibleRect,
                            avoiding: resizeHandleRects(viewBox))
        }
        //        Swift.debugPrint("draw \(Date().timeIntervalSince(now))")
    }

    /// Draws the markers of the comments over the picture: an accent disc with the number, a ring when the
    /// anchor item is gone, faded when the thread is resolved, as SceneCanvasView.
    private func drawPins() {
        for pin in commentPins {
            let c = viewPoint(pinCenter(pin))
            let r = CommentPin.radius
            let disc = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            let color = pin.resolved ? NSColor.controlAccentColor.withAlphaComponent(0.45) : NSColor.controlAccentColor
            let textColor: NSColor
            if pin.detached {
                color.setStroke()
                disc.lineWidth = 2
                disc.stroke()
                textColor = color
            } else {
                color.setFill()
                disc.fill()
                textColor = .white
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: textColor,
            ]
            let number = "\(pin.number)" as NSString
            let size = number.size(withAttributes: attributes)
            number.draw(at: NSPoint(x: c.x - size.width / 2, y: c.y - size.height / 2), withAttributes: attributes)
        }
    }

    /// Draws the line of a refused comment at the top left of the view.
    private func drawMessage() {
        guard let message else { return }
        let text = NSAttributedString(
            string: message,
            attributes: [.font: NSFont.systemFont(ofSize: 13),
                         .foregroundColor: message == SceneCanvasView.rectangleHint ? NSColor.systemBlue : NSColor.systemRed])
        let size = text.size()
        text.draw(at: NSPoint(x: 8, y: bounds.height - size.height - 8))
    }

    public func selectAllItems() {
        self.setActiveItems(self.element!.items)
        scheduleRedraw()
    }

    public func selectAllByKind(kind: ItemKind) {
        self.setActiveItems(self.element!.items.filter({ it in it.kind == kind }))
        scheduleRedraw()
    }

    public func selectNoneItems() {
        self.setActiveItems([])
        scheduleRedraw()
    }

    /// Selectors

    @objc public func zoomIn(_ sender: NSMenuItem?) {
        zoomLevel /= 0.75
        scheduleRedraw()
    }

    @objc public func zoomOut(_ sender: NSMenuItem?) {
        zoomLevel *= 0.75
        scheduleRedraw()
    }

    func zoomToFit() {
        guard let box = scene?.getBounds(), box.width > 0, box.height > 0,
            bounds.width > 0, bounds.height > 0 else { return }
        zoomLevel = min(64, max(0.02, min(bounds.width / box.width, bounds.height / box.height) * 0.9))
        ox = -box.midX
        oy = -box.midY
        scheduleRedraw()
    }

    @objc public func resetZoom(_ sender: NSMenuItem? = nil) {
        // Center diagram to fit all items
        if let bounds = scene?.getBounds() {
            self.ox = -1 * bounds.midX
            self.oy = -1 * bounds.midY
        }
        zoomLevel = 1
        scheduleRedraw()
    }

    @objc public func removeItmAction(_ sender: NSMenuItem) {
        removeItem()
    }

    @objc public func addTopItm(_ sender: NSMenuItem) {
        addTopItem()
    }

    @objc func addNewItemNoCopy(_ sender: NSMenuItem) {
        addNewItem(copyProps: false)
    }
    // For selector
    @objc func addNewItemCopy(_ sender: NSMenuItem) {
        addNewItem(copyProps: true)
    }

    @objc func delete(_ sender: NSObject) {
        removeItem()
    }

    @objc func cut(_ sender: NSObject) {
        copy(sender)
        removeItem()
    }

    @objc func copy(_ sender: NSObject) {
        if self.activeItems.count > 0 {
            let block = self.element!.storeItems(self.activeItems)
            ClipboardUtils.copy(block)
        }
    }

    @objc func pasteAsItem(_ sender: NSObject) {
        if let value = NSPasteboard.general.string(forType: .string) {
            let newEl = DiagramItem(kind: .Item, name: "pasted \(createIndex)")
            self.createIndex += 1

            newEl.x = pivotPoint.x
            newEl.y = pivotPoint.y
            newEl.properties = ModelProperties()

            // Create text and title
            newEl.properties.append(TennNode.newCommand("text", TennNode.newMarkdownNode(value)))
            newEl.properties.append(TennNode.newCommand("title", TennNode.newMarkdownNode("${text}")))
            self.store?.add(self.element!, newEl, undoManager: self.undoManager, refresh: self.scheduleRedraw)

            self.setActiveItem(newEl)
        }
    }
    @objc func pasteAsItemSet(_ sender: NSObject) {
        if let value = NSPasteboard.general.string(forType: .string) {
            let lines = value.split(separator: "\n")

            var items: [DiagramItem] = []

            var rootItem: DiagramItem! = nil
            var i = 0
            for l in lines {
                let newEl = DiagramItem(kind: .Item, name: String(l))
                self.createIndex += 1

                newEl.x = pivotPoint.x
                newEl.y = pivotPoint.y - 35 * CGFloat(i)

                if rootItem == nil {
                    rootItem = newEl
                } else {
                    let li = LinkItem(kind: .Link, name: "", source: rootItem, target: newEl)
                    li.properties.append(TennNode.newCommand("display", TennNode.newIdent("arrow")))
                    items.append(li)
                }

                i += 1
                items.append(newEl)
            }

            self.store?.add(self.element!, items, undoManager: self.undoManager, refresh: self.scheduleRedraw)

        }
    }

    @objc func paste(_ sender: NSObject) {
        ClipboardUtils.paste { node in
            if node.kind == .Command {
                if let activeItem = self.activeItems.first {
                    let props = activeItem.toTennAsProps()
                    props.add(node)
                    if let cmdName = node.getIdent(0), let imgName = node.getIdent(1), cmdName == "image" {
                        if let titleItem = props.getNamedElement("title") {
                            // Prepend image to title
                            if let bodyText = titleItem.getIdent(1) {
                                titleItem.children![1] = TennNode.newMarkdownNode("@(\(imgName)|96)\n\(bodyText)")
                            }
                        } else {
                            // Create title from name and image.
                            props.add(TennNode.newCommand("title", TennNode.newMarkdownNode("@(\(imgName)|96)\n${name}")))
                        }
                    }
                    self.store?.setProperties(self.element!, activeItem, props, undoManager: self.undoManager, refresh: self.scheduleRedraw)
                    return
                } else {
                    // Add new diagram item.
                    let newEl = DiagramItem(kind: .Item, name: "Untitled \(createIndex)")
                    self.createIndex += 1

                    newEl.x = pivotPoint.x
                    newEl.y = pivotPoint.y
                    newEl.properties = ModelProperties()
                    newEl.properties.append(node)
                    if let cmdName = node.getIdent(0), let imgName = node.getIdent(1), cmdName == "image" {
                        // Create title from name and image.
                        newEl.properties.append(TennNode.newCommand("title", TennNode.newMarkdownNode("@(\(imgName)|96)\n${name}")))
                    }
                    self.store?.add(self.element!, newEl, undoManager: self.undoManager, refresh: self.scheduleRedraw)

                    self.setActiveItem(newEl)
                }
            } else {
                let items = Element.parseItems(node: node)
                if items.count > 0 {
                    self.store?.add(self.element!, items, undoManager: self.undoManager, refresh: self.scheduleRedraw)

                    self.setActiveItems(items)
                    scheduleRedraw()
                }
            }
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if let action = menuItem.action {
            if action == #selector(cut) {
                return !self.activeItems.isEmpty
            } else if action == #selector(copy(_:)) {
                return !self.activeItems.isEmpty
            } else if action == #selector(cut(_:)) {
                return !self.activeItems.isEmpty
            } else if action == #selector(delete(_:)) {
                return !self.activeItems.isEmpty
            } else if action == #selector(duplicateItem) {
                return !self.activeItems.isEmpty
            } else if action == #selector(fontMenuAction) {
                return true
            } else if action == #selector(copyItemAsHTML) {
                return true
            } else if action == #selector(paste(_:)) {
                return ClipboardUtils.canPaste()
            }
        }
        return true
    }

    @objc func attachImage(_ sender: NSObject) {
        let myOpen = NSOpenPanel()
        if #available(macOS 12.0, *) {
            myOpen.allowedContentTypes = [.png, .jpeg]
        } else {
            myOpen.allowedFileTypes = ["png", "jpg", "jpeg"]
        }
        myOpen.allowsOtherFileTypes = false
        myOpen.isExtensionHidden = true
        myOpen.nameFieldStringValue = self.element!.name
        myOpen.title = "Attach image file..."

        myOpen.begin { (result) -> Void in
            if result == NSApplication.ModalResponse.OK {
                if let filename = myOpen.url {
                    let image = NSImage(byReferencing: filename)
                    if let active = self.activeItems.first {
                        let name = filename.lastPathComponent
                        //                        self.store?.setImage(self.element!, active, name: name, image: image,
                        //                                             undoManager: self.undoManager,  refresh: {()->Void in})
                        let newProps = active.toTennAsProps(.BlockExpr)
                        if let tiffData = image.tiffRepresentation {
                            let imageRep = NSBitmapImageRep(data: tiffData)
                            if let pngData = imageRep?.representation(using: .png, properties: [:]) {
                                newProps.add(
                                    TennNode.newCommand(
                                        "image", TennNode.newStrNode(name), TennNode.newImageNode(pngData.base64EncodedString())))
                            }
                        }
                        self.store?.setProperties(
                            self.element!, active, newProps,
                            undoManager: self.undoManager, refresh: { () -> Void in })
                    }
                }
            }
        }
    }

    @objc func applyShadow(_ sender: NSMenuItem) {
        // Apply shadow to  default or to selected item.
        if self.activeItems.count == 0 {
            // Apply for default style
            if let active = self.element {
                let newProps = active.properties.clone()

                var styleNode = newProps.get("styles")
                if styleNode == nil {
                    styleNode = TennNode.newCommand("styles", TennNode.newBlockExpr())
                    newProps.append(styleNode!)
                }

                var itemsStyleNode = styleNode?.getChild(1)?.getNamedElement("item")
                if itemsStyleNode == nil {
                    itemsStyleNode = TennNode.newCommand("item", TennNode.newBlockExpr())
                    if let unwrappedStyleNode = styleNode {
                        newProps.append(unwrappedStyleNode)

                        if let itemsStyle = itemsStyleNode {
                            unwrappedStyleNode.getChild(1)?.add(itemsStyle)
                        }
                    }
                }

                if let shadowItem = itemsStyleNode?.getChild(1)?.getNamedElement("shadow") {
                    shadowItem.children =
                        TennNode.newCommand("shadow", TennNode.newIntNode(-5), TennNode.newIntNode(-5), TennNode.newIntNode(5)).children
                } else {
                    // Add new sync config
                    itemsStyleNode?.getChild(1)?.add(
                        TennNode.newCommand("shadow", TennNode.newIntNode(-5), TennNode.newIntNode(-5), TennNode.newIntNode(5))
                    )
                }
                //            self.controller.viewController?.mergeProperties(newProps.asNode())
                self.store?.setProperties(
                    active, newProps.asNode(),
                    undoManager: undoManager, refresh: { () -> Void in })
            }

        } else {
        }
    }

    fileprivate func addChildMenu(menu: NSMenu, title: String, submenu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.addItem(item)
        menu.setSubmenu(submenu, for: item)
    }

    fileprivate func createStylesMenu(_ menu: NSMenu) {
        let style = NSMenuItem(
            title: "Style", action: nil, keyEquivalent: "")
        menu.addItem(style)
        menu.setSubmenu(styleManager?.createMenu(), for: style)

        if self.activeItems.count == 0 {
            let quick = NSMenu()
            quick.autoenablesItems = true

            quick.addItem(NSMenuItem(title: "Enable shadows", action: #selector(applyShadow), keyEquivalent: ""))

            let quickMenuItem = NSMenuItem(title: "Global Styles", action: nil, keyEquivalent: "")
            menu.addItem(quickMenuItem)
            menu.setSubmenu(quick, for: quickMenuItem)
        }
    }

    fileprivate func createQuickStyleMenu(_ menu: NSMenu) {
        let qstyle = NSMenuItem(
            title: "Quick Style", action: nil, keyEquivalent: "")

        let qstyleMenu = NSMenu()

        guard let act = self.activeItems.first, activeItems.count == 1 else {
            return
        }

        addChildMenu(menu: qstyleMenu, title: "Color", submenu: createColorMenu())
        if act.kind != .Link {
            addChildMenu(menu: qstyleMenu, title: "Border color", submenu: createBorderColorMenu())
        }
        addChildMenu(menu: qstyleMenu, title: "Text Color", submenu: createTextColorMenu())
        qstyleMenu.addItem(NSMenuItem.separator())
        addChildMenu(menu: qstyleMenu, title: "Font", submenu: createFontMenu())
        if act.kind != .Link {
            addChildMenu(menu: qstyleMenu, title: "Markers", submenu: createMarkerMenus())
        }
        qstyleMenu.addItem(NSMenuItem.separator())
        addChildMenu(menu: qstyleMenu, title: "Display", submenu: createDisplayMenu(act.kind == .Item))
        addChildMenu(menu: qstyleMenu, title: "Layout", submenu: createLayoutMenu())
        qstyleMenu.addItem(NSMenuItem.separator())
        addChildMenu(menu: qstyleMenu, title: "Line style", submenu: createLineStyleMenu())
        addChildMenu(menu: qstyleMenu, title: "Line width", submenu: createLineWidthMenu())
        qstyleMenu.addItem(NSMenuItem.separator())

        if act.kind != .Link {
            addChildMenu(
                menu: qstyleMenu, title: "Width",
                submenu: createMenu(
                    selector: #selector(commandAction(_:)),
                    items: ["width 10", "width 50", "width 100", "width 300", "width 500"]))
            addChildMenu(
                menu: qstyleMenu, title: "Height",
                submenu: createMenu(
                    selector: #selector(commandAction(_:)),
                    items: ["height 10", "height 50", "height 100", "height 300", "height 500"]))
        }

        qstyleMenu.addItem(NSMenuItem.separator())
        addChildMenu(
            menu: qstyleMenu, title: "Layer",
            submenu: createMenu(
                selector: #selector(commandAction(_:)),
                items: ["layer background", "layer hover"]))
        if act.kind != .Link {
            addChildMenu(
                menu: qstyleMenu, title: "Corner Radius",
                submenu: createMenu(
                    selector: #selector(commandAction(_:)),
                    items: ["corner-radius 0", "corner-radius 5", "corner-radius 15"]))
        }

        addChildMenu(
            menu: qstyleMenu, title: "Shadow",
            submenu: createMenu(
                selector: #selector(commandAction(_:)),
                items: ["shadow 5 -5", "shadow 5 5"]))

        menu.addItem(qstyle)
        menu.setSubmenu(qstyleMenu, for: qstyle)
    }

    @objc public func performGridLayout(_ sender: NSMenuItem) {
        let l = GridLayout()
        let ctx = LayoutContext(self.element!, scene: self.scene!, store: self.store!, bounds: self.viewController!.view.bounds)
        let ops = l.apply(context: ctx, clean: true)
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    @objc public func performSpringLayout(_ sender: NSMenuItem) {
        let l = SpringLayout()
        let vbounds = self.viewController!.scene.bounds
        let bounds = CGRect(x: -1 * vbounds.width / 2, y: -1 * vbounds.height / 2, width: vbounds.width, height: vbounds.height)
        let ctx = LayoutContext(self.element!, scene: self.scene!, store: self.store!, bounds: bounds)
        let ops = l.apply(context: ctx, clean: true)
        if ops.count > 0 {
            store?.compositeOperation(
                notifier: self.element!, undoManaget: self.undoManager,
                refresh: {
                    if let bounds = self.scene?.getBounds() {
                        self.ox = -1 * bounds.midX
                        self.oy = -1 * bounds.midY
                    }
                    self.pivotPoint = CGPoint(x: 0, y: 0)
                    self.scheduleRedraw()
                }, ops)
            return
        }
    }

    /// The place of the selection a link names: the active element and the first selected item, as
    /// go/app's copyLink; the node is empty when the selection holds no item.
    var linkPlace: (element: [String], node: String) {
        (
            element.map { classicElementPath($0) } ?? [],
            activeItems.first { !($0 is LinkItem) && !$0.name.isEmpty }?.name ?? ""
        )
    }

    /// Copy Link of the menu: the active element and the first selected item.
    @objc func copyLink(_ sender: NSMenuItem) {
        let place = linkPlace
        SceneCanvasView.copyLink(
            document: viewController?.document, element: place.element, node: place.node,
            say: { [weak self] in self?.viewController?.linkMessage($0, title: "Copy Link") })
    }

    @objc public func copyItemAsHTML(_ sender: NSMenuItem) {
        if self.activeItems.count == 1 {
            if let actItem = self.activeItems.first, let scene = self.scene, let itm = scene.drawables[actItem] {
                itm.traverse { itm in
                    if let textBox = itm as? TextBox {
                        do {
                            let attrString = textBox.attrStr
                            let dta = try attrString.data(
                                from: NSMakeRange(0, attrString.length),
                                documentAttributes: [
                                    NSAttributedString.DocumentAttributeKey.documentType: NSAttributedString.DocumentType.html
                                ])
                            if let strValue = String(data: dta, encoding: String.Encoding.utf8) {
                                ClipboardUtils.copyHtml(strValue)
                            }
                        } catch _ {
                            // Ignore
                        }
                    }
                    return true
                }
            }
        }
    }

    @objc func alignLeadingEdges(_ sender: NSMenuItem) {
        if self.activeItems.count == 0 {
            return
        }
        var ops: [ElementOperation] = []
        var leftPos = CGFloat(roundf(Float(self.activeItems[0].x)))
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if active.x < leftPos {
                leftPos = CGFloat(roundf(Float(active.x)))
            }
        }
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            let newPos = CGPoint(x: leftPos, y: active.y)
            ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    @objc func moveItemForward(_ sender: NSMenuItem) {
        if self.activeItems.count != 1 {
            return
        }
        var ops: [ElementOperation] = []

        for active in self.activeItems {
            ops.append(contentsOf: store!.createUpdateOrder(item: active, newPos: nil))
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }
    @objc func moveItemBackward(_ sender: NSMenuItem) {
        if self.activeItems.count != 1 {
            return
        }
        var ops: [ElementOperation] = []

        for active in self.activeItems {
            ops.append(contentsOf: store!.createUpdateOrder(item: active, newPos: 0))
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    @objc func selectItemAtPoint(_ sender: NSMenuItem) {
        if let itm = sender.representedObject as? DiagramItem {
            setActiveItem(itm)
        }
    }

    @objc func alignTrailingEdges(_ sender: NSMenuItem) {
        if self.activeItems.count == 0 {
            return
        }
        var ops: [ElementOperation] = []
        var rightPos = CGFloat(roundf(Float(self.activeItems[0].x)))
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                if active.x + bnds.width > rightPos {
                    rightPos = CGFloat(roundf(Float(active.x + bnds.width)))
                }
            }
        }
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                let newPos = CGPoint(x: rightPos - bnds.width, y: active.y)
                ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
            }
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    @objc func alignTopEdges(_ sender: NSMenuItem) {
        if self.activeItems.count == 0 {
            return
        }
        var ops: [ElementOperation] = []
        var topPos = CGFloat(roundf(Float(self.activeItems[0].y)))
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if active.y > topPos {
                topPos = CGFloat(roundf(Float(active.y)))
            }
        }
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            let newPos = CGPoint(x: active.x, y: topPos)
            ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }
    @objc func alignBottomEdges(_ sender: NSMenuItem) {
        if self.activeItems.count == 0 {
            return
        }
        var ops: [ElementOperation] = []
        var bottomPos = CGFloat(roundf(Float(self.activeItems[0].y)))
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                if active.y - bnds.height < bottomPos {
                    bottomPos = CGFloat(roundf(Float(active.y - bnds.height)))
                }
            }
        }
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                let newPos = CGPoint(x: active.x, y: bottomPos + bnds.height)
                ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
            }
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    @objc func alignCenterVertical(_ sender: NSMenuItem) {
        if self.activeItems.count == 0 {
            return
        }
        var ops: [ElementOperation] = []
        var topPos = CGFloat(roundf(Float(self.activeItems[0].y)))
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                if active.y + bnds.height > topPos {
                    topPos = CGFloat(roundf(Float(active.y + bnds.height)))
                }
            }
        }
        for active in self.activeItems {
            if active.kind != .Item {
                continue
            }
            if let dr = self.scene?.drawables[active] {
                let bnds = dr.getBounds()
                let newPos = CGPoint(x: active.x, y: topPos - bnds.height)
                ops.append(store!.createUpdatePosition(item: active, newPos: newPos))
            }
        }
        if ops.count > 0 {
            store?.compositeOperation(notifier: self.element!, undoManaget: self.undoManager, refresh: scheduleRedraw, ops)
            scheduleRedraw()
            return
        }
    }

    fileprivate func createAlighMenu(_ menu: NSMenu) {
        let align = NSMenuItem(
            title: "Align", action: nil, keyEquivalent: "")
        menu.addItem(align)

        let menu = NSMenu()
        menu.autoenablesItems = true

        menu.addItem(NSMenuItem(title: "Leading Edges", action: #selector(alignLeadingEdges(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Trailing Edges", action: #selector(alignTrailingEdges(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Top Edges", action: #selector(alignTopEdges(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Bottom Edges", action: #selector(alignBottomEdges(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        //        menu.addItem(

        menu.setSubmenu(menu, for: align)
    }

    fileprivate func createOrderMenu(_ menu: NSMenu) {
        let order = NSMenuItem(
            title: "Order", action: nil, keyEquivalent: "")
        menu.addItem(order)

        let menu = NSMenu()
        menu.autoenablesItems = true

        menu.addItem(NSMenuItem(title: "Move Forward", action: #selector(moveItemForward(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Move Backward", action: #selector(moveItemBackward(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        //        menu.addItem(

        menu.setSubmenu(menu, for: order)
    }

    fileprivate func createSelection(_ menu: NSMenu) {

        let drawablesLess = findElement(x: self.x, y: self.y)
        let drawables = findElement(x: self.x, y: self.y, allowAll: true)
        if drawablesLess.count == drawables.count && drawables.count <= 1 {
            return
        }

        menu.addItem(NSMenuItem.separator())

        let selectItem = NSMenuItem(
            title: "Select", action: nil, keyEquivalent: "")
        menu.addItem(selectItem)

        let menu = NSMenu()
        menu.autoenablesItems = true

        for dr in drawables {
            if let itm = dr.item {
                let mi = NSMenuItem(title: itm.name, action: #selector(selectItemAtPoint(_:)), keyEquivalent: "")
                mi.representedObject = itm
                menu.addItem(mi)
            }
        }
        menu.setSubmenu(menu, for: selectItem)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        if event.buttonNumber != 1 {
            return nil
        }
        self.updateMousePosition(event)
        self.commentPoint = CGPoint(x: self.x, y: self.y)

        self.dragMap.removeAll()
        self.dragElements.removeAll()

        // Check if some of figures are already
        var checkSelection = true
        let drawables = findElement(x: self.x, y: self.y)
        for itm in drawables {
            if let itm = itm.item {
                if self.activeItems.contains(itm) {
                    checkSelection = false
                }
            }
        }

        if checkSelection {
            if let drawable = findElement(x: self.x, y: self.y).first, let itm = drawable.item {
                if !self.activeItems.contains(itm) {
                    self.setActiveItem(itm, immideateDraw: true)
                }
            } else {
                self.setActiveItem(nil, immideateDraw: true)
            }
        }

        let addAction = NSMenuItem(title: "New item", action: #selector(addTopItm), keyEquivalent: "")

        let commentAction = NSMenuItem(
            title: "Add Comment…", action: #selector(commentFromMenu(_:)), keyEquivalent: "")
        commentAction.target = self

        if self.activeItems.count > 0 {
            let menu = NSMenu()

            let addLinkedAction = NSMenuItem(
                title: "New linked item", action: #selector(addNewItemNoCopy), keyEquivalent: "")
            let addLinkedCopyAction = NSMenuItem(
                title: "Linked styled item", action: #selector(addNewItemCopy), keyEquivalent: "")
            let deleteAction = NSMenuItem(
                title: "Delete", action: #selector(removeItmAction), keyEquivalent: "")

            let duplicateAction = NSMenuItem(
                title: "Duplicate", action: #selector(duplicateItem), keyEquivalent: "")

            menu.addItem(addAction)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(addLinkedAction)
            menu.addItem(addLinkedCopyAction)
            menu.addItem(NSMenuItem.separator())
            createStylesMenu(menu)
            createQuickStyleMenu(menu)
            if self.activeItems.count > 1 {
                menu.addItem(NSMenuItem.separator())
                createAlighMenu(menu)
            }
            menu.addItem(NSMenuItem.separator())
            menu.addItem(duplicateAction)

            if self.activeItems.count == 1 {
                menu.addItem(NSMenuItem.separator())
                menu.addItem(
                    NSMenuItem(
                        title: "Attach image", action: #selector(attachImage), keyEquivalent: ""))
                self.createOrderMenu(menu)

                menu.addItem(NSMenuItem.separator())
                let copyHtml = NSMenuItem(title: "Export text as html", action: #selector(copyItemAsHTML(_:)), keyEquivalent: "")
                menu.addItem(copyHtml)

            }
            self.createSelection(menu)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(deleteAction)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(commentAction)
            menu.addItem(NSMenuItem(title: "Copy Link", action: #selector(copyLink(_:)), keyEquivalent: ""))

            return menu
        } else {

            self.pivotPoint = CGPoint(x: self.x, y: self.y)
            // No items selected.
            let menu = NSMenu()

            let addAction = NSMenuItem(title: "New item", action: #selector(addTopItm), keyEquivalent: "")
            menu.addItem(addAction)

            let testLayout = NSMenuItem(title: "Test layout", action: #selector(performSpringLayout), keyEquivalent: "")
            menu.addItem(testLayout)

            menu.addItem(NSMenuItem.separator())
            self.createStylesMenu(menu)
            self.createSelection(menu)
            menu.addItem(NSMenuItem.separator())
            menu.addItem(commentAction)
            menu.addItem(NSMenuItem(title: "Copy Link", action: #selector(copyLink(_:)), keyEquivalent: ""))

            return menu
        }
    }
}
