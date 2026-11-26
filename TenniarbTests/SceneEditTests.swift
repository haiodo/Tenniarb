//
//  SceneEditTests.swift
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

import Foundation
import XCTest

@testable import Tenniarb

/// The edit producers of go/app/sceneedit.go against the strings its tests pin, and the document side
/// that applies one: the text is what an undo restores and what a save writes.
@MainActor
final class SceneEditTests: SceneDocumentTestCase {

    private let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Workspace

    /// A scratch workspace with one file, so a test never reads or writes web/fixtures in place.
    private func load(_ text: String, _ name: String = "a.tenn") throws -> Scene.Tree {
        let root = try workspace([name: text])
        return try SceneLoader(root: root).load(name)
    }

    private func workspace(_ files: [String: String] = [:]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-scene-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func copy(_ fixture: String, to root: URL) throws -> URL {
        let url = root.appendingPathComponent((fixture as NSString).lastPathComponent)
        try FileManager.default.copyItem(at: repo.appendingPathComponent(fixture), to: url)
        return url
    }

    /// NodeAt of the Go tests: a key path from the file root, items, uses and nested elements by key.
    private func node(_ tree: Scene.Tree, _ path: String) throws -> Scene.Node {
        var n = try XCTUnwrap(tree.main, "no main file")
        for segment in path.components(separatedBy: ".") {
            let next = n.content.first { $0.key == segment } ?? n.elems.first { $0.key == segment }
            n = try XCTUnwrap(next, "no \(segment) in \(path)")
        }
        return n
    }

    /// apply of the Go tests: the text with edit spliced in, byte offsets as Scene.Range.
    private func apply(_ text: String, _ e: Scene.TextEdit) -> String {
        var bytes = Array(text.utf8)
        bytes.replaceSubrange(e.start..<e.end, with: Array(e.new.utf8))
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: - Edits

    func testOwnTextPreservesChildren() throws {
        let source = "item Экран {\n\titem A { item Inner { title Hi } }\n\titem A { item Other }\n\tcolor red\n}\n"
        let tree = try load(source)
        let screen = try node(tree, "Экран")
        let panel = Scene.ownText(source, node: screen)
        XCTAssertEqual(panel, "item Экран {\n\titem A\n\titem A\n\tcolor red\n}")
        let same = try XCTUnwrap(Scene.replaceOwnEdit(source, node: screen, panel: panel))
        XCTAssertEqual(apply(source, same), source)
        let changed = panel.replacingOccurrences(of: "color red", with: "color blue")
        let edit = try XCTUnwrap(Scene.replaceOwnEdit(source, node: screen, panel: changed))
        XCTAssertEqual(apply(source, edit), source.replacingOccurrences(of: "color red", with: "color blue"))
        let deleted = panel.replacingOccurrences(of: "\titem A\n", with: "")
        let restored = try XCTUnwrap(Scene.replaceOwnEdit(source, node: screen, panel: deleted))
        XCTAssertTrue(apply(source, restored).contains("item Inner { title Hi }"))
        XCTAssertTrue(apply(source, restored).contains("item Other"))
        XCTAssertNil(Scene.replaceOwnEdit(source, node: screen, panel: "item Экран {"))
    }

    func testOwnTextMergesInlineChildren() throws {
        let source = "item P { item A { item X }; item B { item Y }; gap 2 }\n"
        let tree = try load(source)
        let parent = try node(tree, "P")
        let panel = Scene.ownText(source, node: parent)
        XCTAssertEqual(panel, "item P { item A; item B; gap 2 }")
        let moved = "item P { gap 2; item B; item A; item New { title Hi } }"
        let edit = try XCTUnwrap(Scene.replaceOwnEdit(source, node: parent, panel: moved))
        XCTAssertEqual(apply(source, edit), "item P { gap 2; item B { item Y }; item A { item X }; item New { title Hi } }\n")
        let removed = try XCTUnwrap(Scene.replaceOwnEdit(source, node: parent, panel: "item P { gap 2 }"))
        let result = apply(source, removed)
        XCTAssertTrue(result.contains("item A { item X }"))
        XCTAssertTrue(result.contains("item B { item Y }"))
    }

    /// What penimport writes: tabs, and plain commands packed on one line.
    private let tabDoc = "item Page {\n\tcolor white; gap 1\n\titem Row {\n\t\tgap 1\n\t\titem A { title a }\n\t}\n\titem Empty\n}\n"

    func testEditsCopyTabIndent() throws {
        let tree = try load(tabDoc)
        let page = try node(tree, "Page")
        let row = try node(tree, "Page.Row")
        let empty = try node(tree, "Page.Empty")
        let cases: [(String, Scene.TextEdit, String)] = [
            (
                "property into a block", insertEdit(tabDoc, row, "color red"),
                tabDoc.replacingOccurrences(of: "\t\titem A { title a }\n", with: "\t\titem A { title a }\n\t\tcolor red\n")
            ),
            (
                "several lines into a block", insertEdit(tabDoc, row, "item B {\n\ttitle b\n}"),
                tabDoc.replacingOccurrences(
                    of: "\t\titem A { title a }\n", with: "\t\titem A { title a }\n\t\titem B {\n\t\t\ttitle b\n\t\t}\n")
            ),
            (
                "several lines into a node without block", insertEdit(tabDoc, empty, "item B {\n\ttitle b\n}"),
                tabDoc.replacingOccurrences(of: "\titem Empty\n", with: "\titem Empty {\n\t\titem B {\n\t\t\ttitle b\n\t\t}\n\t}\n")
            ),
            (
                "property into a packed block", insertEdit(tabDoc, page, "width 9"),
                tabDoc.replacingOccurrences(of: "\titem Empty\n", with: "\titem Empty\n\twidth 9\n")
            ),
        ]
        for (name, e, want) in cases {
            XCTAssertEqual(apply(tabDoc, e), want, name)
        }
        XCTAssertEqual(indentUnit(tabDoc), "\t")
        // a command packed after another one goes with its ;, a line of its own with the line
        let packed = try XCTUnwrap(setPropEdit(tabDoc, page, "gap"))
        XCTAssertEqual(apply(tabDoc, packed), tabDoc.replacingOccurrences(of: "; gap 1", with: ""))
        let line = try XCTUnwrap(setPropEdit(tabDoc, row, "gap"))
        XCTAssertEqual(apply(tabDoc, line), tabDoc.replacingOccurrences(of: "\t\tgap 1\n", with: ""))
    }

    /// The code section of a node loses the indentation of its first line; the replace and merge halves
    /// of the Go test need ReplaceNodeEdit and the stubs, which are later slices.
    func testNodeTextKeepsTabIndent() throws {
        let tree = try load(tabDoc)
        let row = try node(tree, "Page.Row")
        XCTAssertEqual(nodeText(tabDoc, row), "item Row {\n\tgap 1\n\titem A { title a }\n}")
    }

    /// TestSceneTextEdits of go/app/scenedoc_test.go: quoting, packed lines, deletion and insertion.
    func testSceneTextEdits() throws {
        let text = "item Card {\n  auto-layout column\n  item Title { title Hi; color red }\n  item Empty {}\n  item Bare\n}\n"
        let tree = try load(text)
        let cases: [(String, String, (Scene.Node) -> Scene.TextEdit?, String)] = [
            (
                "Card.Title", "title", { setPropEdit(text, $0, "title", "Sign in") },
                #"item Title { title "Sign in"; color red }"#
            ),
            ("Card.Title", "gap", { setPropEdit(text, $0, "gap", "8") }, "item Title { title Hi; color red; gap 8 }"),
            ("Card.Title", "color", { setPropEdit(text, $0, "color") }, "item Title { title Hi }"),
            ("Card.Title", "title removed", { setPropEdit(text, $0, "title") }, "item Title { color red }"),
            ("Card.Empty", "width", { setPropEdit(text, $0, "width", "fill") }, "item Empty { width fill }"),
            ("Card.Bare", "color", { setPropEdit(text, $0, "color", "#ffffff") }, "item Bare { color #ffffff }"),
            (
                "Card", "gap", { setPropEdit(text, $0, "gap", "4") },
                "  auto-layout column\n  item Title { title Hi; color red }\n  item Empty {}\n  item Bare\n  gap 4\n}"
            ),
            ("Card", "auto-layout", { setPropEdit(text, $0, "auto-layout") }, "item Card {\n  item Title"),
        ]
        for (path, name, edit, want) in cases {
            let e = try XCTUnwrap(edit(try node(tree, path)), "\(path) \(name)")
            let got = apply(text, e)
            XCTAssertTrue(got.contains(want), "\(path) \(name):\n\(got)")
            XCTAssertEqual(try load(got).fatalCount, 0, "\(path) \(name): the edit does not parse")
        }
        let empty = try node(tree, "Card.Empty")
        let deleted = apply(text, deleteEdit(text, empty))
        XCTAssertFalse(deleted.contains("Empty"))
        XCTAssertTrue(deleted.contains("}\n  item Bare"))
        let bare = try node(tree, "Card.Bare")
        let inserted = apply(text, insertEdit(text, bare, "use kit.Button as ok"))
        XCTAssertTrue(inserted.contains("item Bare { use kit.Button as ok }"), inserted)
        XCTAssertEqual(commandText("use", "ui.Button", "as", "Primary button"), #"use ui.Button as "Primary button""#)
    }

    /// TestParamEdit of go/app/params_test.go: a value goes in as its declaration writes it, in place of
    /// the command already there, and a removed value gives the default back.
    private let paramEditDoc = """
        element "Button" kind Component {
          export let title = "Button"
          export let kind = primary
          export let n = 40
          styles {
            primary { color red }
            secondary { color blue }
            kind one-of primary secondary
          }
          item Btn { title ${title} }
        }
        element "Screen" { use Button as save }

        """

    func testParamEdit() throws {
        let tree = try load(paramEditDoc)
        let button = try XCTUnwrap(tree.main?.elems.first)
        let use = try node(tree, "Screen.save")
        let cases: [(String, String, String)] = [
            ("title", "Save", #"use Button as save { title "Save" }"#),
            ("title", "Two words", #"use Button as save { title "Two words" }"#),
            ("kind", "secondary", "use Button as save { kind secondary }"),
            ("n", "48", "use Button as save { n 48 }"),
        ]
        for (name, value, want) in cases {
            let prm = try XCTUnwrap(button.param(name))
            let e = paramEdit(paramEditDoc, use, prm, value)
            XCTAssertTrue(apply(paramEditDoc, e).contains(want), "\(name) \(value)")
        }
        // the command already in the block is replaced, not written twice; no value removes it
        let withKind = #"use Button as save { kind secondary }"#
        let text = paramEditDoc.replacingOccurrences(of: "use Button as save", with: withKind)
        let loaded = try load(text)
        let kindButton = try XCTUnwrap(loaded.main?.elems.first)
        let kindUse = try node(loaded, "Screen.save")
        let prm = try XCTUnwrap(kindButton.param("kind"))
        let replaced = apply(text, paramEdit(text, kindUse, prm, "primary"))
        XCTAssertTrue(replaced.contains("use Button as save { kind primary }"), replaced)
        let removed = apply(text, try XCTUnwrap(removeParamEdit(text, kindUse, prm)))
        XCTAssertTrue(removed.contains("use Button as save"))
        XCTAssertFalse(removed.contains("kind secondary"))
    }

    /// penimport shares a repeated subtree as a template; the copies are uses of it. A part of a copy is
    /// edited by an at override in that use, which stays one command as it changes.
    private let sharedDoc =
        "element tpl {\n\titem Card {\n\t\tauto-layout column; width 80\n\t\titem Title { title Hi; font-size 14 }\n\t\titem Row { item Cell }\n\t}\n}\n"
        + "item Page {\n\tauto-layout row\n\tuse tpl.Card as one\n\tuse tpl.Card as two { pos 5 -5 }\n}\n"

    func testAtPropEditStaysInItsUse() throws {
        func use(_ text: String) throws -> Scene.Node { try node(try load(text), "Page.two") }

        var text = sharedDoc
        let first = try XCTUnwrap(atPropEdit(text, try use(text), "Title", "title", "Bye"))
        text = apply(text, first)
        XCTAssertEqual(
            text, sharedDoc.replacingOccurrences(of: "pos 5 -5 }", with: "pos 5 -5; at Title { title Bye } }"))

        // the same part again: its at is updated in place, and a second property goes into it
        let again = try XCTUnwrap(atPropEdit(text, try use(text), "Title", "title", "Again"))
        text = apply(text, again)
        let size = try XCTUnwrap(atPropEdit(text, try use(text), "Title", "font-size", "20"))
        text = apply(text, size)
        XCTAssertTrue(text.contains("at Title { title Again; font-size 20 }"), text)
        XCTAssertEqual(text.components(separatedBy: "at Title").count - 1, 1, text)
        // the template and the other copy are as they were
        XCTAssertTrue(text.hasPrefix(sharedDoc.components(separatedBy: "use tpl.Card as two")[0]))

        // removing the last property of a part leaves the at, and the part shows the component's value
        let removed = try XCTUnwrap(atPropEdit(text, try use(text), "Title", "font-size"))
        text = apply(text, removed)
        XCTAssertFalse(text.contains("font-size 20"), text)
        XCTAssertTrue(text.contains("at Title { title Again }"), text)
        XCTAssertEqual(try load(text).fatalCount, 0)
    }

    func testNumberText() {
        XCTAssertEqual(numText(1.23456), "1.23")
        XCTAssertEqual(numText(2), "2")
        XCTAssertEqual(numText(-0.005), "-0.01")
        XCTAssertTrue(isNumber("0.01"))
        XCTAssertFalse(isNumber("007"))
    }

    // MARK: - The document applies one

    func testSceneEditAppliesUndoAndSave() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)

        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let leaf = try node(tree, "Rules.Stage.LeafTitle")
        let edit = try XCTUnwrap(setPropEdit(text, leaf, "title", "Edited"))
        let written = try XCTUnwrap(text.range(of: #"title "Titled""#))
        let start = text.utf8.distance(from: text.startIndex, to: written.lowerBound)
        XCTAssertEqual(edit.start, start)
        XCTAssertEqual(edit.end, start + #"title "Titled""#.utf8.count)
        XCTAssertEqual(edit.new, "title Edited")

        try document.applySceneEdit(edit, in: leaf.pos.file)
        let want = text.replacingOccurrences(of: #"title "Titled""#, with: "title Edited")
        XCTAssertEqual(document.sceneText, want)
        XCTAssertTrue(document.isDocumentEdited, "an applied edit marks the document")
        let next = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(next.fatalCount, 0, "\(next.diagnostics)")
        XCTAssertEqual(try node(next, "Rules.Stage.LeafTitle").prop("title")?.text(0), "Edited")

        let undo = try XCTUnwrap(document.undoManager)
        undo.undo()
        XCTAssertEqual(document.sceneText, text)
        XCTAssertFalse(document.isDocumentEdited, "an undo back to the saved text clears the mark")
        undo.redo()
        XCTAssertEqual(document.sceneText, want)

        try document.write(to: url, ofType: "tenn")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), want)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// Edits of one text run from its end: one that reaches into an applied range is refused whole, so a
    /// deletion cannot swallow the text another edit already changed.
    func testEditsThatOverlapAreRefused() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)

        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let leaf = try node(tree, "Rules.Stage.LeafTitle")
        let inner = Scene.TextEdit(start: leaf.range.start + 1, end: leaf.range.start + 2, new: "")
        let outer = Scene.TextEdit(start: leaf.range.start, end: leaf.range.start + 2, new: "")

        XCTAssertThrowsError(try document.applySceneEdits([inner, outer], in: leaf.pos.file)) { error in
            XCTAssertTrue(error.localizedDescription.contains("overlap"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertTrue(document.sceneTree === tree)
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testAnEditOfAMountedFileIsRefused() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        let library = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let libraryBefore = try Data(contentsOf: library)
        let document = try openTestDocument(url)

        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let libraryText = try XCTUnwrap(tree.source("design-kit.tenn"))
        let button = try XCTUnwrap(tree.file("design-kit.tenn")?.elems.first)
        let edit = try XCTUnwrap(setPropEdit(libraryText, button, "width", "10"))

        XCTAssertThrowsError(try document.applySceneEdit(edit, in: button.pos.file)) { error in
            XCTAssertTrue(error.localizedDescription.contains("mounted"), error.localizedDescription)
        }
        // the content of the element that mounts the library is written in that file too
        let mount = try XCTUnwrap(tree.main?.elems.first)
        let content = try XCTUnwrap(mount.mount?.pos.file)
        XCTAssertThrowsError(try document.applySceneEdit(edit, in: content)) { error in
            XCTAssertTrue(error.localizedDescription.contains("mounted"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertTrue(document.sceneTree === tree)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(try Data(contentsOf: library), libraryBefore)
    }

    /// The window that has the mounted file owns its edits, as go/app's peerOf: the master's edit lands in
    /// the library's text with the library's undo, and the master reads the same text with no undo of its own.
    func testAnEditOfAnOpenMountedFileGoesToItsWindow() throws {
        let root = try workspace()
        let masterURL = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        let libraryURL = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let master = try openTestDocument(masterURL)
        let library = try openTestDocument(libraryURL)
        manage([master, library])

        let masterText = try XCTUnwrap(master.sceneText)
        let libraryText = try XCTUnwrap(library.sceneText)
        let tree = try XCTUnwrap(master.sceneTree)
        let button = try XCTUnwrap(tree.file("design-kit.tenn")?.elems.first { $0.key == "Button" })
        let btn = try XCTUnwrap(button.content.first { $0.key == "Btn" })
        let edit = try XCTUnwrap(setPropEdit(libraryText, btn, "corner-radius", "9"))
        XCTAssertTrue(libraryText.contains("corner-radius 7"), "the fixture writes the old radius")
        let wanted = libraryText.replacingOccurrences(of: "corner-radius 7", with: "corner-radius 9")

        try master.applySceneEdit(edit, in: "design-kit.tenn")

        XCTAssertEqual(master.sceneText, masterText, "the edit of the mounted file is not written into the master")
        XCTAssertEqual(library.sceneText, wanted, "the window that has the file takes the edit")
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), wanted, "the master reads that text")
        let drawn = try XCTUnwrap(
            master.sceneTree?.file("design-kit.tenn")?.elems.first { $0.key == "Button" }?
                .content.first { $0.key == "Btn" })
        XCTAssertEqual(drawn.prop("corner-radius")?.args.first?.getIdentText(), "9")
        XCTAssertTrue(library.isDocumentEdited)
        XCTAssertFalse(master.isDocumentEdited, "the master's own file is not changed")
        XCTAssertTrue(library.undoManager?.canUndo ?? false)
        XCTAssertFalse(master.undoManager?.canUndo ?? true, "the master keeps no second undo step")

        // The undo and redo of the owner reach the screen that mounts it, as go/app's docChanged.
        library.undoManager?.undo()
        XCTAssertEqual(library.sceneText, libraryText)
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), libraryText)
        library.undoManager?.redo()
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), wanted)

        // A save of the library writes its file; the master keeps its --from-file line.
        try library.write(to: libraryURL, ofType: "tenn")
        XCTAssertEqual(try String(contentsOf: libraryURL, encoding: .utf8), wanted)
        XCTAssertFalse(library.isDocumentEdited)
        XCTAssertTrue(masterText.contains(#"--from-file "design-kit.tenn""#), masterText)
        try master.write(to: masterURL, ofType: "tenn")
        XCTAssertEqual(try String(contentsOf: masterURL, encoding: .utf8), masterText)
        XCTAssertEqual(try String(contentsOf: libraryURL, encoding: .utf8), wanted, "the master's save leaves the library alone")
    }

    /// An undo reloads the master's tree; a second edit is built from that text and goes to the window
    /// that has the file again.
    func testAnEditOfAnOpenMountedFileRepeatsAfterUndo() throws {
        let root = try workspace()
        let master = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let library = try openTestDocument(copy("web/fixtures/scene/design-kit.tenn", to: root))
        manage([master, library])

        func button(_ tree: Scene.Tree) throws -> Scene.Node {
            let element = try XCTUnwrap(tree.file("design-kit.tenn")?.elems.first { $0.key == "Button" })
            return try XCTUnwrap(element.content.first { $0.key == "Btn" })
        }
        func edit(_ radius: String) throws -> Scene.TextEdit {
            let tree = try XCTUnwrap(master.sceneTree)
            let text = try XCTUnwrap(tree.source("design-kit.tenn"))
            return try XCTUnwrap(setPropEdit(text, try button(tree), "corner-radius", radius))
        }

        try master.applySceneEdit(try edit("9"), in: "design-kit.tenn")
        library.undoManager?.undo()
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), try XCTUnwrap(library.sceneText))

        try master.applySceneEdit(try edit("11"), in: "design-kit.tenn")
        XCTAssertTrue(try XCTUnwrap(library.sceneText).contains("corner-radius 11"))
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), try XCTUnwrap(library.sceneText))
    }

    /// Two files that mount each other: each load stops at the cycle one level down, so both documents
    /// mount the other. An edit must reload each of them once and not recurse through the other.
    func testAnEditOfMutuallyMountedFilesDoesNotRecurse() throws {
        let root = try workspace([
            "a.tenn": """
            element "A" { item "T" { title "a" } }
            element "fromB" --from-file "b.tenn"
            """,
            "b.tenn": """
            element "B" { item "T" { title "b" } }
            element "fromA" --from-file "a.tenn"
            """,
        ])
        let a = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let b = try openTestDocument(root.appendingPathComponent("b.tenn"))
        manage([a, b])
        let treeB = try XCTUnwrap(b.sceneTree)
        XCTAssertTrue(b.mountedFiles().contains("a.tenn"), "b mounts a, whose own mount of b is the cycle")
        XCTAssertTrue(a.mountedFiles().contains("b.tenn"))

        let text = try XCTUnwrap(b.sceneText)
        let item = try XCTUnwrap(treeB.main?.elems.first?.content.first { $0.kind == .item })
        try b.applySceneEdit(try XCTUnwrap(setPropEdit(text, item, "title", "b2")), in: "b.tenn")

        XCTAssertTrue(try XCTUnwrap(b.sceneText).contains(#"title b2"#))
        XCTAssertEqual(a.sceneTree?.source("b.tenn"), b.sceneText, "a reads the edited b")
        XCTAssertEqual(a.importedReloads, 1, "a is read once, not around the cycle")
        XCTAssertEqual(b.importedReloads, 0, "b keeps its own text")
    }

    /// A mounts B and C, and both mount D: editing D reads B, C and A, each once.
    func testADiamondOfMountsReloadsEachDocumentOnce() throws {
        let root = try workspace([
            "d.tenn": "item \"Box\" { auto-layout abs; pos 0 0; title \"d\" }\n",
            "b.tenn": "element \"D\" --from-file \"d.tenn\"\n",
            "c.tenn": "element \"D\" --from-file \"d.tenn\"\n",
            "a.tenn": """
            element "B" --from-file "b.tenn"
            element "C" --from-file "c.tenn"
            """,
        ])
        let a = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let b = try openTestDocument(root.appendingPathComponent("b.tenn"))
        let c = try openTestDocument(root.appendingPathComponent("c.tenn"))
        let d = try openTestDocument(root.appendingPathComponent("d.tenn"))
        manage([a, b, c, d])

        let text = try XCTUnwrap(d.sceneText)
        let item = try XCTUnwrap(d.sceneTree?.main?.content.first { $0.kind == .item })
        try d.applySceneEdit(try XCTUnwrap(setPropEdit(text, item, "title", "d2")), in: "d.tenn")

        XCTAssertEqual(a.sceneTree?.source("d.tenn"), d.sceneText)
        XCTAssertEqual(b.sceneTree?.source("d.tenn"), d.sceneText)
        XCTAssertEqual(c.sceneTree?.source("d.tenn"), d.sceneText)
        XCTAssertEqual(a.importedReloads, 1, "the top of the diamond is read once")
        XCTAssertEqual(b.importedReloads, 1)
        XCTAssertEqual(c.importedReloads, 1)
        XCTAssertEqual(d.importedReloads, 0)
    }

    /// The mounted file was changed in its own window while the master was not open: the offsets of the
    /// master's tree are of the older text, so the edit is refused and neither text changes.
    func testAnEditRefusesAnOwnerWithOtherText() throws {
        let root = try workspace()
        let masterURL = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        let libraryURL = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let master = try openTestDocument(masterURL)
        let library = try openTestDocument(libraryURL)
        manage([library])

        let tree = try XCTUnwrap(master.sceneTree)
        let source = try XCTUnwrap(tree.source("design-kit.tenn"))
        let button = try XCTUnwrap(tree.file("design-kit.tenn")?.elems.first)
        try library.applySceneEdit(
            try XCTUnwrap(setPropEdit(try XCTUnwrap(library.sceneText), button, "width", "10")), in: "design-kit.tenn")
        let libraryText = try XCTUnwrap(library.sceneText)
        XCTAssertNotEqual(source, libraryText)
        manage([master])

        let edit = try XCTUnwrap(setPropEdit(source, button, "width", "20"))
        XCTAssertThrowsError(try master.applySceneEdit(edit, in: "design-kit.tenn")) { error in
            XCTAssertTrue(error.localizedDescription.contains("stale"), error.localizedDescription)
        }
        XCTAssertEqual(library.sceneText, libraryText, "the library keeps the text its window has")
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), source)
    }

    /// A classic file has no scene text of its own: a scene node of it is refused, and the owner keeps it.
    func testAnEditRefusesAClassicOwner() throws {
        let root = try workspace([
            "main.tenn": "element \"Lib\" --from-file \"classic.tenn\"\n",
            "classic.tenn": "element \"Card\" { item \"Box\" { title \"b\" } }\n",
        ])
        let master = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let owner = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        manage([master, owner])
        XCTAssertNil(owner.sceneText, "the mounted file opens as a classic diagram")

        let tree = try XCTUnwrap(master.sceneTree)
        let source = try XCTUnwrap(tree.source("classic.tenn"))
        let card = try XCTUnwrap(tree.file("classic.tenn")?.elems.first)
        let box = try XCTUnwrap(card.content.first { $0.kind == .item })
        let edit = try XCTUnwrap(setPropEdit(source, box, "width", "10"))

        XCTAssertThrowsError(try master.applySceneEdit(edit, in: "classic.tenn")) { error in
            XCTAssertTrue(error.localizedDescription.contains("classic diagram"), error.localizedDescription)
        }
        XCTAssertEqual(master.sceneTree?.source("classic.tenn"), source)
    }

    /// The same file opened twice: the edit goes to the window the controller holds, and a second copy of
    /// the text that no window has is not touched.
    func testAnEditPicksOneOfTwoOpenOwners() throws {
        let root = try workspace()
        let master = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let libraryURL = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let first = try openTestDocument(libraryURL)
        let second = try openTestDocument(libraryURL)
        manage([master, first])

        let tree = try XCTUnwrap(master.sceneTree)
        let source = try XCTUnwrap(tree.source("design-kit.tenn"))
        let button = try XCTUnwrap(tree.file("design-kit.tenn")?.elems.first)
        try master.applySceneEdit(try XCTUnwrap(setPropEdit(source, button, "width", "10")), in: "design-kit.tenn")

        XCTAssertTrue(try XCTUnwrap(first.sceneText).contains("width 10"), "the window the controller holds takes the edit")
        XCTAssertEqual(second.sceneText, source, "a copy no window has is not edited")
        XCTAssertEqual(master.sceneTree?.source("design-kit.tenn"), first.sceneText)
    }

    /// A library of the application has no file of the workspace to write: the node is refused and both
    /// texts stay as they were.
    func testAnEditOfABuiltInLibraryIsRefused() throws {
        let libs = try workspace(["icons.tenn": "item \"zap\" { width 24; height 24; path \"M1 2 L3 4\" }\n"])
        let config = try workspace()
        let savedLibs = ProcessInfo.processInfo.environment[Library.envLibraries]
        let savedConfig = ProcessInfo.processInfo.environment["TENNIARB_CONFIG_DIR"]
        setenv(Library.envLibraries, libs.path, 1)
        setenv("TENNIARB_CONFIG_DIR", config.path, 1)
        addTeardownBlock { [savedLibs, savedConfig] in
            if let savedLibs { setenv(Library.envLibraries, savedLibs, 1) } else { unsetenv(Library.envLibraries) }
            if let savedConfig { setenv("TENNIARB_CONFIG_DIR", savedConfig, 1) } else { unsetenv("TENNIARB_CONFIG_DIR") }
        }
        let root = try workspace([
            "main.tenn": "element \"icons\" --from-file \"tenniarb-library://icons\"\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let file = try XCTUnwrap(tree.file("\(SceneLoader.libraryMountDir)/icons.tenn"))
        let item = try XCTUnwrap(file.content.first { $0.kind == .item })
        let libraryText = try XCTUnwrap(tree.source(item.pos.file))
        let edit = try XCTUnwrap(setPropEdit(libraryText, item, "width", "30"))

        XCTAssertThrowsError(try document.applySceneEdit(edit, in: item.pos.file)) { error in
            XCTAssertTrue(error.localizedDescription.contains("read-only"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("library of Tenniarb"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testAnEditThatBreaksTheFileIsRejected() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/scene-text.tenn", to: root)
        let document = try openTestDocument(url)

        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let leaf = try node(tree, "Rules.Stage.LeafTitle")
        let broken = Scene.TextEdit(start: leaf.range.start, end: leaf.range.start, new: "{")

        XCTAssertThrowsError(try document.applySceneEdit(broken, in: leaf.pos.file)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("not applied:"), error.localizedDescription)
        }
        // a text that parses but loads with a scene error is refused the same way
        let missing = Scene.TextEdit(
            start: 0, end: 0, new: "element \"Lost\" --from-file \"missing.tenn\"\n")
        XCTAssertThrowsError(try document.applySceneEdit(missing, in: leaf.pos.file)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("not applied:"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertTrue(document.sceneTree === tree)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text)
    }
}
