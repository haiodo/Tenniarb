//
//  CompareTests.swift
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

/// Compare mode of a document, a scene or a classic diagram: the last commit against the text the window
/// holds. The reports are built without windows; a document is closed unedited by the shared support. The
/// `applyClassicTextEdit` -> `notifyChanges` refresh runs only in a window.
@MainActor
final class CompareTests: SceneDocumentTestCase {
    private let screen = """
        element "Screen" {
          width 240
          item Window { auto-layout column }
        }

        """
    private let editedScreen = """
        element "Screen" {
          width 200
          item Window { auto-layout column }
        }

        """

    /// The printed form of a classic model: a classic document edits the model, so the window's text is
    /// what toTennStr writes, not the bytes on disk.
    private let classic = """
        element "Card" {
            width 240
            item "Header" {
                title "Header"
            }
            item "Body" {
                title "Body"
            }
        }
        """
    private let editedClassic = """
        element "Card" {
            width 200
            item "Header" {
                title "Title"
            }
            item "Footer" {
                title "Footer"
            }
        }
        """

    func testStartBuildsTheReportOfTheLastCommit() throws {
        let root = try workspace(["Screen.tenn": screen])
        try commit(root, "Screen.tenn")
        try editedScreen.write(to: root.appendingPathComponent("Screen.tenn"), atomically: true, encoding: .utf8)
        let document = try openTestDocument(root.appendingPathComponent("Screen.tenn"))

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        let report = try XCTUnwrap(compare.report)
        XCTAssertEqual(report.count(.changed), 1)
        XCTAssertEqual(compare.changedPaths(), ["Screen"])
        XCTAssertEqual(compare.summary(), "Against HEAD: 1 changed")
        XCTAssertTrue(compare.frames().contains { $0.path == "Screen" && $0.color == CompareController.color(.changed) })

        let labels = labels(compare.rows())
        XCTAssertTrue(labels.contains("Screen  changed  1"), "\(labels)")
        XCTAssertTrue(labels.contains("width  240 -> 200"), "\(labels)")

        compare.close()
        XCTAssertFalse(compare.isOn)
        XCTAssertTrue(compare.rows().isEmpty)
        XCTAssertEqual(compare.summary(), "")
    }

    func testADocumentOutsideARepositoryHasNoComparison() throws {
        let root = try workspace(["Screen.tenn": screen])
        guard Diff.repo(root) == nil else {
            throw XCTSkip("the scratch folder is inside a repository")
        }
        let document = try openTestDocument(root.appendingPathComponent("Screen.tenn"))

        let compare = CompareController(document: document)
        XCTAssertFalse(compare.start())
        XCTAssertFalse(compare.isOn)
        XCTAssertEqual(compare.message, "The file is not in a git repository: there is no version to compare with")
        XCTAssertTrue(compare.rows().isEmpty)
    }

    func testAnUntrackedFileHasNoVersionAtHead() throws {
        let root = try workspace(["Screen.tenn": screen])
        try git(root, ["init"])
        try git(root, ["config", "user.email", "test@example.com"])
        try git(root, ["config", "user.name", "Test"])
        let document = try openTestDocument(root.appendingPathComponent("Screen.tenn"))

        let compare = CompareController(document: document)
        XCTAssertFalse(compare.start())
        XCTAssertFalse(compare.isOn)
        XCTAssertTrue(try XCTUnwrap(compare.message).contains("has no version at HEAD"), compare.message ?? "")
    }

    func testRefreshComparesTheEditedTextAgain() throws {
        let root = try workspace(["Screen.tenn": screen])
        try commit(root, "Screen.tenn")
        let url = root.appendingPathComponent("Screen.tenn")
        let document = try openTestDocument(url)

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        XCTAssertEqual(compare.summary(), "No changes against HEAD")

        let text = try XCTUnwrap(document.sceneText)
        let range = try XCTUnwrap(text.range(of: "240"))
        let start = text.utf8.distance(from: text.startIndex, to: range.lowerBound)
        try document.applySceneEdit(
            Scene.TextEdit(start: start, end: start + "240".utf8.count, new: "200"), in: "Screen.tenn")

        compare.refresh()
        XCTAssertEqual(try XCTUnwrap(compare.report).count(.changed), 1)
        XCTAssertEqual(compare.summary(), "Against HEAD: 1 changed")
        XCTAssertEqual(compare.changedPaths(), ["Screen"])
    }

    func testAChangedItemIsNamedFromItsElement() throws {
        let root = try workspace(["Screen.tenn": screen])
        try commit(root, "Screen.tenn")
        let edited = try replace(screen, "item Window { auto-layout column }", "item Window { auto-layout column; gap 10 }")
        try edited.write(to: root.appendingPathComponent("Screen.tenn"), atomically: true, encoding: .utf8)
        let document = try openTestDocument(root.appendingPathComponent("Screen.tenn"))

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        XCTAssertEqual(compare.changedPaths(), ["Screen.Window"])
        let node = try XCTUnwrap(try XCTUnwrap(compare.report).node("Screen.Window"))
        XCTAssertEqual(node.element, "Screen")
        XCTAssertEqual(node.sel, "Window")
        XCTAssertTrue(compare.frames().contains { $0.path == "Screen.Window" })
        XCTAssertNotNil(node.new, "the node of the current version is where a row selects it")
    }

    /// Show on Canvas brings the node of a report row onto the view: a camera panned away moves onto it,
    /// as go/app's selectCompare -> showSelection(..., true).
    func testShowOnCanvasCentresANodeOffTheView() throws {
        let root = try workspace(["Screen.tenn": screen])
        try commit(root, "Screen.tenn")
        let edited = try replace(screen, "item Window { auto-layout column }", "item Window { auto-layout column; gap 10 }")
        try edited.write(to: root.appendingPathComponent("Screen.tenn"), atomically: true, encoding: .utf8)
        let document = try openTestDocument(root.appendingPathComponent("Screen.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        vc.toggleCompare(nil)
        let source = try XCTUnwrap(vc.worldTree.dataSource as? CompareOutlineSource)

        func find(_ rows: [CompareController.Row]) -> CompareController.Row? {
            for row in rows {
                if row.node?.sel == "Window" { return row }
                if let hit = find(row.kids) { return hit }
            }
            return nil
        }
        let row = try XCTUnwrap(find(source.topRows))
        canvas.pan = NSPoint(x: 4000, y: 4000)  // the user panned the camera away

        vc.worldTree.selectRowIndexes(IndexSet([vc.worldTree.row(forItem: row)]), byExtendingSelection: false)

        XCTAssertEqual(canvas.selectedNode?.name, "Window")
        let placed = try XCTUnwrap(canvas.placed(at: canvas.selection))
        let centre = canvas.viewPoint(Scene.Point(x: placed.x + placed.w / 2, y: placed.y + placed.h / 2))
        XCTAssertEqual(centre.x, canvas.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(centre.y, canvas.bounds.midY, accuracy: 0.5)
    }

    // MARK: - Revert

    func testRevertWritesTheCommittedTextBackAsOneUndoStep() throws {
        let root = try workspace(["Screen.tenn": screen])
        try commit(root, "Screen.tenn")
        let url = root.appendingPathComponent("Screen.tenn")
        try editedScreen.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        XCTAssertEqual(compare.changedPaths(), ["Screen"])

        XCTAssertNil(compare.revert(path: "Screen"), "the revert of a changed node goes in")
        XCTAssertEqual(document.sceneText, screen)
        XCTAssertEqual(compare.summary(), "No changes against HEAD")
        XCTAssertTrue(compare.changedPaths().isEmpty)
        XCTAssertEqual(compare.revert(path: "Screen"), "The node is the same as HEAD")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, editedScreen, "one undo step takes the revert back")
    }

    /// A routed edit of a mounted file is visible in the master's comparison: the new side reads the open
    /// window's text, and the revert goes to that window as one undo step there.
    func testCompareSeesARoutedLibraryEditAndRevertsItInItsWindow() throws {
        let libraryText = "item \"A\" { auto-layout abs; width 100 }\n"
        let root = try workspace([
            "Screen.tenn": "element \"Kit\" --from-file \"lib.tenn\"\n",
            "lib.tenn": libraryText,
        ])
        try commit(root, "Screen.tenn")
        try git(root, ["add", "lib.tenn"])
        try git(root, ["commit", "-m", "the library"])
        let master = try openTestDocument(root.appendingPathComponent("Screen.tenn"))
        let library = try openTestDocument(root.appendingPathComponent("lib.tenn"))
        manage([master, library])
        let source = try XCTUnwrap(master.sceneTree?.source("lib.tenn"))
        let item = try XCTUnwrap(master.sceneTree?.file("lib.tenn")?.content.first { $0.kind == .item })
        try master.applySceneEdit(try XCTUnwrap(setPropEdit(source, item, "width", "150")), in: "lib.tenn")
        let edited = try XCTUnwrap(library.sceneText)
        XCTAssertTrue(edited.contains("width 150"))

        let compare = CompareController(document: master)
        XCTAssertTrue(compare.start())
        XCTAssertEqual(compare.changedPaths(), ["Kit.A"], "the row of the mounted item is built from its own file")
        let row = try XCTUnwrap(try XCTUnwrap(compare.report).node("Kit.A"))
        XCTAssertEqual(row.props, [Diff.Prop(name: "width", old: "100", new: "150")])

        XCTAssertNil(compare.revert(path: "Kit.A"), "the revert goes to the window that holds the library")
        XCTAssertEqual(library.sceneText, libraryText)
        XCTAssertEqual(master.sceneTree?.source("lib.tenn"), libraryText, "the master reads the reverted text")
        XCTAssertEqual(compare.summary(), "No changes against HEAD")

        library.undoManager?.undo()
        XCTAssertEqual(library.sceneText, edited, "the revert is one undo step of the library")
        XCTAssertEqual(master.sceneTree?.source("lib.tenn"), edited)
    }

    // MARK: - Classic diagrams

    func testAClassicDiagramIsComparedWithTheLastCommit() throws {
        let root = try workspace(["Card.tenn": classic])
        try commit(root, "Card.tenn")
        try editedClassic.write(to: root.appendingPathComponent("Card.tenn"), atomically: true, encoding: .utf8)
        let document = try openTestDocument(root.appendingPathComponent("Card.tenn"))
        XCTAssertNil(document.sceneTree, "the fixture is a classic diagram")

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        let report = try XCTUnwrap(compare.report)
        XCTAssertEqual(report.count(.changed), 2)
        XCTAssertEqual(report.count(.added), 1)
        XCTAssertEqual(report.count(.removed), 1)
        XCTAssertEqual(compare.changedPaths(), ["Card", "Card.Header", "Card.Footer", "Card.Body"])
        XCTAssertEqual(compare.summary(), "Against HEAD: 2 changed, 1 added, 1 removed")
        let labels = labels(compare.rows())
        XCTAssertTrue(labels.contains("Card  changed  4"), "\(labels)")
        XCTAssertTrue(labels.contains("Header  changed"), "\(labels)")
        XCTAssertTrue(labels.contains("Footer  added"), "\(labels)")
        XCTAssertTrue(labels.contains("Body  removed"), "\(labels)")
        XCTAssertTrue(labels.contains("width  240 -> 200"), "\(labels)")
    }

    func testRevertOfAClassicItemIsOneUndoStep() throws {
        let root = try workspace(["Card.tenn": classic])
        try commit(root, "Card.tenn")
        let url = root.appendingPathComponent("Card.tenn")
        try editedClassic.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        let working = try XCTUnwrap(document.snapshotText())
        let store = try XCTUnwrap(document.store)
        let model = store.model

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        XCTAssertNil(compare.revert(path: "Card.Header"), "the revert of a changed item goes in")
        XCTAssertTrue(document.store === store, "the revert keeps the store")
        XCTAssertTrue(document.store?.model === model, "the revert keeps the model root")
        let reverted = try replace(working, #"title "Title""#, #"title "Header""#)
        XCTAssertEqual(document.snapshotText(), reverted)
        XCTAssertEqual(compare.changedPaths(), ["Card", "Card.Footer", "Card.Body"], "the item is the same as HEAD now")

        document.undoManager?.undo()
        XCTAssertEqual(document.snapshotText(), working, "one undo step takes the revert back")
        XCTAssertTrue(document.store === store)
        document.undoManager?.redo()
        XCTAssertEqual(document.snapshotText(), reverted, "the redo writes the revert again")
        XCTAssertTrue(document.store?.model === model)
    }

    func testRevertKeepsTheHistoryOfEarlierEdits() throws {
        let root = try workspace(["Card.tenn": classic])
        try commit(root, "Card.tenn")
        let url = root.appendingPathComponent("Card.tenn")
        try editedClassic.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        let store = try XCTUnwrap(document.store)
        let undo = try XCTUnwrap(document.undoManager)
        undo.groupsByEvent = false  // the window would close a group per edit; a test needs it explicit
        let footer = try XCTUnwrap(store.model.elements.first?.items.first { $0.name == "Footer" })
        undo.beginUndoGrouping()
        store.updateName(item: footer, "Footer 2", undoManager: undo, refresh: {})
        undo.endUndoGrouping()
        XCTAssertTrue(try XCTUnwrap(document.snapshotText()).contains(#"item "Footer 2""#))

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        undo.beginUndoGrouping()
        XCTAssertNil(compare.revert(path: "Card.Header"))
        undo.endUndoGrouping()

        undo.undo()
        let working = try XCTUnwrap(document.snapshotText())
        XCTAssertTrue(working.contains(#"item "Footer 2""#), "only the revert is undone")
        XCTAssertTrue(working.contains(#"title "Title""#))
        undo.undo()
        XCTAssertEqual(document.snapshotText(), editedClassic, "the edit before the revert is undone too")
        XCTAssertTrue(document.store === store, "the history runs on the same store")
    }

    func testTwoRevertsUndoAndRedoOneByOne() throws {
        let root = try workspace(["Card.tenn": classic])
        try commit(root, "Card.tenn")
        let url = root.appendingPathComponent("Card.tenn")
        try editedClassic.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        let undo = try XCTUnwrap(document.undoManager)
        undo.groupsByEvent = false
        let working = try XCTUnwrap(document.snapshotText())
        let headerReverted = try replace(working, #"title "Title""#, #"title "Header""#)
        let footer = try XCTUnwrap(headerReverted.range(of: "    item \"Footer\" {\n        title \"Footer\"\n    }\n"))
        let bothReverted = headerReverted.replacingCharacters(in: footer, with: "")

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        undo.beginUndoGrouping()
        XCTAssertNil(compare.revert(path: "Card.Header"))
        undo.endUndoGrouping()
        XCTAssertEqual(document.snapshotText(), headerReverted)
        undo.beginUndoGrouping()
        XCTAssertNil(compare.revert(path: "Card.Footer"))
        undo.endUndoGrouping()
        XCTAssertEqual(document.snapshotText(), bothReverted)

        undo.undo()
        XCTAssertEqual(document.snapshotText(), headerReverted, "the second revert is undone")
        undo.undo()
        XCTAssertEqual(document.snapshotText(), working, "the first revert is undone")
        undo.redo()
        XCTAssertEqual(document.snapshotText(), headerReverted)
        undo.redo()
        XCTAssertEqual(document.snapshotText(), bothReverted)
    }

    /// The window loads a view but is not shown: enough for the selection and the camera of the classic
    /// canvas. A revert that drops the selected item keeps its element.
    func testARevertThatDropsTheSelectedItemKeepsTheElementAndCamera() throws {
        let root = try workspace(["Card.tenn": classic])
        try commit(root, "Card.tenn")
        let url = root.appendingPathComponent("Card.tenn")
        try editedClassic.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let card = try XCTUnwrap(document.store?.model.elements.first)
        vc.onElementSelected(card)
        vc.scene.setActiveItem(try XCTUnwrap(card.items.first { $0.name == "Footer" }))
        vc.scene.ox = 12
        vc.scene.oy = -4
        vc.scene.zoomLevel = 1.7
        let view = vc.captureClassicView()

        let compare = CompareController(document: document)
        XCTAssertTrue(compare.start())
        XCTAssertNil(compare.revert(path: "Card.Footer"))
        vc.restoreClassicView(view)

        let shown = try XCTUnwrap(document.store?.model.elements.first)
        XCTAssertTrue(vc.selectedElement === shown, "the element is found by its name, not the file root")
        XCTAssertTrue(vc.scene.element === shown)
        XCTAssertEqual(shown.name, "Card")
        XCTAssertEqual(vc.scene.zoomLevel, 1.7)
        XCTAssertEqual(shown.ox, 12)
        XCTAssertEqual(shown.oy, -4)
        XCTAssertTrue(vc.activeItems.isEmpty, "the selected item is gone")
    }

    func testAClassicDocumentOutsideARepositoryHasNoComparison() throws {
        let root = try workspace(["Card.tenn": classic])
        guard Diff.repo(root) == nil else {
            throw XCTSkip("the scratch folder is inside a repository")
        }
        let document = try openTestDocument(root.appendingPathComponent("Card.tenn"))

        let compare = CompareController(document: document)
        XCTAssertFalse(compare.start())
        XCTAssertFalse(compare.isOn)
        XCTAssertEqual(compare.message, "The file is not in a git repository: there is no version to compare with")
    }

    // MARK: - Helpers

    /// A scratch workspace with the files written; the suite removes it after the documents are closed.
    private func workspace(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tenniarb-compare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return root
    }

    /// Makes root a repository with the committed file name; a machine without git skips the test.
    private func commit(_ root: URL, _ name: String) throws {
        try git(root, ["init"])
        try git(root, ["config", "user.email", "test@example.com"])
        try git(root, ["config", "user.name", "Test"])
        try git(root, ["config", "commit.gpgsign", "false"])
        try git(root, ["add", name])
        try git(root, ["commit", "-m", "the first version"])
    }

    private func git(_ dir: URL, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", dir.path] + args
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do {
            try process.run()
        } catch {
            throw XCTSkip("git is not installed")
        }
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw XCTSkip("git \(args.joined(separator: " ")) failed: \(text)")
        }
    }

    /// The labels of the rows, the nested ones after their parent.
    private func labels(_ rows: [CompareController.Row]) -> [String] {
        rows.flatMap { [$0.label] + labels($0.kids) }
    }

    /// Swaps the first occurrence of old in text.
    private func replace(_ text: String, _ old: String, _ new: String) throws -> String {
        let range = try XCTUnwrap(text.range(of: old), "\(old) is not in the text")
        return text.replacingCharacters(in: range, with: new)
    }
}
