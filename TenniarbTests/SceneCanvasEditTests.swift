//
//  SceneCanvasEditTests.swift
//  TenniarbTests
//
//  Licensed under the Eclipse Public License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License. You may
//  obtain a copy of the License at https://www.eclipse.org/legal/epl-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.  See the
//  License for the specific language governing permissions and limitations under
//  the License.
//

import XCTest

@testable import Tenniarb

/// Input on the scene canvas: a click selects the drawn item under it, a double click edits its title
/// through the document, a part of a library is edited through its use, and a node of a mounted file
/// shown as it is is refused.
@MainActor
final class SceneCanvasEditTests: SceneDocumentTestCase {

    private let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Fixtures

    /// A scratch workspace: the fixtures are copied, never opened in place.
    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-scene-canvas-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func copy(_ fixture: String, to root: URL) throws -> URL {
        let url = root.appendingPathComponent((fixture as NSString).lastPathComponent)
        try FileManager.default.copyItem(at: repo.appendingPathComponent(fixture), to: url)
        return url
    }

    /// A canvas of a fixture at 100%: no document, only the picture and the hit-test.
    private func canvas(_ fixture: String) throws -> SceneCanvasView {
        let root = try workspace()
        let url = try copy(fixture, to: root)
        let view = SceneCanvasView(frame: .zero)
        view.show(try SceneLoader(root: root).load(url.lastPathComponent))
        let screen = try XCTUnwrap(view.screen)
        view.frame = NSRect(origin: .zero, size: SceneCanvasView.contentSize(screen))
        return view
    }

    /// A canvas that writes through the document it draws.
    private func canvas(_ document: Document) throws -> SceneCanvasView {
        let view = SceneCanvasView(frame: .zero)
        view.document = document
        view.show(document.sceneTree)
        let screen = try XCTUnwrap(view.screen)
        view.frame = NSRect(origin: .zero, size: SceneCanvasView.contentSize(screen))
        return view
    }

    /// A canvas over a .tenn written into a scratch workspace, no document: the picture and the hit-test.
    private func canvas(text: String) throws -> SceneCanvasView {
        let root = try workspace()
        let url = root.appendingPathComponent("a.tenn")
        try text.write(to: url, atomically: true, encoding: .utf8)
        let view = SceneCanvasView(frame: .zero)
        view.show(try SceneLoader(root: root).load("a.tenn"))
        let screen = try XCTUnwrap(view.screen)
        view.frame = NSRect(origin: .zero, size: SceneCanvasView.contentSize(screen))
        return view
    }

    /// A scene document on text written into a scratch workspace.
    private func document(_ text: String, in root: URL? = nil) throws -> Document {
        let dir: URL
        if let root {
            dir = root
        } else {
            dir = try workspace()
        }
        let url = dir.appendingPathComponent("a.tenn")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return try openTestDocument(url)
    }

    /// The index path of the first drawn item below the screen root that matches.
    private func path(in canvas: SceneCanvasView, where match: (Scene.Placed) -> Bool) -> [Int]? {
        guard let root = canvas.placed else { return nil }
        func walk(_ pl: Scene.Placed, _ p: [Int]) -> [Int]? {
            for i in pl.kids.indices {
                if match(pl.kids[i]) { return p + [i] }
                if let found = walk(pl.kids[i], p + [i]) { return found }
            }
            return nil
        }
        return walk(root, [])
    }

    /// Whether pl is drawn in the instance named name, itself or one of its parts.
    private func inside(_ pl: Scene.Placed, _ name: String) -> Bool {
        var p: Scene.Placed? = pl
        while let c = p {
            if c.r.name == name { return true }
            p = c.parent
        }
        return false
    }

    // MARK: - Bitmap

    private func bitmap(_ view: NSView) throws -> (rep: NSBitmapImageRep, scale: CGFloat) {
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return (rep, CGFloat(rep.pixelsWide) / view.bounds.width)
    }

    /// The colour at a point of the view, y from the top as the canvas draws it.
    private func color(_ bitmap: (rep: NSBitmapImageRep, scale: CGFloat), _ x: Double, _ y: Double) throws -> NSColor {
        let px = Int((x * bitmap.scale).rounded(.down))
        let py = Int((y * bitmap.scale).rounded(.down))
        return try XCTUnwrap(bitmap.rep.colorAt(x: px, y: py)?.usingColorSpace(.deviceRGB))
    }

    private func isAccent(_ c: NSColor) -> Bool {
        c.blueComponent > c.redComponent + 0.2 && c.blueComponent > 0.6
    }

    /// A mouse event at a point of the view, in window coordinates, as AppKit delivers it.
    private func mouse(_ type: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1, in view: NSView) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 1, clickCount: clicks,
                pressure: 1))
    }

    // MARK: - Selection

    func testResizeHandlesStayOutsideFrameAtAnyZoom() {
        for zoom in [0.1, 1.0, 4.0] {
            let box = NSRect(x: 80, y: 120, width: 90 * zoom, height: 50 * zoom)
            let frame = box.insetBy(dx: -5, dy: -5)
            let handles = resizeHandleRects(box)
            XCTAssertEqual(handles.count, 4)
            for handle in handles {
                XCTAssertEqual(handle.size, NSSize(width: 8, height: 8))
                XCTAssertFalse(handle.intersects(frame))
            }
            XCTAssertEqual(handles[0].maxX, frame.minX - 2, accuracy: 0.001)
            XCTAssertEqual(handles[3].minX, frame.maxX + 2, accuracy: 0.001)
            XCTAssertEqual(handles[0].maxY, frame.minY - 2, accuracy: 0.001)
            XCTAssertEqual(handles[3].minY, frame.maxY + 2, accuracy: 0.001)
        }
    }

    func testSceneHandleHitAndResizeAtDifferentZooms() throws {
        let document = try document("element Page { item Screen { auto-layout abs; width 400; height 300; item Box { pos 30 -40; width 80; height 60; color #d9e8ff } } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.setContentSize(NSSize(width: 944, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        let opened = expectation(description: "scene window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { opened.fulfill() }
        wait(for: [opened], timeout: 2)
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Box" })
        let undo = try XCTUnwrap(document.undoManager)
        let groupsByEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = groupsByEvent }
        let before = try XCTUnwrap(document.sceneText)
        for zoom in [0.1, 1.0, 4.0] {
            canvas.zoom = zoom
            canvas.select(itemPath)
            let item = try XCTUnwrap(canvas.placed(at: itemPath))
            let box = NSRect(origin: canvas.viewPoint(Scene.Point(x: item.x, y: item.y)),
                             size: NSSize(width: item.w * zoom, height: item.h * zoom))
            let handle = resizeHandleRects(box)[3]
            let positions: [NSCursor.FrameResizePosition] = [.bottomLeft, .bottomRight, .topLeft, .topRight]
            for (index, rect) in resizeHandleRects(box).enumerated() {
                canvas.mouseMoved(with: try mouse(.mouseMoved, NSPoint(x: rect.midX, y: rect.midY), in: canvas))
                XCTAssertEqual(canvas.hoveredResizeHandle, index)
                let position = positions[canvas.isFlipped ? index ^ 2 : index]
                XCTAssertEqual(NSCursor.current, NSCursor.frameResize(position: position, directions: .all))
            }
            if zoom == 1 {
                let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
                canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
                let attachment = XCTAttachment(data: try XCTUnwrap(bitmap.representation(using: .png, properties: [:])),
                                               uniformTypeIdentifier: "public.png")
                attachment.name = "scene-active-resize-handle"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            canvas.mouseMoved(with: try mouse(.mouseMoved, NSPoint(x: box.midX, y: box.midY), in: canvas))
            XCTAssertNil(canvas.hoveredResizeHandle)
            let down = NSPoint(x: handle.midX + 2, y: handle.midY)
            canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))
            canvas.mouseUp(with: try mouse(.leftMouseUp, down, in: canvas))
            XCTAssertEqual(document.sceneText, before)
            undo.beginUndoGrouping()
            canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))
            let up = NSPoint(x: down.x + 10, y: down.y)
            canvas.mouseDragged(with: try mouse(.leftMouseDragged, up, in: canvas))
            XCTAssertEqual(try XCTUnwrap(canvas.placed(at: itemPath)).w, 80 + 10 / zoom, accuracy: 0.01)
            canvas.mouseUp(with: try mouse(.leftMouseUp, up, in: canvas))
            undo.endUndoGrouping()
            undo.undo()
            XCTAssertEqual(document.sceneText, before)
        }
    }

    func testResizeLabelStaysInsideVisibleCanvas() {
        let visible = NSRect(x: 10, y: 15, width: 100, height: 80)
        let frame = resizeLabelFrame(NSSize(width: 50, height: 14), near: NSPoint(x: 150, y: 140), inside: visible)
        XCTAssertTrue(visible.contains(frame))
        XCTAssertEqual(frame.maxX, visible.maxX - 4, accuracy: 0.01)
        XCTAssertEqual(frame.maxY, visible.maxY - 4, accuracy: 0.01)
        let box = NSRect(x: 60, y: 50, width: 45, height: 40)
        let handles = resizeHandleRects(box)
        let label = resizeLabelFrame(NSSize(width: 35, height: 14), around: box, inside: visible, avoiding: handles)
        XCTAssertNotNil(label)
        if let label {
            XCTAssertTrue(visible.contains(label))
            XCTAssertFalse(handles.contains { $0.intersects(label) })
        }
    }

    func testRotatedAncestorHasNoResizeHandles() throws {
        let canvas = try canvas(text: "element Page { item Parent { auto-layout abs; rotate 10; item Child { pos 0 0; width 40; height 30 } } }")
        let child = try XCTUnwrap(canvas.placed(at: path(in: canvas) { $0.src?.name == "Child" }))
        XCTAssertFalse(canvas.canResizeRectangle(child))
    }

    func testFlowResizePreviewsLayoutAndKeepsUnchangedAxis() throws {
        let document = try document("""
            element Page { item Screen { pos 0 0; width 400; height 300; auto-layout column
              item Row { auto-layout row; width 300; height 40
                item Frame { pos 17 -6; absolute no; width 60; height 120; max-width 75; color #d9e8ff }
                item Sibling { width 30; height 30; color #ffcc00 }
              }
            } }
            """)
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.setContentSize(NSSize(width: 944, height: 764))
        window.makeKeyAndOrderFront(nil)
        let opened = expectation(description: "window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { opened.fulfill() }
        wait(for: [opened], timeout: 2)
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let framePath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Frame" })
        canvas.select(framePath)
        XCTAssertTrue(canvas.canResizeRectangle(try XCTUnwrap(canvas.placed(at: framePath))))
        let frame = try XCTUnwrap(canvas.placed(at: framePath))
        let originalZoom = canvas.zoom
        let originalPan = canvas.pan
        for zoom in [0.1, 1.0, 4.0] {
            canvas.zoom = zoom
            let centre = canvas.viewPoint(Scene.Point(x: frame.x + frame.w / 2, y: frame.y + frame.h / 2))
            canvas.pan = NSPoint(x: canvas.pan.x + canvas.bounds.midX - centre.x,
                                 y: canvas.pan.y + canvas.bounds.midY - centre.y)
            let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
            canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
            let attachment = XCTAttachment(data: try XCTUnwrap(bitmap.representation(using: .png, properties: [:])),
                                           uniformTypeIdentifier: "public.png")
            attachment.name = "scene-handles-zoom-\(zoom)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        canvas.zoom = originalZoom
        canvas.pan = originalPan
        let siblingPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Sibling" })
        let siblingX = try XCTUnwrap(canvas.placed(at: siblingPath)).x
        let origin = canvas.viewPoint(Scene.Point(x: 0, y: 0))
        let box = NSRect(origin: canvas.viewPoint(Scene.Point(x: frame.x, y: frame.y)),
                         size: NSSize(width: frame.w * canvas.zoom, height: frame.h * canvas.zoom))
        let handle = resizeHandleRects(box)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let target = NSPoint(x: corner.x + 30 * canvas.zoom, y: corner.y)
        let before = try XCTUnwrap(document.sceneText)
        canvas.mouseDown(with: try mouse(.leftMouseDown, corner, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: framePath)).w, 75, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: siblingPath)).x, siblingX + 15, accuracy: 0.01)
        XCTAssertEqual(canvas.viewPoint(Scene.Point(x: 0, y: 0)).x, origin.x, accuracy: 0.01)
        let image = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: image)
        let shot = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        shot.name = "scene-flow-resize-preview"
        shot.lifetime = .keepAlways
        add(shot)
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, corner, in: canvas))
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: framePath)).w, 60, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: siblingPath)).x, siblingX, accuracy: 0.01)
        canvas.mouseUp(with: try mouse(.leftMouseUp, corner, in: canvas))
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.undoManager?.canUndo ?? true)
        canvas.mouseDown(with: try mouse(.leftMouseDown, corner, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, target, in: canvas))
        let after = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(after.contains("pos 17 -6; absolute no; width 90; height 120; max-width 75"), after)
        XCTAssertFalse(after.contains("absolute yes"))
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        document.undoManager?.redo()
        XCTAssertEqual(document.sceneText, after)
    }

    func testFlowResizeEscapeAndHugHeight() throws {
        let document = try document("element Page { item Screen { auto-layout column; item Row { auto-layout row; item Frame { width 60; height hug; title Hi } } } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let framePath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Frame" })
        canvas.select(framePath)
        let frame = try XCTUnwrap(canvas.placed(at: framePath))
        let box = NSRect(origin: canvas.viewPoint(Scene.Point(x: frame.x, y: frame.y)),
                         size: NSSize(width: frame.w * canvas.zoom, height: frame.h * canvas.zoom))
        let handle = resizeHandleRects(box)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let target = NSPoint(x: corner.x + 20 * canvas.zoom, y: corner.y)
        let before = try XCTUnwrap(document.sceneText)
        canvas.mouseDown(with: try mouse(.leftMouseDown, corner, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: framePath)).w, 80, accuracy: 0.01)
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        canvas.keyDown(with: escape)
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: framePath)).w, 60, accuracy: 0.01)
        XCTAssertFalse(document.undoManager?.canUndo ?? true)
        canvas.mouseDown(with: try mouse(.leftMouseDown, corner, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, target, in: canvas))
        XCTAssertTrue(document.sceneText?.contains("width 80; height hug") ?? false)
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    func testResizePreviewStopsWhenDocumentChanges() throws {
        let document = try document("element Page { item Screen { auto-layout column; item Frame { width 60; height 40 } } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let framePath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Frame" })
        canvas.select(framePath)
        let frame = try XCTUnwrap(canvas.placed(at: framePath))
        let node = try XCTUnwrap(frame.src)
        let source = try XCTUnwrap(document.sceneTree?.source(node.pos.file))
        let before = try XCTUnwrap(document.sceneText)
        let box = NSRect(origin: canvas.viewPoint(Scene.Point(x: frame.x, y: frame.y)),
                         size: NSSize(width: frame.w * canvas.zoom, height: frame.h * canvas.zoom))
        let handle = resizeHandleRects(box)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let target = NSPoint(x: corner.x + 20 * canvas.zoom, y: corner.y)
        canvas.mouseDown(with: try mouse(.leftMouseDown, corner, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        XCTAssertEqual(try XCTUnwrap(canvas.placed(at: framePath)).w, 80, accuracy: 0.01)
        let edit = try XCTUnwrap(setPropEdit(source, node, "title", "Changed"))
        try document.applySceneEdit(edit, in: node.pos.file)
        let updated = try XCTUnwrap(document.sceneText)
        canvas.mouseUp(with: try mouse(.leftMouseUp, target, in: canvas))
        XCTAssertEqual(document.sceneText, updated)
        XCTAssertTrue(updated.contains("title Changed"))
        XCTAssertTrue(updated.contains("width 60"))
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    func testDrawRectanglesInsideScreenAndResizeWithUndo() throws {
        let document = try document("element Page { item Screen { pos 0 0; width 400; height 300; auto-layout column; color #ffffff } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.setContentSize(NSSize(width: 1180, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        let opened = expectation(description: "window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { opened.fulfill() }
        wait(for: [opened], timeout: 2)
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let undo = try XCTUnwrap(document.undoManager)
        let originalGrouping = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = originalGrouping }
        let initial = try XCTUnwrap(document.sceneText)
        let screen = try XCTUnwrap(canvas.placed?.kids.first)
        func button(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == "Draw Rectangle" { return button }
            return view.subviews.lazy.compactMap { button($0) }.first
        }
        let drawButton = try XCTUnwrap(button(controller.view))
        func draw(_ a: Scene.Point, _ b: Scene.Point) throws {
            drawButton.performClick(nil)
            XCTAssertTrue(canvas.drawingRectangle)
            let down = canvas.viewPoint(a)
            let up = canvas.viewPoint(b)
            undo.beginUndoGrouping()
            canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))
            canvas.mouseDragged(with: try mouse(.leftMouseDragged, up, in: canvas))
            canvas.mouseUp(with: try mouse(.leftMouseUp, up, in: canvas))
            undo.endUndoGrouping()
        }
        try draw(Scene.Point(x: screen.x + 30, y: screen.y + 40), Scene.Point(x: screen.x + 110, y: screen.y + 90))
        let first = try XCTUnwrap(document.sceneText)
        var node = try XCTUnwrap(canvas.screenNode?.content.first { $0.name == "Screen" })
        XCTAssertEqual(node.content.count, 1)
        XCTAssertEqual(node.content.first?.props.first { $0.name == "absolute" }?.text(0), "yes")
        XCTAssertEqual(node.content.first?.props.first { $0.name == "pos" }?.text(0), "30")
        XCTAssertEqual(node.content.first?.props.first { $0.name == "pos" }?.text(1), "-40")
        try draw(Scene.Point(x: screen.x + 220, y: screen.y + 130), Scene.Point(x: screen.x + 150, y: screen.y + 100))
        node = try XCTUnwrap(canvas.screenNode?.content.first { $0.name == "Screen" })
        XCTAssertEqual(node.content.count, 2)
        XCTAssertEqual(node.content.last?.props.first { $0.name == "pos" }?.text(0), "150")
        XCTAssertEqual(node.content.last?.props.first { $0.name == "pos" }?.text(1), "-100")
        let image = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: image)
        let shot = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        shot.name = "scene-rectangle-handles"
        shot.lifetime = .keepAlways
        add(shot)
        let selected = try XCTUnwrap(canvas.placed(at: canvas.selection))
        let box = NSRect(origin: canvas.viewPoint(Scene.Point(x: selected.x, y: selected.y)),
                         size: NSSize(width: selected.w * canvas.zoom, height: selected.h * canvas.zoom))
        let handle = resizeHandleRects(box)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let target = NSPoint(x: corner.x + 20, y: corner.y + 10)
        let before = try XCTUnwrap(document.sceneText)
        let near = NSPoint(x: corner.x + 2, y: corner.y + 2)
        canvas.mouseDown(with: try mouse(.leftMouseDown, near, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, near, in: canvas))
        XCTAssertEqual(document.sceneText, before)
        canvas.mouseDown(with: try mouse(.leftMouseDown, near, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        canvas.keyDown(with: escape)
        XCTAssertEqual(document.sceneText, before)
        undo.beginUndoGrouping()
        canvas.mouseDown(with: try mouse(.leftMouseDown, near, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, target, in: canvas))
        XCTAssertEqual(document.sceneText, before)
        XCTAssertGreaterThan(try XCTUnwrap(canvas.placed(at: canvas.selection)).w, selected.w)
        canvas.mouseUp(with: try mouse(.leftMouseUp, target, in: canvas))
        undo.endUndoGrouping()
        let resized = try XCTUnwrap(document.sceneText)
        XCTAssertNotEqual(resized, before)
        let resizedNode = try XCTUnwrap(canvas.selectedNode)
        let width = try XCTUnwrap(resizedNode.props.first { $0.name == "width" }?.num(0))
        XCTAssertEqual(width, ((70 + 18 / canvas.zoom) * 100).rounded() / 100, accuracy: 0.01)
        undo.undo()
        XCTAssertEqual(document.sceneText, before)
        undo.undo()
        XCTAssertEqual(document.sceneText, first)
        undo.undo()
        XCTAssertEqual(document.sceneText, initial)
        undo.redo()
        XCTAssertEqual(document.sceneText, first)
        undo.redo()
        XCTAssertEqual(document.sceneText, before)
        undo.redo()
        XCTAssertEqual(document.sceneText, resized)
    }

    func testToolbarDrawsRectangleInsideRow() throws {
        let document = try document("element Page { item Screen { width 400; height 300; auto-layout column; item Row { width 200; height 100; auto-layout row } } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        let frame = window.frame
        defer { window.setFrame(frame, display: false); window.orderOut(nil) }
        window.setContentSize(NSSize(width: 1180, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        let ready = expectation(description: "window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ready.fulfill() }
        wait(for: [ready], timeout: 2)
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        func button(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == "Draw Rectangle" { return button }
            return view.subviews.lazy.compactMap { button($0) }.first
        }
        try XCTUnwrap(button(controller.view)).performClick(nil)
        let row = try XCTUnwrap(canvas.placed?.kids.first?.kids.first)
        let down = canvas.viewPoint(Scene.Point(x: row.x + 20, y: row.y + 20))
        let up = canvas.viewPoint(Scene.Point(x: row.x + 80, y: row.y + 60))
        canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, up, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, up, in: canvas))
        let screen = try XCTUnwrap(canvas.screenNode?.content.first { $0.name == "Screen" })
        let savedRow = try XCTUnwrap(screen.content.first { $0.name == "Row" })
        let rectangle = try XCTUnwrap(savedRow.content.first { $0.name == "Rectangle" })
        XCTAssertEqual(rectangle.props.first { $0.name == "absolute" }?.text(0), "yes")
        XCTAssertEqual(rectangle.props.first { $0.name == "pos" }?.text(0), "20")
        XCTAssertEqual(rectangle.props.first { $0.name == "pos" }?.text(1), "-20")
    }

    func testLinkedTabUsesMovedAndResizedClassicItem() throws {
        let document = try document("element Page { item First { pos 0 0; width 100; height 50 } }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        let originalFrame = window.frame
        defer { window.setFrame(originalFrame, display: false); window.orderOut(nil) }
        window.setContentSize(NSSize(width: 1180, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        let ready = expectation(description: "window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ready.fulfill() }
        wait(for: [ready], timeout: 2)
        let view = try XCTUnwrap(controller.scene)
        controller.worldTree.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        let element = try XCTUnwrap(controller.selectedElement)
        let first = try XCTUnwrap(element.items.first)
        let undo = try XCTUnwrap(document.undoManager)
        let groupsByEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = groupsByEvent }
        view.zoomLevel = 2
        view.setActiveItem(first)
        view.needsDisplay = true
        view.displayIfNeeded()
        let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        func dragEvent(_ point: NSPoint, dx: Int64, dy: Int64) throws -> NSEvent {
            let screen = window.convertPoint(toScreen: view.convert(point, to: nil))
            let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged,
                mouseCursorPosition: screen, mouseButton: .left))
            event.setIntegerValueField(.mouseEventDeltaX, value: dx)
            event.setIntegerValueField(.mouseEventDeltaY, value: dy)
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }
        let panStart = NSPoint(x: 10, y: 10)
        let panEnd = NSPoint(x: 40, y: 10)
        view.mouseDown(with: try mouse(.leftMouseDown, panStart, in: view))
        view.mouseDragged(with: try dragEvent(panEnd, dx: 30, dy: 0))
        view.mouseUp(with: try mouse(.leftMouseUp, panEnd, in: view))
        XCTAssertTrue(view.activeItems.first === first)
        let box = try XCTUnwrap(view.scene?.drawables[first]?.getSelectorBounds())
        let down = view.viewPoint(NSPoint(x: box.midX, y: box.midY))
        let up = NSPoint(x: down.x + 80, y: down.y + 40)
        let jitter = NSPoint(x: down.x + 2, y: down.y)
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, down, in: view))
        view.mouseDragged(with: try dragEvent(jitter, dx: 2, dy: 0))
        view.mouseUp(with: try mouse(.leftMouseUp, jitter, in: view))
        undo.endUndoGrouping()
        XCTAssertEqual(first.x, 0)
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, down, in: view))
        let drag = try dragEvent(up, dx: 80, dy: -40)
        XCTAssertEqual(drag.deltaX, 80)
        view.mouseDragged(with: drag)
        view.mouseUp(with: try mouse(.leftMouseUp, up, in: view))
        undo.endUndoGrouping()
        let movedX = first.x
        let movedY = first.y
        XCTAssertNotEqual(movedX, 0)
        undo.beginUndoGrouping()
        view.keyDown(with: tab)
        undo.endUndoGrouping()
        let second = try XCTUnwrap(view.activeItems.first)
        XCTAssertEqual(second.x, movedX + 110, accuracy: 1)
        XCTAssertEqual(second.y, movedY, accuracy: 1)
        XCTAssertEqual(element.items.filter { $0.kind == .Link }.count, 1)
        let drawn = expectation(description: "second item drawn")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { drawn.fulfill() }
        wait(for: [drawn], timeout: 2)
        window.displayIfNeeded()
        let secondBox = try XCTUnwrap(view.scene?.drawables[second]?.getSelectorBounds())
        let secondDown = view.viewPoint(NSPoint(x: secondBox.midX, y: secondBox.midY))
        let secondUp = NSPoint(x: secondDown.x + 60, y: secondDown.y + 20)
        let previousSecondX = second.x
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, secondDown, in: view))
        view.mouseDragged(with: try dragEvent(secondUp, dx: 60, dy: -20))
        view.mouseUp(with: try mouse(.leftMouseUp, secondUp, in: view))
        undo.endUndoGrouping()
        XCTAssertNotEqual(second.x, previousSecondX)
        let secondMoved = expectation(description: "second item moved")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { secondMoved.fulfill() }
        wait(for: [secondMoved], timeout: 2)
        window.displayIfNeeded()
        let movedBox = try XCTUnwrap(view.scene?.drawables[second]?.getSelectorBounds())
        let viewBox = rectangleBetween(view.viewPoint(movedBox.origin), view.viewPoint(NSPoint(x: movedBox.maxX, y: movedBox.maxY)))
        let handle = resizeHandleRects(viewBox)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let resized = NSPoint(x: corner.x + 40, y: corner.y + 20)
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, corner, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, resized, in: view))
        view.mouseUp(with: try mouse(.leftMouseUp, resized, in: view))
        undo.endUndoGrouping()
        let width = try XCTUnwrap(second.properties.get("width")?.getFloat(1))
        let zoom = view.zoomLevel
        undo.beginUndoGrouping()
        view.keyDown(with: tab)
        undo.endUndoGrouping()
        let third = try XCTUnwrap(view.activeItems.first)
        XCTAssertEqual(third.x, second.x + CGFloat(width) + 10, accuracy: 1)
        XCTAssertEqual(third.y, second.y, accuracy: 1)
        XCTAssertEqual(element.items.filter { $0.kind == .Link }.count, 2)
        let shown = expectation(description: "new item revealed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { shown.fulfill() }
        wait(for: [shown], timeout: 2)
        window.displayIfNeeded()
        let thirdBox = try XCTUnwrap(view.scene?.drawables[third]?.getBounds())
        let point = view.viewPoint(NSPoint(x: thirdBox.maxX, y: thirdBox.midY))
        XCTAssertLessThanOrEqual(point.x, view.bounds.maxX + 1)
        XCTAssertEqual(view.zoomLevel, zoom)
        undo.undo()
        XCTAssertEqual(element.items.filter { $0.kind == .Link }.count, 1)
        undo.undo()
        undo.undo()
        undo.undo()
        XCTAssertEqual(element.items.filter { $0.kind == .Link }.count, 0)
        undo.undo()
        XCTAssertEqual(first.x, 0, accuracy: 1)
    }

    func testClassicRectangleDragResizeAndUndo() throws {
        let document = try document("element Page { }")
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        let element = try XCTUnwrap(document.store?.model.elements.first)
        controller.onElementSelected(element)
        let view = try XCTUnwrap(controller.scene)
        let opened = expectation(description: "classic window layout")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { opened.fulfill() }
        wait(for: [opened], timeout: 2)
        let undo = try XCTUnwrap(document.undoManager)
        let groupsByEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = groupsByEvent }
        view.drawingRectangle = true
        let down = NSPoint(x: view.bounds.midX - 40, y: view.bounds.midY - 30)
        let up = NSPoint(x: view.bounds.midX + 40, y: view.bounds.midY + 30)
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, down, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, up, in: view))
        view.mouseUp(with: try mouse(.leftMouseUp, up, in: view))
        undo.endUndoGrouping()
        let item = try XCTUnwrap(element.items.first)
        let waitForDraw = expectation(description: "draw rectangle")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { waitForDraw.fulfill() }
        wait(for: [waitForDraw], timeout: 2)
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let shot = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        shot.name = "classic-rectangle-handles"
        shot.lifetime = .keepAlways
        add(shot)
        let original = try XCTUnwrap(view.scene?.drawables[item]?.getSelectorBounds())
        for zoom: CGFloat in [0.1, 1, 4] {
            view.zoomLevel = zoom
            let selector = try XCTUnwrap(view.scene?.activeDrawables.first as? SelectorBox)
            XCTAssertEqual(selector.lineWidth * zoom, 1, accuracy: 0.001)
            XCTAssertEqual(selector.dashLength * zoom, 5, accuracy: 0.001)
            XCTAssertEqual((original.minX - selector.pos.x) * zoom, 5, accuracy: 0.001)
            let viewBox = rectangleBetween(view.viewPoint(original.origin), view.viewPoint(CGPoint(x: original.maxX, y: original.maxY)))
            let handle = resizeHandleRects(viewBox)[3]
            let positions: [NSCursor.FrameResizePosition] = [.bottomLeft, .bottomRight, .topLeft, .topRight]
            for (index, rect) in resizeHandleRects(viewBox).enumerated() {
                view.mouseMoved(with: try mouse(.mouseMoved, NSPoint(x: rect.midX, y: rect.midY), in: view))
                XCTAssertEqual(view.hoveredResizeHandle, index)
                let position = positions[view.isFlipped ? index ^ 2 : index]
                XCTAssertEqual(NSCursor.current, NSCursor.frameResize(position: position, directions: .all))
            }
            if zoom == 1 {
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let attachment = XCTAttachment(data: try XCTUnwrap(bitmap.representation(using: .png, properties: [:])),
                                               uniformTypeIdentifier: "public.png")
                attachment.name = "classic-active-resize-handle"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            view.mouseMoved(with: try mouse(.mouseMoved, NSPoint(x: viewBox.midX, y: viewBox.midY), in: view))
            XCTAssertNil(view.hoveredResizeHandle)
            let pointer = NSPoint(x: handle.midX + 2, y: handle.midY)
            view.mouseDown(with: try mouse(.leftMouseDown, pointer, in: view))
            view.mouseUp(with: try mouse(.leftMouseUp, pointer, in: view))
            XCTAssertTrue(view.activeItems.first === item)
            XCTAssertEqual(item.properties.get("width")?.getFloat(1), 80)
            view.mouseDown(with: try mouse(.leftMouseDown, pointer, in: view))
            view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: pointer.x + 10, y: pointer.y), in: view))
            XCTAssertEqual(try XCTUnwrap(view.scene?.drawables[item]?.getSelectorBounds()).width,
                           original.width + 10 / zoom, accuracy: 0.02)
            let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false, keyCode: 53))
            view.keyDown(with: escape)
            XCTAssertEqual(try XCTUnwrap(view.scene?.drawables[item]?.getSelectorBounds()), original)
            XCTAssertEqual(item.properties.get("width")?.getFloat(1), 80)
            if zoom != 1 {
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let attachment = XCTAttachment(data: try XCTUnwrap(bitmap.representation(using: .png, properties: [:])),
                                               uniformTypeIdentifier: "public.png")
                attachment.name = "classic-handles-zoom-\(zoom)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        view.zoomLevel = 1
        let box = rectangleBetween(view.viewPoint(original.origin), view.viewPoint(CGPoint(x: original.maxX, y: original.maxY)))
        let handle = resizeHandleRects(box)[3]
        let corner = NSPoint(x: handle.midX, y: handle.midY)
        let near = NSPoint(x: corner.x + 2, y: corner.y + 2)
        view.mouseDown(with: try mouse(.leftMouseDown, near, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: corner.x + 20, y: corner.y + 10), in: view))
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        view.keyDown(with: escape)
        XCTAssertEqual(try XCTUnwrap(view.scene?.drawables[item]?.getSelectorBounds()), original)
        XCTAssertEqual(item.properties.get("width")?.getFloat(1), 80)
        undo.beginUndoGrouping()
        view.mouseDown(with: try mouse(.leftMouseDown, near, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: corner.x + 20, y: corner.y + 10), in: view))
        XCTAssertEqual(item.properties.get("width")?.getFloat(1), 80)
        let preview = try XCTUnwrap(view.scene?.drawables[item]?.getSelectorBounds())
        XCTAssertEqual(preview.width, 80 + 18 / view.zoomLevel, accuracy: 0.02)
        let during = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: during)
        let previewShot = XCTAttachment(data: try XCTUnwrap(during.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
        previewShot.name = "classic-resize-preview"
        previewShot.lifetime = .keepAlways
        add(previewShot)
        view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: corner.x + 20, y: corner.y + 10), in: view))
        undo.endUndoGrouping()
        XCTAssertEqual(item.properties.get("width")?.getFloat(1) ?? 0, Float(80 + 18 / view.zoomLevel), accuracy: 0.02)
        undo.undo()
        XCTAssertEqual(item.properties.get("width")?.getFloat(1), 80)
        undo.undo()
        XCTAssertTrue(element.items.isEmpty)
        undo.redo()
        XCTAssertEqual(element.items.count, 1)
        undo.redo()
        XCTAssertNotEqual(item.properties.get("width")?.getFloat(1), 80)
    }

    /// scene-text.tenn: Stage covers the 640 by 420 screen, LeafTitle is a 120 by 40 leaf at 160,20.
    func testAHitPicksTheDeepestDrawnItemAndEmptySpaceHitsNothing() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")

        let leaf = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)), "the middle of LeafTitle")
        XCTAssertEqual(canvas.placed(at: leaf)?.r.name, "LeafTitle", "the leaf over the Stage fill wins")
        XCTAssertTrue(canvas.placed(at: leaf)?.r.kids.isEmpty ?? false)

        let stage = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 600, y: 380)), "the empty part of Stage")
        XCTAssertEqual(canvas.placed(at: stage)?.r.name, "Stage", "a fill with no child under it")
        XCTAssertNil(canvas.hitItem(Scene.Point(x: 700, y: 450)), "below the screen")
        XCTAssertNil(canvas.hitItem(Scene.Point(x: -10, y: 20)), "left of the screen")

        canvas.select(leaf)
        XCTAssertEqual(canvas.selection, leaf)
        canvas.select(nil)
        XCTAssertNil(canvas.selection)
    }

    func testTheSelectionStrokeIsDrawnAroundTheItem() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)

        let shot = try bitmap(canvas)
        let corner = canvas.viewPoint(Scene.Point(x: 160, y: 20))
        let left = (x: corner.x - 5, y: corner.y + 22)
        var foundStroke = false
        for offset in 12...32 {
            if isAccent(try color(shot, left.x, corner.y + Double(offset))) { foundStroke = true }
        }
        XCTAssertTrue(foundStroke, "the dashed selection stroke is not on the box edge")
        XCTAssertFalse(isAccent(try color(shot, left.x - 6, left.y)), "the stroke is thin, not a fill")
        XCTAssertFalse(isAccent(try color(shot, left.x + 6, left.y)), "the stroke does not cover the item")

        canvas.select(nil)
        let clean = try bitmap(canvas)
        XCTAssertFalse(isAccent(try color(clean, left.x, left.y)), "no stroke without a selection")
    }

    // MARK: - Inline title

    func testLinkGestureWritesSelectsAndUndoes() throws {
        let document = try document("""
            element Screen {
              item A { pos 0 0; width 100; height 50; auto-layout abs; title A }
              item B { pos 200 0; width 100; height 50; title B }
            }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let a = try XCTUnwrap(canvas.placed(at: path(in: canvas) { $0.src?.key == "A" }))
        let b = try XCTUnwrap(canvas.placed(at: path(in: canvas) { $0.src?.key == "B" }))
        let from = Scene.Point(x: a.x + a.w / 2, y: a.y + a.h / 2)
        let to = Scene.Point(x: b.x + b.w / 2, y: b.y + b.h / 2)
        XCTAssertTrue(canvas.beginLink(from))
        canvas.moveLink(from)
        canvas.endLink()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertTrue(canvas.beginLink(from))
        canvas.moveLink(to)
        canvas.endLink()
        XCTAssertTrue(try XCTUnwrap(document.sceneText).contains("link A B"))
        XCTAssertEqual(canvas.selectedNode?.kind, .link)
        XCTAssertEqual(canvas.selectedNode?.from, "A")
        let withLink = try XCTUnwrap(document.sceneText)
        canvas.delete(nil)
        XCTAssertEqual(document.sceneText, before)
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, withLink)
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    func testLinkGestureWritesIndexesForDuplicateNames() throws {
        let document = try document("""
            element Screen {
              item Node { pos 0 0; width 100; height 50; auto-layout abs; title First }
              item Node { pos 200 0; width 100; height 50; title Second }
            }
            """)
        let canvas = try canvas(document)
        let first = try XCTUnwrap(canvas.placed?.kids.first)
        let second = try XCTUnwrap(canvas.placed?.kids.last)
        XCTAssertTrue(canvas.beginLink(Scene.Point(x: first.x + 10, y: first.y + 10)))
        canvas.moveLink(Scene.Point(x: second.x + 10, y: second.y + 10))
        canvas.endLink()
        let text = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(text.contains("source-index 0"))
        XCTAssertTrue(text.contains("target-index 1"))
    }

    func testControlLeftClickDoesNotOpenTheContextMenu() throws {
        let canvas = try canvas(text: "element Screen { item A { width 100; height 50 } }")
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: .control, timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        XCTAssertNil(canvas.menu(for: event))
    }

    func testNestedLinkSelectionExpandsItemsAndClears() throws {
        let document = try document("""
            element Screen {
              item Container {
                auto-layout abs
                item A { pos 0 0; width 100; height 50; title A }
                item B { pos 200 0; width 100; height 50; title B }
              }
            }
            """)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let canvas = try XCTUnwrap(vc.editorViewController?.shownCanvas)
        let outline = try XCTUnwrap(vc.outlineSidebarController?.itemsOutlineView)
        let a = try XCTUnwrap(canvas.placed(at: path(in: canvas) { $0.src?.key == "A" }))
        let b = try XCTUnwrap(canvas.placed(at: path(in: canvas) { $0.src?.key == "B" }))
        XCTAssertTrue(canvas.beginLink(Scene.Point(x: a.x + 10, y: a.y + 10)))
        canvas.moveLink(Scene.Point(x: b.x + 10, y: b.y + 10))
        canvas.endLink()
        let row = try XCTUnwrap(outline.item(atRow: outline.selectedRow) as? SceneItemsDelegate.Row)
        let link = try XCTUnwrap(row.link)
        XCTAssertEqual(link.kind, .link)
        canvas.select(nil)
        XCTAssertEqual(outline.selectedRow, -1)
        canvas.selectLink(in: "another.tenn", at: link.range.start)
        XCTAssertNil(canvas.selectedNode)
        canvas.selectLink(in: link.pos.file, at: link.range.start)
        XCTAssertTrue(canvas.selectedNode === link)
    }

    func testItemsDoNotExposeLinksFromInstanceParts() throws {
        let source = copiesDoc.replacingOccurrences(
            of: "item Row { item Cell }",
            with: "item Row { auto-layout abs; item Cell { width 20; height 20 }; "
                + "item Other { pos 40 0; width 20; height 20 }; link Cell Other }")
        let document = try document(source)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let canvas = try XCTUnwrap(vc.editorViewController?.shownCanvas)
        let part = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Row" && inside($0, "one") })
        XCTAssertNotNil(canvas.part(at: part))
        func links(_ rows: [SceneItemsDelegate.Row]) -> [Scene.Node] {
            rows.flatMap { ($0.link.map { [$0] } ?? []) + links($0.kids) }
        }
        XCTAssertTrue(links(try XCTUnwrap(vc.outlineSidebarController).itemsRows).isEmpty)
        canvas.select(part)
        canvas.delete(nil)
        XCTAssertEqual(document.sceneText, source)
    }

    func testDeleteAndEscapeOnTheCanvas() throws {
        let document = try document("element Screen { item A { title Hello }; item B { auto-layout column; title World } }")
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let path = try XCTUnwrap(path(in: canvas) { $0.src?.key == "A" })
        func key(_ code: UInt16) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
        }

        canvas.keyDown(with: try key(51))
        XCTAssertEqual(document.sceneText, before)
        canvas.select(path)
        canvas.keyDown(with: try key(53))
        XCTAssertNil(canvas.selection)
        XCTAssertEqual(document.sceneText, before)
        canvas.select(path)
        canvas.keyDown(with: try key(51))
        XCTAssertFalse(try XCTUnwrap(document.sceneText).contains("item A"))
        XCTAssertNil(canvas.selection)
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    /// Go scene delete removes only the node: links are the classic model's business, so a scene item
    /// leaves the link that names it.
    func testSceneDeleteLeavesTheLinksThatNameTheItem() throws {
        let document = try document(
            """
            element Screen {
                item Stage {
                    item A { pos 0 0; width 80; height 40; title A }
                    item B { pos 200 0; width 80; height 40; title B }
                    link A B
                }
            }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        XCTAssertEqual(canvas.screen?.classic, false)
        let item = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(item)
        canvas.delete(nil)

        let after = try XCTUnwrap(document.sceneText)
        XCTAssertFalse(after.contains("item A"), after)
        XCTAssertTrue(after.contains("link A B"), "a scene delete does not touch links: \(after)")
        XCTAssertTrue(after.contains("item B"))
        XCTAssertTrue(
            document.sceneTree?.diagnostics.contains { $0.message.contains("link \"A\" \"B\"") } == true,
            "the link left without its item is reported until it is removed too")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// A classic item takes the links that name it, as GetRelatedItems, in the same undo step as the item.
    func testClassicDeleteRemovesTheLinksThatNameTheItem() throws {
        let document = try document(
            """
            element "Classic" {
                item A { pos 0 0; width 80; height 40; title A }
                item B { pos 200 0; width 80; height 40; title B }
                link A B
            }
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        XCTAssertEqual(canvas.screen?.classic, true)
        let item = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(item)
        canvas.delete(nil)

        let after = try XCTUnwrap(document.sceneText)
        XCTAssertFalse(after.contains("item A"), after)
        XCTAssertFalse(after.contains("link A B"), "the link of the deleted classic item goes with it: \(after)")
        XCTAssertTrue(after.contains("item B"))

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// A link names its ends by written name and an integer index only: the repeat it picks goes with the
    /// item, a foreign index stays, and the last valid command wins over an invalid one after it.
    func testDeleteUsesWrittenIntegerLinkIndexes() throws {
        let document = try document(
            """
            element "Classic" {
                item A { pos 0 0; title A1 }
                item A { pos 0 50; title A2 }
                item B { pos 100 0; title B1 }
                item B { pos 100 50; title B2 }
                link A B
                link A B { source-index 1 }
                link A B { source-index 1.5 }
                link A B { source-index 1; source-index 1.5 }
                link A B { source-index 1.5; source-index 0 }
                link B A { target-index 1 }
            }
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        XCTAssertEqual(canvas.screen?.classic, true)
        let item = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(item)
        canvas.delete(nil)

        let after = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(after.contains("title A2"), "the other A stays")
        XCTAssertTrue(after.contains("link A B { source-index 1 }"), "the link of the second A stays")
        XCTAssertTrue(after.contains("link A B { source-index 1; source-index 1.5 }"), "the last valid index is 1")
        XCTAssertTrue(after.contains("link B A { target-index 1 }"), "the link of the second A as a target stays")
        XCTAssertFalse(after.contains("source-index 1.5;"), "the last valid index here is 0")
        XCTAssertFalse(after.contains("link A B { source-index 1.5 }"), "1.5 alone is not an index")
        XCTAssertEqual(after.components(separatedBy: "link ").count - 1, 3, "links with index 0 go with the first A")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    /// A written index is an integer, as Go's parseIndex: a fraction and a number outside Int are not one
    /// and never trap the conversion.
    func testALinkIndexIsAWrittenInteger() {
        XCTAssertEqual(writtenLinkIndex("1"), 1)
        XCTAssertEqual(writtenLinkIndex("+2"), 2)
        XCTAssertEqual(writtenLinkIndex("-1"), -1)
        XCTAssertNil(writtenLinkIndex("1.5"))
        XCTAssertNil(writtenLinkIndex("999999999999999999999"))
        XCTAssertNil(writtenLinkIndex(nil))
    }

    /// Two deletes whose ranges touch or overlap become one edit, so a one-line item and its link leave the
    /// next line whole.
    func testDeleteMergesTouchingRangesInOneLine() throws {
        let document = try document(
            """
            element "Classic" { item A { pos 0 0 }; link A B
            item B { pos 0 50 } }
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        XCTAssertEqual(canvas.screen?.classic, true)
        let item = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(item)
        canvas.delete(nil)

        let after = try XCTUnwrap(document.sceneText)
        XCTAssertNotNil(document.sceneTree, "the merged edit leaves a file that parses: \(after)")
        XCTAssertFalse(after.contains("item A"))
        XCTAssertFalse(after.contains("link A B"))
        XCTAssertTrue(after.contains("\nitem B { pos 0 50 } }"), "the next line is whole: \(after)")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    /// A command between the item and its link keeps its text: the two deletes do not merge over it.
    func testDeleteKeepsACommandBetweenTheItemAndItsLink() throws {
        let document = try document(
            """
            element "Classic" { item A { pos 0 0 }; gap 1; link A B
            item B { pos 0 50 } }
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        XCTAssertEqual(canvas.screen?.classic, true)
        let item = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(item)
        canvas.delete(nil)

        let after = try XCTUnwrap(document.sceneText)
        XCTAssertFalse(after.contains("item A"))
        XCTAssertFalse(after.contains("link A B"))
        XCTAssertTrue(after.contains("gap 1"), "the command between them stays: \(after)")
        XCTAssertTrue(after.contains("\nitem B { pos 0 50 } }"))

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    func testDeleteRejectsPartAndMountedNode() throws {
        let document = try document(copiesDoc)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let part = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Title" && inside($0, "two") })
        canvas.select(part)
        canvas.delete(nil)
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(canvas.selection, part)

        let root = try workspace()
        let library = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let libraryBefore = try Data(contentsOf: library)
        let mounted = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let mountedBefore = try XCTUnwrap(mounted.sceneText)
        let mountedCanvas = try self.canvas(mounted)
        mountedCanvas.select(try XCTUnwrap(path(in: mountedCanvas) {
            $0.src?.key == "t" && $0.src?.pos.file == "design-kit.tenn"
        }))
        mountedCanvas.delete(nil)
        XCTAssertEqual(mounted.sceneText, mountedBefore)
        XCTAssertEqual(try Data(contentsOf: library), libraryBefore)
        XCTAssertEqual(mountedCanvas.message, "design-kit.tenn is a mounted file: open it to edit it")
    }

    /// A title typed into the canvas of the master goes to the window that has the mounted file: the
    /// master's text stays, the library's text follows, and its undo reaches both.
    func testATitleOfAMountedNodeGoesToItsOpenWindow() throws {
        let root = try workspace()
        let master = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let library = try openTestDocument(copy("web/fixtures/scene/design-kit.tenn", to: root))
        manage([master, library])
        let masterText = try XCTUnwrap(master.sceneText)
        let libraryText = try XCTUnwrap(library.sceneText)
        let canvas = try self.canvas(master)
        let mounted = try XCTUnwrap(
            path(in: canvas) {
                $0.src?.key == "t" && $0.src?.pos.file == "design-kit.tenn" && $0.src?.kind == .item
            })
        canvas.select(mounted)
        canvas.beginTitleEdit()
        let field = try XCTUnwrap(canvas.editField)
        field.stringValue = "Routed"
        canvas.endTitleEdit(commit: true)

        XCTAssertNil(canvas.message, canvas.message ?? "")
        XCTAssertEqual(master.sceneText, masterText, "the master's own text is not changed")
        XCTAssertTrue(try XCTUnwrap(library.sceneText).contains("title Routed"))
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), library.sceneText)

        library.undoManager?.undo()
        XCTAssertEqual(library.sceneText, libraryText)
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), libraryText)
    }

    func testACommitWritesTheTitleAndUndoBringsItBack() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)

        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)
        canvas.beginTitleEdit()
        let field = try XCTUnwrap(canvas.editField, "a selected item opens the field")
        XCTAssertEqual(field.stringValue, "Titled", "the field holds the text the layout drew")

        field.stringValue = "Edited title"
        canvas.endTitleEdit(commit: true)

        let old = #"title "Titled"; color #eeeeee"#
        let new = #"title "Edited title"; color #eeeeee"#
        XCTAssertTrue(before.contains(old), "the fixture still writes the old title")
        XCTAssertEqual(
            document.sceneText, before.replacingOccurrences(of: old, with: new), "only the title changes")
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertNil(canvas.editField)

        XCTAssertEqual(canvas.selection, path, "the canvas keeps the selection")
        XCTAssertEqual(
            canvas.placed(at: path)?.r.prop("title")?.text(0), "Edited title", "the canvas draws the new title")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited, "an undo back to the saved text clears the mark")
        // The window controller reloads the scene tree; a canvas with no window is told here.
        canvas.show(document.sceneTree)
        XCTAssertEqual(
            canvas.placed(at: path)?.r.prop("title")?.text(0), "Titled", "the old title is drawn again")
        XCTAssertEqual(canvas.selection, path)
    }

    /// A classic element of a mixed document is drawn by the classic profile of the scene canvas, and its
    /// title edit is written into the file's text, not into a model that Save would drop.
    func testAClassicElementOfAMixedDocumentKeepsItsEditInTheText() throws {
        let document = try document(
            """
            element "Classic" {
                item "A" {
                    pos 10 10
                    value 41
                    title "value ${value}"
                }
                item "B" {
                    pos 120 10
                }
                link "A" "B"
            }

            element "Screen" {
                item "Root" {
                    item "Child" {
                        title "c"
                    }
                }
            }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)

        XCTAssertEqual(canvas.screen?.classic, true, "\(canvas.message ?? "no screen")")
        let path = try XCTUnwrap(path(in: canvas) { $0.r.name == "A" })
        XCTAssertEqual(canvas.placed(at: path)?.r.prop("title")?.text(0), "value 41")
        canvas.select(path)
        canvas.beginTitleEdit()
        canvas.editField?.stringValue = "changed"
        canvas.endTitleEdit(commit: true)

        let text = try XCTUnwrap(document.sceneText)
        XCTAssertNotEqual(text, before)
        XCTAssertTrue(text.contains("title changed"), "the classic half writes its own command, not a model copy")
        XCTAssertFalse(text.contains(#"title "value ${value}""#))
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(canvas.placed(at: path)?.r.prop("title")?.text(0), "changed", "the hook is read from the new tree")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
        canvas.show(document.sceneTree)
        XCTAssertEqual(canvas.placed(at: path)?.r.prop("title")?.text(0), "value 41", "undo brings the old values back")
    }

    /// A title edited on the classic half of a page survives Save and Reopen as the text of the file.
    func testAClassicTitleOfAMixedDocumentSurvivesReopen() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("mixed.tenn")
        try """
        element "Classic" {
            item "A" {
                pos 10 10
                value 41
                title "value ${value}"
            }
        }

        element "Screen" {
            item "Root" {
                item "Child" {
                    title "c"
                }
            }
        }
        """.write(to: url, atomically: true, encoding: .utf8)

        let first = try openTestDocument(url)
        let view = try canvas(first)
        let item = try XCTUnwrap(path(in: view) { $0.r.name == "A" })
        view.select(item)
        view.beginTitleEdit()
        view.editField?.stringValue = "Saved title"
        view.endTitleEdit(commit: true)
        let changed = try XCTUnwrap(first.sceneText)
        XCTAssertTrue(changed.contains("Saved title"))
        try first.write(to: url, ofType: "tenn")

        let reopened = try openTestDocument(url)
        let again = try canvas(reopened)
        XCTAssertEqual(reopened.sceneText, changed)
        XCTAssertEqual(again.screen?.classic, true)
        XCTAssertTrue(try XCTUnwrap(again.screen).boxes().contains { $0.lines == ["Saved title"] })
    }

    func testEscapeLeavesTheTitleAlone() throws {
        let root = try workspace()
        let document = try openTestDocument(copy("web/fixtures/scene/scene-text.tenn", to: root))
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)

        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)
        canvas.beginTitleEdit()
        canvas.editField?.stringValue = "Dropped"
        canvas.endTitleEdit(commit: false)

        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertNil(canvas.editField)
        XCTAssertEqual(canvas.selection, path, "Escape keeps the selection and drops the text")
    }

    func testATitleOfALibraryPartGoesToTheUseAroundIt() throws {
        let root = try workspace()
        let library = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let libraryBefore = try Data(contentsOf: library)
        let document = try document(
            """
            element Screen {
                use kit.Badge as pending
            }

            element kit --from-file "design-kit.tenn"
            """, in: root)
        let canvas = try canvas(document)

        let path = try XCTUnwrap(
            path(in: canvas) { $0.src?.key == "t" && $0.src?.pos.file == "design-kit.tenn" },
            "the label of a badge, a part of the mounted library")
        canvas.select(path)
        canvas.beginTitleEdit()
        let field = try XCTUnwrap(canvas.editField, "a part of a component opens the field like an item")
        XCTAssertEqual(field.stringValue, "New", "prefilled with the title the layout drew")
        field.stringValue = "Nope"
        canvas.endTitleEdit(commit: true)

        let text = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(
            text.contains("\(commandText("at", "Box.t")) { \(commandText("title", "Nope")) }"), text)
        XCTAssertEqual(try Data(contentsOf: library), libraryBefore, "the mounted library is not touched")
        XCTAssertEqual(
            canvas.placed(at: path)?.r.prop("title")?.text(0), "Nope", "the part draws the override")
        XCTAssertEqual(canvas.selection, path)
    }

    /// library-screen.tenn shows the mount element `kit` first, whose content is written in design-kit.tenn:
    /// an item of that file is edited there, and the document refuses it.
    func testANodeOfAMountedFileIsRefused() throws {
        let root = try workspace()
        let library = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let libraryBefore = try Data(contentsOf: library)
        let document = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)

        let path = try XCTUnwrap(
            path(in: canvas) { $0.src?.key == "t" && $0.src?.pos.file == "design-kit.tenn" },
            "a drawn node of the mounted file")
        canvas.select(path)
        canvas.beginTitleEdit()
        let field = try XCTUnwrap(canvas.editField)
        field.stringValue = "Nope"
        canvas.endTitleEdit(commit: true)

        XCTAssertEqual(canvas.message, "design-kit.tenn is a mounted file: open it to edit it")
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(try Data(contentsOf: library), libraryBefore)
        XCTAssertEqual(canvas.selection, path, "a refused edit keeps the selection")
    }

    // MARK: - Parts of a component

    /// The template and two copies of it, as go/app/sceneedit_test.go sharedDoc: one command per copy.
    private let copiesDoc = """
        element Screen {
            auto-layout row
            use tpl.Card as one
            use tpl.Card as two { pos 5 -5 }
        }

        element tpl {
            item Card {
                auto-layout column
                width 80
                item Title { title Hi; font-size 14 }
                item Row { item Cell }
            }
        }
        """

    /// Two copies side by side: a click selects a copy whole, the next double click steps one level in.
    private let pickDoc = """
        element Screen {
            item Row {
                auto-layout row
                gap 20
                use tpl.Card as one
                use tpl.Card as two
            }
        }

        element tpl {
            item Card {
                auto-layout column
                width 80
                item Title { title Hi; font-size 14 }
                item Row { item Cell }
            }
        }
        """

    func testAClickSelectsTheCopyAndADoubleClickStepsIn() throws {
        let canvas = try canvas(text: pickDoc)
        let title = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Title" && inside($0, "two") })
        let box = try XCTUnwrap(canvas.placed(at: title))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)

        canvas.click(p, clicks: 1)
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "two", "the copy is selected whole")
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.src?.kind, .use)

        canvas.click(p, clicks: 2)
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.src?.key, "Title", "the next click steps in")

        let other = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Title" && inside($0, "one") })
        let otherBox = try XCTUnwrap(canvas.placed(at: other))
        canvas.click(Scene.Point(x: otherBox.x + otherBox.w / 2, y: otherBox.y + otherBox.h / 2), clicks: 1)
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "one", "the other copy is its own")
    }

    /// The title of a part is an at override in the use around it, so the template and the other copy keep
    /// theirs; a second edit updates that at instead of writing another.
    func testATitleOfAPartStaysInItsUse() throws {
        let document = try document(copiesDoc)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let part = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Title" && inside($0, "two") })
        let at = commandText("at", "Title")

        canvas.select(part)
        canvas.beginTitleEdit()
        try XCTUnwrap(canvas.editField).stringValue = "Bye"
        canvas.endTitleEdit(commit: true)

        XCTAssertEqual(
            document.sceneText,
            before.replacingOccurrences(
                of: "use tpl.Card as two { pos 5 -5 }",
                with: "use tpl.Card as two { pos 5 -5; \(at) { title Bye } }"))
        XCTAssertEqual(canvas.placed(at: part)?.r.prop("title")?.text(0), "Bye", "the part draws the override")
        XCTAssertEqual(canvas.selection, part, "the edit keeps the selection")
        let other = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Title" && inside($0, "one") })
        XCTAssertEqual(canvas.placed(at: other)?.r.prop("title")?.text(0), "Hi", "the other copy keeps its title")

        canvas.beginTitleEdit()
        try XCTUnwrap(canvas.editField).stringValue = "Again"
        canvas.endTitleEdit(commit: true)
        let text = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(text.contains("\(at) { title Again }"), text)
        XCTAssertEqual(text.components(separatedBy: at).count - 1, 1, "one at, not two")

        document.undoManager?.undo()
        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        canvas.show(document.sceneTree)
        XCTAssertEqual(canvas.placed(at: part)?.r.prop("title")?.text(0), "Hi", "undo draws the old title")
    }

    /// The fallback of a slot is reached through the slot, as go/app TestAtPathThroughASlot.
    func testAPartReachedThroughASlotIsNamedThroughTheSlot() throws {
        let document = try document(
            """
            element Screen {
                use tpl.Box as b
            }

            element tpl {
                item Box {
                    item Head
                    slot body { item Fallback { title a } }
                }
            }
            """)
        let canvas = try canvas(document)
        let part = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Fallback" })

        canvas.select(part)
        canvas.beginTitleEdit()
        try XCTUnwrap(canvas.editField).stringValue = "z"
        canvas.endTitleEdit(commit: true)

        XCTAssertTrue(
            document.sceneText?.contains("\(commandText("at", "body.Fallback")) { title z }") ?? false,
            document.sceneText ?? "")
        XCTAssertEqual(canvas.placed(at: part)?.r.prop("title")?.text(0), "z")
        XCTAssertNil(canvas.message)
    }

    /// Two parts with one name cannot be told apart by an at path, so the canvas refuses and keeps the text.
    func testAPartWithNoUniqueNameIsRefused() throws {
        let document = try document(
            """
            element Screen {
                use tpl.Box as b
            }

            element tpl {
                item Box {
                    item Chip { title A }
                    item Chip { title B }
                }
            }
            """)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let instance = try XCTUnwrap(path(in: canvas) { $0.inst })
        let second = instance + [1]  // the second Chip among the drawn siblings: its name is chip#1

        canvas.select(second)
        canvas.beginTitleEdit()
        try XCTUnwrap(canvas.editField).stringValue = "C"
        canvas.endTitleEdit(commit: true)

        XCTAssertEqual(
            canvas.message, "Not applied: the item has no unique name inside the instance, edit it in the use")
        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(canvas.selection, second, "a refused edit keeps the selection")
    }

    // MARK: - Drag

    /// scene-text.tenn writes LeafTitle at pos 160 -20; a drag of 30 right and 10 down keeps pos y up.
    func testADragWritesThePositionOfAFreeItem() throws {
        let document = try document(String(contentsOf: repo.appendingPathComponent("web/fixtures/scene/scene-text.tenn"), encoding: .utf8))
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let p = Scene.Point(x: 220, y: 40)  // the middle of LeafTitle
        let path = try XCTUnwrap(canvas.hitItem(p))
        canvas.select(path)

        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(Scene.Point(x: p.x + 30, y: p.y + 10))
        canvas.endDrag()

        XCTAssertEqual(
            document.sceneText, before.replacingOccurrences(of: "pos 160 -20", with: "pos 190 -30"))
        XCTAssertEqual(canvas.placed(at: path)?.x, 190, "the canvas draws the item where the drag left it")
        XCTAssertEqual(canvas.placed(at: path)?.y, 30, "pos y up, the screen y down")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        canvas.show(document.sceneTree)
        XCTAssertEqual(canvas.placed(at: path)?.x, 160, "undo puts the item back")
    }

    /// A part with a pos of its own moves by an at override in its use.
    func testADragOfAPartWritesPosInItsUse() throws {
        let document = try document(
            """
            element Screen {
                use tpl.Box as b
            }

            element tpl {
                item Box {
                    width 100
                    height 100
                    item Dot { title d; pos 10 10 }
                }
            }
            """)
        let canvas = try canvas(document)
        let path = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Dot" })
        let dot = try XCTUnwrap(canvas.placed(at: path))
        canvas.select(path)

        XCTAssertTrue(canvas.beginDrag(Scene.Point(x: dot.x + dot.w / 2, y: dot.y + dot.h / 2)))
        canvas.moveDrag(Scene.Point(x: dot.x + dot.w / 2 + 5, y: dot.y + dot.h / 2 - 7))
        canvas.endDrag()

        XCTAssertTrue(
            document.sceneText?.contains("\(commandText("at", "Dot")) { pos 15 17 }") ?? false,
            document.sceneText ?? "")
        XCTAssertEqual(canvas.placed(at: path)?.x, 15, "the part draws the override")
        XCTAssertEqual(canvas.placed(at: path)?.y, -17, "pos y up, the screen y down")
    }

    /// A click on a node inside an auto-layout moves the container it sits in, as movable does: the pos
    /// goes into the use of the instance, not into an at override of the leaf.
    func testADragOfAFlowItemMovesItsContainer() throws {
        let document = try document(
            """
            element Screen {
                use tpl.Col as c
            }

            element tpl {
                item Col {
                    auto-layout column
                    width 50
                    item Leaf { title x }
                }
            }
            """)
        let canvas = try canvas(document)
        let path = try XCTUnwrap(path(in: canvas) { $0.src?.key == "Leaf" })
        let leaf = try XCTUnwrap(canvas.placed(at: path))
        canvas.select(path)

        XCTAssertTrue(canvas.beginDrag(Scene.Point(x: leaf.x + leaf.w / 2, y: leaf.y + leaf.h / 2)))
        canvas.moveDrag(Scene.Point(x: leaf.x + leaf.w / 2 + 4, y: leaf.y + leaf.h / 2 + 6))
        canvas.endDrag()

        XCTAssertTrue(
            document.sceneText?.contains("use tpl.Col as c { pos 4 -6 }") ?? false, document.sceneText ?? "")
        XCTAssertFalse(document.sceneText?.contains("at ") ?? true, "the leaf has no place of its own")
    }

    func testAPressWithoutAMoveWritesNothing() throws {
        let document = try document(String(contentsOf: repo.appendingPathComponent("web/fixtures/scene/scene-text.tenn"), encoding: .utf8))
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let p = Scene.Point(x: 220, y: 40)
        canvas.select(try XCTUnwrap(canvas.hitItem(p)))

        XCTAssertTrue(canvas.beginDrag(p))
        canvas.endDrag()

        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.isDocumentEdited)
    }

    // MARK: - Drag and links

    /// Two free siblings and a link, B far enough that the edge anchors barely turn as A moves.
    private let linkedDoc = """
        element Screen {
            item Stage {
                auto-layout abs
                width 1200
                height 300
                item A { title a; pos 0 0; width 80; height 40 }
                item B { title b; pos 1000 0; width 80; height 40 }
                link "A" "B"
            }
        }
        """

    /// The points of the one link of the screen, in the coordinates of the item that owns it.
    private func linkPoints(_ canvas: SceneCanvasView) throws -> [Scene.Point] {
        let links = try XCTUnwrap(canvas.screen?.links())
        XCTAssertEqual(links.count, 1, "the fixture writes one link")
        return try XCTUnwrap(links.first).path.map { step in
            switch step {
            case let .move(x, y), let .line(x, y): return Scene.Point(x: x, y: y)
            case let .quad(_, _, x, y): return Scene.Point(x: x, y: y)
            }
        }
    }

    /// The first point is the end near A; it follows the box while the drag is in flight, before the edit.
    /// The anchor slides a little along the edge as the line turns, so the delta is not exact.
    func testALinkFollowsTheDraggedItemBeforeTheMouseIsReleased() throws {
        let document = try document(linkedDoc)
        let canvas = try canvas(document)
        let a = try XCTUnwrap(path(in: canvas) { $0.src?.key == "A" })
        let box = try XCTUnwrap(canvas.placed(at: a))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        let before = try linkPoints(canvas)
        canvas.select(a)

        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(Scene.Point(x: p.x + 30, y: p.y + 10))

        let after = try linkPoints(canvas)
        let from = try XCTUnwrap(before.first)
        let moved = try XCTUnwrap(after.first)
        XCTAssertEqual(moved.x - from.x, 30, accuracy: 1, "the end near A moves with it")
        XCTAssertEqual(moved.y - from.y, 10, accuracy: 1, "the screen y down, as the pointer")
        XCTAssertEqual(try XCTUnwrap(after.last).x, try XCTUnwrap(before.last).x, accuracy: 1, "B stays")
        canvas.endDrag()
    }

    /// A press that never moves the pointer shifts neither the frame nor the line drawn from it.
    func testAClickOnALinkedItemLeavesTheLinkAlone() throws {
        let document = try document(linkedDoc)
        let canvas = try canvas(document)
        let a = try XCTUnwrap(path(in: canvas) { $0.src?.key == "A" })
        let box = try XCTUnwrap(canvas.placed(at: a))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        let before = try linkPoints(canvas)
        let frame = try XCTUnwrap(canvas.screen?.p.frames[ObjectIdentifier(box.r)])
        let x = frame.rx
        let y = frame.ry
        canvas.select(a)

        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(p)
        canvas.endDrag()

        XCTAssertEqual(frame.rx, x)
        XCTAssertEqual(frame.ry, y)
        let after = try linkPoints(canvas)
        XCTAssertEqual(try XCTUnwrap(after.first).x, try XCTUnwrap(before.first).x, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(after.first).y, try XCTUnwrap(before.first).y, accuracy: 1e-9)
    }

    /// The release writes pos and the rebuilt screen draws the link where the drag drew it.
    func testARebuiltScreenLinksTheItemAtItsWrittenPos() throws {
        let document = try document(linkedDoc)
        let canvas = try canvas(document)
        let a = try XCTUnwrap(path(in: canvas) { $0.src?.key == "A" })
        let box = try XCTUnwrap(canvas.placed(at: a))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        canvas.select(a)
        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(Scene.Point(x: p.x + 30, y: p.y + 10))
        let during = try linkPoints(canvas)
        canvas.endDrag()

        XCTAssertTrue(document.sceneText?.contains("pos 30 -10") ?? false, document.sceneText ?? "")
        let moved = try XCTUnwrap(canvas.placed(at: a))
        XCTAssertEqual(moved.x, 30)
        XCTAssertEqual(moved.y, 10, "pos y up, the screen y down")
        let after = try linkPoints(canvas)
        XCTAssertEqual(try XCTUnwrap(after.first).x, try XCTUnwrap(during.first).x, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(after.first).y, try XCTUnwrap(during.first).y, accuracy: 1e-9)
    }

    /// A document refuses an item of a mounted file: the rebuilt screen undoes the drag, links with it.
    func testARefusedDragLeavesTheLinkWhereItWas() throws {
        let root = try workspace()
        let library = root.appendingPathComponent("linked-kit.tenn")
        let libraryText = """
            item Card {
                item A { title a; pos 0 0; width 80; height 40 }
                item B { title b; pos 400 0; width 80; height 40 }
                link "A" "B"
            }
            """
        try libraryText.write(to: library, atomically: true, encoding: .utf8)
        let document = try document(
            """
            element lib --from-file "linked-kit.tenn"

            element Screen {
                use lib.Card as card
            }
            """, in: root)
        let before = try XCTUnwrap(document.sceneText)
        let canvas = try canvas(document)
        let a = try XCTUnwrap(path(in: canvas) { $0.src?.key == "A" }, "a drawn node of the mounted file")
        let box = try XCTUnwrap(canvas.placed(at: a))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        let link = try linkPoints(canvas)
        canvas.select(a)

        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(Scene.Point(x: p.x + 30, y: p.y + 10))
        XCTAssertEqual(
            try XCTUnwrap(linkPoints(canvas).first).x - (try XCTUnwrap(link.first).x), 30, accuracy: 1,
            "the link follows the drag before the edit is refused")
        canvas.endDrag()

        XCTAssertEqual(canvas.message, "linked-kit.tenn is a mounted file: open it to edit it")
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(try String(contentsOf: library, encoding: .utf8), libraryText)
        let after = try linkPoints(canvas)
        XCTAssertEqual(try XCTUnwrap(after.first).x, try XCTUnwrap(link.first).x, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(after.first).y, try XCTUnwrap(link.first).y, accuracy: 1e-9)
    }

    // MARK: - Window

    func testSceneCodeRejectsInvalidAndEmptyTextAndUndoesValidEdit() async throws {
        let source = "element Screen {\n    auto-layout row\n    item Box { title Original }\n}\n"
        let document = try document(source)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let box = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Box" })
        canvas.select(box)
        let editor = try XCTUnwrap(vc.textView)
        XCTAssertTrue(editor.isEditable)
        for panel in ["", "item Box {"] {
            editor.string = panel
            vc.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
            try await Task.sleep(nanoseconds: 500_000_000)
            XCTAssertEqual(document.sceneText, source)
        }
        editor.string = "item Box { title Updated }"
        vc.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(document.sceneText, source.replacingOccurrences(of: "Original", with: "Updated"))
        try XCTUnwrap(document.undoManager).undo()
        XCTAssertEqual(document.sceneText, source)
    }

    /// The double click, on the canvas of a real window, reaches the document the canvas was given.
    func testADoubleClickOpensTheTitleField() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        XCTAssertTrue(canvas.document === document, "the canvas writes through the document of its window")
        XCTAssertNotNil(canvas.screen)

        let at = canvas.convert(canvas.viewPoint(Scene.Point(x: 220, y: 40)), to: nil)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: at, modifierFlags: [], timestamp: 0,
                windowNumber: vc.view.window?.windowNumber ?? 0, context: nil, eventNumber: 1, clickCount: 2,
                pressure: 1))
        canvas.mouseDown(with: event)

        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "LeafTitle")
        let field = try XCTUnwrap(canvas.editField, "a double click opens the title field")
        XCTAssertEqual(field.stringValue, "Titled")
        // The field sits on the box the canvas draws for the item, not on a text rect of its own.
        let corner = canvas.viewPoint(Scene.Point(x: 160, y: 20))
        XCTAssertEqual(field.frame.minX, corner.x, accuracy: 0.01)
        XCTAssertEqual(field.frame.minY, corner.y, accuracy: 0.01)
        XCTAssertEqual(field.frame.width, 120 * canvas.zoom, accuracy: 0.01)

        let before = try String(contentsOf: url, encoding: .utf8)
        field.stringValue = "Edited title"
        canvas.endTitleEdit(commit: true)
        XCTAssertNotEqual(document.sceneText, before, "the double click commits through the document")
        XCTAssertEqual(
            canvas.placed(at: canvas.selection)?.r.prop("title")?.text(0), "Edited title",
            "the window reloads the canvas")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(
            canvas.placed(at: canvas.selection)?.r.prop("title")?.text(0), "Titled", "the undo reaches the canvas")
    }

    /// A drag of real events through the canvas of a window writes the new pos through the document.
    func testADragInTheWindowWritesThePosition() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)

        let down = canvas.viewPoint(Scene.Point(x: 220, y: 40))
        // the first click selects; the press on the selection is what a drag picks the item up with
        canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, down, in: canvas))
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "LeafTitle")
        canvas.mouseDown(with: try mouse(.leftMouseDown, down, in: canvas))

        let up = canvas.viewPoint(Scene.Point(x: 250, y: 50))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, up, in: canvas))
        canvas.mouseUp(with: try mouse(.leftMouseUp, up, in: canvas))

        let text = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(text.contains("pos 190 -30"), text)
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.x, 190, "the drawing follows the drag")
    }

    // MARK: - Items pane

    /// The rows under the element and under an item, as the Items pane lists them: a row per drawn item,
    /// kids only where something is drawn under it.
    func testItemRowsFollowTheDrawnTree() throws {
        let canvas = try canvas(text: pickDoc)
        let top = canvas.itemRows()
        XCTAssertEqual(top.map(\.label), ["Row"])
        XCTAssertTrue(top[0].kids)
        XCTAssertEqual(canvas.itemRows(top[0].path).map(\.label), ["one", "two"])
        XCTAssertEqual(canvas.itemRows([0, 1]).map(\.label), ["Title", "Row"])
        XCTAssertFalse(canvas.itemRows([0, 1])[0].kids, "a leaf opens nothing")
        XCTAssertTrue(canvas.itemRows([0, 1])[1].kids)
        XCTAssertEqual(canvas.itemRows([9]).count, 0, "a stale path lists nothing")
    }

    // MARK: - Built screens

    /// Five elements, one item each: a screen per element, and a sixth build of the first drops its entry.
    private let cacheDoc = """
        element A {
            item One { auto-layout column; title a }
        }

        element B {
            item One { auto-layout column; title b }
        }

        element C {
            item One { auto-layout column; title c }
        }

        element D {
            item One { auto-layout column; title d }
        }

        element E {
            item One { auto-layout column; title e }
        }
        """

    /// A switch back to an element shown before draws the screen it was built into, and reports the
    /// selection as a build does.
    func testAScreenOfAnotherElementComesBackAsItWasBuilt() throws {
        let canvas = try canvas(text: cacheDoc)
        let first = try XCTUnwrap(canvas.screen)
        XCTAssertEqual(canvas.cachedScreenCount, 0, "the shown screen is not cached")
        var changes = 0
        canvas.onSelectionChange = { changes += 1 }

        canvas.showElement([1])
        XCTAssertFalse(canvas.screen === first, "another element builds its own screen")
        XCTAssertEqual(canvas.cachedScreenCount, 1)
        canvas.showElement([0])

        XCTAssertTrue(canvas.screen === first, "the screen of the first element comes back as it was built")
        XCTAssertEqual(canvas.placed(at: [0])?.r.prop("title")?.text(0), "a")
        XCTAssertEqual(changes, 2, "a cache hit reports the selection as a build does")
    }

    /// An edit loads a new tree: its screens are built again, and the entries of the old tree are gone.
    func testAnEditThatReloadsTheTreeDropsTheCachedScreens() throws {
        let document = try document(cacheDoc)
        let canvas = try canvas(document)
        let first = try XCTUnwrap(canvas.screen)
        let firstTree = try XCTUnwrap(canvas.shownTree)
        canvas.showElement([1])
        canvas.showElement([0])
        XCTAssertTrue(canvas.screen === first, "the screen comes back before the edit")
        XCTAssertEqual(canvas.cachedScreenCount, 1)

        canvas.select(try XCTUnwrap(path(in: canvas) { $0.src?.key == "One" }))
        canvas.beginTitleEdit()
        try XCTUnwrap(canvas.editField).stringValue = "Edited"
        canvas.endTitleEdit(commit: true)

        XCTAssertFalse(canvas.shownTree === firstTree, "the edit reloaded the document")
        XCTAssertFalse(canvas.screen === first, "the new tree builds the element anew")
        XCTAssertEqual(canvas.cachedScreenCount, 0, "the screens of the old tree are gone")
        XCTAssertEqual(canvas.placed(at: [0])?.r.prop("title")?.text(0), "Edited")
    }

    /// The cache holds four screens: the fifth one pushed out is the least recently shown.
    func testAFifthElementDropsTheOldestScreen() throws {
        let canvas = try canvas(text: cacheDoc)
        var screens = [try XCTUnwrap(canvas.screen)]
        for i in 1...4 {
            canvas.showElement([i])
            screens.append(try XCTUnwrap(canvas.screen))
        }
        XCTAssertEqual(canvas.cachedScreenCount, 4)

        canvas.showElement([0])
        XCTAssertFalse(canvas.screen === screens[0], "the screen of A was the oldest and is gone")
        XCTAssertEqual(canvas.cachedScreenCount, 4)
        canvas.showElement([3])
        XCTAssertTrue(canvas.screen === screens[3], "the four newest stay for a switch back")
    }

    /// The element shown and the selection of the element survive a switch away and back.
    func testTheSelectionAndTheElementStayOnTheCacheHit() throws {
        let canvas = try canvas(text: cacheDoc)
        let first = try XCTUnwrap(canvas.screen)
        canvas.select([0])
        XCTAssertNil(canvas.elementPath, "the canvas opens on the first element")

        canvas.showElement([1])
        XCTAssertEqual(canvas.elementPath, [1])
        canvas.showElement([0])

        XCTAssertEqual(canvas.elementPath, [0])
        XCTAssertTrue(canvas.screen === first)
        XCTAssertEqual(canvas.selection, [0], "the selection of the element is still there")
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.prop("title")?.text(0), "a")
    }

    /// A path an edit left behind names no element: the canvas shows the first element and keeps its own
    /// path, not the stale one.
    func testAStaleElementPathShowsTheFirstElementUnderItsOwnPath() throws {
        let canvas = try canvas(text: cacheDoc)
        canvas.showElement([2])
        XCTAssertEqual(canvas.elementPath, [2])

        canvas.showElement([9])

        XCTAssertEqual(canvas.elementPath, [0], "the stale path does not stay on the shown element")
        XCTAssertEqual(canvas.screenNode?.name, "A")
    }

    /// A cache hit draws the placed tree the first build produced, item boxes and hit-test with it.
    func testACacheHitDrawsTheItemWhereItWasBuilt() throws {
        let canvas = try canvas(text: cacheDoc)
        let before = try XCTUnwrap(canvas.placed(at: [0]))
        let box = (x: before.x, y: before.y, w: before.w, h: before.h)
        let middle = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        let hit = try XCTUnwrap(canvas.hitItem(middle))

        canvas.showElement([1])
        canvas.showElement([0])

        let after = try XCTUnwrap(canvas.placed(at: [0]))
        XCTAssertTrue(after === before, "the placed tree is the one the cache kept")
        XCTAssertEqual(after.x, box.x)
        XCTAssertEqual(after.y, box.y)
        XCTAssertEqual(after.w, box.w)
        XCTAssertEqual(after.h, box.h)
        XCTAssertEqual(canvas.hitItem(middle), hit, "the hit-test lands on the same item")
    }

    // MARK: - Title field

    /// The field over an item covers the box the canvas draws, filled and rounded as the Go editor draws
    /// it: the native bezel let the title behind it show through.
    func testTheTitleFieldIsTheItemBoxFilledAndRounded() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)
        canvas.beginTitleEdit()
        let field = try XCTUnwrap(canvas.editField, "a selected item opens the field")
        let pl = try XCTUnwrap(canvas.placed(at: path))
        let ti = try XCTUnwrap(canvas.screen?.p.texts[ObjectIdentifier(pl.r)])

        XCTAssertTrue(field.drawsBackground)
        XCTAssertFalse(field.isBordered, "no bezel over the drawn item")
        XCTAssertFalse(field.isBezeled)
        let origin = canvas.viewPoint(Scene.Point(x: pl.x, y: pl.y))
        XCTAssertEqual(
            field.frame,
            NSRect(x: origin.x, y: origin.y, width: pl.w * canvas.zoom, height: pl.h * canvas.zoom),
            "the field is the box of the item, not a text rect of its own")
        XCTAssertEqual(field.font?.pointSize, ti.font.size * canvas.zoom, "the size the item draws its title in")
        XCTAssertEqual(field.alignment, .center, "the item centres its title")
        XCTAssertEqual(try XCTUnwrap(field.backgroundColor).alphaComponent, 1, "the fill hides the title behind it")
        XCTAssertEqual(field.layer?.cornerRadius, 8, "no corner-radius written: the Go editor uses 8")

        canvas.endTitleEdit(commit: false)
        XCTAssertNil(canvas.editField)
        XCTAssertNil(field.superview, "the field leaves the canvas with the edit")
    }

    /// corner-radius comes from the item, kept inside half the field and never under two points.
    func testTheTitleFieldCornersFollowTheItem() throws {
        let canvas = try canvas(
            text: """
                element A {
                    item Round { width 120; height 40; title "R"; corner-radius 30 }
                    item Square { width 120; height 40; title "S"; corner-radius 1 }
                }
                """)

        for (path, radius) in [([0], CGFloat(20)), ([1], CGFloat(2))] {
            canvas.select(path)
            canvas.beginTitleEdit()
            let field = try XCTUnwrap(canvas.editField, "an item of the element opens the field")
            XCTAssertEqual(field.layer?.cornerRadius, radius, "radius of the item at \(path)")
            canvas.endTitleEdit(commit: false)
        }
    }

    // MARK: - Camera

    /// The scene point under the pointer stays there while the zoom grows, as ZoomCamera of Go.
    func testZoomKeepsThePointUnderThePointer() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let p = NSPoint(x: 200, y: 150)
        let before = canvas.scenePoint(p)

        canvas.zoom(by: 2, around: p)

        XCTAssertEqual(canvas.zoom, 2, accuracy: 1e-9)
        XCTAssertEqual(canvas.scenePoint(p).x, before.x, accuracy: 0.001)
        XCTAssertEqual(canvas.scenePoint(p).y, before.y, accuracy: 0.001)
    }

    func testZoomStopsAtTheLimits() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")

        canvas.zoom(by: 1000, around: .zero)
        XCTAssertEqual(canvas.zoom, SceneCanvasView.maxZoom, accuracy: 1e-9)
        XCTAssertEqual(canvas.zoom, 64, accuracy: 1e-9)

        canvas.zoom(by: 1e-6, around: .zero)
        XCTAssertEqual(canvas.zoom, SceneCanvasView.minZoom, accuracy: 1e-9)
        XCTAssertEqual(canvas.zoom, 0.02, accuracy: 1e-9)
    }

    /// Zoom In divides the zoom by 0.75 and Zoom Out multiplies it, as SceneDrawView and ZoomStep.
    func testTheToolbarZoomsByTheGoStep() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        XCTAssertTrue(
            canvas.responds(to: #selector(SceneDrawView.zoomIn(_:))),
            "the View menu zoom items reach the scene canvas by the same selector")

        canvas.zoomIn(nil)
        XCTAssertEqual(canvas.zoom, 1 / 0.75, accuracy: 1e-9)
        canvas.zoomOut(nil)
        XCTAssertEqual(canvas.zoom, 1, accuracy: 1e-9)
    }

    /// Reset Zoom goes back to 100% with the content centred, as Go's resetZoom and the classic canvas.
    func testResetZoomGoesToOneAndCentresTheContent() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let screen = try XCTUnwrap(canvas.screen)
        var reported: [Int] = []
        canvas.onZoomChange = { reported.append($0) }
        canvas.frame = NSRect(origin: .zero, size: NSSize(width: 335, height: 225))
        canvas.zoom = 3
        canvas.scroll(by: NSPoint(x: 40, y: -20))

        canvas.resetZoom(nil)

        XCTAssertEqual(canvas.zoom, 1, accuracy: 1e-9)
        XCTAssertEqual(canvas.pan, .zero, "Reset Zoom drops the pan")
        XCTAssertEqual(reported.last, 100, "Reset Zoom reports 100%")
        let centre = canvas.scenePoint(NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY))
        XCTAssertEqual(centre.x, screen.w / 2, accuracy: 0.001, "100% is centred, with no pan")
        XCTAssertEqual(centre.y, screen.h / 2, accuracy: 0.001)
    }

    /// A pan moves the picture by the delta, and the two mappings still invert each other.
    func testAPanMovesThePictureAndKeepsTheMapping() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let origin = canvas.viewPoint(Scene.Point())

        canvas.scroll(by: NSPoint(x: 30, y: -12))

        let moved = canvas.viewPoint(Scene.Point())
        XCTAssertEqual(moved.x - origin.x, 30, accuracy: 1e-9)
        XCTAssertEqual(moved.y - origin.y, -12, accuracy: 1e-9)
        let p = NSPoint(x: 123, y: 77)
        let s = canvas.scenePoint(p)
        XCTAssertEqual(canvas.viewPoint(s).x, p.x, accuracy: 0.001)
        XCTAssertEqual(canvas.viewPoint(s).y, p.y, accuracy: 0.001)
    }

    /// A clip larger than the content lets the camera pan, and a layout after that keeps the camera.
    func testTheContainerLetsTheCameraPanOverALargeClip() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let scroll = SceneCanvasScrollView()
        scroll.frame = NSRect(origin: .zero, size: NSSize(width: 1200, height: 900))
        scroll.show(try SceneLoader(root: root).load(url.lastPathComponent))
        scroll.layout()
        XCTAssertEqual(scroll.canvas.zoom, 1, accuracy: 1e-9, "a clip larger than the content fits at 1")

        let before = scroll.canvas.viewPoint(Scene.Point())
        scroll.canvas.scroll(by: NSPoint(x: 25, y: 15))
        XCTAssertEqual(scroll.canvas.viewPoint(Scene.Point()).x - before.x, 25, accuracy: 1e-9)
        XCTAssertEqual(scroll.canvas.viewPoint(Scene.Point()).y - before.y, 15, accuracy: 1e-9)

        scroll.layout()
        XCTAssertEqual(
            scroll.canvas.viewPoint(Scene.Point()).x - before.x, 25, accuracy: 1e-9,
            "a layout keeps the camera")
    }

    /// The View menu reaches the canvas through the window controller while Items keeps the focus.
    func testTheViewMenuZoomCommandsReachTheCanvasWhenFocusIsOutsideIt() throws {
        let root = try workspace()
        let document = try openTestDocument(copy("web/fixtures/scene/scene-text.tenn", to: root))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let window = try XCTUnwrap(vc.view.window)
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.shownCanvas)
        let outline = try XCTUnwrap(vc.outlineSidebarController?.itemsOutlineView)

        XCTAssertTrue(window.makeFirstResponder(outline))
        XCTAssertTrue(window.firstResponder === outline)
        XCTAssertFalse(window.firstResponder === canvas)
        XCTAssertTrue(window.contentViewController === vc)

        var responder: NSResponder? = outline.nextResponder
        while let next = responder, next !== vc {
            responder = next.nextResponder
        }
        XCTAssertTrue(responder === vc, "the ViewController is not in the responder chain")

        let menu = try XCTUnwrap(NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == "View" })
        let fit = try XCTUnwrap(menu.items.first { $0.action == #selector(ViewController.zoomToFitAction(_:)) })
        let selection = try XCTUnwrap(
            menu.items.first { $0.action == #selector(ViewController.zoomToSelectionAction(_:)) })
        XCTAssertEqual(fit.keyEquivalent, "9")
        XCTAssertEqual(fit.keyEquivalentModifierMask, .command)
        XCTAssertEqual(selection.keyEquivalent, "")
        XCTAssertNil(fit.target)
        XCTAssertNil(selection.target)
        XCTAssertTrue(vc.validateMenuItem(fit))
        XCTAssertTrue(vc.validateMenuItem(selection))

        let screen = try XCTUnwrap(canvas.screen)
        canvas.frame = NSRect(origin: .zero, size: NSSize(width: 335, height: 225))
        canvas.zoom = 3
        canvas.scroll(by: NSPoint(x: 40, y: -20))
        XCTAssertTrue(window.makeFirstResponder(outline))
        let fitAction = try XCTUnwrap(fit.action)
        XCTAssertEqual(fitAction, #selector(ViewController.zoomToFitAction(_:)))
        XCTAssertTrue(NSApp.sendAction(fitAction, to: vc, from: fit))
        let content = SceneCanvasView.contentSize(screen)
        XCTAssertEqual(
            canvas.zoom,
            SceneCanvasView.fitZoom(content.width, content.height, canvas.bounds.width, canvas.bounds.height),
            accuracy: 1e-9)
        XCTAssertEqual(canvas.pan, .zero)

        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)
        let pl = try XCTUnwrap(canvas.placed(at: path))
        canvas.frame = NSRect(origin: .zero, size: NSSize(width: 800, height: 600))
        XCTAssertTrue(window.makeFirstResponder(outline))
        let selectionAction = try XCTUnwrap(selection.action)
        XCTAssertEqual(selectionAction, #selector(ViewController.zoomToSelectionAction(_:)))
        XCTAssertTrue(NSApp.sendAction(selectionAction, to: vc, from: selection))
        XCTAssertEqual(
            canvas.zoom, SceneCanvasView.clampZoom(0.9 * min(800 / pl.w, 600 / pl.h)), accuracy: 1e-9)
        let centre = canvas.viewPoint(Scene.Point(x: pl.x + pl.w / 2, y: pl.y + pl.h / 2))
        XCTAssertEqual(centre.x, canvas.bounds.midX, accuracy: 1e-6)
        XCTAssertEqual(centre.y, canvas.bounds.midY, accuracy: 1e-6)
    }

    /// Fit fills a frame smaller than the screen, as Go's FitCamera: no pan, both corners inside.
    func testZoomToFitFitsTheScreenAndDropsThePan() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let screen = try XCTUnwrap(canvas.screen)
        canvas.frame = NSRect(origin: .zero, size: NSSize(width: 335, height: 225))
        canvas.zoom = 3
        canvas.scroll(by: NSPoint(x: 40, y: -20))

        canvas.zoomToFit(nil)

        let content = SceneCanvasView.contentSize(screen)
        XCTAssertEqual(
            canvas.zoom,
            SceneCanvasView.fitZoom(content.width, content.height, canvas.bounds.width, canvas.bounds.height),
            accuracy: 1e-9)
        XCTAssertEqual(canvas.pan, .zero)
        for p in [Scene.Point(x: 0, y: 0), Scene.Point(x: screen.w, y: screen.h)] {
            let v = canvas.viewPoint(p)
            XCTAssertTrue(canvas.bounds.contains(NSPoint(x: v.x, y: v.y)), "a screen corner is outside the view")
        }
    }

    /// Selection centres the drawn item and leaves 10% on the tighter axis, as Go's zoomToSelection.
    func testZoomToSelectionCentresTheItemWithAReserve() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        let path = try XCTUnwrap(canvas.hitItem(Scene.Point(x: 220, y: 40)))
        canvas.select(path)
        let pl = try XCTUnwrap(canvas.placed(at: path))
        canvas.frame = NSRect(origin: .zero, size: NSSize(width: 800, height: 600))

        canvas.zoomToSelection(nil)

        let expected = SceneCanvasView.clampZoom(0.9 * min(800 / pl.w, 600 / pl.h))
        XCTAssertEqual(canvas.zoom, expected, accuracy: 1e-9)
        let centre = canvas.viewPoint(Scene.Point(x: pl.x + pl.w / 2, y: pl.y + pl.h / 2))
        XCTAssertEqual(centre.x, canvas.bounds.midX, accuracy: 1e-6)
        XCTAssertEqual(centre.y, canvas.bounds.midY, accuracy: 1e-6)
        let ratioW = pl.w * canvas.zoom / canvas.bounds.width
        let ratioH = pl.h * canvas.zoom / canvas.bounds.height
        XCTAssertLessThanOrEqual(ratioW, 0.9 + 1e-9)
        XCTAssertLessThanOrEqual(ratioH, 0.9 + 1e-9)
        XCTAssertEqual(max(ratioW, ratioH), 0.9, accuracy: 1e-9, "the tighter axis fills the reserve")
    }

    /// Without a drawn selection the command leaves the camera alone, as Go's zoomToSelection.
    func testZoomToSelectionLeavesTheCameraWithoutADrawnSelection() throws {
        let canvas = try canvas("web/fixtures/scene/scene-text.tenn")
        XCTAssertNil(canvas.selection)
        canvas.zoom = 3
        canvas.scroll(by: NSPoint(x: 40, y: -20))
        let pan = canvas.pan

        canvas.zoomToSelection(nil)

        XCTAssertEqual(canvas.zoom, 3, accuracy: 1e-9)
        XCTAssertEqual(canvas.pan, pan)
    }

    /// A zero-size item cannot fit, so the command keeps the camera, as Go's pl.W <= 0 guard.
    func testZoomToSelectionLeavesTheCameraForAZeroSizeItem() throws {
        let canvas = try canvas(
            text: """
                element A {
                    item Zero { width 0; height 0 }
                }
                """)
        canvas.select([0])
        let zero = try XCTUnwrap(canvas.placed(at: [0]))
        XCTAssertEqual(zero.r.name, "Zero")
        XCTAssertEqual(zero.w, 0, accuracy: 1e-9)
        canvas.zoom = 3
        canvas.scroll(by: NSPoint(x: 40, y: -20))
        let pan = canvas.pan

        canvas.zoomToSelection(nil)

        XCTAssertEqual(canvas.zoom, 3, accuracy: 1e-9)
        XCTAssertEqual(canvas.pan, pan)
    }

}
