//
//  Document.swift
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

class Document: NSDocument, IElementModelListener, NSWindowDelegate, @unchecked Sendable {
    static let newDocumentText = "element \"Unnamed diagram\" {\n}\n"

    @MainActor var store: ElementModelStore?

    @MainActor var vc: ViewController?

    /// The tree of a scene document, read in on open; nil for a classic one.
    @MainActor private(set) var sceneTree: Scene.Tree?

    /// What the file held when it was read, as `kindOfModel` classified it. Classic values are chosen per
    /// element, so an edit can make this stale; nothing reads it as a behavior switch.
    @MainActor private(set) var documentKind: DocKind = .diagram

    /// The element models parsed for the classic values of the scene tree, by file, and the element each
    /// drawn node stands for; both die with the tree they were read from.
    @MainActor private var classicModels: [String: ElementModel] = [:]
    @MainActor private var classicElements: [ObjectIdentifier: Element] = [:]
    /// The values of a drawn classic element by node; estimated names the measurer they were built with.
    @MainActor private var classicHooks: [ObjectIdentifier: (estimated: Bool, hook: Scene.ClassicFunc)] = [:]

    /// The text a scene document holds now: every edit goes through it, and a save writes it.
    @MainActor private(set) var sceneText: String?

    /// The number the next element added to a scene gets, as go/editor AddElement counts them.
    @MainActor private var sceneElementCount = 0

    /// The text the last read or save put on disk, so an undo back to it clears the edited mark.
    @MainActor private var savedSceneText: String?

    /// The canonical text of a classic document as the last read or save put it on disk.
    @MainActor private var savedText: String?

    /// A model edit can make a classic element a scene. Its store and model operation stay live for undo.
    @MainActor private var sceneConvertedFromClassic = false
    @MainActor private var convertedModelText: String?
    @MainActor private var convertedElements: [Element]?

    @MainActor private var notifyingModelChange = false

    /// The version of the file the last read or write left on disk; a different one there is another
    /// program's.
    @MainActor private var diskStamp: FileStamp?

    /// The version on disk the poll has asked about: one change is asked about once. Unlike `diskStamp`
    /// it is not the version the document accepted, so a save still asks before it overwrites the file.
    @MainActor private var handledStamp: FileStamp?

    /// Set when the user kept the text of the document over another program's version: an autosave
    /// writes nothing, and a save asks before it overwrites the file, as go/app's `conflict`.
    @MainActor private(set) var conflictOnDisk = false

    /// Set while a close's own save runs after the user agreed to overwrite the file on disk: the save
    /// that follows carries that yes and must not ask again.
    @MainActor private var overwriteApproved = false

    /// Answers a question before the file is read over the text or the text written over the file. A
    /// test decides without a window.
    @MainActor var confirmDiskQuestion: @MainActor (DiskQuestion) -> Bool = DiskQuestion.ask

    /// Why the last reload could not read the file, as go/app's banner; the window shows it.
    @MainActor private(set) var loadMessage: String?

    /// The versions of the files of the scene tree, the mounted ones included, when the tree was last
    /// read, kept or saved; a different one there is a library another program changed.
    @MainActor private var sceneStamps: [String: FileStamp?] = [:]

    /// What the last conversion from or to JSON Canvas left out; the window shows it.
    @MainActor private(set) var sceneCanvasNotes: [String] = []

    /// The workspace root the scene mounts resolve in, kept so an edit loads the same tree.
    @MainActor private var sceneRoot: URL?

    /// How many times a change in a file this document mounts has reloaded its tree; a test counts a
    /// diamond of mounts once per document.
    @MainActor private(set) var importedReloads = 0

    /// Where each row of the scene outline is: the index path of its element among the elements of the
    /// file the tree was loaded for.
    @MainActor private(set) var sceneElementPaths: [ObjectIdentifier: [Int]] = [:]
    /// The rows of the outline by path, for the canvas to find the row of the element it shows.
    @MainActor private var sceneElementsByPath: [[Int]: Element] = [:]

    /// The path of an outline row of a scene; nil for a classic document.
    @MainActor
    func sceneElementPath(of element: Element) -> [Int]? {
        sceneElementPaths[ObjectIdentifier(element)]
    }

    /// The row of the element at a path, as the canvas keeps it; nil when the path is gone.
    @MainActor
    func sceneElement(at path: [Int]) -> Element? {
        sceneElementsByPath[path]
    }

    /// The scene node at a path of elements from the main file: the file itself for an empty path, nil
    /// when the path is gone.
    @MainActor
    func sceneNode(at path: [Int]) -> Scene.Node? {
        guard let main = sceneTree?.main else { return nil }
        if path.isEmpty { return main }
        var nodes = main.elems
        var node: Scene.Node?
        for i in path {
            guard nodes.indices.contains(i) else { return nil }
            node = nodes[i]
            nodes = nodes[i].elems
        }
        return node
    }

    /// The node an outline row names; nil for a classic document or a row the tree no longer holds.
    @MainActor
    func sceneNode(of element: Element) -> Scene.Node? {
        sceneElementPath(of: element).flatMap(sceneNode(at:))
    }

    /// The index path of an element among the elements of its file, as sceneElementPaths keeps them.
    @MainActor
    private func elementPathInFile(_ node: Scene.Node) -> [Int] {
        var path: [Int] = []
        var cur = node
        while cur.kind != .file, let parent = cur.parent {
            guard let i = parent.elems.firstIndex(where: { $0 === cur }) else { break }
            path.insert(i, at: 0)
            cur = parent
        }
        return path
    }

    /// The rows of a scene: one element per row, nested as the file writes them, each with the index path
    /// that tells the canvas which element to show.
    @MainActor
    private func sceneOutline(_ root: Scene.Node?) -> (rows: [Element], paths: [ObjectIdentifier: [Int]], byPath: [[Int]: Element]) {
        var paths: [ObjectIdentifier: [Int]] = [:]
        var byPath: [[Int]: Element] = [:]
        func rows(_ nodes: [Scene.Node], _ path: [Int]) -> [Element] {
            var out: [Element] = []
            for (i, n) in nodes.enumerated() where n.kind == .element {
                let row = Element(name: n.name)
                paths[ObjectIdentifier(row)] = path + [i]
                byPath[path + [i]] = row
                // The content of --from-file is written in that file: the row is the mount, not its screen.
                row.elements = n.mount == nil ? rows(n.elems, path + [i]) : []
                out.append(row)
            }
            return out
        }
        let rows = rows(root?.elems ?? [], [])
        return (rows, paths, byPath)
    }

    /// Keeps the outline rows in step with the tree after an edit: a property edit leaves the elements as
    /// they are, so their rows and the selection stay; a rename takes the new names on the rows; a mount
    /// added or undone makes new rows. keep is the index path of the row an edit left; a move names the
    /// path on each side of the undo, so the selection follows the element rather than the place it left.
    @MainActor
    private func refreshOutlineRows(keep: [Int]?) {
        let (rows, paths, byPath) = sceneOutline(sceneTree?.main)
        if Set(paths.values) == Set(sceneElementPaths.values) {
            var renamed = false
            for (path, name) in byPath.mapValues(\.name) where sceneElementsByPath[path]?.name != name {
                sceneElementsByPath[path]?.name = name
                renamed = true
            }
            // A move between equal names leaves every row path named as before: only keep tells the
            // selection to move.
            if renamed || keep != nil { vc?.reloadOutline(keep: keep) }
            return
        }
        sceneElementPaths = paths
        sceneElementsByPath = byPath
        store?.model.elements = rows
        vc?.reloadOutline(keep: keep)
    }

    override class var autosavesInPlace: Bool {
        return true
    }

    override init() {
        super.init()

        let elementModel = ElementModelFactory().elementModel
        elementModel.modelName = "Unnamed"
        updateStore(elementModel)
    }

    fileprivate func updateStore(_ elementModel: ElementModel) {
        // If we had a previous store, unregister from its listeners first.
        if let old = self.store {
            old.onUpdate.removeAll(where: { ($0 as AnyObject) === (self as AnyObject) })
        }
        // Create a new store and register this Document as its listener.
        self.store = ElementModelStore(elementModel)
        if !(self.store!.onUpdate.contains(where: { ($0 as AnyObject) === (self as AnyObject) })) {
            self.store!.onUpdate.append(self)
        }
    }

    func notifyChanges(_ evt: ModelEvent) {
        notifyingModelChange = true
        defer { notifyingModelChange = false }
        synchronizeClassicScene()
        updateChangeCount(.changeDone)
        vc?.updateWindowTitle()
    }

    override func makeWindowControllers() {
        // Create window programmatically instead of loading it from the storyboard.
        // The layout and controllers are still the same classes (WindowController / ViewController)
        // but instantiated in code so the UI can be managed and changed more easily.
        let contentRect = NSMakeRect(196, 240, 944, 764)
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        style.insert(.fullSizeContentView)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: style,
            backing: .buffered,
            defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 400)

        let windowController = WindowController(window: window)

        // Register the window controller with the document first.
        self.addWindowController(windowController)

        // Instantiate the main content view controller programmatically.
        let contentVC = ViewController()

        // Keep a reference to the view controller and wire things up.
        self.vc = contentVC
        contentVC.document = self
        windowController.window?.delegate = self

        // Set contentViewController after window is registered to avoid zero-size constraint conflicts
        // The view will be properly sized by the window's content rect
        windowController.contentViewController = contentVC

        self.vc?.setElementModel(elementStore: self.store!)
        self.vc?.setSceneTree(sceneTree)

        // Restore saved window position (if any).
        if let uri = self.fileURL?.absoluteString, let window = windowController.window,
            let data = PreferenceConstants.preference.defaults.string(forKey: windowPositionOption + uri)
        {
            let p = TennParser()
            let node = p.parse(data)
            if !p.errors.hasErrors() {
                if let pos = node.getChild(0) {
                    let frame = CGRect(
                        x: CGFloat(pos.getFloat(1) ?? 0), y: CGFloat(pos.getFloat(2) ?? 0), width: CGFloat(pos.getFloat(3) ?? 0),
                        height: CGFloat(pos.getFloat(4) ?? 0))
                    window.setFrame(frame, display: true)
                }
            }
        }

    }

    func saveWindowPosition() {
        if let frame = vc?.view.window?.frame, let uri = self.fileURL?.absoluteString {
            let nde = TennNode.newCommand(
                "pos",
                TennNode.newFloatNode(Double(frame.origin.x)),
                TennNode.newFloatNode(Double(frame.origin.y)),
                TennNode.newFloatNode(Double(frame.size.width)),
                TennNode.newFloatNode(Double(frame.size.height))
            )
            PreferenceConstants.preference.defaults.set(nde.toStr(), forKey: windowPositionOption + uri)
        }
    }
    func windowDidMove(_ notification: Notification) {
        saveWindowPosition()
    }
    func windowDidResize(_ notification: Notification) {
        saveWindowPosition()
    }
    func windowDidExpose(_ notification: Notification) {
        saveWindowPosition()
    }

    override func read(from url: URL, ofType typeName: String) throws {
        // Stamped before the read, as go/app's Load: a write that lands during it is the next poll's.
        let stamp = fileStamp(of: url)

        do {
            var storedValue: String
            var notes: [String] = []
            if JSONCanvas.isCanvas(url.path) {
                let converted = try JSONCanvas.canvasText(path: url.path, data: try Data(contentsOf: url))
                storedValue = converted.text
                notes = converted.notes
            } else {
                storedValue = try String(contentsOf: url, encoding: String.Encoding.utf8)
            }
            setCanvasNotes(notes)

            let now = Date()

            let parser = TennParser()
            let node = parser.parse(storedValue)

            if parser.errors.hasErrors() {
                // The file is read, its text kept out of the document, and the version is asked about but
                // not accepted: the poll waits for the next one and a save still asks.
                setHandledStamp(stamp)
                return
            }

            let elementModel = ElementModel.parseTenn(node: node)

            Swift.debugPrint("Elapsed parse \(Date().timeIntervalSince(now))")

            // The kind reads the parsed model, as go/app does; a scene document then keeps the tree and
            // drops the model, so its file is never treated as a classic diagram.
            let kind = kindOfModel(elementModel)
            if kind != .diagram {
                let openScene = {
                    MainActor.assumeIsolated {
                        self.readScene(url, text: storedValue, kind: kind)
                        self.setDiskStamp(stamp)
                    }
                }
                if Thread.isMainThread {
                    openScene()
                } else {
                    DispatchQueue.main.sync(execute: openScene)
                }
                return
            }

            elementModel.modelName = url.lastPathComponent

            // AppKit may call read() off the main queue (autosave, open-in-place, iCloud).
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self.showClassic(elementModel)
                }
            } else {
                DispatchQueue.main.sync {
                    MainActor.assumeIsolated {
                        self.showClassic(elementModel)
                    }
                }
            }

            self.fileURL = url
            setDiskStamp(stamp)
            setSavedText(elementModel.toTennStr())
            let tellImporters = { MainActor.assumeIsolated { self.notifyImporters() } }
            if Thread.isMainThread {
                tellImporters()
            } else {
                DispatchQueue.main.sync(execute: tellImporters)
            }
        } catch {
            Swift.print("Failed to load file")
        }
    }

    /// Puts a classic document in the window, dropping the scene of a document read before.
    @MainActor private func showClassic(_ elementModel: ElementModel) {
        sceneConvertedFromClassic = false
        convertedModelText = nil
        convertedElements = nil
        documentKind = .diagram
        clearClassicValues()
        sceneTree = nil
        sceneText = nil
        savedSceneText = nil
        sceneRoot = nil
        sceneStamps = [:]
        sceneElementCount = 0
        updateStore(elementModel)
        vc?.setElementModel(elementStore: self.store!)
        vc?.setSceneTree(nil)
    }

    /// Opens a scene document: the tree is kept, the outline stays empty, and the text is what an edit
    /// changes and a save writes.
    @MainActor private func readScene(_ url: URL, text: String, kind: DocKind) {
        sceneConvertedFromClassic = false
        convertedModelText = nil
        convertedElements = nil
        documentKind = kind
        clearClassicValues()
        sceneElementCount = 0
        let root = workspaceRoot(url)
        sceneRoot = root
        sceneText = text
        savedSceneText = text
        savedText = nil
        let loader = sceneLoader(root: root)
        let source = url.resolvingSymlinksInPath().standardizedFileURL
        let rel = relativePath(from: root.resolvingSymlinksInPath().standardizedFileURL, to: source) ?? url.lastPathComponent
        loader.overlay[rel] = text
        do {
            sceneTree = try loader.loadAuto(rel)
        } catch {
            sceneTree = nil
            Swift.print("Failed to load scene \(url.path): \(error)")
        }
        let (rows, paths, byPath) = sceneOutline(sceneTree?.main)
        sceneElementPaths = paths
        sceneElementsByPath = byPath
        let model = ElementModel()
        model.modelName = url.lastPathComponent
        model.elements = rows
        updateStore(model)
        vc?.setElementModel(elementStore: self.store!)
        vc?.setSceneTree(sceneTree)
        self.fileURL = url
        stampScene()
        loadMessage = sceneProblems()
        // Opening and File > Reload both land here: the windows that mount this file read its new text.
        notifyImporters()
    }

    /// Keeps the renderer in step with a classic model edit. Conversion only changes the document's view:
    /// the store and its ComplexUpdateElement stay in place, so undo restores the classic objects too.
    @MainActor
    func synchronizeClassicScene() {
        guard let store, sceneConvertedFromClassic || sceneTree == nil else { return }
        if sceneConvertedFromClassic {
            guard sceneText == convertedModelText else { return }
        }
        let kind = kindOfModel(store.model)
        if kind == .diagram {
            if sceneConvertedFromClassic { hideConvertedScene() }
            return
        }
        let text = store.model.toTennStr()
        guard sceneText != text || sceneTree == nil else { return }
        let root = sceneRoot ?? fileURL.map(workspaceRoot) ?? FileManager.default.temporaryDirectory
        let source = fileURL ?? root.appendingPathComponent("Untitled.tenn")
        let standardizedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let standardizedSource = source.resolvingSymlinksInPath().standardizedFileURL
        let rel = relativePath(from: standardizedRoot, to: standardizedSource) ?? source.lastPathComponent
        let loader = sceneLoader(root: root)
        loader.overlay[rel] = text
        do {
            let tree = try loader.loadAuto(rel)
            showConvertedScene(text, tree, kind, root: root)
        } catch {
            loadMessage = "\(error)"
            vc?.showBanner(loadMessage)
        }
    }

    @MainActor
    private func showConvertedScene(_ text: String, _ tree: Scene.Tree, _ kind: DocKind, root: URL) {
        clearClassicValues()
        let firstConversion = !sceneConvertedFromClassic
        if firstConversion { convertedElements = store?.model.elements }
        sceneConvertedFromClassic = true
        convertedModelText = text
        documentKind = kind
        sceneRoot = root
        sceneText = text
        if firstConversion { savedSceneText = savedText }
        sceneTree = tree
        mapConvertedOutline(tree)
        stampScene()
        vc?.setSceneTree(tree)
    }

    @MainActor
    private func hideConvertedScene() {
        if let convertedElements { store?.model.elements = convertedElements }
        sceneConvertedFromClassic = false
        convertedModelText = nil
        convertedElements = nil
        documentKind = .diagram
        clearClassicValues()
        sceneTree = nil
        sceneText = nil
        savedSceneText = nil
        sceneRoot = nil
        sceneStamps = [:]
        sceneElementPaths = [:]
        sceneElementsByPath = [:]
        vc?.setSceneTree(nil)
    }

    /// Conversion keeps the model's element objects as outline rows; replacing them would orphan the undo.
    @MainActor
    private func mapConvertedOutline(_ tree: Scene.Tree) {
        var paths: [ObjectIdentifier: [Int]] = [:]
        var byPath: [[Int]: Element] = [:]
        func map(_ elements: [Element], _ nodes: [Scene.Node], _ prefix: [Int]) {
            var next = 0
            for (i, node) in nodes.enumerated() where node.kind == .element {
                guard elements.indices.contains(next) else { return }
                let element = elements[next]
                next += 1
                let path = prefix + [i]
                paths[ObjectIdentifier(element)] = path
                byPath[path] = element
                map(element.elements, node.elems, path)
            }
        }
        map(store?.model.elements ?? [], tree.main?.elems ?? [], [])
        sceneElementPaths = paths
        sceneElementsByPath = byPath
    }

    /// What the tree of the scene cannot load, as go/app's sceneErr: the first non-warn diagnostics,
    /// warnings left out; nil when the scene is whole.
    @MainActor
    private func sceneProblems() -> String? {
        let reasons = sceneTree?.diagnostics.filter { !$0.warn }.prefix(5).map(\.message) ?? []
        return reasons.isEmpty ? nil : reasons.joined(separator: "\n")
    }

    /// The values an element reads in its classic profile, as go/app's sceneOptions: its properties come
    /// from the element model, not from the scene scope. Only nodes of the main file get a hook: an element
    /// of a mounted file keeps its own evaluator, as `classic.Hook` gives nil there. An element that is a
    /// scene element gets no hook; a mount is the element `--from-file` of the main file, as in Go, so the
    /// file's items get no values.
    @MainActor
    func classicValues(for node: Scene.Node, measurer: Scene.TextMeasurer) -> Scene.ClassicFunc? {
        guard node.kind == .element, let tree = sceneTree, node.pos.file == tree.main?.pos.file else {
            return nil
        }
        let key = ObjectIdentifier(node)
        if let hit = classicHooks[key], hit.estimated == measurer.estimated { return hit.hook }
        let element: Element
        if let known = classicElements[key] {
            element = known
        } else {
            guard let found = modelElement(for: node) else { return nil }
            classicElements[key] = found
            element = found
        }
        guard !Tenniarb.sceneElement(element) else { return nil }
        let hook = Scene.classicValues(
            element, Scene.classicContext(tree, node, measurer: measurer)(element))
        classicHooks[key] = (measurer.estimated, hook)
        return hook
    }

    /// Forgets the parsed models and hooks of a tree that is gone or changed.
    @MainActor
    private func clearClassicValues() {
        classicModels = [:]
        classicElements = [:]
        classicHooks = [:]
    }

    /// The element model of file, parsed once per tree.
    @MainActor
    private func classicModel(of file: String) -> ElementModel? {
        if let known = classicModels[file] { return known }
        guard let tree = sceneTree, let text = tree.source(file) else { return nil }
        let parser = TennParser()
        let node = parser.parse(text)
        guard !parser.errors.hasErrors() else { return nil }
        let model = ElementModel.parseTenn(node: node)
        classicModels[file] = model
        return model
    }

    /// The model element a drawn node stands for: the ancestors of the node pick the child by written name
    /// and repeat, without a dotted path to split. A mount pairs with its own `--from-file` element, as Go's
    /// mount pass does, not with the root of the mounted file.
    @MainActor
    private func modelElement(for node: Scene.Node) -> Element? {
        guard let model = classicModel(of: node.pos.file) else { return nil }
        var segments: [String] = []
        var current = node
        while current.kind != .file {
            guard let parent = current.parent else { return nil }
            segments.append(CommentPaths.nameSegment(current, among: parent.elems))
            current = parent
        }
        return classicElement(model, segments.reversed(), byKey: false)
    }

    /// Mounts a library file as an element at the end of the document, as Go's Element > Add Library
    /// does: the path is relative to the document, the name is the stem or the next free one, one undo step.
    @MainActor
    func addLibrary(at url: URL) throws {
        guard let text = sceneText, let tree = sceneTree, let root = sceneRoot, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        let rootURL = root.resolvingSymlinksInPath().standardizedFileURL
        guard isInside(target, rootURL) else {
            throw SceneEditError(
                message:
                    "\(url.lastPathComponent) is outside the workspace root \(rootURL.path): move it into the folder of the document, then add it again"
            )
        }
        let base = (fileURL?.deletingLastPathComponent() ?? rootURL).resolvingSymlinksInPath().standardizedFileURL
        guard let rel = relativePath(from: base, to: target) else {
            throw SceneEditError(message: "cannot mount \(url.lastPathComponent) from this document")
        }
        guard rel != "." else {
            throw SceneEditError(message: "the document cannot mount itself as a library")
        }
        var name = target.deletingPathExtension().lastPathComponent
        if name.isEmpty {
            name = "library"
        }
        let taken = Set(tree.main?.elems.map(\.name) ?? [])
        let first = name
        var i = 2
        while taken.contains(name) {
            name = "\(first) \(i)"
            i += 1
        }
        let cmd =
            "element " + TennNode.newStrNode(name).toStr(0, false) + " --from-file "
            + TennNode.newStrNode(rel).toStr(0, false)
        let bytes = Array(text.utf8)
        let prefix = bytes.last == 0x0A ? "" : "\n"
        try applySceneEdit(
            Scene.TextEdit(start: bytes.count, end: bytes.count, new: prefix + cmd + "\n"), in: main.pos.file)
    }

    /// Element > New element of a scene document: `element "Unnamed element: N" { }` goes at the end of
    /// parent, or of the file when it is nil, as go/editor AddElement writes it, one undo step. Answers
    /// the path of the new element.
    @MainActor
    @discardableResult
    func addSceneElement(under parent: Scene.Node?) throws -> [Int] {
        guard let text = sceneText, let tree = sceneTree, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        if let parent {
            try checkMainFile(parent, main)
            guard parent.kind == .element else {
                throw SceneEditError(message: "a new element can go only into an element or the file")
            }
            guard parent.mount == nil else {
                throw SceneEditError(message: "\(parent.mount?.pos.file ?? parent.from) is a mounted file: open it to edit it")
            }
        }
        let name = "Unnamed element: \(sceneElementCount)"
        sceneElementCount += 1
        let cmd = "element " + TennNode.newStrNode(name).toStr(0, false) + " { }"
        let parentPath = parent.map(elementPathInFile) ?? []
        let index = (parent ?? main).elems.count
        let path = parentPath + [index]
        try applySceneEdit(insertEdit(text, parent ?? main, cmd), in: main.pos.file, keep: path)
        return path
    }

    /// Edit > Add of a scene document: `item <kind> { body }` goes at the end of node, one undo step. A
    /// child of the element starts from pos; a child of an item or a use takes no place of its own.
    @MainActor
    @discardableResult
    func insertSceneItem(_ kind: String, body: String, into node: Scene.Node, spot: (x: Double, y: Double)? = nil) throws -> Int {
        guard let text = sceneText, let tree = sceneTree, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        try checkMainFile(node, main)
        // A mount element has the main file as its pos.file, so checkMainFile passes: its content is the
        // mounted file, and the window of this document has no undo for it.
        guard node.mount == nil else {
            throw SceneEditError(message: "\(node.mount?.pos.file ?? node.from) is a mounted file: open it to edit it")
        }
        guard node.kind == .element || node.kind == .item || node.kind == .use else {
            throw SceneEditError(message: "a new item can go only into an element, an item or a use")
        }
        let name = freeName(node, kind)
        let head = commandText("item", name)
        var inner = body
        if node.kind == .element, let spot {
            inner = commandText("pos", numText(spot.x), numText(spot.y)) + "; " + body
        }
        let cmd = head + " { " + inner + " }"
        let edit = insertEdit(text, node, cmd)
        guard let at = byteOffset(of: head, in: edit.new) else {
            throw SceneEditError(message: "cannot find the item in \(cmd)")
        }
        try applySceneEdit(edit, in: main.pos.file)
        return edit.start + at
    }

    /// Element > Delete of a scene document: removes the element with the children and items it wrote, as
    /// one undo step, and answers the path of its parent row; nil when it was at the top of the file.
    @MainActor
    @discardableResult
    func deleteSceneElement(_ node: Scene.Node) throws -> [Int]? {
        guard let text = sceneText, let tree = sceneTree, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        try checkMainFile(node, main)
        guard node.kind == .element, let parent = node.parent else {
            throw SceneEditError(message: "the file itself cannot be deleted")
        }
        let parentPath = parent.kind == .element ? elementPathInFile(parent) : nil
        try applySceneEdit(deleteEdit(text, node), in: main.pos.file)
        return parentPath
    }

    /// Element > Duplicate of a scene document: the text of the element, with the children and items it
    /// wrote, goes at the end of its parent as Go's DuplicateElement adds a Clone, one undo step. The copy
    /// keeps the name, as Clone does. Answers the path of the copy.
    @MainActor
    @discardableResult
    func duplicateSceneElement(_ node: Scene.Node) throws -> [Int] {
        guard let text = sceneText, let tree = sceneTree, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        try checkMainFile(node, main)
        guard node.kind == .element, let parent = node.parent else {
            throw SceneEditError(message: "the file itself cannot be duplicated")
        }
        guard parent.mount == nil else {
            throw SceneEditError(message: "\(parent.mount?.pos.file ?? parent.from) is a mounted file: open it to edit it")
        }
        let bytes = Array(text.utf8)
        guard node.range.start >= 0, node.range.start < node.range.end, node.range.end <= bytes.count else {
            throw SceneEditError(message: "the element has no text to copy")
        }
        let cmd = String(decoding: bytes[node.range.start..<node.range.end], as: UTF8.self)
        let parentPath = parent.kind == .file ? [] : elementPathInFile(parent)
        let index = parent.elems.count
        let path = parentPath + [index]
        try applySceneEdit(insertEdit(text, parent, cmd), in: main.pos.file, keep: path)
        return path
    }

    /// Element > Move Up/Down of a scene document: the element changes places with the sibling delta
    /// places away among the elements of its parent, one undo step. Answers its new path; nil when it has
    /// no such sibling.
    @MainActor
    func moveSceneElement(_ node: Scene.Node, by delta: Int) throws -> [Int]? {
        guard let text = sceneText, let tree = sceneTree, let main = tree.main else {
            throw SceneEditError(message: "the document is not a scene")
        }
        try checkMainFile(node, main)
        guard node.kind == .element, let parent = node.parent,
            let i = parent.elems.firstIndex(where: { $0 === node }),
            let moved = moveElementEdit(text, node, delta)
        else {
            return nil
        }
        let parentPath = parent.kind == .file ? [] : elementPathInFile(parent)
        try applySceneEdit(
            moved, in: main.pos.file, keep: parentPath + [i + delta], undoKeep: parentPath + [i])
        return parentPath + [i + delta]
    }

    /// Refuses a node written in a mounted file: this window has no undo for that file.
    @MainActor
    private func checkMainFile(_ node: Scene.Node, _ main: Scene.Node) throws {
        guard node.pos.file == main.pos.file else {
            throw SceneEditError(message: "\(node.pos.file) is a mounted file: open it to edit it")
        }
    }

    /// The files the document mounts with --from-file, each once: the alias a use names and the file.
    @MainActor
    func libraries() -> [(lib: String, file: String)] {
        guard let f = sceneTree?.main else { return [] }
        var out: [(lib: String, file: String)] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ n: Scene.Node) {
            for c in n.elems {
                if let m = c.mount, seen.insert(ObjectIdentifier(m)).inserted {
                    out.append((c.key, m.pos.file))
                }
                walk(c)
            }
        }
        walk(f)
        return out
    }

    /// The files the tree mounts, nested mounts included, as slash paths from the workspace root; the
    /// tree holds every file it loaded, so a library mounted through another file is here too.
    @MainActor
    func mountedFiles() -> [String] {
        guard let tree = sceneTree else { return [] }
        let main = tree.main?.pos.file
        return tree.order.map(\.pos.file).filter { $0 != main }
    }

    /// What File > Open Library offers: every mounted file with the alias of its first mount and its
    /// absolute URL.
    @MainActor
    func mountedLibraries() -> [(lib: String, file: String, url: URL)] {
        guard let root = sceneRoot else { return [] }
        var aliases: [String: String] = [:]
        for l in libraries() where aliases[l.file] == nil {
            aliases[l.file] = l.lib
        }
        return mountedFiles().map { file in
            (aliases[file] ?? (file as NSString).deletingPathExtension, file, root.appendingPathComponent(file))
        }
    }

    /// What the mounted libraries offer for the query, then what the document itself reuses, grouped
    /// by the branch they are defined in (go/app/outline_scene.go components).
    @MainActor
    func components(_ q: String, limit: Int) -> [Scene.Component] {
        guard let tree = sceneTree else { return [] }
        var out: [Scene.Component] = []
        for r in libraries() {
            guard let n = tree.file(r.file) else { continue }
            out += sceneComponents(alias: r.lib, root: n, q: q, limit: limit - out.count)
        }
        return byGroup(out + ownComponents(q, limit: limit - out.count))
    }

    /// The nodes the document's own use statements target: a path from the root names them wherever
    /// the insertion goes. A node the file never uses is not offered.
    @MainActor
    func ownComponents(_ q: String, limit: Int) -> [Scene.Component] {
        guard let tree = sceneTree, let f = tree.main, limit > 0 else { return [] }
        var seen = Set<ObjectIdentifier>()
        var nodes: [Scene.Node] = []
        func walk(_ n: Scene.Node) {
            for k in sceneNodes(n) {
                if k.mount != nil {
                    continue
                }
                guard k.kind == .use else {
                    walk(k)
                    continue
                }
                guard let parent = k.parent, let target = try? tree.resolve(parent, k.path) else { continue }
                guard !seen.contains(ObjectIdentifier(target)), target.pos.file == f.pos.file else { continue }
                guard usePath("", target) != nil, !target.name.isEmpty else { continue }
                seen.insert(ObjectIdentifier(target))
                nodes.append(target)
            }
        }
        walk(f)
        let root = commonAncestor(nodes)
        let query = q.lowercased()
        var out: [Scene.Component] = []
        for n in nodes {
            if !query.isEmpty && !n.name.lowercased().contains(query) && !n.key.lowercased().contains(query) {
                continue
            }
            guard let p = usePath("", n) else { continue }
            out.append(Scene.Component(path: p, name: n.name, group: branchOf(root, n), node: n))
            if out.count >= limit {
                break
            }
        }
        return out
    }

    /// Writes `use <path> as <name>` into node, in slot, or on the canvas at spot when node is nil.
    /// The command is written in the file that holds the target, so a node of a mounted file lands in
    /// its own text and goes to its open window. Answers the byte offset of the use in that text.
    @MainActor
    func insertComponent(
        path: String, name: String, into node: Scene.Node?, slot: String, canvas: Scene.Node,
        spot: (x: Double, y: Double)
    ) throws -> Int {
        guard let text = sceneText, let tree = sceneTree else {
            throw SceneEditError(message: "the document is not a scene")
        }
        let target = node ?? canvas
        let file = (target.mount ?? target).pos.file
        let source: String
        if file == tree.main?.pos.file {
            source = text
        } else if let mounted = tree.source(file) {
            source = mounted
        } else {
            throw SceneEditError(message: "\(file) is not a file of this document")
        }
        let useName = freeName(target, name)
        var use = commandText("use", path, "as", useName)
        var cmd = slotCommand(slot, use)
        if node == nil {
            use += " { " + commandText("pos", numText(spot.x), numText(spot.y)) + " }"
            cmd = use
        }
        let edit = insertEdit(source, target, cmd)
        guard let at = byteOffset(of: use, in: edit.new) else {
            throw SceneEditError(message: "cannot find the use in \(cmd)")
        }
        try applySceneEdit(edit, in: file)
        return edit.start + at
    }

    /// The byte offset of needle in text; nil when text does not hold it.
    private func byteOffset(of needle: String, in text: String) -> Int? {
        let hay = Array(text.utf8)
        let pin = Array(needle.utf8)
        guard !pin.isEmpty, hay.count >= pin.count else { return nil }
        for i in 0...(hay.count - pin.count) where Array(hay[i..<i + pin.count]) == pin {
            return i
        }
        return nil
    }

    /// Whether target is root or under it, both resolved.
    private func isInside(_ target: URL, _ root: URL) -> Bool {
        target.path == root.path || target.path.hasPrefix(root.path + "/")
    }

    /// The path of target from base as a slash path, the way filepath.Rel writes it; nil when the two are
    /// on different volumes.
    private func relativePath(from base: URL, to target: URL) -> String? {
        let a = base.pathComponents
        let b = target.pathComponents
        var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        var parts = Array(repeating: "..", count: a.count - i)
        parts += b[i...]
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }

    /// Applies one text edit of a scene document: the edited text is loaded again before it is kept, and
    /// an edit that does not parse or that adds an error is dropped whole, so a save never writes a
    /// broken file. An edit of a mounted file goes to the window that owns it.
    ///
    /// file is the file the offsets are in, as go/app's fileOf/ownFileOf choose it.
    @MainActor
    func applySceneEdit(_ edit: Scene.TextEdit, in file: String, keep: [Int]? = nil, undoKeep: [Int]? = nil) throws {
        try applySceneEdits([edit], in: file, keep: keep, undoKeep: undoKeep)
    }

    /// Applies edits of one file as one undo step. A list from setShadowsEdit addresses one text, so its
    /// edits come last-to-first and each one leaves the range of the next valid. A mounted file is
    /// edited in the window that owns it, as go/app's applyFileText: the step belongs to that window.
    @MainActor
    func applySceneEdits(
        _ edits: [Scene.TextEdit], in file: String, keep: [Int]? = nil, undoKeep: [Int]? = nil
    ) throws {
        guard let text = sceneText, let tree = sceneTree, let root = sceneRoot else {
            throw SceneEditError(message: "the document is not a scene")
        }
        guard let main = tree.main?.pos.file else {
            throw SceneEditError(message: "\(file) is a mounted file: open it to edit it")
        }
        guard file == main else {
            guard tree.file(file) != nil else {
                throw SceneEditError(message: "\(file) is not a file of this document")
            }
            try applyMountedSceneEdits(edits, in: file)
            return
        }
        var bytes = Array(text.utf8)
        var limit = bytes.count
        for edit in edits {
            guard edit.start >= 0, edit.start <= edit.end, edit.end <= bytes.count else {
                throw SceneEditError(message: "range \(edit.start)..\(edit.end) is outside the text of \(bytes.count) bytes")
            }
            guard edit.end <= limit else {
                throw SceneEditError(
                    message:
                        "edits overlap at \(edit.start)..\(edit.end): run them from the end of the text, without covering another edit"
                )
            }
            bytes.replaceSubrange(edit.start..<edit.end, with: edit.new.utf8)
            limit = edit.start
        }
        let after = String(decoding: bytes, as: UTF8.self)
        let loader = sceneLoader(root: root)
        loader.overlay[main] = after
        let next: Scene.Tree
        do {
            next = try loader.loadAuto(main)
        } catch {
            throw SceneEditError(message: "not applied: \(error)")
        }
        if next.fatalCount > tree.fatalCount {
            let first = next.diagnostics.first { !$0.warn }?.message ?? "the scene does not load"
            throw SceneEditError(message: "not applied: \(first)")
        }
        keepScene(after, next, keep: keep)
        // The undo keeps the text, not the tree: a scene tree is tens of megabytes, and the old text
        // loads again as it did before the edit.
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated { doc.restoreScene(text, keep: undoKeep, redoKeep: keep) }
        }
        undoManager?.setActionName("Edit text")
        updateChangeCount(.changeDone)
        notifyImporters()
    }

    /// Applies edits of a mounted file in the window that owns it, as go/app's applyLibText: its text,
    /// its undo step, and this tree reads the result. A built-in library has no file to write.
    @MainActor
    private func applyMountedSceneEdits(_ edits: [Scene.TextEdit], in file: String) throws {
        guard !isLibraryMount(file) else {
            throw SceneEditError(
                message:
                    "\((file as NSString).lastPathComponent) is a library of Tenniarb, not a file of the workspace: read-only"
            )
        }
        guard let url = workspaceURL(of: file) else {
            throw SceneEditError(
                message: "\(file) is outside the workspace root \(sceneRoot?.path ?? ""): open it to edit it")
        }
        guard let owner = openOwner(of: url) else {
            throw SceneEditError(message: "\(file) is a mounted file: open it to edit it")
        }
        guard let ownerText = owner.sceneText else {
            throw SceneEditError(
                message: "\(file) is open as a classic diagram: a scene node is edited in a scene document")
        }
        guard let ownerMain = owner.sceneTree?.main?.pos.file else {
            throw SceneEditError(message: "\(file) is open without a scene tree: reload it to edit it")
        }
        guard sceneTree?.source(file) == ownerText else {
            throw SceneEditError(message: "\(file) changed in its window: the mounted node is stale")
        }
        try owner.applySceneEdits(edits, in: ownerMain)
        // The owner's edit reloads the documents that mount it through notifyImporters; a master the
        // controller does not hold is read here.
        if sceneTree?.source(file) != owner.sceneText {
            reloadImportedScene()
        }
    }

    /// Puts the text and the tree of a scene in the document and in its window. The canvas sees the new
    /// tree first, so a path an edit left behind is replaced before the outline picks its row.
    @MainActor
    private func keepScene(_ text: String, _ tree: Scene.Tree, keep: [Int]? = nil) {
        clearClassicValues()
        if sceneConvertedFromClassic, text == convertedModelText, let convertedElements {
            store?.model.elements = convertedElements
            mapConvertedOutline(tree)
        }
        sceneText = text
        sceneTree = tree
        stampScene()
        vc?.setSceneTree(tree)
        refreshOutlineRows(keep: keep)
        syncSceneEdited()
    }

    /// Reads the tree again in every open document that mounts this file, as go/app's docChanged. A
    /// document mounts its files transitively, so the loop sees a diamond once and a cycle ends: the
    /// reload itself does not notify. The changed document is read already: the callers keep its text.
    @MainActor
    private func notifyImporters() {
        guard let url = fileURL else { return }
        for case let other as Document in NSDocumentController.shared.documents where other !== self {
            guard other.imports(url) else { continue }
            other.reloadImportedScene()
        }
    }

    /// Reads the tree again after a file it mounts changed in another window, as go/app's sceneReload:
    /// the document's own text, edited mark and undo stay as they were. It does not notify in turn.
    @MainActor
    private func reloadImportedScene() {
        guard let text = sceneText, let root = sceneRoot, let main = sceneTree?.main?.pos.file else { return }
        let loader = sceneLoader(root: root)
        loader.overlay[main] = text
        let tree: Scene.Tree
        do {
            tree = try loader.loadAuto(main)
        } catch {
            loadMessage = "\(error)"
            vc?.showBanner(loadMessage)
            return
        }
        keepScene(text, tree)
        importedReloads += 1
        loadMessage = sceneProblems()
        vc?.showBanner(loadMessage)
    }

    /// Whether the tree of this document reads the file at url from the workspace, as go/app's imports.
    @MainActor
    private func imports(_ url: URL) -> Bool {
        guard let root = sceneRoot else { return false }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        guard let rel = relPath(of: target, under: base) else { return false }
        return mountedFiles().contains(rel)
    }

    /// The loader the document reads its scene with: the text of every open document under root stands
    /// in for its file, as go/app's othersText, so a screen shows a library as it is being edited.
    @MainActor
    private func sceneLoader(root: URL) -> SceneLoader {
        let loader = SceneLoader(root: root)
        loader.overlay = openFileTexts(under: root)
        return loader
    }

    /// The text of every open scene document under root, by slash path, as go/app's othersText.
    @MainActor
    func openFileTexts(under root: URL) -> [String: String] {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        var out: [String: String] = [:]
        for case let doc as Document in NSDocumentController.shared.documents where doc !== self {
            guard let url = doc.fileURL, let text = doc.sceneText else { continue }
            let target = url.resolvingSymlinksInPath().standardizedFileURL
            guard let rel = relPath(of: target, under: base) else { continue }
            out[rel] = text
        }
        return out
    }

    /// The slash path of target under base; nil when target is outside base.
    private func relPath(of target: URL, under base: URL) -> String? {
        guard isInside(target, base) else { return nil }
        return relativePath(from: base, to: target)
    }

    /// The file of the workspace a slash path of the tree names; nil when it leaves the root.
    @MainActor
    private func workspaceURL(of file: String) -> URL? {
        guard let root = sceneRoot else { return nil }
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let target = base.appendingPathComponent(file).resolvingSymlinksInPath().standardizedFileURL
        return isInside(target, base) ? target : nil
    }

    /// The open scene document whose file is url, as go/app's peerOf: nil when no window has it. A file
    /// registered twice prefers a document that holds a scene tree.
    @MainActor
    private func openOwner(of url: URL) -> Document? {
        let target = url.resolvingSymlinksInPath().standardizedFileURL
        var first: Document?
        for case let doc as Document in NSDocumentController.shared.documents where doc !== self {
            guard let docURL = doc.fileURL?.resolvingSymlinksInPath().standardizedFileURL else { continue }
            guard docURL.path == target.path else { continue }
            if doc.sceneTree != nil { return doc }
            if first == nil { first = doc }
        }
        return first
    }

    /// Whether a window holds file of this workspace, as the owner of a routed edit.
    @MainActor
    func hasOpenOwner(of file: String) -> Bool {
        guard let url = workspaceURL(of: file) else { return false }
        return openOwner(of: url) != nil
    }

    /// Whether file is where a `tenniarb-library://` mount puts its text: that lies outside the
    /// workspace, so no window of the workspace may write it.
    private func isLibraryMount(_ file: String) -> Bool {
        sceneTree?.libraryMounts.contains(file) == true
    }

    /// Puts back the text an undo returns to, and makes the undo that comes next its redo.
    @MainActor
    private func restoreScene(_ text: String, keep: [Int]? = nil, redoKeep: [Int]? = nil) {
        guard let tree = sceneTree, let root = sceneRoot, let main = tree.main?.pos.file, let current = sceneText else {
            return
        }
        let loader = sceneLoader(root: root)
        loader.overlay[main] = text
        guard let next = try? loader.loadAuto(main) else { return }
        keepScene(text, next, keep: keep)
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated { doc.restoreScene(current, keep: redoKeep, redoKeep: keep) }
        }
        undoManager?.setActionName("Edit text")
        notifyImporters()
    }

    /// Keeps the edited mark and the title in step with the text, so an undo back to the saved text
    /// clears them without a second count of the changes.
    @MainActor
    private func syncSceneEdited() {
        store?.modified = sceneText != savedSceneText
        vc?.updateWindowTitle()
    }

    /// Keeps the notes of a JSON Canvas conversion for the window; read and write may run off the
    /// main queue.
    private func setCanvasNotes(_ notes: [String]) {
        let work = { MainActor.assumeIsolated { self.sceneCanvasNotes = notes } }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    /// Keeps the stamp of the file version just read or written; read and write may run off the main queue.
    nonisolated private func setDiskStamp(_ stamp: FileStamp?) {
        let work = { MainActor.assumeIsolated { self.knowVersion(stamp) } }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    /// Keeps the version of the file a read could not use, so the poll asks about it once; read may run
    /// off the main queue. It stays unseen: a save asks before it overwrites that file.
    nonisolated private func setHandledStamp(_ stamp: FileStamp?) {
        let work = { MainActor.assumeIsolated { self.handledStamp = stamp } }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    /// The version on disk is the one the document knows again, so a conflict is over.
    @MainActor
    private func knowVersion(_ stamp: FileStamp?) {
        diskStamp = stamp
        handledStamp = nil
        conflictOnDisk = false
    }

    /// Stamps every file of the tree: a load, an edit or a save makes the text of the mounted files
    /// what the document shows now.
    @MainActor
    /// Takes the stamps of the files the tree was loaded from. A save that did not relayout the mounts
    /// leaves theirs alone, so a library changed before the save is still read by the poll.
    private func stampScene(includeMounts: Bool = true) {
        guard let tree = sceneTree, let root = sceneRoot else {
            sceneStamps = [:]
            return
        }
        var next: [String: FileStamp?] = includeMounts ? [:] : sceneStamps
        for n in tree.order where includeMounts || n.pos.file == tree.main?.pos.file {
            next[n.pos.file] = fileStamp(of: root.appendingPathComponent(n.pos.file))
        }
        sceneStamps = next
    }

    /// The main-queue hop for a save, which AppKit may run off the main queue.
    nonisolated private func refreshSceneStamps() {
        let work = { MainActor.assumeIsolated { self.stampScene(includeMounts: false) } }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    /// Keeps the canonical classic text of the version just read or written.
    nonisolated private func setSavedText(_ text: String?) {
        let work = { MainActor.assumeIsolated { self.savedText = text } }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
    }

    override var isDocumentEdited: Bool {
        get {
            flushPropertiesDraft()
            if vc?.textViewDelegate?.hasInvalidDocumentDraft == true { return true }
            if let sceneText {
                if !sceneConvertedFromClassic, store?.modified == true { return true }
                return sceneText != savedSceneText
            }
            if let store, let savedText { return store.model.toTennStr() != savedText }
            return store?.modified ?? true
        }
    }

    /// Whether the file on disk is not the version this document last read or wrote. A version only asked
    /// about does not count: a save still asks before it overwrites the file. A file that cannot be
    /// stat-ed (an editor replacing it) is not a change, as go/app's Watcher.Poll.
    @MainActor
    func diskChanged() -> Bool {
        if conflictOnDisk { return true }
        guard let url = fileURL, let known = diskStamp, let now = fileStamp(of: url) else { return false }
        return now != known
    }

    /// The version on disk the poll has not asked about yet; nil when it has, or when it is accepted.
    @MainActor
    private func unseenStamp() -> FileStamp? {
        guard let url = fileURL, let known = handledStamp ?? diskStamp, let now = fileStamp(of: url) else {
            return nil
        }
        return now == known ? nil : now
    }

    /// Whether a file the tree mounts changed on disk since the last read, edit or save. A stat error is
    /// not a change, as for the main file.
    @MainActor
    func mountedFileChanged() -> Bool {
        guard let root = sceneRoot else { return false }
        let main = sceneTree?.main?.pos.file
        for (file, known) in sceneStamps where file != main {
            guard let now = fileStamp(of: root.appendingPathComponent(file)) else { continue }
            if now != known { return true }
        }
        return false
    }

    /// Loads the scene again after a file it mounts changed, as go/app's sceneReload: the tree is read
    /// with the text the document holds over its own file, so the main file on disk is not read here and
    /// its version stays unseen. A scene that does not load keeps the tree it has and shows the reason.
    @MainActor
    private func reloadScene() {
        guard let text = sceneText, let root = sceneRoot, let main = sceneTree?.main?.pos.file else { return }
        let loader = sceneLoader(root: root)
        loader.overlay[main] = text
        let tree: Scene.Tree
        do {
            tree = try loader.loadAuto(main)
        } catch {
            loadMessage = "\(error)"
            vc?.showBanner(loadMessage)
            // The library version is seen, so the next poll reaches the main file's own change.
            stampScene()
            return
        }
        // The checked tree goes in as it is: a second load could see another library version.
        keepScene(text, tree)
        loadMessage = sceneProblems()
        vc?.showBanner(loadMessage)
        updateChangeCount(.changeCleared)
        syncSceneEdited()
        notifyImporters()
    }

    /// Why the file at url does not load as this document, as go/app's Load; nil when it reads. The
    /// text is read and parsed before the document changes, so a broken version cannot drop the open one.
    @MainActor
    private func loadProblem(of url: URL) -> String? {
        let text: String
        do {
            if JSONCanvas.isCanvas(url.path) {
                text = try JSONCanvas.canvasText(path: url.path, data: try Data(contentsOf: url)).text
            } else {
                text = try String(contentsOf: url, encoding: .utf8)
            }
        } catch {
            return error.localizedDescription
        }
        let parser = TennParser()
        _ = parser.parse(text)
        if parser.errors.hasErrors() {
            // go/app's errorText: the first errors as the parser reports them.
            var lines: [String] = []
            for (i, e) in parser.errors.errors.enumerated() {
                if i == 5 {
                    lines.append("...")
                    break
                }
                lines.append("\(e.line):\(e.col): \(e.message)")
            }
            return lines.joined(separator: "\n")
        }
        if isClassicDiagram {
            return nil
        }
        guard let root = sceneRoot, let main = sceneTree?.main?.pos.file else { return nil }
        let loader = SceneLoader(root: root)
        loader.overlay = [main: text]
        do {
            _ = try loader.loadAuto(main)
        } catch {
            return "\(error)"
        }
        return nil
    }

    /// Reads the file again, dropping the unsaved text: the reload paths have asked, or nothing was lost.
    /// A version that does not load leaves the text, the undo and the conflict alone and shows its error,
    /// as go/app's reload; its stamp is handled, so the poll waits for the next version.
    @MainActor
    private func reloadFile(_ url: URL) {
        if let problem = loadProblem(of: url) {
            loadMessage = problem
            vc?.showBanner(problem)
            handledStamp = fileStamp(of: url)
            return
        }
        // shortcut: the file is read and loaded twice, once to check and once by revert, so a write
        // between the two lands in read() unchallenged. Upgrade to one load that applies the checked
        // tree when a reload has to be atomic.
        do {
            try revert(toContentsOf: url, ofType: fileType ?? "")
            loadMessage = sceneProblems()
            vc?.showBanner(loadMessage)
            // go/app's reload starts a new session: an undo of dropped edits means nothing on this text.
            undoManager?.removeAllActions()
            vc?.updateWindowTitle()
        } catch {
            loadMessage = error.localizedDescription
            vc?.showBanner(loadMessage)
            handledStamp = fileStamp(of: url)
        }
    }

    /// Follows another program's changes: an unedited document reads the file again, a changed library
    /// reloads the whole scene, an edited document is asked before its text is dropped.
    @MainActor
    func pollExternalChanges() {
        guard let url = fileURL else { return }
        if sceneTree != nil, mountedFileChanged(), !hasUnautosavedChanges {
            reloadScene()
            return
        }
        guard let seen = unseenStamp() else { return }
        let dirty = hasUnautosavedChanges
        switch DiskQuestion.poll(edited: dirty, name: url.lastPathComponent) {
        case .read:
            reloadFile(url)
        case .ask(let question):
            if confirmDiskQuestion(question) {
                reloadFile(url)
            } else {
                conflictOnDisk = true
                handledStamp = seen
            }
        }
    }

    /// File > Reload: reads the file again, asking first when it would drop edits, as go/app's reloadCommand.
    @objc func reloadDocument(_ sender: Any?) {
        guard let url = fileURL else { return }
        if case .ask(let question) = DiskQuestion.command(edited: hasUnautosavedChanges),
            !confirmDiskQuestion(question)
        {
            return
        }
        reloadFile(url)
    }

    /// File > Reload is for a document that has a file, as go/app's reloadCommand.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(reloadDocument(_:)) { return fileURL != nil }
        return super.validateUserInterfaceItem(item)
    }

    /// The text a stopped run keeps: the scene text, or the classic model written as .tenn.
    @MainActor
    func snapshotText() -> String? {
        sceneText ?? store?.model.toTennStr()
    }

    /// Whether the document is a classic diagram: it has neither scene text nor a scene tree. A scene
    /// whose tree failed to load keeps its text, so it is not classic.
    @MainActor
    var isClassicDiagram: Bool { sceneText == nil && sceneTree == nil }

    /// Puts a kept text back as an unsaved draft, one undo step back to what the document held.
    /// Nothing changes when the text does not load.
    @MainActor
    func restoreDraft(_ text: String) throws {
        if let tree = sceneTree {
            guard let root = sceneRoot, let main = tree.main?.pos.file else {
                throw SceneEditError(message: "the document is not a scene")
            }
            let loader = sceneLoader(root: root)
            loader.overlay[main] = text
            let next: Scene.Tree
            do {
                next = try loader.loadAuto(main)
            } catch {
                throw SceneEditError(message: "not restored: \(error)")
            }
            if next.fatalCount > tree.fatalCount {
                let first = next.diagnostics.first { !$0.warn }?.message ?? "the scene does not load"
                throw SceneEditError(message: "not restored: \(first)")
            }
            let before = sceneText
            keepScene(text, next, keep: nil)
            undoManager?.registerUndo(withTarget: self) { doc in
                MainActor.assumeIsolated {
                    if let before { doc.restoreScene(before) }
                }
            }
            undoManager?.setActionName("Restore unsaved changes")
            updateChangeCount(.changeDone)
            notifyImporters()
            return
        }
        guard let model = classicModel(text) else {
            throw SceneEditError(message: "not restored: the text does not parse")
        }
        let before = store?.model.toTennStr()
        showClassic(model)
        store?.modified = text != savedText
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                if let before { doc.restoreClassicDraft(before) }
            }
        }
        undoManager?.setActionName("Restore unsaved changes")
        updateChangeCount(.changeDone)
        vc?.updateWindowTitle()
        notifyImporters()
    }

    /// Applies one edit of a classic document, as compare mode reverts a node: the printed text is read
    /// back as a model and its content swapped in place as one undo step; a broken text changes nothing.
    @MainActor
    func applyClassicTextEdit(_ edit: Scene.TextEdit) throws {
        guard isClassicDiagram, let store else {
            throw SceneEditError(message: "the document is not a classic diagram")
        }
        let text = store.model.toTennStr()
        var bytes = Array(text.utf8)
        guard edit.start >= 0, edit.start <= edit.end, edit.end <= bytes.count else {
            throw SceneEditError(message: "range \(edit.start)..\(edit.end) is outside the text of \(bytes.count) bytes")
        }
        bytes.replaceSubrange(edit.start..<edit.end, with: edit.new.utf8)
        let after = String(decoding: bytes, as: UTF8.self)
        guard let model = classicModel(after) else {
            throw SceneEditError(message: "not applied: the text does not parse")
        }
        let view = vc?.captureClassicView()
        store.replaceContent(
            with: model, undoManager: undoManager,
            refresh: { [weak self] in
                guard let self, let view else { return }
                self.undoManager?.setActionName("Edit text")
                self.vc?.restoreClassicView(view)
            })
        undoManager?.setActionName("Edit text")
        notifyImporters()
    }

    /// Parses a classic document's text; nil when it does not parse.
    @MainActor
    private func classicModel(_ text: String) -> ElementModel? {
        let parser = TennParser()
        let node = parser.parse(text)
        guard !parser.errors.hasErrors() else { return nil }
        let model = ElementModel.parseTenn(node: node)
        model.modelName = store?.model.modelName ?? ""
        return model
    }

    /// Puts a classic text back in the document, as the undo of restoreDraft.
    @MainActor
    private func restoreClassicDraft(_ text: String) {
        guard let model = classicModel(text) else { return }
        let current = store?.model.toTennStr()
        showClassic(model)
        store?.modified = text != savedText
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                if let current { doc.restoreClassicDraft(current) }
            }
        }
        undoManager?.setActionName("Restore unsaved changes")
        vc?.updateWindowTitle()
        notifyImporters()
    }

    /// A save or close commits a document command typed into classic properties before it checks the text.
    @MainActor
    private func flushPropertiesDraft() {
        guard !notifyingModelChange else { return }
        vc?.textViewDelegate?.flushDocumentDraft()
        synchronizeClassicScene()
    }

    /// A save over another program's version asks first, as go/app's save. An autosave that would
    /// overwrite a version another program left writes nothing and reports a cancellation: a nil error
    /// would mark the change as autosaved, and a close would then drop the edits unseen.
    override func save(
        to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
        completionHandler: @escaping (Error?) -> Void
    ) {
        flushPropertiesDraft()
        switch saveOperation {
        case .autosaveInPlaceOperation, .autosaveElsewhereOperation, .autosaveAsOperation:
            if overwriteApproved {
                overwriteApproved = false
            } else if diskChanged() {
                return completionHandler(cancelledSave())
            }
        case .saveOperation:
            if diskChanged(), !confirmDiskQuestion(DiskQuestion.overwrite(name: url.lastPathComponent)) {
                return completionHandler(cancelledSave())
            }
        default:
            break
        }
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }

    /// An autosave writes nothing over a version another program left, as go/app's autosaveNow, and
    /// reports it as cancelled rather than saved. A close or a quit is a save of its own, so it asks the
    /// save question and a refusal keeps the document.
    override func autosave(
        withImplicitCancellability implicitlyCancellable: Bool,
        completionHandler: @escaping (Error?) -> Void
    ) {
        guard let url = fileURL, diskChanged() else {
            return super.autosave(withImplicitCancellability: implicitlyCancellable, completionHandler: completionHandler)
        }
        if implicitlyCancellable { return completionHandler(cancelledSave()) }
        guard confirmDiskQuestion(DiskQuestion.overwrite(name: url.lastPathComponent)) else {
            return completionHandler(cancelledSave())
        }
        // The write that follows is the user's yes: it must not ask a second time. A failed write leaves
        // `diskStamp` alone, so the next save asks again.
        overwriteApproved = true
        super.autosave(withImplicitCancellability: implicitlyCancellable) { error in
            MainActor.assumeIsolated { self.overwriteApproved = false }
            completionHandler(error)
        }
    }

    /// A skipped write must not read as a finished one: NSChangeAutosaved would make
    /// `hasUnautosavedChanges` false, and a close would proceed without the edits.
    private func cancelledSave() -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
    }

    /// Edits stay unsaved until the text matches what the last read or save wrote, however AppKit counts
    /// the changes: an undo back to the saved text is clean, an autosave that wrote nothing is not.
    override var hasUnautosavedChanges: Bool {
        flushPropertiesDraft()
        if vc?.textViewDelegate?.hasInvalidDocumentDraft == true { return true }
        if let sceneText {
            return sceneText != savedSceneText
        }
        // shortcut: the classic branch prints the whole model on every change; a revision kept by the
        // store would answer it without the print.
        if let store, let savedText {
            return store.model.toTennStr() != savedText
        }
        return super.hasUnautosavedChanges
    }

    override func write(to url: URL, ofType typeName: String) throws {
        // AppKit calls write() off the main queue when autosavesInPlace is true.
        let readStore: () -> ElementModelStore? = {
            if Thread.isMainThread {
                return MainActor.assumeIsolated { self.store }
            }
            return DispatchQueue.main.sync { MainActor.assumeIsolated { self.store } }
        }
        let sceneTextNow: () -> String? = {
            if Thread.isMainThread {
                return MainActor.assumeIsolated { self.sceneText }
            }
            return DispatchQueue.main.sync { MainActor.assumeIsolated { self.sceneText } }
        }
        let markSaved: (String) -> Void = { text in
            let work = {
                MainActor.assumeIsolated {
                    self.savedSceneText = text
                    if self.sceneConvertedFromClassic { self.savedText = text }
                    self.syncSceneEdited()
                }
            }
            if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        }
        let finish: (String) -> Void = { name in
            let work = {
                MainActor.assumeIsolated {
                    // The file on disk is this text now: a reason the last read failed no longer holds.
                    self.loadMessage = nil
                    self.vc?.showBanner(nil)
                    self.updateChangeCount(.changeCleared)
                    self.vc?.updateWindowTitle()
                }
            }
            if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
            _ = name
        }
        if JSONCanvas.isCanvas(url.path) {
            let convert: () throws -> (data: Data, notes: [String], text: String?) = {
                let work = { try MainActor.assumeIsolated { try self.canvasData(to: url) } }
                if Thread.isMainThread { return try work() }
                return try DispatchQueue.main.sync(execute: work)
            }
            let converted = try convert()
            try converted.data.write(to: url, options: .atomic)
            setDiskStamp(fileStamp(of: url))
            refreshSceneStamps()
            if let text = converted.text {
                markSaved(text)
            } else if let es = readStore() {
                es.modified = false
                es.model.modelName = url.lastPathComponent
                setSavedText(es.model.toTennStr())
            }
            setCanvasNotes(converted.notes)
            self.fileURL = url
            finish(url.lastPathComponent)
            return
        }
        do {
            if let text = sceneTextNow() {
                // shortcut: a save under another name keeps the tree of the old path; an edit after it
                // still loads from the folder the document was opened in.
                try Data(text.utf8).write(to: url, options: .atomic)
                setDiskStamp(fileStamp(of: url))
                refreshSceneStamps()
                markSaved(text)
                self.fileURL = url
                finish(url.lastPathComponent)
                return
            }
            if let es = readStore() {
                let value = es.model.toTennStr()
                try value.write(to: url, atomically: true, encoding: String.Encoding.utf8)
                setDiskStamp(fileStamp(of: url))
                refreshSceneStamps()
                es.modified = false
                setSavedText(value)

                es.model.modelName = url.lastPathComponent
                self.fileURL = url
                finish(url.lastPathComponent)
            }
        } catch {
            Swift.print("Some error happen")
        }
    }

    /// The document as JSON Canvas: the current scene text, or the classic model written as .tenn, loaded
    /// again through the workspace root so mounts resolve.
    @MainActor
    private func canvasData(to url: URL) throws -> (data: Data, notes: [String], text: String?) {
        let text: String
        let savedText: String?
        if let sceneText {
            text = sceneText
            savedText = sceneText
        } else if let modelText = store?.model.toTennStr() {
            text = modelText
            savedText = nil
        } else {
            throw SceneEditError(message: "the document has no text to write as JSON Canvas")
        }
        let source = (fileURL ?? url).resolvingSymlinksInPath().standardizedFileURL
        let storedRoot = sceneRoot?.resolvingSymlinksInPath().standardizedFileURL
        let root =
            storedRoot.flatMap { isInside(source, $0) ? $0 : nil } ?? workspaceRoot(source).resolvingSymlinksInPath().standardizedFileURL
        guard let rel = relativePath(from: root, to: source), rel != "..", !rel.hasPrefix("../") else {
            throw SceneEditError(message: "\(source.path) is outside the workspace root \(root.path)")
        }
        let loader = sceneLoader(root: root)
        loader.overlay[rel] = text
        let tree = try loader.loadAuto(rel)
        let converted = try JSONCanvas.fromTree(tree)
        if let main = tree.main, !main.elems.isEmpty, converted.canvas.nodes.isEmpty {
            let why =
                converted.notes.isEmpty
                ? "no element of the document could be written as JSON Canvas" : converted.notes.joined(separator: "\n")
            throw SceneEditError(message: why)
        }
        return (try JSONCanvas.marshal(converted.canvas), converted.notes, savedText)
    }
}

/// A question the window asks before the file is read over the text of the document or the text is
/// written over another program's version, with the wording of go/app's poll, save and reloadCommand.
struct DiskQuestion: Equatable {
    let title: String
    let text: String

    /// Asks it in a modal alert, Yes meaning do it; the window is not exercised by the tests.
    @MainActor
    static func ask(_ question: DiskQuestion) -> Bool {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.text
        alert.addButton(withTitle: "Yes")
        alert.addButton(withTitle: "No")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// What the poll and File > Reload do with a version of the file that appeared on disk, as go/app's
/// DecideReload: a clean document follows it, an edited one is asked before its text is dropped.
enum DiskReload: Equatable {
    case read
    case ask(DiskQuestion)
}

extension DiskQuestion {
    /// A save over another program's version, as go/app's save.
    static func overwrite(name: String) -> DiskQuestion {
        DiskQuestion(
            title: "File changed on disk",
            text: "\"\(name)\" was changed by another program. Overwrite it with your version?")
    }

    /// What the poll does with a version of the file that appeared: a clean document follows it, an
    /// edited one is asked as go/app's poll.
    static func poll(edited: Bool, name: String) -> DiskReload {
        guard edited else { return .read }
        return .ask(
            DiskQuestion(
                title: "File changed on disk",
                text: "\"\(name)\" was changed by another program. Discard your unsaved changes and reload it?"))
    }

    /// What File > Reload does: the same choice, asked with the wording of go/app's reloadCommand.
    static func command(edited: Bool) -> DiskReload {
        guard edited else { return .read }
        return .ask(DiskQuestion(title: "Reload", text: "Discard your unsaved changes and reload the file?"))
    }
}

/// A version of a file on disk: modification time and size, as go/app's Stamp.
private struct FileStamp: Equatable {
    let modified: Date
    let size: Int64
}

/// The stamp of the file at url, or nil when it cannot be stat-ed.
private func fileStamp(of url: URL) -> FileStamp? {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
        let size = (attrs[.size] as? NSNumber)?.int64Value,
        let modified = attrs[.modificationDate] as? Date
    else {
        return nil
    }
    return FileStamp(modified: modified, size: size)
}

/// Why a scene edit was dropped: the message the window shows.
struct SceneEditError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

/// The folder mounts resolve in, as app.WorkspaceRoot: the nearest folder up with .git or
/// tenniarb.tenn, else the folder of the file.
private func workspaceRoot(_ path: URL) -> URL {
    let dir = path.deletingLastPathComponent().path
    var d = dir
    while true {
        for mark in [".git", "tenniarb.tenn"] {
            if FileManager.default.fileExists(atPath: (d as NSString).appendingPathComponent(mark)) {
                return URL(fileURLWithPath: d)
            }
        }
        // URL.deletingLastPathComponent of "/" gives "/..", so the string path is what terminates.
        let up = (d as NSString).deletingLastPathComponent
        if up == d { return URL(fileURLWithPath: dir) }
        d = up
    }
}
