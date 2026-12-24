//
//  SceneDocumentTests.swift
//  TenniarbTests
//
//  Licensed under the Eclipse Public License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License. You may
//  obtain a copy of the License at https://www.eclipse.org/legal/epl-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
//  WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.  See the
//  License for the specific language governing permissions and limitations under
//  the License.
//

import Tenn
import XCTest

@testable import Tenniarb

/// The document layer with a scene file: go/model/scenekind.go picks the kind on read, and a scene keeps
/// its text, which an edit changes and a save writes.
@MainActor
final class SceneDocumentTests: SceneDocumentTestCase {

    private let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    /// A scratch workspace: tests never read or write web/fixtures in place.
    private func workspace(_ files: [String: String] = [:]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-scene-doc-\(UUID().uuidString)", isDirectory: true)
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

    private func model(_ source: String) throws -> ElementModel {
        let parser = TennParser()
        let node = parser.parse(source)
        XCTAssertFalse(parser.errors.hasErrors(), "\(source) does not parse")
        return ElementModel.parseTenn(node: node)
    }

    // MARK: - scenekind.go

    func testSceneElementIsTheGoRule() throws {
        let scene = try model("element A { item Window { auto-layout row } }")
        XCTAssertTrue(sceneElement(try XCTUnwrap(scene.elements.first)), "auto-layout of an item")

        let nested = try model("element A { item B { item C {} } }")
        XCTAssertTrue(sceneElement(try XCTUnwrap(nested.elements.first)), "an item with child nodes")

        let use = try model("element A { use lib.Card as card }")
        XCTAssertTrue(sceneElement(try XCTUnwrap(use.elements.first)), "a use with a path")

        let property = try model("element A { use }")
        XCTAssertFalse(sceneElement(try XCTUnwrap(property.elements.first)), "a bare use is a user property")

        let classic = try model("element A { item B { pos 1 2 } }")
        XCTAssertFalse(sceneElement(try XCTUnwrap(classic.elements.first)))

        let link = try model("element A { item B {} item C {} link B C { auto-layout row } }")
        XCTAssertFalse(sceneElement(try XCTUnwrap(link.elements.first)), "a link gives no child nodes")

        for kind in ["Screen", "Component", "Library", "Application"] {
            let element = try model("element A { kind \(kind) }")
            XCTAssertTrue(sceneElement(try XCTUnwrap(element.elements.first)), "element kind \(kind)")
            let item = try model("element A { item B { kind \(kind) } }")
            XCTAssertTrue(sceneElement(try XCTUnwrap(item.elements.first)), "item kind \(kind)")
        }
        for kind in ["Task", "Person", "Unknown"] {
            let element = try model("element A { kind \(kind) }")
            XCTAssertFalse(sceneElement(try XCTUnwrap(element.elements.first)), "classic element kind \(kind)")
            let item = try model("element A { item B { kind \(kind) } }")
            XCTAssertFalse(sceneElement(try XCTUnwrap(item.elements.first)), "classic item kind \(kind)")
        }
    }

    func testKindOfModelClassifiesADocument() throws {
        XCTAssertEqual(try kindOfModel(model("element A { item B {} }")), .diagram)
        XCTAssertEqual(try kindOfModel(model("element A { item B { auto-layout row } }")), .scene)
        XCTAssertEqual(try kindOfModel(model("element A { item B {} }\nelement C { item D { item E {} } }")), .mixed)
        XCTAssertEqual(
            try kindOfModel(model("element Kit --from-file 'kit.tenn'")), .scene,
            "a mounted file makes a document a scene when nothing else decides")
        XCTAssertEqual(try kindOfModel(model("kind Library")), .scene)
        XCTAssertEqual(try kindOfModel(model("kind Application")), .scene)
        XCTAssertEqual(try kindOfModel(model("kind Task")), .diagram)
    }

    func testFromFileIsReadFromTheElementArguments() throws {
        let m = try model(#"element "kit" --from-file "design-kit.tenn""#)
        XCTAssertEqual(m.elements.first?.fromFile, "design-kit.tenn")
    }

    // MARK: - Reading

    func testClassicFixtureStaysClassic() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/Example.tenn", to: root)

        let document = try openTestDocument(url)

        XCTAssertNil(document.sceneTree)
        XCTAssertEqual(document.documentKind, .diagram)
        let store = try XCTUnwrap(document.store)
        XCTAssertEqual(store.model.modelName, "Example.tenn")
        XCTAssertFalse(store.model.elements.isEmpty)
        XCTAssertEqual(kindOfModel(store.model), .diagram)
    }

    func testSceneFixtureOpensWithItsTree() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/auto-layout-tour.tenn", to: root)

        let document = try openTestDocument(url)

        let tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(document.documentKind, .scene)
        XCTAssertEqual(tree.main?.pos.file, "auto-layout-tour.tenn")
        XCTAssertEqual(tree.entry, "")
        XCTAssertEqual(tree.fatalCount, 0, "\(tree.diagnostics)")
        XCTAssertEqual(
            try XCTUnwrap(document.store).model.elements.map(\.name), ["Settings"],
            "the outline lists the elements of the file, not the classic model")
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testSceneMountStaysOutOfTheClassicModel() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        try copy("web/fixtures/scene/design-kit.tenn", to: root)

        let document = try openTestDocument(url)

        let tree = try XCTUnwrap(document.sceneTree)
        XCTAssertNotNil(tree.file("design-kit.tenn"))
        let rows = try XCTUnwrap(document.store).model.elements
        XCTAssertEqual(rows.map(\.name), ["kit", "Inbox"], "a mount is one row, its file is not parsed")
        XCTAssertTrue(rows[0].elements.isEmpty)
        XCTAssertTrue(rows[0].items.isEmpty, "the components of the mounted file stay out of the model")
    }

    func testAMountKeepsTheFileKindOutOfItsOwnProps() throws {
        let root = try workspace([
            "main.tenn": "element kit --from-file \"kit.tenn\"\n",
            "kit.tenn": "kind Library\ncolor red\nitem Root { auto-layout row }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let mount = try XCTUnwrap(document.sceneTree?.main?.elems.first)
        XCTAssertEqual(mount.type, "library")
        XCTAssertNil(ownProp(mount, "kind"))
        XCTAssertEqual(ownProp(mount, "color")?.text(0), "red")
        XCTAssertEqual(try XCTUnwrap(mount.mount).prop("kind")?.text(0), "Library")
    }

    func testSceneEntryPropertyIsLoadedInItsContext() throws {
        let root = try workspace([
            "tenniarb.tenn": "element \"Workspace\" {}\n",
            "design.tenn": "element \"p\" --from-file \"apps/part.tenn\"\n",
            "apps/part.tenn": "entry \"../design.tenn\"\n"
                + "element \"Screen\" { item Window { auto-layout row } }\n",
        ])

        let document = try openTestDocument(root.appendingPathComponent("apps/part.tenn"))

        let tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(tree.entry, "design.tenn")
        XCTAssertEqual(tree.main?.pos.file, "apps/part.tenn")
        XCTAssertEqual(tree.fatalCount, 0, "\(tree.diagnostics)")
    }

    func testASceneDocumentOpensAWindow() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/auto-layout-tour.tenn", to: root)
        let document = try openTestDocument(url)

        document.makeWindowControllers()

        XCTAssertNotNil(document.vc)
        let model = try XCTUnwrap(document.vc?.elementStore?.model)
        XCTAssertEqual(model.elements.map(\.name), ["Settings"], "the outline lists the screen")
        XCTAssertTrue(model.elements.allSatisfy { $0.items.isEmpty }, "no classic item is parsed")
    }

    // MARK: - Saving

    func testOpenAndSaveKeepEverySceneByte() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        let library = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let before = try Data(contentsOf: url)
        let libraryBefore = try Data(contentsOf: library)

        let document = try openTestDocument(url)
        // An edit would set this; the save must not print the empty classic model over the scene.
        try XCTUnwrap(document.store).modified = true
        XCTAssertTrue(document.isDocumentEdited)

        try document.write(to: url, ofType: "tenn")

        XCTAssertEqual(try Data(contentsOf: url), before)
        XCTAssertEqual(try Data(contentsOf: library), libraryBefore)
    }

    func testAppKitSaveKeepsTheSceneBytes() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/auto-layout-tour.tenn", to: root)
        let before = try Data(contentsOf: url)

        let document = try openTestDocument(url)

        let saved = expectation(description: "saved")
        document.save(to: url, ofType: "tenn", for: .saveOperation) { error in
            XCTAssertNil(error)
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)

        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    /// A scene document lists its elements in the outline, nested as the file writes them: the canvas has
    /// no other way to reach an element than the first one.
    func testTheOutlineListsTheElementsOfAScene() throws {
        let root = try workspace()
        let document = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        let rows = try XCTUnwrap(document.store?.model.elements)

        XCTAssertEqual(rows.map(\.name), ["kit", "Inbox"], "the file writes a mount, then the screen")
        XCTAssertEqual(document.sceneElementPath(of: rows[0]), [0])
        XCTAssertEqual(document.sceneElementPath(of: rows[1]), [1])
        XCTAssertTrue(rows[0].elements.isEmpty, "a mount element holds no element of its own")
    }

    func testNestedElementsNestInTheOutline() throws {
        let root = try workspace([
            "a.tenn": """
            element Screen {
                use kit.Chip as chip
            }

            element kit {
                element Group { item Box { item Dot } }
            }

            element Other { item Row { auto-layout row } }

            item Chip { title c }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let rows = try XCTUnwrap(document.store?.model.elements)

        XCTAssertEqual(rows.map(\.name), ["Screen", "kit", "Other"], "a root item is no outline row")
        XCTAssertEqual(rows[1].elements.map(\.name), ["Group"])
        XCTAssertEqual(document.sceneElementPath(of: rows[1].elements[0]), [1, 0])
        XCTAssertEqual(document.sceneElementPath(of: rows[2]), [2])
    }

    /// A click in the outline puts the element of that row on the canvas: the document opens on its first
    /// element, and the mount of library-screen.tenn comes first.
    func testSelectingAnOutlineRowShowsThatElement() throws {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let document = try openTestDocument(copy("web/fixtures/scene/library-screen.tenn", to: root))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)

        XCTAssertEqual(canvas.screen?.name, "kit", "the first element of the file is shown")

        let inbox = try XCTUnwrap((document.store?.model.elements ?? []).last)
        let row = vc.worldTree.row(forItem: inbox)
        XCTAssertGreaterThanOrEqual(row, 0, "the outline has a row for the screen")
        vc.worldTree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        XCTAssertEqual(canvas.screen?.name, "Inbox")
        XCTAssertEqual(canvas.screen?.w, 640, "the screen of the document is drawn")
        XCTAssertNotNil(canvas.placed)
    }

    // MARK: - Mixed documents

    private let mixedDocument = """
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
                auto-layout row
                item "Child" {
                    title "c"
                }
            }
        }
        """

    /// A mixed file keeps the scene tree and draws each element by its own profile: the classic one reads
    /// the values of the element model, the scene one keeps the scene evaluator.
    func testMixedDocumentDrawsEachElementByItsProfile() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))

        XCTAssertEqual(document.documentKind, .mixed)
        let tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(tree.fatalCount, 0, "\(tree.diagnostics)")
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(rows.map(\.name), ["Classic", "Screen"], "the outline lists the elements of the file")
        XCTAssertEqual(document.sceneElementPath(of: rows[0]), [0])
        XCTAssertEqual(document.sceneElementPath(of: rows[1]), [1])

        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(tree)

        canvas.showElement([0])
        XCTAssertEqual(canvas.screen?.classic, true, "\(canvas.message ?? "no screen")")
        let boxes = try XCTUnwrap(canvas.screen).boxes()
        let a = try XCTUnwrap(boxes.first { $0.name == "A" })
        XCTAssertEqual(a.lines, ["value 41"], "the classic element reads the value of its item, not scene scope")
        XCTAssertTrue(boxes.contains { $0.name == "B" })
        XCTAssertFalse(canvas.screen?.links().isEmpty ?? true, "the classic link is drawn")

        canvas.showElement([1])
        XCTAssertEqual(canvas.screen?.classic, false, "\(canvas.message ?? "no screen")")
        XCTAssertEqual(canvas.screen?.boxes().map(\.name), ["Screen", "Root", "Child"])

        canvas.showElement([0])
        XCTAssertEqual(canvas.screen?.classic, true, "a step back shows the classic element again")
    }

    /// Open Link and the history name the element by its path, and both profiles are found: the classic
    /// item and the scene node select in the picture of their own element.
    func testMixedDocumentLinksAndHistoryResolveBothProfiles() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)

        let classicNode = try XCTUnwrap(tree.main?.elems.first)
        let sceneNode = try XCTUnwrap(tree.main?.elems.last)
        XCTAssertEqual(CommentPaths.elementPath(of: classicNode), ["Classic"])
        XCTAssertEqual(CommentPaths.elementPath(of: sceneNode), ["Screen"])
        XCTAssertEqual(CommentPaths.nodePath(of: try XCTUnwrap(CommentPaths.node(at: "A", from: classicNode)), from: classicNode), "A")
        XCTAssertEqual(
            CommentPaths.nodePath(
                of: try XCTUnwrap(CommentPaths.node(at: "Root.Child", from: sceneNode)), from: sceneNode), "Root.Child")

        let classic = try XCTUnwrap(LinkOpen.target(in: document, element: ["Classic"], node: "A"))
        XCTAssertEqual(classic.elementPath, [0])
        XCTAssertEqual(classic.nodePath, "A")
        let scene = try XCTUnwrap(LinkOpen.target(in: document, element: ["Screen"], node: "Root.Child"))
        XCTAssertEqual(scene.elementPath, [1])
        XCTAssertEqual(scene.nodePath, "Root.Child")

        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(tree)
        canvas.showElement(classic.elementPath)
        XCTAssertEqual(canvas.screen?.classic, true)
        XCTAssertTrue(canvas.selectNode(try XCTUnwrap(classic.nodePath)))
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "A", "the link selects the classic item")

        canvas.showElement(scene.elementPath)
        XCTAssertEqual(canvas.screen?.classic, false)
        XCTAssertTrue(canvas.selectNode(try XCTUnwrap(scene.nodePath)))
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "Child", "the link selects the scene node")

        let entry = NavigationEntry(element: ["Classic"], nodes: ["A"])
        let place = try XCTUnwrap(NavigateResolve.scene(entry, in: tree))
        XCTAssertEqual(place.path, [0])
        XCTAssertEqual(place.nodes.map(\.name), ["A"])
        canvas.showElement(place.path)
        XCTAssertEqual(canvas.screen?.classic, true, "Back shows the classic element with its profile")
        let sceneEntry = NavigationEntry(element: ["Screen"], nodes: ["Root.Child"])
        let scenePlace = try XCTUnwrap(NavigateResolve.scene(sceneEntry, in: tree))
        XCTAssertEqual(scenePlace.path, [1])
        XCTAssertEqual(scenePlace.nodes.map(\.name), ["Child"])
    }

    /// The values of a classic element follow the drawn node to its model element by written names and
    /// repeats: a second A reads its own value, a name with a dot is not a path. A mount keeps its own
    /// `--from-file` element with no items, as in Go, so the items of the mounted file get no values.
    func testMixedClassicValuesFollowRepeatsAndDottedNamesButNotMounts() throws {
        let root = try workspace([
            "main.tenn": """
            element "A" { item "A" { pos 0 0; value 1; title "one ${value}" } }
            element "A" { item "A" { pos 0 0; value 2; title "two ${value}" } }
            element "v1.0" { item "A" { pos 0 0; value 3; title "dot ${value}" } }
            element "kit" --from-file "kit.tenn"
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """,
            "kit.tenn": """
            item "A" {
                pos 0 0
                value 41
                title "v ${value}"
            }
            """,
            "mount.tenn": """
            element "kit" --from-file "kit.tenn"
            """,
        ])
        let document = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(rows.map(\.name), ["A", "A", "v1.0", "kit", "Screen"])

        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(tree)

        func shown(_ path: [Int], _ line: String) throws {
            canvas.showElement(path)
            XCTAssertEqual(canvas.screen?.classic, true, "\(canvas.message ?? "no screen")")
            let item = try XCTUnwrap(canvas.screen?.boxes().first { $0.name == "A" && !$0.lines.isEmpty })
            XCTAssertEqual(item.lines, [line])
        }
        try shown([0], "one 1")
        try shown([1], "two 2")
        try shown([2], "dot 3")
        canvas.showElement([3])
        XCTAssertEqual(canvas.screen?.classic, true, "\(canvas.message ?? "no screen")")
        let mountA = try XCTUnwrap(canvas.screen?.boxes().first { $0.name == "A" })
        XCTAssertEqual(mountA.lines, ["A"], "the title expression is not resolved and the item draws its name")
        XCTAssertFalse(
            canvas.screen?.boxes().flatMap(\.lines).contains("v 41") ?? true,
            "a mount is the --from-file element of the main file, so the mounted items read no model values")
        canvas.showElement([4])
        XCTAssertEqual(canvas.screen?.classic, false)

        // A document that only mounts a file is a scene; its row draws the mounted items without values and
        // does not fail without a hook.
        let mounted = try openTestDocument(root.appendingPathComponent("mount.tenn"))
        XCTAssertEqual(mounted.documentKind, .scene)
        let mountCanvas = SceneCanvasView(frame: .zero)
        mountCanvas.document = mounted
        mountCanvas.show(try XCTUnwrap(mounted.sceneTree))
        mountCanvas.showElement([0])
        XCTAssertEqual(mountCanvas.screen?.classic, true, "\(mountCanvas.message ?? "no screen")")
        let onlyA = try XCTUnwrap(mountCanvas.screen?.boxes().first { $0.name == "A" })
        XCTAssertEqual(onlyA.lines, ["A"], "the item is drawn; its title expression stays unresolved")
        XCTAssertFalse(
            mountCanvas.screen?.boxes().flatMap(\.lines).contains("v 41") ?? true,
            "the scene still builds without a classic hook for the mount")
    }

    /// An element of a mounted file is outside the main file, as Go's classic.Hook: no model values reach
    /// it, and a page or a component preview builds it without a hook.
    func testAnElementInsideAMountGetsNoClassicValues() throws {
        let root = try workspace([
            "main.tenn": """
            element "Classic" { item "A" { pos 0 0; value 41; title "v ${value}" } }
            element "kit" --from-file "lib.tenn"
            element "Screen" { item "Root" { item "Child" { title "c" } } }
            """,
            "lib.tenn": """
            element "Card" {
                item "A" { pos 0 0; value 41; title "v ${value}" }
            }
            """,
        ])
        let document = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let main = try XCTUnwrap(tree.main?.elems.first)
        let card = try XCTUnwrap(tree.file("lib.tenn")?.elems.first)
        XCTAssertNotNil(document.classicValues(for: main, measurer: Scene.TextMeasurer()), "the main file keeps its hook")
        XCTAssertNil(document.classicValues(for: card, measurer: Scene.TextMeasurer()), "a mounted element has no hook")

        let measurer = Scene.TextMeasurer()
        let page = try XCTUnwrap(
            tree.buildElement(
                card, measurer: measurer, eval: sceneEvalVars,
                classic: document.classicValues(for: card, measurer: measurer)))
        XCTAssertEqual(page.boxes().first { $0.name == "A" }?.lines, ["A"], "the title is not resolved")
        XCTAssertFalse(page.boxes().flatMap(\.lines).contains("v 41"), "the page carries no classic value")

        let preview = try XCTUnwrap(ComponentPreview.previewScreen(tree: tree, node: card))
        XCTAssertEqual(preview.boxes().first { $0.name == "A" }?.lines, ["A"], "the preview has no classic value")
        XCTAssertFalse(preview.boxes().flatMap(\.lines).contains("v 41"), "the preview carries no classic value")
        XCTAssertFalse(preview.boxes().flatMap(\.lines).contains("v 41"), "the preview carries no classic value")
        XCTAssertNotNil(ComponentPreview.image(tree: tree, node: card), "the preview draws without classic values")
    }

    /// The classic values are chosen per element, not by the kind read at open: a classic element added to a
    /// scene by a text edit reads its model values at once.
    func testAClassicElementAddedToASceneReadsValuesWithoutReopen() throws {
        let root = try workspace([
            "late.tenn": """
            element "Screen" {
                item "Root" { auto-layout row; item "Child" { title "c" } }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("late.tenn"))
        XCTAssertEqual(document.documentKind, .scene)
        let end = try XCTUnwrap(document.sceneText).utf8.count
        try document.applySceneEdit(
            Scene.TextEdit(
                start: end, end: end,
                new: "\nelement \"Late\" { item \"A\" { pos 0 0; value 7; title \"late ${value}\" } }\n"),
            in: "late.tenn")
        XCTAssertEqual(document.documentKind, .scene, "the kind read at open is stale")

        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(try XCTUnwrap(document.sceneTree))
        canvas.showElement([1])
        XCTAssertEqual(canvas.screen?.classic, true, "\(canvas.message ?? "no screen")")
        let item = try XCTUnwrap(canvas.screen?.boxes().first { $0.name == "A" })
        XCTAssertEqual(item.lines, ["late 7"])
    }

    /// Only a document whose elements live in scene text keeps them there: a diagram edits the model, while
    /// scene and mixed files are saved from their text.
    func testOnlySceneTextDocumentsKeepTheirElementsInText() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let diagram = try openTestDocument(copy("web/fixtures/Example.tenn", to: root))
        let scene = try openTestDocument(copy("web/fixtures/scene/auto-layout-tour.tenn", to: root))
        let mixed = try openTestDocument(root.appendingPathComponent("mixed.tenn"))

        for (document, expected) in [(diagram, false), (scene, true), (mixed, true)] {
            let vc = ViewController()
            vc.document = document
            XCTAssertEqual(vc.isSceneTextDocument, expected, document.store?.model.modelName ?? "a document")
        }
    }

    // MARK: - Element outline edits

    /// A scene document of two elements, one of them repeated.
    private let outlineScene = """
        element "Screen" {
          item "Root" {
            auto-layout row
          }
        }
        element "Second" {
          item "Box" {
            auto-layout row
          }
        }
        """

    /// The row of a top-level element of the outline by name.
    private func row(_ document: Document, _ name: String) throws -> Element {
        try XCTUnwrap(document.store?.model.elements.first { $0.name == name }, "no row \(name)")
    }

    /// Element > New element writes the Go name at the end of the file, one undo takes the text, the tree
    /// and the row back.
    func testAddElementToAMixedDocumentWritesTheText() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let before = try XCTUnwrap(document.sceneText)

        let path = try document.addSceneElement(under: nil)

        XCTAssertEqual(path, [2])
        XCTAssertEqual(document.sceneText, before + "\nelement \"Unnamed element: 0\" { }\n")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen", "Unnamed element: 0"])
        let added = try XCTUnwrap(document.sceneNode(at: path))
        XCTAssertEqual(added.name, "Unnamed element: 0")
        XCTAssertEqual(added.kind, .element)
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before, "one undo takes the new element back")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
        XCTAssertFalse(document.isDocumentEdited)

        let classic = try XCTUnwrap(document.sceneNode(of: try row(document, "Classic")))
        XCTAssertEqual(try document.addSceneElement(under: classic), [0, 0], "an element goes into a classic one too")
        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["Unnamed element: 1"])
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")
    }

    /// New element goes into the selected row of a scene document, and the number counts as AddElement.
    func testAddElementUnderASceneRowAndIntoASceneOnlyDocument() throws {
        let root = try workspace(["scene.tenn": outlineScene])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let screen = try row(document, "Screen")
        let parent = try XCTUnwrap(document.sceneNode(of: screen))

        XCTAssertEqual(try document.addSceneElement(under: parent), [0, 0])
        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["Unnamed element: 0"])
        XCTAssertEqual(document.sceneNode(at: [0, 0])?.name, "Unnamed element: 0")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, outlineScene, "one undo takes the element and its row back")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Second"])

        XCTAssertEqual(try document.addSceneElement(under: nil), [2])
        XCTAssertEqual(document.sceneNode(at: [2])?.name, "Unnamed element: 1", "the count keeps running, as Go's")
    }

    /// Every structural edit refuses a parent whose content lives in a mounted file and a node of that
    /// file; the text stays.
    func testOutlineEditsRefuseAMount() throws {
        let main = """
            element "Screen" {
              item "Root" {
                auto-layout row
              }
            }

            element "kit" --from-file "kit.tenn"
            """
        let root = try workspace(["a.tenn": main, "kit.tenn": "element \"Inner\" { item \"A\" }\n"])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let mount = try XCTUnwrap(tree.main?.elems.last)
        let inner = try XCTUnwrap(tree.file("kit.tenn")?.elems.first)

        XCTAssertThrowsError(try document.addSceneElement(under: mount)) { error in
            XCTAssertTrue(error.localizedDescription.contains("mounted"), error.localizedDescription)
        }
        XCTAssertThrowsError(try document.addSceneElement(under: inner)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertThrowsError(try document.deleteSceneElement(inner)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertThrowsError(try document.duplicateSceneElement(inner)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertThrowsError(try document.moveSceneElement(inner, by: 1)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertEqual(tree.source("kit.tenn"), "element \"Inner\" { item \"A\" }\n")
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// Edit > Add under the element writes the Go body with a place of its own, the new node starts at the
    /// offset the canvas selects, and one undo takes it back.
    func testAddFrameUnderTheElementWritesPositionAndUndoes() throws {
        let root = try workspace([
            "scene.tenn": "element Holder { item Plate { auto-layout row } }\nelement Screen { }\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let screen = try XCTUnwrap(document.sceneNode(at: [1]))

        let offset = try document.insertSceneItem(
            "Frame",
            body: "width 200; height 120; auto-layout column; gap 8; padding 8; color #ffffff",
            into: screen, spot: (10, 20))

        let text = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(text.contains("item Frame"), text)
        XCTAssertTrue(text.contains("pos 10 20"), text)
        let shown = try XCTUnwrap(document.sceneNode(at: [1]))
        let frame = try XCTUnwrap(shown.content.first)
        XCTAssertEqual(frame.name, "Frame")
        XCTAssertEqual(frame.range.start, offset)
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before, "one undo takes the item back")
        XCTAssertFalse(try XCTUnwrap(document.sceneNode(at: [1])).content.contains { $0.name == "Frame" })
    }

    /// A child of an item takes a free name and no pos: its place comes from the layout of the parent.
    func testAddRowUnderAnItemTakesAFreeNameAndNoPos() throws {
        let root = try workspace(["scene.tenn": "element Screen { item A { auto-layout row } }\n"])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let body = "width 200; height 40; auto-layout row; gap 8; color #ffffff"
        let firstAdd = try XCTUnwrap(document.sceneNode(at: [0]))
        let a = try XCTUnwrap(firstAdd.content.first { $0.name == "A" })

        // A test body is one event for the undo manager: each Add is a nested group of its own.
        document.undoManager?.beginUndoGrouping()
        try document.insertSceneItem("Row", body: body, into: a)
        document.undoManager?.endUndoGrouping()
        let secondAdd = try XCTUnwrap(document.sceneNode(at: [0]))
        let grown = try XCTUnwrap(secondAdd.content.first { $0.name == "A" })
        document.undoManager?.beginUndoGrouping()
        try document.insertSceneItem("Row", body: body, into: grown)
        document.undoManager?.endUndoGrouping()

        let screen = try XCTUnwrap(document.sceneNode(at: [0]))
        let parent = try XCTUnwrap(screen.content.first { $0.name == "A" })
        XCTAssertEqual(parent.content.map(\.name), ["Row", "Row_2"])
        let text = try XCTUnwrap(document.sceneText)
        XCTAssertFalse(Scene.ownText(text, node: parent.content[0]).contains("pos"), "an item child takes no pos")

        document.undoManager?.undoNestedGroup()
        XCTAssertEqual(
            try XCTUnwrap(document.sceneNode(at: [0])).content.first?.content.map(\.name), ["Row"],
            "one undo takes the second row back")
        document.undoManager?.undoNestedGroup()
        XCTAssertEqual(document.sceneText, before, "the second undo takes the first")
    }

    /// A use is a target too: the item goes into its block, and the use owns no place for its children.
    func testAddBoxIntoAUseWritesIntoItsBlock() throws {
        let root = try workspace([
            "scene.tenn": "element Chip { item Plate { slot { } } }\n"
                + "element Screen { item A { use Chip as chip } }\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let screen = try XCTUnwrap(document.sceneNode(at: [1]))
        let a = try XCTUnwrap(screen.content.first)
        let use = try XCTUnwrap(a.content.first { $0.kind == .use })

        let offset = try document.insertSceneItem("Box", body: "width 100; height 100", into: use)

        let text = try XCTUnwrap(document.sceneText)
        let shown = try XCTUnwrap(document.sceneNode(at: [1])?.content.first?.content.first { $0.kind == .use })
        let box = try XCTUnwrap(shown.content.first)
        XCTAssertEqual(box.name, "Box")
        XCTAssertEqual(box.range.start, offset)
        XCTAssertFalse(Scene.ownText(text, node: box).contains("pos"), "a use child takes no pos")
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
    }

    /// The target of Add: an item or a use, never a part of an instance, a link or nothing.
    func testSceneAddTargetTakesAnItemOrAUseOnly() {
        let screen = Scene.Node(kind: .element, name: "Screen")
        let item = Scene.Node(kind: .item, name: "A", parent: screen)
        let use = Scene.Node(kind: .use, name: "chip", parent: item)
        let link = Scene.Node(kind: .link, name: "", parent: screen)

        XCTAssertTrue(ViewController.sceneAddTarget(selected: item, isPart: false, screen: screen) === item)
        XCTAssertTrue(ViewController.sceneAddTarget(selected: use, isPart: false, screen: screen) === use)
        XCTAssertTrue(ViewController.sceneAddTarget(selected: use, isPart: true, screen: screen) === screen)
        XCTAssertTrue(ViewController.sceneAddTarget(selected: link, isPart: false, screen: screen) === screen)
        XCTAssertTrue(ViewController.sceneAddTarget(selected: nil, isPart: false, screen: screen) === screen)
    }

    /// A mount and the nodes written in its file refuse a new item: this window has no undo for that file.
    func testAddSceneItemRefusesAMount() throws {
        let root = try workspace([
            "a.tenn": "element \"kit\" --from-file \"kit.tenn\"\n",
            "kit.tenn": "element \"Inner\" { item \"A\" { } }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let text = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let mount = try XCTUnwrap(tree.main?.elems.last)
        let inner = try XCTUnwrap(tree.file("kit.tenn")?.elems.first)

        XCTAssertThrowsError(try document.insertSceneItem("Box", body: "width 100; height 100", into: mount)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertThrowsError(try document.insertSceneItem("Box", body: "width 100; height 100", into: inner)) { error in
            XCTAssertTrue(error.localizedDescription.contains("kit.tenn is a mounted file"), error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, text)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// The menu and the lines a new node starts as stay the ones of go/app's SceneKinds.
    func testSceneAddKindsMatchGo() {
        XCTAssertEqual(ViewController.sceneAddKinds.map(\.title), ["Frame", "Row", "Text", "Box"])
        XCTAssertEqual(
            ViewController.sceneAddKinds.map(\.body),
            [
                "width 200; height 120; auto-layout column; gap 8; padding 8; color #ffffff",
                "width 200; height 40; auto-layout row; gap 8; color #ffffff",
                #"title "Text"; font-size 14"#,
                "width 100; height 100; color #ffffff",
            ])
    }

    /// Delete takes the element's text with the children it wrote, one undo puts it back; the mount row is
    /// an element of the main file and goes too.
    func testDeleteElementRemovesTheTextAndOneUndoRestoresIt() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let classic = try XCTUnwrap(document.sceneNode(of: try row(document, "Classic")))

        XCTAssertNil(try document.deleteSceneElement(classic), "a top-level element has no parent row")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen"])
        XCTAssertFalse(document.sceneText?.contains("item \"A\"") ?? true, "the children of the element went too")
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before, "one undo takes the whole element back")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
    }

    /// The row of a mount is an element of the main file: deleting it removes the line and leaves the
    /// mounted file as it was, as Go removes the element of the master.
    func testDeleteOfAMountRowKeepsTheMountedFile() throws {
        let main =
            "element \"Screen\" {\n  item \"Root\" {\n    auto-layout row\n  }\n}\n\n"
            + "element \"kit\" --from-file \"kit.tenn\"\n"
        let library = "element \"Inner\" { item \"A\" }\n"
        let root = try workspace(["a.tenn": main, "kit.tenn": library])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let mount = try XCTUnwrap(document.sceneTree?.main?.elems.last)

        XCTAssertNil(try document.deleteSceneElement(mount))
        XCTAssertFalse(document.sceneText?.contains("--from-file") ?? true)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen"])
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("kit.tenn"), encoding: .utf8), library)
    }

    /// Delete of the only element leaves an empty text, and the empty scene takes a new element; one undo
    /// brings the deleted element back.
    func testDeleteOfTheOnlyElementLeavesAnEmptyTextThatTakesAnElement() throws {
        let text = "element \"Screen\" {\n  item \"Root\" {\n    auto-layout row\n  }\n}\n"
        let root = try workspace(["scene.tenn": text])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))

        XCTAssertNil(try document.deleteSceneElement(try XCTUnwrap(document.sceneNode(at: [0]))))
        XCTAssertEqual(document.sceneText, "", "the file is empty now")
        XCTAssertEqual(document.sceneTree?.main?.elems.count, 0)
        XCTAssertTrue(document.store?.model.elements.isEmpty ?? false)
        XCTAssertEqual(document.sceneTree?.fatalCount, 0, "\(document.sceneTree?.diagnostics ?? [])")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen"])

        XCTAssertNil(try document.deleteSceneElement(try XCTUnwrap(document.sceneNode(at: [0]))))
        XCTAssertEqual(try document.addSceneElement(under: nil), [0], "the empty main file takes an element")
        XCTAssertEqual(document.sceneText, "element \"Unnamed element: 0\" { }\n")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Unnamed element: 0"])
        XCTAssertEqual(document.sceneNode(at: [])?.kind, .file, "an empty path names the file")
    }

    /// Move of a nested element swaps it with its neighbour and one undo puts the file back.
    func testMoveElementSwapsANestedElement() throws {
        let text = """
            element "Screen" {
              element "A" {
                item "X" { auto-layout row }
              }
              element "B" {
                item "Y" { auto-layout row }
              }
            }
            """
        let root = try workspace(["scene.tenn": text])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))

        XCTAssertEqual(try document.moveSceneElement(try XCTUnwrap(document.sceneNode(at: [0, 0])), by: 1), [0, 1])
        XCTAssertEqual(document.sceneNode(at: [0, 0])?.name, "B")
        XCTAssertEqual(document.sceneNode(at: [0, 1])?.name, "A")
        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["B", "A"])

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text)
        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["A", "B"])
    }

    /// Duplicate copies the text of the element with its items as Go's Clone adds it to the parent; the
    /// name stays, and one undo takes the copy back.
    func testDuplicateElementCopiesItsTextAndOneUndoRestoresIt() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let screen = try XCTUnwrap(document.sceneNode(of: try row(document, "Screen")))
        let bytes = Array(before.utf8)
        let copy = String(decoding: bytes[screen.range.start..<screen.range.end], as: UTF8.self)

        XCTAssertEqual(try document.duplicateSceneElement(screen), [2])
        XCTAssertEqual(document.sceneText, before + "\n" + copy + "\n")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen", "Screen"])
        let added = try XCTUnwrap(document.sceneNode(at: [2]))
        XCTAssertEqual(added.kind, .element)
        XCTAssertEqual(added.elems.map(\.name), ["Root"], "the children came with the copy")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
    }

    /// Move Up/Down swaps the element with its neighbour by text, one undo puts the file back; the ends
    /// have no place and write nothing.
    func testMoveElementSwapsTheTextAndOneUndoRestoresIt() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let tree = try XCTUnwrap(document.sceneTree)
        let classic = try XCTUnwrap(tree.main?.elems.first)

        XCTAssertNil(try document.moveSceneElement(classic, by: -1), "the first element has no place before it")
        XCTAssertEqual(document.sceneText, before)

        XCTAssertEqual(try document.moveSceneElement(classic, by: 1), [1])
        let moved = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(moved.hasPrefix("element \"Screen\""), moved)
        XCTAssertTrue(moved.hasSuffix("}"), moved)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Classic"])
        XCTAssertEqual(document.sceneNode(at: [1])?.name, "Classic")
        let last = try XCTUnwrap(document.sceneNode(of: try row(document, "Classic")))
        XCTAssertNil(try document.moveSceneElement(last, by: 1), "the moved element is the last one now")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before, "one undo swaps the elements back")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
    }

    /// Duplicate of a scene-only document copies the element text; one undo takes the copy back.
    func testDuplicateElementOnASceneOnlyDocumentCopiesTheText() throws {
        let root = try workspace(["scene.tenn": outlineScene])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let second = try XCTUnwrap(document.sceneNode(of: try row(document, "Second")))
        let bytes = Array(before.utf8)
        let copy = String(decoding: bytes[second.range.start..<second.range.end], as: UTF8.self)

        XCTAssertEqual(try document.duplicateSceneElement(second), [2])
        XCTAssertEqual(document.sceneText, before + "\n" + copy + "\n")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Second", "Second"])

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Second"])
    }

    /// Delete of a scene-only document removes the range with its items; one undo brings it back.
    func testDeleteElementOnASceneOnlyDocumentRemovesTheRange() throws {
        let root = try workspace(["scene.tenn": outlineScene])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)
        let screen = try XCTUnwrap(document.sceneNode(at: [0]))

        XCTAssertNil(try document.deleteSceneElement(screen))
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Second"])
        XCTAssertFalse(document.sceneText?.contains("item \"Root\"") ?? true, "the item of the element went too")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Second"])
    }

    /// Move of a scene-only document swaps the element with its neighbour; one undo puts the file back.
    func testMoveElementOnASceneOnlyDocumentSwapsTheText() throws {
        let root = try workspace(["scene.tenn": outlineScene])
        let document = try openTestDocument(root.appendingPathComponent("scene.tenn"))
        let before = try XCTUnwrap(document.sceneText)

        XCTAssertEqual(try document.moveSceneElement(try XCTUnwrap(document.sceneNode(at: [1])), by: -1), [0])
        XCTAssertTrue(try XCTUnwrap(document.sceneText).hasPrefix("element \"Second\""))
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Second", "Screen"])

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, before)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "Second"])
    }

    /// The text of the edits is what a save writes and a reopen reads: the rows come from the file.
    func testOutlineEditsSurviveSaveAndReopen() throws {
        let root = try workspace(["scene.tenn": outlineScene])
        let url = root.appendingPathComponent("scene.tenn")
        let document = try openTestDocument(url)
        let screen = try XCTUnwrap(document.sceneNode(of: try row(document, "Screen")))
        _ = try document.addSceneElement(under: screen)
        let second = try XCTUnwrap(document.sceneNode(of: try row(document, "Second")))
        let copy = try document.duplicateSceneElement(second)
        let written = try XCTUnwrap(document.sceneText)

        try document.write(to: url, ofType: "tenn")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), written)

        let reopened = try openTestDocument(url)
        XCTAssertEqual(reopened.sceneText, written)
        XCTAssertEqual(reopened.store?.model.elements.map(\.name), ["Screen", "Second", "Second"])
        XCTAssertEqual(reopened.sceneNode(at: copy)?.kind, .element)
        XCTAssertEqual(reopened.store?.model.elements.first?.elements.map(\.name), ["Unnamed element: 0"])
        XCTAssertEqual(reopened.sceneTree?.fatalCount, 0, "\(reopened.sceneTree?.diagnostics ?? [])")
    }

    /// A row typed over renames the element in the text, the use that names it follows, and the row keeps
    /// the name after an undo.
    func testTheRowNameOfASceneElementGoesIntoTheText() throws {
        let text = """
            element Parts {
              item Button { width 40 }
            }
            element Screen {
              use Parts.Button as b
            }
            """
        let (vc, document) = try renameDocument(["a.tenn": text])
        let parts = try XCTUnwrap(document.store?.model.elements.first)
        let row = vc.worldTree.row(forItem: parts)
        XCTAssertGreaterThanOrEqual(row, 0)
        vc.worldTree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        vc.renameConfirm = { _ in .yes }

        vc.outlineTextChanged(NSTextField(string: "Kit"))

        XCTAssertEqual(
            document.sceneText,
            "element Kit {\n  item Button { width 40 }\n}\nelement Screen {\n  use Kit.Button as b\n}")
        XCTAssertEqual(document.store?.model.elements.first?.name, "Kit", "the row shows the name of the text")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text)
        XCTAssertEqual(document.store?.model.elements.first?.name, "Parts", "an undo brings the old row name back")
    }

    /// An element of a mixed document whose own content is a classic diagram is renamed in the text too,
    /// and one undo brings the old name and the row back.
    func testRenameOfAClassicElementInAMixedDocumentWritesTheText() throws {
        let text = """
            element "Classic" {
              item "A" { pos 10 10 }
            }
            element "Screen" {
              item "Root" { auto-layout row }
            }
            """
        let (vc, document) = try renameDocument(["a.tenn": text])
        let classic = try XCTUnwrap(document.store?.model.elements.first)
        vc.onElementSelected(classic)
        vc.renamePrompt = { _ in "Old" }

        vc.renameSelection(nil)

        XCTAssertEqual(
            document.sceneText,
            "element Old {\n  item \"A\" { pos 10 10 }\n}\nelement \"Screen\" {\n  item \"Root\" { auto-layout row }\n}")
        XCTAssertEqual(document.store?.model.elements.first?.name, "Old")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text)
        XCTAssertEqual(document.store?.model.elements.first?.name, "Classic")
    }

    /// Undo of a top-level add leaves no row on the path that is gone: the canvas shows the first element
    /// under its own path, and the outline selects that row.
    func testAddUndoDropsTheVanishedRowSelection() throws {
        let (vc, document) = try renameDocument(["mixed.tenn": mixedDocument], "mixed.tenn")
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        vc.selectedElement = nil

        vc.handleAddElement()
        XCTAssertEqual(canvas.elementPath, [2], "the canvas shows the new element")
        XCTAssertEqual(vc.selectedElement?.name, "Unnamed element: 0")

        document.undoManager?.undo()

        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
        XCTAssertEqual(canvas.elementPath, [0], "a path the undo left behind is replaced by the first element")
        let row = vc.worldTree.selectedRow
        XCTAssertGreaterThanOrEqual(row, 0, "a row that still exists is selected")
        XCTAssertEqual((vc.worldTree.item(atRow: row) as? Element)?.name, "Classic")
        XCTAssertEqual(vc.selectedElement?.name, "Classic")

        document.undoManager?.redo()

        XCTAssertEqual(
            document.store?.model.elements.map(\.name), ["Classic", "Screen", "Unnamed element: 0"])
        XCTAssertEqual(canvas.elementPath, [2], "redo shows the added element")
        XCTAssertEqual(vc.selectedElement?.name, "Unnamed element: 0")
    }

    /// The second of two elements with the same name is renamed and stays selected: the rows differ by
    /// path, not by name.
    func testRenameOfTheSecondOfTwoEqualNamesKeepsTheSecond() throws {
        let text = """
            element A {
              item One { auto-layout column; title a }
            }
            element A {
              item One { auto-layout column; title b }
            }
            """
        let (vc, document) = try renameDocument(["same.tenn": text], "same.tenn")
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(rows.map(\.name), ["A", "A"])
        vc.onElementSelected(rows[1])
        vc.worldTree.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        vc.renamePrompt = { _ in "B" }

        vc.renameSelection(nil)

        XCTAssertEqual(
            document.sceneText,
            "element A {\n  item One { auto-layout column; title a }\n}\n"
                + "element B {\n  item One { auto-layout column; title b }\n}")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["A", "B"])
        let selected = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(selected.name, "B")
        XCTAssertEqual(document.sceneElementPath(of: selected), [1], "the renamed second element stays selected")
        XCTAssertEqual(vc.worldTree.selectedRow, 1)
    }

    /// Duplicate from the outline menu shows and selects the copy; between two elements named A the copy
    /// is A#1, and one undo brings the selection back to the original.
    func testDuplicateSelectsTheCopy() throws {
        let text = """
            element A {
              item One { auto-layout column; title a }
            }
            """
        let (vc, document) = try renameDocument(["dup.tenn": text], "dup.tenn")
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        vc.worldTree.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)

        vc.duplicateSceneRowFromOutline()

        XCTAssertEqual(document.store?.model.elements.map(\.name), ["A", "A"])
        let selected = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(document.sceneElementPath(of: selected), [1], "the copy is selected")
        let copy = try XCTUnwrap(document.sceneNode(of: selected))
        XCTAssertEqual(CommentPaths.elementPath(of: copy), ["A#1"])
        XCTAssertEqual(canvas.elementPath, [1])

        document.undoManager?.undo()
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["A"])
        XCTAssertEqual(document.sceneElementPath(of: try XCTUnwrap(vc.selectedElement)), [0])

        document.undoManager?.redo()
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["A", "A"])
        XCTAssertEqual(
            document.sceneElementPath(of: try XCTUnwrap(vc.selectedElement)), [1], "redo shows the copy")
    }

    /// A move and its undo leave the selection on the moved element, not on the place it left.
    func testMoveUndoKeepsTheMovedRowSelected() throws {
        let (vc, document) = try renameDocument(["mixed.tenn": mixedDocument], "mixed.tenn")
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let classic = try XCTUnwrap(document.store?.model.elements.first)
        vc.onElementSelected(classic)
        let row = vc.worldTree.row(forItem: classic)
        XCTAssertGreaterThanOrEqual(row, 0)
        if row >= 0 {
            vc.worldTree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }

        vc.moveSceneNodeDown(nil)

        let moved = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(moved.name, "Classic")
        XCTAssertEqual(document.sceneElementPath(of: moved), [1])
        XCTAssertEqual(canvas.elementPath, [1])

        document.undoManager?.undo()

        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Classic", "Screen"])
        let selected = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(selected.name, "Classic", "the selection follows the element, not the place")
        XCTAssertEqual(document.sceneElementPath(of: selected), [0])
        XCTAssertEqual(canvas.elementPath, [0])

        document.undoManager?.redo()

        let redone = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(redone.name, "Classic")
        XCTAssertEqual(document.sceneElementPath(of: redone), [1], "redo moves the selection with the element")
        XCTAssertEqual(canvas.elementPath, [1])
    }

    /// A literal `A#1` sits among two elements named A: the second A moves past it by index, and the
    /// move, its undo and its redo select the element that moved, not the one a name path names.
    func testMovePastALiteralNameKeepsTheMovedElementSelected() throws {
        let text = """
            element A {
              item One { auto-layout column; title a }
            }
            element A {
              item One { auto-layout column; title b }
            }
            element "A#1" {
              item One { auto-layout column; title c }
            }
            """
        let (vc, document) = try renameDocument(["same.tenn": text], "same.tenn")
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(rows.map(\.name), ["A", "A", "A#1"])
        vc.onElementSelected(rows[1])
        vc.worldTree.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)

        vc.moveSceneNodeDown(nil)

        XCTAssertEqual(
            document.store?.model.elements.map(\.name), ["A", "A#1", "A"],
            "the second A moved past the literal A#1")
        let moved = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(document.sceneElementPath(of: moved), [2], "the moved A is selected")
        XCTAssertEqual(vc.worldTree.selectedRow, 2)

        document.undoManager?.undo()

        XCTAssertEqual(document.store?.model.elements.map(\.name), ["A", "A", "A#1"])
        let undone = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(document.sceneElementPath(of: undone), [1], "undo keeps the moved A")

        document.undoManager?.redo()

        let redone = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(document.sceneElementPath(of: redone), [2], "redo moves the selection with the element")
        XCTAssertEqual(vc.worldTree.selectedRow, 2)
    }

    /// A right click below the rows clears the selection, so Duplicate and Delete do not act on the row
    /// that was selected before the menu opened.
    func testOutlineMenuOnEmptySpaceDeselectsTheRow() throws {
        let root = try workspace([
            "classic.tenn": "element D {\n  item A { pos 0 0; width 10 }\n}\n"
                + "element E {\n  item B { pos 0 0; width 10 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let outline = try XCTUnwrap(vc.worldTree as? OutlineNSOutlineView)
        let window = try XCTUnwrap(vc.view.window)
        let first = try XCTUnwrap(document.store?.model.elements.first)
        let row = outline.row(forItem: first)
        XCTAssertGreaterThanOrEqual(row, 0)
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        XCTAssertEqual(outline.selectedRow, row)
        XCTAssertGreaterThan(outline.numberOfRows, 0)
        let below = NSPoint(x: 8, y: outline.rect(ofRow: outline.numberOfRows - 1).maxY + 8)
        let event = try XCTUnwrap(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: outline.convert(below, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1))
        let before = document.store?.model.elements.count

        _ = outline.menu(for: event)

        XCTAssertEqual(outline.selectedRow, -1, "a click below the rows clears the selection")
        vc.outlineViewDelegate?.deleteElementAction(NSMenuItem())
        XCTAssertEqual(
            document.store?.model.elements.map(\.name), ["D", "E"], "the vanished row is not deleted")
        vc.outlineViewDelegate?.duplicateElementAction(NSMenuItem())
        XCTAssertEqual(document.store?.model.elements.count, before, "the vanished row is not duplicated")
    }

    /// The outline menu duplicates the classic row it was opened on, even with the canvas focused.
    func testClassicOutlineDuplicateUsesTheRowNotTheFocus() throws {
        let root = try workspace([
            "classic.tenn": "element D {\n  item A { pos 0 0; width 10 }\n}\n"
                + "element E {\n  item B { pos 0 0; width 10 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let window = try XCTUnwrap(vc.view.window)
        XCTAssertTrue(window.makeFirstResponder(vc.scene), "the canvas has the focus")
        let outline = try XCTUnwrap(vc.worldTree as? OutlineNSOutlineView)
        let elements = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(elements.map(\.name), ["D", "E"])
        let row = outline.row(forItem: elements[1])
        XCTAssertGreaterThanOrEqual(row, 0)
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        let item = NSMenuItem(
            title: "Duplicate", action: #selector(OutlineViewControllerDelegate.duplicateElementAction(_:)),
            keyEquivalent: "")
        XCTAssertTrue(outline.validateMenuItem(item), "the row offers Duplicate")

        vc.outlineViewDelegate?.duplicateElementAction(item)

        XCTAssertEqual(document.store?.model.elements.map(\.name), ["D", "E", "E"])
    }

    /// A nested element moves among its siblings and the moved row stays selected through the undo.
    func testNestedMoveKeepsTheMovedRowSelectedThroughUndo() throws {
        let text = """
            element Screen {
              element Left { item One { auto-layout column; title l } }
              element Right { item One { auto-layout column; title r } }
            }
            """
        let (vc, document) = try renameDocument(["nested.tenn": text], "nested.tenn")
        let screen = try XCTUnwrap(document.store?.model.elements.first)
        XCTAssertEqual(screen.elements.map(\.name), ["Left", "Right"])
        let right = try XCTUnwrap(screen.elements.last)
        vc.onElementSelected(right)
        vc.worldTree.expandItem(screen)
        let row = vc.worldTree.row(forItem: right)
        XCTAssertGreaterThanOrEqual(row, 0)
        if row >= 0 {
            vc.worldTree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }

        vc.moveSceneNodeUp(nil)

        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["Right", "Left"])
        let moved = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(moved.name, "Right")
        XCTAssertEqual(document.sceneElementPath(of: moved), [0, 0], "the moved nested element stays selected")

        document.undoManager?.undo()

        XCTAssertEqual(document.store?.model.elements.first?.elements.map(\.name), ["Left", "Right"])
        let undone = try XCTUnwrap(vc.selectedElement)
        XCTAssertEqual(undone.name, "Right")
        XCTAssertEqual(document.sceneElementPath(of: undone), [0, 1], "undo keeps the nested element selected")
    }

    /// Add shows the new element on the canvas and selects its row.
    func testAddElementShowsAndSelectsTheNewRow() throws {
        let root = try workspace(["mixed.tenn": mixedDocument])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)

        vc.selectedElement = nil
        vc.handleAddElement()

        let added = try XCTUnwrap(document.store?.model.elements.last)
        XCTAssertEqual(added.name, "Unnamed element: 0")
        XCTAssertEqual(canvas.elementPath, [2], "the canvas shows the new element")
        XCTAssertEqual(canvas.screenNode?.name, "Unnamed element: 0")
        let selected = vc.worldTree.selectedRow
        XCTAssertGreaterThanOrEqual(selected, 0, "the new row is selected")
        XCTAssertEqual(vc.worldTree.item(atRow: selected) as? Element, added)
    }

    /// A mounted file stays one outline row without children, as in a scene, and its root items are drawn
    /// on the row's element.
    func testMixedDocumentOutlineKeepsAMountAsOneRow() throws {
        let root = try workspace([
            "mixed.tenn": """
            element "Classic" {
                item "A" {
                    pos 0 0
                }
            }

            element "kit" --from-file "kit.tenn"
            """,
            "kit.tenn": """
            item "Root" {
                item "Child" {
                    title "c"
                }
            }
            """,
        ])
        let document = try openTestDocument(root.appendingPathComponent("mixed.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let rows = try XCTUnwrap(document.store?.model.elements)

        XCTAssertEqual(rows.map(\.name), ["Classic", "kit"])
        XCTAssertTrue(rows[1].elements.isEmpty, "the mounted file is not parsed into the outline")
        XCTAssertTrue(rows[1].items.isEmpty)
        XCTAssertEqual(document.sceneElementPath(of: rows[1]), [1])

        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(tree)
        canvas.showElement([1])
        XCTAssertEqual(canvas.screen?.classic, false, "\(canvas.message ?? "no screen")")
        XCTAssertEqual(canvas.screen?.boxes().map(\.name), ["kit", "Root", "Child"])
    }

    /// The Items pane lists what the canvas draws: the rows of the shown element, and a row selects its
    /// item on the canvas.
    func testTheItemsPaneListsAndSelectsTheDrawnItems() throws {
        let root = try workspace()
        let document = try openTestDocument(copy("web/fixtures/scene/scene-text.tenn", to: root))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let outline = try XCTUnwrap(vc.outlineSidebarController?.itemsOutlineView)

        XCTAssertEqual(outline.numberOfRows, 1, "the element draws one item, Stage")
        let cell = try XCTUnwrap(outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSTableCellView)
        XCTAssertEqual(cell.textField?.stringValue, "Stage")

        outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        XCTAssertEqual(canvas.placed(at: canvas.selection)?.r.name, "Stage")
    }

    // MARK: - Libraries

    /// Add Library appends the element that mounts the file, one undo step, and the outline lists its row.
    func testAddLibraryMountsTheFileAtTheEnd() throws {
        let root = try workspace([
            "screen.tenn": "element Screen { item Box { auto-layout row } }\n",
            "lib.tenn": "item Chip { title c }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        try document.addLibrary(at: root.appendingPathComponent("lib.tenn"))

        XCTAssertEqual(
            document.sceneText,
            "element Screen { item Box { auto-layout row } }\nelement \"lib\" --from-file \"lib.tenn\"\n")
        XCTAssertNotNil(document.sceneTree?.file("lib.tenn"), "the mount is in the tree")
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "lib"], "a row for the mount")
        XCTAssertTrue(document.isDocumentEdited, "the edit is the document's")

        // a second mount of the same file takes the next free name
        try document.addLibrary(at: root.appendingPathComponent("lib.tenn"))
        XCTAssertTrue(document.sceneText?.contains(#"element "lib 2" --from-file "lib.tenn""#) ?? false)
        XCTAssertEqual(document.store?.model.elements.map(\.name), ["Screen", "lib", "lib 2"], "a row each")
        document.undoManager?.undo()
        XCTAssertFalse(document.sceneText?.contains("lib 2") ?? true, "undo takes the mount back")
        XCTAssertFalse(document.store?.model.elements.contains { $0.name == "lib 2" } ?? true, "and its row")
    }

    /// The path is written from the folder of the document, with the document in a subfolder of the root.
    func testAddLibraryUsesThePathFromTheDocumentFolder() throws {
        let root = try workspace([
            "tenniarb.tenn": "",
            "sub/screen.tenn": "element Screen { item Box { auto-layout row } }\n",
            "lib.tenn": "item Chip { title c }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("sub/screen.tenn"))
        try document.addLibrary(at: root.appendingPathComponent("lib.tenn"))
        XCTAssertTrue(
            document.sceneText?.contains(#"--from-file "../lib.tenn""#) ?? false, document.sceneText ?? "")
    }

    func testAddLibraryRefusesAFileOutsideTheWorkspace() throws {
        let root = try workspace([
            "tenniarb.tenn": "",
            "screen.tenn": "element Screen { item Box { auto-layout row } }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID()).tenn")
        try "item Chip { title c }\n".write(to: outside, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: outside) }

        XCTAssertThrowsError(try document.addLibrary(at: outside)) { error in
            XCTAssertTrue(
                error.localizedDescription.contains("is outside the workspace root"),
                error.localizedDescription)
        }
        XCTAssertEqual(document.sceneText, "element Screen { item Box { auto-layout row } }\n")
    }

    // MARK: - Insert Component

    /// A mounted library offers what it says are components: the elements marked kind component and
    /// the items that declare parameters, never a plate or a part.
    func testComponentsOfAMountedLibrary() throws {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let document = try openTestDocument(try copy("web/fixtures/scene/library-screen.tenn", to: root))

        let comps = document.components("", limit: 100)
        XCTAssertEqual(comps.map(\.path), ["kit.Button", "kit.Badge"], "\(comps)")
        XCTAssertEqual(comps.map(\.name), ["Button", "Badge"])
        XCTAssertEqual(comps.map(\.group), ["", ""], "root components have no branch")

        XCTAssertEqual(document.components("bad", limit: 100).map(\.name), ["Badge"], "the query folds case")
        XCTAssertEqual(document.components("", limit: 1).map(\.name), ["Button"], "limit caps the list")
        XCTAssertTrue(document.components("nothing", limit: 100).isEmpty)
    }

    /// The document's own use statements name nodes it can insert again, grouped by the branch they
    /// are defined in, as go/app/component_browser_test.go TestOwnComponentsOfTheDocument.
    func testOwnComponentsAreTheNodesTheDocumentReuses() throws {
        let root = try workspace([
            "own.tenn": """
            element Kit {
                item Icons {
                    item Plus { width 10; height 10 }
                    item Minus { width 10; height 10 }
                }
                item Chrome {
                    item Check { width 10; height 10 }
                }
            }
            element Screen {
                item Frame {
                    use Kit.Icons.Plus as plus
                    use Kit.Chrome.Check as check
                }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("own.tenn"))

        let comps = document.components("", limit: 100)
        XCTAssertEqual(comps.map(\.path), ["Kit.Icons.Plus", "Kit.Chrome.Check"])
        XCTAssertEqual(comps.map(\.group), ["Icons", "Chrome"])
        XCTAssertEqual(document.components("plus", limit: 100).map(\.name), ["Plus"], "the query filters")
        XCTAssertTrue(document.components("minus", limit: 100).isEmpty, "an unused node is no component")
    }

    /// A use written into an item lands in its block and takes the next free name.
    func testInsertComponentWritesAUseIntoAnItem() throws {
        let root = try workspace([
            "a.tenn": """
            element Screen {
                item Frame { auto-layout row; width 300; height 200 }
            }

            item Chip { title c }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let main = try XCTUnwrap(tree.main)
        let screen = try XCTUnwrap(try? tree.resolve(main, "Screen"))
        let frame = try XCTUnwrap(try? tree.resolve(main, "Screen.Frame"))

        let offset = try document.insertComponent(
            path: "Chip", name: "Chip", into: frame, slot: "", canvas: screen, spot: (0, 0))
        XCTAssertTrue(
            document.sceneText?.contains("item Frame { auto-layout row; width 300; height 200; use Chip as Chip }") ?? false,
            document.sceneText ?? "")

        let next = try XCTUnwrap(document.sceneTree)
        let nextMain = try XCTUnwrap(next.main)
        let use = try XCTUnwrap(try? next.resolve(nextMain, "Screen.Frame.Chip"))
        XCTAssertEqual(use.kind, .use)
        XCTAssertEqual(use.range.start, offset, "the answer is where the canvas selects")
        XCTAssertEqual(use.key, "Chip")

        // the same name again takes the next free one
        let nextFrame = try XCTUnwrap(try? next.resolve(nextMain, "Screen.Frame"))
        let second = try document.insertComponent(
            path: "Chip", name: "Chip", into: nextFrame, slot: "", canvas: nextMain, spot: (0, 0))
        XCTAssertTrue(document.sceneText?.contains("use Chip as Chip_2") ?? false, document.sceneText ?? "")
        let after = try XCTUnwrap(document.sceneTree)
        let afterMain = try XCTUnwrap(after.main)
        XCTAssertEqual(try? after.resolve(afterMain, "Screen.Frame.Chip_2").range.start, second)
    }

    /// A use written into an item of a mounted file goes into that file's text and to its open window:
    /// the ranges and the indent are of the library, not of the master.
    func testInsertComponentWritesAUseIntoAMountedItem() throws {
        let root = try workspace([
            "main.tenn": "element \"kit\" --from-file \"kit.tenn\"\n",
            "kit.tenn": """
            item "Box" {
                auto-layout column
                width 200
            }

            item "Chip" { title c }
            """,
        ])
        let master = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let library = try openTestDocument(root.appendingPathComponent("kit.tenn"))
        manage([master, library])
        let masterText = try XCTUnwrap(master.sceneText)
        let libraryText = try XCTUnwrap(library.sceneText)
        let tree = try XCTUnwrap(master.sceneTree)
        let box = try XCTUnwrap(tree.file("kit.tenn")?.content.first { $0.kind == .item && $0.key == "Box" })

        let offset = try master.insertComponent(
            path: "Chip", name: "Chip", into: box, slot: "", canvas: box, spot: (0, 0))

        XCTAssertEqual(master.sceneText, masterText, "the master's own text is not changed")
        let written = try XCTUnwrap(library.sceneText)
        XCTAssertTrue(written.contains("    use Chip as Chip\n}"), written)
        let bytes = Array(written.utf8)
        XCTAssertEqual(
            String(decoding: bytes[offset...].prefix("use Chip as Chip".utf8.count), as: UTF8.self),
            "use Chip as Chip", "the answer is in the library text")
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), written, "the master reads the library text")
        XCTAssertTrue(written.contains("width 200"), "the body of the item stays")

        library.undoManager?.undo()
        XCTAssertEqual(library.sceneText, libraryText)
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), libraryText)
    }

    /// Without the window that holds the library the use cannot be written: the master refuses and both
    /// texts stay as they were.
    func testInsertComponentIntoAMountedItemWithoutItsWindowIsRefused() throws {
        let root = try workspace([
            "main.tenn": "element \"kit\" --from-file \"kit.tenn\"\n",
            "kit.tenn": """
            item "Box" { auto-layout column; width 200 }
            item "Chip" { title c }
            """,
        ])
        let master = try openTestDocument(root.appendingPathComponent("main.tenn"))
        let masterText = try XCTUnwrap(master.sceneText)
        let libraryText = try String(contentsOf: root.appendingPathComponent("kit.tenn"), encoding: .utf8)
        let tree = try XCTUnwrap(master.sceneTree)
        let box = try XCTUnwrap(tree.file("kit.tenn")?.content.first { $0.kind == .item })

        XCTAssertThrowsError(
            try master.insertComponent(path: "Chip", name: "Chip", into: box, slot: "", canvas: box, spot: (0, 0))
        ) { error in
            XCTAssertTrue(
                error.localizedDescription.contains("is a mounted file: open it to edit it"), error.localizedDescription)
        }
        XCTAssertEqual(master.sceneText, masterText)
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), libraryText)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("kit.tenn"), encoding: .utf8), libraryText)
    }

    /// Inserting into an instance puts the use into the slot its component defines.
    func testInsertComponentFillsTheSlotOfAnInstance() throws {
        let root = try workspace([
            "a.tenn": """
            element Screen {
                item Frame { auto-layout row; width 300 }
                use Card as card
            }

            item Card {
                slot header
                slot { item Empty { title e } }
            }

            item Chip { title c }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        var tree = try XCTUnwrap(document.sceneTree)
        let main = try XCTUnwrap(tree.main)
        let screen = try XCTUnwrap(try? tree.resolve(main, "Screen"))
        let cardUse = try XCTUnwrap(screen.content.first { $0.kind == .use })
        let card = try XCTUnwrap(try? tree.resolve(main, "Card"))
        XCTAssertEqual(insertTarget(tree, cardUse).slots, ["", "header"], "the default slot comes first")
        XCTAssertEqual(componentSlots(card).named, ["header"])

        _ = try document.insertComponent(
            path: "Chip", name: "Chip", into: cardUse, slot: "header", canvas: main, spot: (0, 0))
        XCTAssertTrue(
            document.sceneText?.contains("use Card as card { slot header { use Chip as Chip } }") ?? false,
            document.sceneText ?? "")
        tree = try XCTUnwrap(document.sceneTree)
        let nextUse = try XCTUnwrap(try XCTUnwrap(tree.main).elems.first?.content.first { $0.kind == .use })
        XCTAssertTrue(nextUse.block.contains { $0.slot == "header" }, "the use sits in the named slot")
    }

    /// On the canvas the use gets the spot the caller picked, and undo takes the whole use back.
    func testInsertComponentOnTheCanvasWritesItsPosition() throws {
        let root = try workspace([
            "a.tenn": """
            element Screen {
                item Frame { auto-layout row; width 300; height 200 }
            }

            item Chip { title c }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let main = try XCTUnwrap(tree.main)
        let screen = try XCTUnwrap(try? tree.resolve(main, "Screen"))

        let offset = try document.insertComponent(
            path: "Chip", name: "Chip", into: nil, slot: "", canvas: screen, spot: (420, 35))
        XCTAssertTrue(
            document.sceneText?.contains("use Chip as Chip { pos 420 35 }") ?? false, document.sceneText ?? "")
        let next = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(try? next.resolve(try XCTUnwrap(next.main), "Screen.Chip").range.start, offset)

        document.undoManager?.undo()
        XCTAssertFalse(document.sceneText?.contains("use Chip") ?? true, "undo takes the use back")
    }

    /// The items of the screen decide where a new top level node goes: right of the content, at its top.
    func testFreeSpotSitsRightOfTheContent() throws {
        let root = try workspace([
            "a.tenn": """
            element Screen {
                item A { auto-layout abs; pos 10 20; width 100; height 50 }
                item B { auto-layout abs; pos 200 -30; width 80; height 40 }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let view = SceneCanvasView(frame: .zero)
        view.show(document.sceneTree)
        XCTAssertEqual(view.freeSpot().x, 380, "200 + 80 + the 100 gap")
        XCTAssertEqual(view.freeSpot().y, 20, "the top of the placed content is -20")
    }

    /// The picker lists what the libraries offer and writes the chosen use where the selection points:
    /// the sheet, its Insert button and the canvas selection, end to end.
    func testInsertComponentSheetWritesThePickedUse() throws {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let url = root.appendingPathComponent("screen.tenn")
        try """
        element Screen {
            item Frame { auto-layout row; width 300 }
        }

        element kit --from-file "design-kit.tenn"
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.name, "Frame")

        vc.insertComponent(nil)
        let sheet = try XCTUnwrap(vc.view.window?.attachedSheet, "Insert Component… opens a sheet")
        let insert = try XCTUnwrap(button("Insert", in: try XCTUnwrap(sheet.contentView)))
        insert.performClick(nil)

        XCTAssertTrue(
            document.sceneText?.contains("item Frame { auto-layout row; width 300; use kit.Button as Button }")
                ?? false, document.sceneText ?? "")
        XCTAssertNil(vc.view.window?.attachedSheet, "the sheet closes on insert")
        XCTAssertEqual(canvas.selectedNode?.name, "Button", "the inserted use is selected")
    }

    private func button(_ title: String, in view: NSView) -> NSButton? {
        if let b = view as? NSButton, b.title == title {
            return b
        }
        for sub in view.subviews {
            if let b = button(title, in: sub) {
                return b
            }
        }
        return nil
    }

    /// The picker puts a heading where the branch changes and filters by the search text.
    func testThePickerGroupsAndFiltersItsRows() throws {
        let node = Scene.Node(kind: .item)
        let all = [
            Scene.Component(path: "kit.Button", name: "Button", group: "", node: node),
            Scene.Component(path: "kit.Input", name: "Input", group: "Forms", node: node),
            Scene.Component(path: "kit.Tag", name: "Tag", group: "Forms", node: node),
        ]
        var picked: Scene.Component?
        let picker = ComponentPickerController(
            provider: { q in all.filter { q.isEmpty || $0.name.lowercased().contains(q) } },
            onPick: { picked = $0 })

        XCTAssertEqual(picker.rows.map(\.label), ["Button", "Forms", "Input", "Tag"], "one heading per branch")
        XCTAssertEqual(picker.selectedComponent?.path, "kit.Button", "the first component is selected")
        picker.query = "ta"
        XCTAssertEqual(picker.rows.map(\.label), ["Forms", "Tag"])
        XCTAssertEqual(picker.selectedComponent?.path, "kit.Tag")
        picker.query = "nothing"
        XCTAssertTrue(picker.rows.isEmpty)
        XCTAssertNil(picked)
    }

    // MARK: - The Items pane: component browser

    /// A scene that mounts design-kit.tenn, with a Frame on the canvas for an insert to land in.
    private func componentBrowserDocument() throws -> (ViewController, Document) {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let url = root.appendingPathComponent("screen.tenn")
        try """
        element Screen {
            item Frame { auto-layout row; width 300 }
        }

        element kit --from-file "design-kit.tenn"
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        return (vc, document)
    }

    /// The browser lists what the library offers, a root component under no heading, and the pane returns
    /// to the drawn items of the canvas when switched back.
    func testComponentBrowserRowsAndModeSwitch() throws {
        let (vc, _) = try componentBrowserDocument()
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        XCTAssertFalse(sidebar.showsComponents)
        XCTAssertEqual(sidebar.itemsRows.map(\.label), ["Frame"], "the drawn items of the canvas")

        sidebar.setItemsMode(true)
        XCTAssertTrue(sidebar.showsComponents)
        XCTAssertEqual(sidebar.itemsRows.map(\.label), ["Button", "Badge"])
        XCTAssertTrue(sidebar.itemsRows.allSatisfy(\.component))
        XCTAssertFalse(sidebar.itemsRows.contains { $0.kind == .group }, "a root component has no heading")

        sidebar.setItemsMode(false)
        XCTAssertEqual(sidebar.itemsRows.map(\.label), ["Frame"], "the items of the canvas again")
    }

    /// A document that mounts no library says where a library comes from instead of showing an empty list.
    func testComponentBrowserHintsWhenNothingIsOffered() throws {
        let root = try workspace([
            "plain.tenn": """
            element Screen {
                item Frame { auto-layout row; width 100 }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("plain.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)

        sidebar.setItemsMode(true)
        let hint = try XCTUnwrap(sidebar.itemsRows.first)
        XCTAssertEqual(sidebar.itemsRows.count, 1)
        XCTAssertEqual(hint.kind, .hint)
        XCTAssertFalse(hint.component)
        XCTAssertTrue(hint.label.contains("Add Library"), hint.label)
    }

    /// A double click on a component row writes the use where the selection points and selects it.
    func testComponentRowInsertWritesWhereTheSelectionPoints() throws {
        let (vc, document) = try componentBrowserDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.name, "Frame")

        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        sidebar.setItemsMode(true)
        let button = try XCTUnwrap(sidebar.itemsRows.first { $0.usePath == "kit.Button" })
        sidebar.itemsDelegate?.activate(button)

        XCTAssertTrue(
            document.sceneText?.contains("item Frame { auto-layout row; width 300; use kit.Button as Button }") ?? false,
            document.sceneText ?? "")
        XCTAssertEqual(canvas.selectedNode?.name, "Button", "the inserted use is selected")
    }

    /// A component dropped on the canvas takes the spot of the drop; a path the document does not offer
    /// writes nothing.
    func testComponentDropWritesAtTheDropPoint() throws {
        let (vc, document) = try componentBrowserDocument()
        XCTAssertTrue(vc.dropComponent(path: "kit.Button", at: Scene.Point(x: 420, y: 35)))
        XCTAssertTrue(
            document.sceneText?.contains("use kit.Button as Button { pos 420 35 }") ?? false,
            document.sceneText ?? "")
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        XCTAssertEqual(canvas.selectedNode?.name, "Button", "the dropped use is selected")

        let before = document.sceneText
        XCTAssertFalse(vc.dropComponent(path: "kit.Nothing", at: Scene.Point(x: 10, y: 10)))
        XCTAssertEqual(document.sceneText, before, "a component the document does not offer was written")
    }

    /// The picture of a component is the piece it draws; a component of slots does not break the preview.
    func testComponentPreviewDrawsTheComponent() throws {
        let (vc, document) = try componentBrowserDocument()
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        sidebar.setItemsMode(true)

        let button = try XCTUnwrap(sidebar.previewImage(path: "kit.Button"), "Button draws something")
        XCTAssertEqual(button.size, NSSize(width: 160, height: 100))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(button.tiffRepresentation)))
        var drawn = false
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 4)
            where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                drawn = true
            }
        }
        XCTAssertTrue(drawn, "the preview shows the button, not an empty box")

        // kit.Card is not offered by the browser; its slots are what the preview has to survive.
        let tree = try XCTUnwrap(document.sceneTree)
        let kit = try XCTUnwrap(tree.file("design-kit.tenn"))
        let card = try XCTUnwrap(try? tree.resolve(kit, "Card"))
        _ = ComponentPreview.image(tree: tree, node: card)
    }

    /// A mounted library read again keeps the same components but is a new tree: the pictures are drawn
    /// again, as go/app keeps them by the document version.
    func testPreviewCacheFollowsTheTree() throws {
        let (vc, document) = try componentBrowserDocument()
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        sidebar.setItemsMode(true)
        let tree = try XCTUnwrap(document.sceneTree)
        let before = try XCTUnwrap(sidebar.previewImage(path: "kit.Button")?.tiffRepresentation)

        let library = try XCTUnwrap(document.fileURL?.deletingLastPathComponent())
            .appendingPathComponent("design-kit.tenn")
        let text = try String(contentsOf: library, encoding: .utf8)
        try text.replacingOccurrences(of: #"export let label = "Button""#, with: #"export let label = "Confirm""#)
            .write(to: library, atomically: true, encoding: .utf8)
        document.pollExternalChanges()

        XCTAssertFalse(document.sceneTree === tree, "the mounted file was read again")
        let after = try XCTUnwrap(sidebar.previewImage(path: "kit.Button")?.tiffRepresentation)
        XCTAssertNotEqual(after, before, "the preview is drawn from the new tree")
    }

    // MARK: - Items context menu

    /// A scene that mounts design-kit and draws a use: the Items pane lists the use and the parts of
    /// its instance.
    private func useMenuDocument() throws -> (ViewController, Document) {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let url = root.appendingPathComponent("screen.tenn")
        try """
        element Screen {
            use kit.Badge as badge
            item Frame { auto-layout row; width 300 }
            use kit.Button as button
        }

        element kit --from-file "design-kit.tenn"
        """.write(to: url, atomically: true, encoding: .utf8)
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        return (vc, document)
    }

    private func flatten(_ rows: [SceneItemsDelegate.Row]) -> [SceneItemsDelegate.Row] {
        rows.flatMap { [$0] + flatten($0.kids) }
    }

    private func titles(_ entries: [SceneItemsMenuEntry]) -> [String] {
        entries.map { $0.separator ? "-" : $0.title }
    }

    /// A classic element lists its items and links; a row carries the item menu, and selecting a row
    /// selects the item on the canvas.
    func testClassicItemRowsAndMenu() throws {
        let url = try workspace([
            "classic.tenn": """
            element Alpha {
                item One { pos 10 10 }
                item Two { pos 20 20 }
                link One Two { }
            }
            """
        ]).appendingPathComponent("classic.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let alpha = try XCTUnwrap(document.store?.model.elements.first { $0.name == "Alpha" })
        vc.onElementSelected(alpha)
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        let delegate = try XCTUnwrap(sidebar.itemsDelegate)

        XCTAssertEqual(
            sidebar.itemsRows.map(\.label), ["One", "Two", "One -> Two"],
            "a classic element lists its items and its links")
        let one = try XCTUnwrap(sidebar.itemsRows.first { $0.label == "One" })
        let entries = delegate.menuEntries(for: one)
        XCTAssertEqual(titles(entries), ["Duplicate", "Delete", "-", "Copy Link"])
        XCTAssertTrue(entries.filter { !$0.separator }.allSatisfy(\.enabled))
        XCTAssertTrue(
            titles(delegate.menuEntries(for: try XCTUnwrap(sidebar.itemsRows.last))).contains("Copy Link"),
            "a link row keeps the item menu")

        let row = sidebar.itemsOutlineView.row(forItem: one)
        sidebar.itemsOutlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        let item = try XCTUnwrap(one.item)
        XCTAssertTrue(vc.scene.activeItems.first === item, "the row selects its item")

        let two = try XCTUnwrap(sidebar.itemsRows.first { $0.label == "Two" })
        vc.scene.setActiveItem(try XCTUnwrap(two.item))
        XCTAssertEqual(
            sidebar.itemsOutlineView.selectedRow, sidebar.itemsOutlineView.row(forItem: two),
            "the canvas selection selects its row")

        vc.renamePrompt = { _ in "Renamed" }
        delegate.activate(one)
        XCTAssertEqual(item.name, "Renamed", "Return on a classic row renames the item")
    }

    /// A position change makes the same rows: the pane keeps the selected row and its scroll.
    func testClassicItemSelectionSurvivesPositionChange() throws {
        let url = try workspace([
            "classic.tenn": """
            element Alpha {
                item One { pos 10 10 }
                item Two { pos 20 20 }
            }
            """
        ]).appendingPathComponent("classic.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let alpha = try XCTUnwrap(document.store?.model.elements.first { $0.name == "Alpha" })
        vc.onElementSelected(alpha)
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        let row = try XCTUnwrap(sidebar.itemsRows.first { $0.label == "One" })
        let item = try XCTUnwrap(row.item)
        let rows = sidebar.itemsRows
        let index = sidebar.itemsOutlineView.row(forItem: row)
        sidebar.itemsOutlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)

        let done = expectation(description: "moved")
        document.store?.updatePosition(
            item: item, newPos: CGPoint(x: 90, y: 90), undoManager: nil,
            refresh: { done.fulfill() })
        wait(for: [done], timeout: 2)

        XCTAssertEqual(item.x, 90)
        XCTAssertTrue(
            zip(rows, sidebar.itemsRows).allSatisfy { $0 === $1 },
            "the pane keeps its rows, not only a selection syncItems restores")
        XCTAssertEqual(sidebar.itemsOutlineView.selectedRow, index, "the row keeps its selection")
    }

    /// A scene edit makes new tree nodes: the pane keeps the rows and the selected one, the link
    /// included, as go/app's rowsSig names a link by its ends.
    func testSceneItemSelectionSurvivesADragBesideALink() throws {
        let url = try workspace([
            "screen.tenn": """
            element Screen {
                item A { pos 0 0; width 100; height 50; auto-layout abs }
                item B { pos 200 0; width 100; height 50 }
                link A B
            }
            """
        ]).appendingPathComponent("screen.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        let rows = sidebar.itemsRows
        XCTAssertEqual(rows.map(\.label), ["A", "B", "A - B"])
        let index = try XCTUnwrap(rows.firstIndex { $0.label == "B" })
        sidebar.itemsOutlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)

        let path = try XCTUnwrap(canvas.itemRows()[index].path)
        let box = try XCTUnwrap(canvas.placed(at: path))
        let p = Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2)
        canvas.select(path)
        XCTAssertTrue(canvas.beginDrag(p))
        canvas.moveDrag(Scene.Point(x: p.x + 30, y: p.y + 10))
        canvas.endDrag()

        XCTAssertTrue(document.sceneText?.contains("pos 230 -10") ?? false, document.sceneText ?? "")
        XCTAssertTrue(
            zip(rows, sidebar.itemsRows).allSatisfy { $0 === $1 },
            "the same rows, not ones built again and re-selected")
        XCTAssertEqual(sidebar.itemsOutlineView.selectedRow, index, "the row keeps its selection")
    }

    /// A component row inserts on its only command, where the selected item is.
    func testComponentRowMenuInserts() throws {
        let (vc, document) = try componentBrowserDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        sidebar.setItemsMode(true)
        let delegate = try XCTUnwrap(sidebar.itemsDelegate)
        let button = try XCTUnwrap(sidebar.itemsRows.first { $0.usePath == "kit.Button" })

        let entries = delegate.menuEntries(for: button)
        XCTAssertEqual(titles(entries), ["Insert"])
        entries[0].run()

        XCTAssertTrue(
            document.sceneText?.contains("item Frame { auto-layout row; width 300; use kit.Button as Button }") ?? false,
            document.sceneText ?? "")
        XCTAssertEqual(canvas.selectedNode?.name, "Button", "the inserted use is selected")
    }

    /// A scene row carries the canvas commands: Go to Component for a use, Move and Delete for a node
    /// written in this file, and no Insert Component outside a mount.
    func testSceneNodeMenuCommandsAndAvailability() throws {
        let (vc, _) = try useMenuDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        let delegate = try XCTUnwrap(sidebar.itemsDelegate)
        let rows = flatten(sidebar.itemsRows)
        let use = try XCTUnwrap(rows.first { canvas.placed(at: $0.path)?.src?.path == "kit.Button" })

        let entries = delegate.menuEntries(for: use)
        XCTAssertEqual(
            titles(entries), ["Go to Component", "-", "Move", "-", "Zoom to Item", "-", "Delete", "-", "Copy Link"])
        XCTAssertTrue(try XCTUnwrap(entries.first { $0.title == "Go to Component" }).enabled)
        XCTAssertTrue(try XCTUnwrap(entries.first { $0.title == "Delete" }).enabled)
        let move = try XCTUnwrap(entries.first { $0.title == "Move" })
        XCTAssertTrue(move.enabled)
        XCTAssertEqual(
            move.submenu.filter { !$0.separator }.map(\.title), ["Up", "Down", "Into Previous", "Into Next"])
        XCTAssertEqual(
            move.submenu.filter { !$0.separator }.map(\.enabled), [true, false, true, false],
            "Frame is before the use, nothing after it")

        let target = try XCTUnwrap(delegate.componentTarget(for: use))
        XCTAssertEqual(target.file, "design-kit.tenn")
        XCTAssertEqual(target.element, ["Button"])
        XCTAssertEqual(target.node, "")

        let badge = try XCTUnwrap(rows.first { canvas.placed(at: $0.path)?.src?.path == "kit.Badge" })
        let badgeTarget = try XCTUnwrap(delegate.componentTarget(for: badge))
        XCTAssertEqual(badgeTarget.file, "design-kit.tenn")
        XCTAssertEqual(badgeTarget.element, [], "Badge is a root item: no element above it")
        XCTAssertEqual(badgeTarget.node, "Badge")

        let part = try XCTUnwrap(rows.first { canvas.part(at: $0.path) != nil })
        let partEntries = delegate.menuEntries(for: part)
        XCTAssertEqual(titles(partEntries), ["Zoom to Item", "-", "Delete", "-", "Copy Link"])
        XCTAssertFalse(try XCTUnwrap(partEntries.first { $0.title == "Delete" }).enabled)
        XCTAssertTrue(try XCTUnwrap(partEntries.first { $0.title == "Zoom to Item" }).enabled)
        XCTAssertNil(partEntries.first { $0.title == "Move" }, "a part of an instance gets no Move")

        XCTAssertNil(delegate.menu(forRowAt: -1), "no row, no menu")
        XCTAssertTrue(delegate.menuEntries(for: SceneItemsDelegate.Row(label: "Group", kind: .group)).isEmpty)

        vc.goToComponent(badgeTarget)
        XCTAssertEqual(canvas.screenNode?.name, "kit", "the mounting element draws the root item")
        XCTAssertEqual(canvas.selectedNode?.name, "Badge", "the definition is selected")
    }

    /// A nested item of an element: the target names the element and the item in it, and the jump shows
    /// the element and selects the item.
    func testGoToComponentNestedItemInElement() throws {
        let url = try workspace([
            "own.tenn": """
            element Host {
                kind Component
                item Icon { pos 10 10; width 20; height 20 }
            }

            element Screen {
                use Host.Icon as icon
            }
            """
        ]).appendingPathComponent("own.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let elements = try XCTUnwrap(document.sceneTree?.main?.elems)
        let index = try XCTUnwrap(elements.firstIndex { $0.name == "Screen" })
        vc.editorViewController?.showSceneElement([index])
        vc.reloadSceneItems()
        let sidebar = try XCTUnwrap(vc.outlineSidebarController)
        let delegate = try XCTUnwrap(sidebar.itemsDelegate)
        let use = try XCTUnwrap(flatten(sidebar.itemsRows).first { canvas.placed(at: $0.path)?.src?.kind == .use })

        let target = try XCTUnwrap(delegate.componentTarget(for: use))
        XCTAssertEqual(target.file, "own.tenn")
        XCTAssertEqual(target.element, ["Host"])
        XCTAssertEqual(target.node, "Icon")

        vc.goToComponent(target)
        XCTAssertEqual(canvas.screenNode?.name, "Host", "the element that writes the item is shown")
        XCTAssertEqual(canvas.selectedNode?.name, "Icon", "the nested item is selected")
    }

    // MARK: - Element > Move

    /// The text one scene edit makes of text, as applySceneEdits does.
    private func applied(_ text: String, _ edit: Scene.TextEdit) -> String {
        var b = Array(text.utf8)
        b.replaceSubrange(edit.start..<edit.end, with: Array(edit.new.utf8))
        return String(decoding: b, as: UTF8.self)
    }

    private func sceneNode(_ tree: Scene.Tree, _ path: String) throws -> Scene.Node {
        let main = try XCTUnwrap(tree.main)
        return try XCTUnwrap(try? tree.resolve(main, path), "no node \(path)")
    }

    /// Down swaps a node with the sibling after it in one edit, the answer is where it starts in the new
    /// text, and one undo puts the file back.
    func testMoveNodeEditSwapsSiblings() throws {
        let root = try workspace([
            "a.tenn": "element Screen {\n  item A { auto-layout abs; pos 10 20; width 100 }\n"
                + "  item B { width 120 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let main = try XCTUnwrap(tree.main)
        let text = try XCTUnwrap(tree.source(main.pos.file))
        let a = try sceneNode(tree, "Screen.A")

        let down = try XCTUnwrap(moveNodeEdit(text, a, 1))
        XCTAssertEqual(
            applied(text, down.edit),
            "element Screen {\n  item B { width 120 }\n  item A { auto-layout abs; pos 10 20; width 100 }\n}\n")

        try document.applySceneEdit(down.edit, in: a.pos.file)
        XCTAssertEqual(document.sceneText, applied(text, down.edit))
        XCTAssertEqual(try sceneNode(try XCTUnwrap(document.sceneTree), "Screen.A").range.start, down.at)

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text, "one undo step puts the file back")
    }

    /// The first sibling has nothing above it and the last nothing below: no edit, no change.
    func testMoveNodeEditHasNoPlaceAtTheEnds() throws {
        let root = try workspace([
            "a.tenn": "element Screen {\n  item A { auto-layout abs; width 100 }\n  item B { width 120 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let text = try XCTUnwrap(tree.source(try XCTUnwrap(tree.main).pos.file))

        XCTAssertNil(moveNodeEdit(text, try sceneNode(tree, "Screen.A"), -1))
        XCTAssertNil(moveNodeEdit(text, try sceneNode(tree, "Screen.B"), 1))
        XCTAssertEqual(document.sceneText, text, "a refused move writes nothing")
    }

    /// A nested element swaps with the sibling delta places away by its text range, with the gap between
    /// them kept; the ends have no place.
    func testMoveElementEditSwapsNestedElements() throws {
        let text = """
            element Screen {
              item I { title i }
              element A { title a }

              element B { title b }
              element C
            }
            """
        let root = try workspace(["a.tenn": text])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let screen = try sceneNode(tree, "Screen")
        let a = try XCTUnwrap(screen.elems.first)

        let down = try XCTUnwrap(moveElementEdit(text, a, 1))
        XCTAssertEqual(
            applied(text, down),
            "element Screen {\n  item I { title i }\n  element B { title b }\n\n"
                + "  element A { title a }\n  element C\n}")
        XCTAssertNil(moveElementEdit(text, a, -1), "the first element has no place before it")
        XCTAssertNil(
            moveElementEdit(text, try XCTUnwrap(screen.elems.last), 1), "the last element has no place after it")
        XCTAssertNil(moveElementEdit(text, try sceneNode(tree, "Screen.I"), 1), "an item is not an element")
    }

    /// A flow layout places its kids by itself, so a node moved into it loses its pos; an absolute parent
    /// keeps it.
    func testMoveNodeEditDropsThePosOfAFlowParent() throws {
        let root = try workspace([
            "a.tenn": "element Flow {\n  item Row {\n    auto-layout row\n"
                + "    item A { pos 5 5; width 10 }\n    item B { width 20 }\n  }\n}\n\n"
                + "element Abs {\n  item A { pos 5 5; width 10 }\n  item B { width 20 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        let text = try XCTUnwrap(tree.source(try XCTUnwrap(tree.main).pos.file))

        let flow = applied(text, try XCTUnwrap(moveNodeEdit(text, try sceneNode(tree, "Flow.Row.A"), 1)).edit)
        XCTAssertTrue(
            flow.hasPrefix(
                "element Flow {\n  item Row {\n    auto-layout row\n    item B { width 20 }\n"
                    + "    item A { width 10 }\n  }\n}"), "a flow parent places the node, its pos goes: \(flow)")

        let abs = applied(text, try XCTUnwrap(moveNodeEdit(text, try sceneNode(tree, "Abs.A"), 1)).edit)
        XCTAssertTrue(abs.contains("item A { pos 5 5; width 10 }"), "an absolute parent keeps the pos")
    }

    /// Left puts the node last inside the sibling before it, right first inside the one after; the answer
    /// is where the node starts in the new text, and one undo puts the file back.
    func testMoveNodeIntoEditTakesTheNeighbour() throws {
        let root = try workspace([
            "a.tenn": "element Screen {\n  item A { pos 1 2; width 10 }\n  item B { width 20 }\n"
                + "  item F {\n    auto-layout column\n  }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let text = try XCTUnwrap(document.sceneText)
        var tree = try XCTUnwrap(document.sceneTree)
        let file = try XCTUnwrap(tree.main).pos.file

        let left = try XCTUnwrap(moveNodeIntoEdit(text, try sceneNode(tree, "Screen.B"), -1))
        try document.applySceneEdit(left.edit, in: file)
        XCTAssertEqual(
            document.sceneText,
            "element Screen {\n  item A { pos 1 2; width 10; item B { width 20 } }\n"
                + "  item F {\n    auto-layout column\n  }\n}\n")
        tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(try sceneNode(tree, "Screen.A.B").range.start, left.at)

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text)
        tree = try XCTUnwrap(document.sceneTree)
        XCTAssertNil(moveNodeIntoEdit(text, try sceneNode(tree, "Screen.A"), -1), "no sibling before A")
        XCTAssertNil(moveNodeIntoEdit(text, try sceneNode(tree, "Screen.F"), 1), "no sibling after the flow")

        let right = try XCTUnwrap(moveNodeIntoEdit(text, try sceneNode(tree, "Screen.A"), 1))
        try document.applySceneEdit(right.edit, in: file)
        XCTAssertEqual(
            document.sceneText,
            "element Screen {\n  item B { item A { pos 1 2; width 10 }; width 20 }\n"
                + "  item F {\n    auto-layout column\n  }\n}\n")
        tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(try sceneNode(tree, "Screen.B.A").range.start, right.at)
    }

    /// The Element menu actions edit through the document and keep the moved node selected.
    func testMoveMenuActionsSwapAndSelectTheNode() throws {
        let root = try workspace([
            "screen.tenn": "element Screen {\n  item A { auto-layout abs; width 100 }\n  item B { width 120 }\n}\n"
        ])
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let tree = try XCTUnwrap(document.sceneTree)
        canvas.selectSource(at: try sceneNode(tree, "Screen.A").range.start)
        XCTAssertEqual(canvas.selectedNode?.name, "A")
        let up = NSMenuItem(title: "Move Up", action: #selector(ViewController.moveSceneNodeUp(_:)), keyEquivalent: "")
        XCTAssertTrue(vc.validateMenuItem(up), "a written node of the scene can move")

        vc.moveSceneNodeDown(nil)

        XCTAssertEqual(
            document.sceneText,
            "element Screen {\n  item B { width 120 }\n  item A { auto-layout abs; width 100 }\n}\n")
        XCTAssertEqual(canvas.selectedNode?.name, "A", "the moved node stays selected")

        document.undoManager?.undo()
        XCTAssertEqual(
            document.sceneText,
            "element Screen {\n  item A { auto-layout abs; width 100 }\n  item B { width 120 }\n}\n")
        canvas.selectSource(at: try sceneNode(try XCTUnwrap(document.sceneTree), "Screen.A").range.start)
        vc.moveSceneNodeIntoNext(nil)
        XCTAssertEqual(
            document.sceneText,
            "element Screen {\n  item B { item A { auto-layout abs; width 100 }; width 120 }\n}\n")
        XCTAssertEqual(canvas.selectedNode?.name, "A", "the node moved into the sibling is selected")

        canvas.select(nil)
        XCTAssertFalse(vc.validateMenuItem(up), "no selection, no move")
    }

    /// A node written in a mounted file resolves to that file; the document refuses it and the main text
    /// stays as it was.
    func testMoveMenuActionLeavesTheMainTextOfAMountAlone() throws {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let document = try openTestDocument(try copy("web/fixtures/scene/library-screen.tenn", to: root))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        XCTAssertEqual(canvas.screen?.name, "kit")

        canvas.select([0])
        let node = try XCTUnwrap(canvas.selectedNode, "the mount draws the items of its file")
        XCTAssertEqual(node.pos.file, "design-kit.tenn")
        let before = document.sceneText

        vc.moveSceneNodeDown(nil)

        XCTAssertEqual(document.sceneText, before, "the main file keeps its text")
        XCTAssertTrue(canvas.message?.contains("mounted file") ?? false, canvas.message ?? "no message")
    }

    // MARK: - Element > Rename

    /// A scene window whose rename dialogs the closures answer, so no alert opens.
    private func renameDocument(_ files: [String: String], _ main: String = "a.tenn") throws -> (ViewController, Document) {
        let document = try openTestDocument(try workspace(files).appendingPathComponent(main))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        return (vc, document)
    }

    /// Yes writes the node name and the use path that names it, as one undo step (go/app/rename_ui.go).
    func testRenameNodeUpdatesTheUsePathAsOneUndoStep() throws {
        let text = "element Parts {\n  item Button { width 40 }\n}\nelement Screen {\n  use Parts.Button as b\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.name, "Button")
        var asked: Scene.RenamePlan?
        vc.renamePrompt = { _ in "Icon" }
        vc.renameConfirm = { plan in
            asked = plan
            return .yes
        }

        vc.renameSelection(nil)

        XCTAssertEqual(asked?.name, "Icon")
        XCTAssertEqual(asked?.refs.count, 1, "the use path names the item")
        XCTAssertEqual(
            document.sceneText,
            "element Parts {\n  item Icon { width 40 }\n}\nelement Screen {\n  use Parts.Icon as b\n}\n")
        XCTAssertEqual(canvas.selectedNode?.name, "Icon", "the renamed node stays selected")
        XCTAssertEqual(
            canvas.selectedNode?.range.start,
            try sceneNode(try XCTUnwrap(document.sceneTree), "Parts.Icon").range.start,
            "the selection is where the node starts in the new text")

        document.undoManager?.undo()
        XCTAssertEqual(document.sceneText, text, "one undo takes the name and the path back")
    }

    /// No writes the name alone: the use keeps the old name (go/app TestRenameOnlyLeavesReferences).
    func testRenameNodeNoLeavesTheReference() throws {
        let text = "element Parts {\n  item Button { width 40 }\n}\nelement Screen {\n  use Parts.Button as b\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        vc.renamePrompt = { _ in "Icon" }
        vc.renameConfirm = { _ in .no }

        vc.renameSelection(nil)

        XCTAssertEqual(
            document.sceneText,
            "element Parts {\n  item Icon { width 40 }\n}\nelement Screen {\n  use Parts.Button as b\n}\n")
    }

    /// Cancel keeps the old name and writes nothing.
    func testRenameNodeCancelKeepsTheName() throws {
        let text = "element Parts {\n  item Button { width 40 }\n}\nelement Screen {\n  use Parts.Button as b\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        vc.renamePrompt = { _ in "Icon" }
        vc.renameConfirm = { _ in .cancel }

        vc.renameSelection(nil)

        XCTAssertEqual(document.sceneText, text, "Cancel keeps the old name")
    }

    /// Nothing names this node, so the references question is not asked.
    func testRenameNodeWithoutReferencesDoesNotAsk() throws {
        let text = "element Screen {\n  item A { auto-layout abs; width 100 }\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        vc.renamePrompt = { _ in "C" }
        vc.renameConfirm = { _ in
            XCTFail("no references, so no question about them")
            return .cancel
        }

        vc.renameSelection(nil)

        XCTAssertEqual(document.sceneText, "element Screen {\n  item C { auto-layout abs; width 100 }\n}\n")
        XCTAssertEqual(canvas.selectedNode?.name, "C")
    }

    /// A key a sibling holds is refused by the plan, and the plan's message is what the canvas shows.
    func testRenameRefusesAKeyATakenSiblingHolds() throws {
        let text = "element Screen {\n  item A { auto-layout abs }\n  item B { auto-layout abs }\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        vc.renamePrompt = { _ in "B" }

        vc.renameSelection(nil)

        XCTAssertEqual(canvas.message, "There is something named \"B\" here already.")
        XCTAssertEqual(document.sceneText, text)
    }

    /// An empty name is refused by the plan, and nothing is written.
    func testRenameRefusesAnEmptyName() throws {
        let text = "element Screen {\n  item A { auto-layout abs }\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        vc.renamePrompt = { _ in "   " }

        vc.renameSelection(nil)

        XCTAssertEqual(canvas.message, "The name cannot be empty.")
        XCTAssertEqual(document.sceneText, text)
    }

    /// A reference in a mounted file makes the plan span two files: it is refused whole until a rename
    /// can write both windows.
    func testRenameRefusesAReferenceInAMountedFile() throws {
        let main = "element Parts {\n  item Button { width 40 }\n}\n\nelement kit --from-file \"lib.tenn\"\n"
        let lib = "element Screen {\n  use Parts.Button as b\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": main, "lib.tenn": lib])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.name, "Button")
        vc.renamePrompt = { _ in "Icon" }
        vc.renameConfirm = { _ in .yes }

        vc.renameSelection(nil)

        XCTAssertEqual(
            canvas.message, "Not renamed: the name is used in a.tenn and lib.tenn; renaming across files is not ported")
        XCTAssertEqual(document.sceneText, main, "nothing of the main file is written")
        XCTAssertEqual(document.sceneTree?.source("lib.tenn"), lib, "the mounted file keeps its text")
    }

    /// A library node that only its own file names is renamed through the window that has the file: one
    /// undo there, and the master's own text stays.
    func testRenameOfAMountedNodeGoesToItsOpenWindow() throws {
        let root = try workspace([
            "a.tenn": "element \"kit\" --from-file \"lib.tenn\"\n",
            "lib.tenn": "item \"A\" { auto-layout abs; width 100 }\n",
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let library = try openTestDocument(root.appendingPathComponent("lib.tenn"))
        manage([document, library])
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.pos.file, "lib.tenn")
        vc.renamePrompt = { _ in "B" }
        vc.renameConfirm = { _ in
            XCTFail("a node nothing references does not ask about references")
            return .cancel
        }

        vc.renameSelection(nil)

        XCTAssertTrue(try XCTUnwrap(library.sceneText).contains("item B "), library.sceneText ?? "")
        XCTAssertEqual(document.sceneText, #"element "kit" --from-file "lib.tenn""# + "\n")
        XCTAssertEqual(document.sceneTree?.source("lib.tenn"), library.sceneText)
        library.undoManager?.undo()
        XCTAssertEqual(document.sceneTree?.source("lib.tenn"), library.sceneText)
    }

    /// A name its own file references is renamed through the window that has the file: the item and its
    /// use in that file are one undo step there, not a refusal.
    func testRenameOfAMountedNodeWithItsReferenceGoesToOneUndo() throws {
        let root = try workspace([
            "a.tenn": "element \"kit\" --from-file \"lib.tenn\"\n",
            "lib.tenn": """
            item "Chip" { title c }
            item "Box" { auto-layout abs; width 100; use Chip as chip }
            """,
        ])
        let document = try openTestDocument(root.appendingPathComponent("a.tenn"))
        let library = try openTestDocument(root.appendingPathComponent("lib.tenn"))
        manage([document, library])
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        canvas.select([0])
        XCTAssertEqual(canvas.selectedNode?.name, "Chip")
        XCTAssertEqual(canvas.selectedNode?.pos.file, "lib.tenn")
        let before = try XCTUnwrap(library.sceneText)
        vc.renamePrompt = { _ in "Chip2" }
        var asked: Scene.RenamePlan?
        vc.renameConfirm = { plan in
            asked = plan
            return .yes
        }

        vc.renameSelection(nil)

        XCTAssertEqual(asked?.refs.count, 1, "the use in the same file is the one reference")
        let wanted = """
            item Chip2 { title c }
            item "Box" { auto-layout abs; width 100; use Chip2 as chip }
            """
        XCTAssertEqual(library.sceneText, wanted)
        XCTAssertEqual(document.sceneText, #"element "kit" --from-file "lib.tenn""# + "\n")
        XCTAssertEqual(document.sceneTree?.source("lib.tenn"), library.sceneText)

        library.undoManager?.undo()
        XCTAssertEqual(library.sceneText, before, "one undo takes the name and its use back")
        XCTAssertEqual(document.sceneTree?.source("lib.tenn"), before)
    }

    /// With no node selected, the element the canvas shows is renamed and the paths that name it follow.
    func testRenameElementFollowsThePathsThatNameIt() throws {
        let text = "element Parts {\n  item Button { width 40 }\n}\nelement Screen {\n  use Parts.Button as b\n}\n"
        let (vc, document) = try renameDocument(["a.tenn": text])
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        XCTAssertEqual(canvas.screenNode?.name, "Parts")
        canvas.select(nil)
        var asked: Scene.RenamePlan?
        vc.renamePrompt = { _ in "Kit" }
        vc.renameConfirm = { plan in
            asked = plan
            return .yes
        }

        vc.renameSelection(nil)

        XCTAssertEqual(asked?.refs.count, 1)
        XCTAssertEqual(
            document.sceneText,
            "element Kit {\n  item Button { width 40 }\n}\nelement Screen {\n  use Kit.Button as b\n}\n")
        XCTAssertEqual(document.store?.model.elements.first?.name, "Kit", "the outline row follows")

        let row = try XCTUnwrap(document.store?.model.elements.first)
        let index = vc.worldTree.row(forItem: row)
        XCTAssertGreaterThanOrEqual(index, 0, "the outline lists the screen")
        if index >= 0 {
            vc.worldTree.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            let item = NSMenuItem(
                title: "Rename", action: #selector(OutlineViewControllerDelegate.renameElementAction(_:)), keyEquivalent: "")
            XCTAssertTrue(vc.outlineViewDelegate?.validateMenuItem(item) ?? false, "a scene element row offers Rename")
        }
    }

    /// A classic document has no scene text: the selected element is renamed through the model.
    func testRenameClassicElementGoesThroughTheModel() throws {
        let root = try workspace(["classic.tenn": "element D {\n  item A { pos 0 0; width 10 }\n}\n"])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let element = try XCTUnwrap(document.store?.model.elements.first)
        vc.onElementSelected(element)
        vc.renamePrompt = { _ in "Home" }

        vc.renameSelection(nil)

        XCTAssertEqual(element.name, "Home")
        document.undoManager?.undo()
        XCTAssertEqual(element.name, "D", "the model rename is one undo step")
    }

    // MARK: - Navigate: Back and Forward

    /// A scene of two elements with a node each, in a window whose view is loaded and laid out.
    private func navigationDocument() throws -> (ViewController, Document) {
        let url = try workspace([
            "a.tenn": """
            element A {
                item Box { auto-layout abs; width 100; height 50 }
                item Two { auto-layout abs; pos 120 0; width 100; height 50 }
            }
            element B {
                item Row { auto-layout abs; width 100; height 50 }
            }
            """
        ]).appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        return (vc, document)
    }

    private func validated(_ vc: ViewController, _ action: Selector) -> Bool {
        vc.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
    }

    /// The selections in the order the canvas showed them; Back returns to the element and the node an
    /// entry named, Forward walks ahead, and the menu offers only the directions that resolve.
    func testBackAndForwardWalkTheSelections() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertEqual(canvas.screenNode?.name, "A", "the first element is shown")
        XCTAssertEqual(vc.navigation.entries.count, 1, "the element on screen is the first entry")
        XCTAssertFalse(validated(vc, #selector(ViewController.navigateBack(_:))), "nothing is behind it")
        XCTAssertFalse(validated(vc, #selector(ViewController.navigateForward(_:))))

        canvas.select([0])
        vc.onElementSelected(rows[1])
        XCTAssertEqual(canvas.screenNode?.name, "B")
        XCTAssertEqual(canvas.selectedNode?.name, "Row")
        XCTAssertEqual(vc.navigation.entries.map(\.element), [["A"], ["A"], ["B"]])
        XCTAssertEqual(vc.navigation.entries.map(\.nodes), [[], ["Box"], ["Row"]])

        vc.navigateBack(nil)
        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertEqual(canvas.selectedNode?.name, "Box", "the entry keeps the selected node")

        vc.navigateForward(nil)
        XCTAssertEqual(canvas.screenNode?.name, "B")
        XCTAssertEqual(canvas.selectedNode?.name, "Row")
        XCTAssertTrue(validated(vc, #selector(ViewController.navigateBack(_:))))
        XCTAssertFalse(validated(vc, #selector(ViewController.navigateForward(_:))), "nothing is ahead")

        vc.navigateBack(nil)
        vc.navigateBack(nil)
        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertNil(canvas.selectedNode, "the first entry has no node")
        XCTAssertFalse(validated(vc, #selector(ViewController.navigateBack(_:))), "the start of the history")
        XCTAssertTrue(validated(vc, #selector(ViewController.navigateForward(_:))))
    }

    /// A selection made after Back cuts off the entries that were ahead, as Go's push does.
    func testSelectionAfterBackDropsTheEntriesAhead() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        canvas.select([0])
        vc.onElementSelected(rows[1])
        vc.navigateBack(nil)

        canvas.select([1])

        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertEqual(canvas.selectedNode?.name, "Two")
        XCTAssertEqual(vc.navigation.entries.map(\.nodes), [[], ["Box"], ["Two"]])
        XCTAssertFalse(validated(vc, #selector(ViewController.navigateForward(_:))), "Forward is gone")
        vc.navigateForward(nil)
        XCTAssertEqual(canvas.selectedNode?.name, "Two", "nothing ahead to show")
    }

    /// The entry already on screen is not written again, so Back does not grow the list.
    func testTheSameEntryIsWrittenOnce() {
        var history = NavigateHistory()
        let entry = NavigationEntry(element: ["A"], nodes: ["Box"])
        history.push(entry)
        history.push(entry)
        XCTAssertEqual(history.entries.count, 1)
        history.push(NavigationEntry(element: ["B"]))
        XCTAssertEqual(history.entries.count, 2)
        XCTAssertEqual(history.at, 1)

        for i in 0..<130 { history.push(NavigationEntry(element: ["E\(i)"])) }
        XCTAssertEqual(history.entries.count, NavigateHistory.limit, "the oldest entries go")
        XCTAssertEqual(history.at, NavigateHistory.limit - 1)
    }

    /// The Navigate menu offers Back and Forward on Go's shortcuts.
    func testTheNavigateMenuOffersBackAndForward() throws {
        let menu = try XCTUnwrap(NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == "Navigate" })
        for (action, key) in [
            (#selector(ViewController.navigateBack(_:)), "["),
            (#selector(ViewController.navigateForward(_:)), "]"),
        ] {
            let item = try XCTUnwrap(menu.items.first { $0.action == action })
            XCTAssertEqual(item.keyEquivalent, key)
            XCTAssertEqual(item.keyEquivalentModifierMask, .command)
        }
    }

    /// The history brings the place into view: a camera panned away from the node of the entry moves to
    /// it, the zoom kept; a plain selection of another element does not reveal.
    func testBackCentresAnOffScreenNode() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        canvas.select([0])
        vc.onElementSelected(rows[1])
        XCTAssertEqual(canvas.screenNode?.name, "B")

        canvas.pan = NSPoint(x: 4000, y: 4000)  // the user panned the camera away
        let zoom = canvas.zoom

        vc.navigateBack(nil)

        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertEqual(canvas.selectedNode?.name, "Box", "Back keeps the node of the entry")
        let box = try XCTUnwrap(canvas.placed(at: [0]))
        let centre = canvas.viewPoint(Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2))
        XCTAssertEqual(centre.x, canvas.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(centre.y, canvas.bounds.midY, accuracy: 0.5)
        XCTAssertEqual(canvas.zoom, zoom, "the reveal keeps the zoom")

        canvas.pan = NSPoint(x: 4000, y: 4000)
        vc.onElementSelected(rows[0])
        XCTAssertEqual(canvas.screenNode?.name, "A", "the plain selection still shows its element")
        XCTAssertEqual(canvas.pan, NSPoint(x: 4000, y: 4000), "a plain selection does not reveal")
    }

    /// A node already on the view keeps the camera on a history jump, as revealScene centres only an
    /// off-view node.
    func testBackKeepsTheCameraOnAVisibleNode() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        canvas.select([0])
        canvas.select([1])
        XCTAssertEqual(canvas.selectedNode?.name, "Two")
        let pan = canvas.pan
        let box = try XCTUnwrap(canvas.placed(at: [0]))
        let centre = canvas.viewPoint(Scene.Point(x: box.x + box.w / 2, y: box.y + box.h / 2))
        XCTAssertTrue(canvas.bounds.contains(centre), "Box is on the view")

        vc.navigateBack(nil)

        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertEqual(canvas.selectedNode?.name, "Box")
        XCTAssertEqual(canvas.pan, pan, "a node on the view does not move the camera")
    }

    /// Back scrolls the row of the element the entry names into view; the plain selection leaves the
    /// scroll where the user put it.
    func testBackScrollsTheElementRowIntoView() throws {
        let source = (0..<80).map { "element E\($0) {\n    item I\($0) { pos 0 0 }\n}" }.joined(separator: "\n")
        let url = try workspace(["many.tenn": source]).appendingPathComponent("many.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(vc.worldTree)
        outline.layoutSubtreeIfNeeded()
        let rows = try XCTUnwrap(document.store?.model.elements)
        let last = rows[rows.count - 1]
        vc.onElementSelected(last)
        vc.onElementSelected(rows[0])
        vc.outlineSidebarController.setSelectedElement(rows[0])
        outline.scrollRowToVisible(0)
        let top = outline.visibleRect.origin
        XCTAssertEqual(outline.selectedRow, 0)

        vc.navigateBack(nil)

        let row = outline.row(forItem: last)
        XCTAssertEqual(row, outline.selectedRow)
        XCTAssertTrue(outline.visibleRect.intersects(outline.rect(ofRow: row)), "the row is scrolled into view")
        XCTAssertNotEqual(outline.visibleRect.origin, top)

        let scrolled = outline.visibleRect.origin
        vc.outlineSidebarController.setSelectedElement(rows[0])
        XCTAssertEqual(outline.selectedRow, 0)
        XCTAssertEqual(outline.visibleRect.origin, scrolled, "a plain selection does not scroll")
    }

    /// Back opens a collapsed parent of the target's row before selecting and scrolling it.
    func testBackOpensACollapsedParentOfTheRow() throws {
        let url = try workspace([
            "nested.tenn": """
            element A {
                item Box { pos 0 0 }
            }
            element C {
                element D {
                    item Row { pos 0 0 }
                }
            }
            """
        ]).appendingPathComponent("nested.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(vc.worldTree)
        outline.layoutSubtreeIfNeeded()
        let rows = try XCTUnwrap(document.store?.model.elements)
        let a = try XCTUnwrap(rows.first { $0.name == "A" })
        let c = try XCTUnwrap(rows.first { $0.name == "C" })
        let d = try XCTUnwrap(c.elements.first { $0.name == "D" })

        vc.onElementSelected(d)
        vc.onElementSelected(a)
        outline.collapseItem(c)
        XCTAssertLessThan(outline.row(forItem: d), 0, "the row of D is hidden under C")

        vc.navigateBack(nil)

        XCTAssertTrue(outline.isItemExpanded(c), "Back opens the parent")
        let row = outline.row(forItem: d)
        XCTAssertEqual(row, outline.selectedRow)
        XCTAssertTrue(outline.visibleRect.intersects(outline.rect(ofRow: row)), "the row is in view")
    }

    /// Open Link opens a collapsed parent of the target's row before selecting it, as history does.
    func testOpenLinkOpensACollapsedParentOfTheRow() throws {
        let url = try workspace([
            "nested.tenn": """
            element C {
                element D {
                    item Row { auto-layout row }
                }
            }
            """
        ]).appendingPathComponent("nested.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(vc.worldTree)
        outline.layoutSubtreeIfNeeded()
        let rows = try XCTUnwrap(document.store?.model.elements)
        let c = try XCTUnwrap(rows.first { $0.name == "C" })
        let d = try XCTUnwrap(c.elements.first { $0.name == "D" })
        outline.collapseItem(c)
        XCTAssertLessThan(outline.row(forItem: d), 0, "the row of D is hidden under C")

        vc.showLink(element: ["C", "D"], node: "Row")

        XCTAssertTrue(outline.isItemExpanded(c), "Open Link opens the parent")
        let row = outline.row(forItem: d)
        XCTAssertEqual(row, outline.selectedRow)
        XCTAssertTrue(outline.visibleRect.intersects(outline.rect(ofRow: row)), "the row is in view")
    }

    /// Open Link on a classic tree opens the collapsed parent of the target row as well.
    func testOpenLinkOpensACollapsedParentOfAClassicRow() throws {
        let url = try workspace([
            "nested.tenn": """
            element C {
                element D {
                    item Row { pos 0 0 }
                }
            }
            """
        ]).appendingPathComponent("nested.tenn")
        let document = try openTestDocument(url)
        XCTAssertNil(document.sceneTree)
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        vc.view.window?.contentView?.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(vc.worldTree)
        outline.layoutSubtreeIfNeeded()
        let rows = try XCTUnwrap(document.store?.model.elements)
        let c = try XCTUnwrap(rows.first { $0.name == "C" })
        let d = try XCTUnwrap(c.elements.first { $0.name == "D" })
        outline.collapseItem(c)
        XCTAssertLessThan(outline.row(forItem: d), 0, "the row of D is hidden under C")

        vc.showLink(element: ["C", "D"], node: "Row")

        XCTAssertTrue(outline.isItemExpanded(c), "Open Link opens the parent")
        XCTAssertEqual(outline.row(forItem: d), outline.selectedRow)
    }

    /// An entry whose node the file lost is skipped for the older one, and it stays in the list.
    func testAnEntryWhoseNodeIsGoneIsSkipped() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        canvas.select([0])
        vc.onElementSelected(rows[1])
        let box = try sceneNode(try XCTUnwrap(document.sceneTree), "A.Box")
        try document.applySceneEdit(Scene.TextEdit(start: box.range.start, end: box.range.end, new: ""), in: "a.tenn")

        vc.navigateBack(nil)

        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertNil(canvas.selectedNode)
        XCTAssertEqual(vc.navigation.at, 0)
        XCTAssertEqual(vc.navigation.entries.count, 3, "an entry that no longer resolves stays")
    }

    /// A classic document records the element and the items by name, and Back selects them again.
    func testClassicHistoryRestoresTheElementAndItsItems() throws {
        let root = try workspace([
            "classic.tenn": """
            element D {
                item A { pos 0 0; width 10; height 10 }
                item B { pos 20 0; width 10; height 10 }
            }
            element E {
                item C { pos 0 0; width 10; height 10 }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let rows = try XCTUnwrap(document.store?.model.elements)
        XCTAssertNil(document.sceneTree, "a classic document")
        vc.onElementSelected(rows[0])
        vc.scene.setActiveItem(try XCTUnwrap(rows[0].items.first { $0.name == "A" }))
        vc.onElementSelected(rows[1])

        XCTAssertEqual(vc.navigation.entries.map(\.element), [["D"], ["D"], ["E"]])
        XCTAssertEqual(vc.navigation.entries.map(\.items), [[], ["A"], []])

        vc.navigateBack(nil)

        XCTAssertTrue(vc.selectedElement === rows[0])
        XCTAssertEqual(vc.activeItems.map(\.name), ["A"])
        XCTAssertEqual(vc.scene.activeItems.map(\.name), ["A"])
    }

    /// Two items of one name: the entry writes the "#n" of the one on screen, and Back picks it again.
    func testClassicHistoryWritesTheRepeatOfAnItemName() throws {
        let root = try workspace([
            "classic.tenn": """
            element Card {
                item Row { pos 0 0; width 10; height 10 }
                item Row { pos 20 0; width 10; height 10 }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let vc = try XCTUnwrap(document.vc)
        _ = vc.view
        let card = try XCTUnwrap(document.store?.model.elements.first)
        vc.onElementSelected(card)
        let first = try XCTUnwrap(card.items.first)
        let second = try XCTUnwrap(card.items.last)
        vc.scene.setActiveItem(second)
        XCTAssertEqual(vc.navigation.entries.last?.items, ["Row#1"])

        vc.scene.setActiveItem(first)
        vc.navigateBack(nil)

        XCTAssertTrue(vc.activeItems.first === second, "Back picks the second Row, not the first")
    }

    /// A rename rewrites the entry that named the node, so Back and Forward still resolve it by its new
    /// name.
    func testRenameRewritesTheHistoryNodePath() throws {
        let (vc, document) = try navigationDocument()
        let canvas = try XCTUnwrap(vc.editorViewController?.sceneCanvas?.canvas)
        let rows = try XCTUnwrap(document.store?.model.elements)
        canvas.select([0])
        vc.onElementSelected(rows[1])
        vc.navigateBack(nil)
        XCTAssertEqual(canvas.selectedNode?.name, "Box")

        vc.renamePrompt = { _ in "Crate" }
        vc.renameConfirm = { _ in .yes }
        vc.renameSelection(nil)

        XCTAssertTrue(document.sceneText?.contains("item Crate") ?? false, document.sceneText ?? "")
        XCTAssertEqual(vc.navigation.entries[1].nodes, ["Crate"], "the entry follows the rename")
        XCTAssertEqual(vc.navigation.entries.count, 3, "the rename is no new entry")

        vc.navigateForward(nil)
        XCTAssertEqual(canvas.screenNode?.name, "B")
        vc.navigateBack(nil)
        XCTAssertEqual(canvas.screenNode?.name, "A")
        XCTAssertEqual(canvas.selectedNode?.name, "Crate", "the rewritten entry resolves")
    }

    // MARK: - Classic properties document drafts

    func testOutlineTabCreatesOnlyAnItemAndMovesFocus() throws {
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        settleProperties()
        let outline = try XCTUnwrap(controller.worldTree)
        outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        settleProperties()
        let element = try XCTUnwrap(controller.selectedElement)
        let undo = try XCTUnwrap(document.undoManager)
        let byEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = byEvent }
        undo.beginUndoGrouping()
        controller.scene.addTopItem()
        undo.endUndoGrouping()
        settleProperties()
        let originalCount = element.items.count
        let elementCount = controller.elementStore?.model.elements.count
        let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.capsLock], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        window.makeFirstResponder(outline)
        undo.beginUndoGrouping()
        outline.keyDown(with: tab)
        undo.endUndoGrouping()
        XCTAssertEqual(element.items.count, originalCount + 1)
        XCTAssertEqual(element.items.filter { $0.kind == .Link }.count, 0)
        XCTAssertEqual(controller.elementStore?.model.elements.count, elementCount)
        XCTAssertTrue(window.firstResponder === controller.scene)
        document.undoManager?.undo()
        settleProperties()
        XCTAssertEqual(element.items.count, originalCount)
        outline.deselectAll(nil)
        outline.keyDown(with: tab)
        XCTAssertEqual(element.items.count, originalCount)
        let shiftTab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\u{19}", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        let delegate = try XCTUnwrap(outline.delegate as? OutlineViewControllerDelegate)
        XCTAssertFalse(delegate.keyDown(for: shiftTab, try XCTUnwrap(outline as? OutlineNSOutlineView)))
        XCTAssertEqual(element.items.count, originalCount)
    }

    func testOutlineTabAddsSceneFrameToElementInsteadOfSelectedItem() throws {
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        defer { window.orderOut(nil) }
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        settleProperties()
        let undo = try XCTUnwrap(document.undoManager)
        let byEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = byEvent }
        undo.beginUndoGrouping()
        controller.createFirstScreen(0)
        undo.endUndoGrouping()
        settleProperties()
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas)
        let before = try XCTUnwrap(document.sceneText)
        let outline = try XCTUnwrap(controller.worldTree)
        outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        settleProperties()
        let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        window.makeFirstResponder(outline)
        undo.beginUndoGrouping()
        outline.keyDown(with: tab)
        undo.endUndoGrouping()
        settleProperties()
        let root = try XCTUnwrap(canvas.screenNode)
        XCTAssertTrue(root.content.contains { $0.name == "Frame" })
        XCTAssertFalse(root.content.first { $0.name == "Screen" }?.content.contains { $0.name == "Frame" } ?? true)
        XCTAssertTrue(window.firstResponder === canvas)
        document.undoManager?.undo()
        settleProperties()
        XCTAssertEqual(document.sceneText, before)
    }

    func testClassicToolbarParityWindow() throws {
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        let frame = window.frame
        let appearance = window.appearance
        let darkMode = PreferenceConstants.preference.darkMode
        defer {
            PreferenceConstants.preference.darkMode = darkMode
            window.appearance = appearance
            window.setFrame(frame, display: false)
            window.orderOut(nil)
        }
        window.setFrame(NSRect(x: frame.minX, y: frame.minY, width: 1180, height: 760), display: true)
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        settleProperties()
        func button(_ view: NSView, title: String) -> NSButton? {
            if let button = view as? NSButton, button.title == title { return button }
            return view.subviews.lazy.compactMap { button($0, title: title) }.first
        }
        try XCTUnwrap(button(controller.view, title: "New Item")).performClick(nil)
        settleProperties()
        try XCTUnwrap(button(controller.view, title: "New Linked Item")).performClick(nil)
        settleProperties()
        controller.scene.zoomIn(nil)
        controller.scene.zoomIn(nil)
        settleProperties()
        XCTAssertEqual(controller.scene.activeItems.count, 1)
        controller.inspectorController.refresh()
        let width = try XCTUnwrap(controller.inspectorController.rows.first { $0.label == "Size W" })
        let height = try XCTUnwrap(controller.inspectorController.rows.first { $0.label == "Size H" })
        XCTAssertFalse(width.placeholder.isEmpty)
        XCTAssertFalse(height.placeholder.isEmpty)
        let selected = try XCTUnwrap(controller.scene.activeItems.first)
        controller.inspectorController.setText("30", for: "Position X")
        XCTAssertNil(selected.properties.get("width"))
        XCTAssertNil(selected.properties.get("height"))
        controller.inspectorController.setText("100", for: "Position X")
        settleProperties()
        func buttonByTooltip(_ view: NSView, _ tooltip: String) -> NSButton? {
            if let button = view as? NSButton, button.toolTip == tooltip { return button }
            return view.subviews.lazy.compactMap { buttonByTooltip($0, tooltip) }.first
        }
        let search = try XCTUnwrap(buttonByTooltip(controller.view, "Search"))
        let code = try XCTUnwrap(buttonByTooltip(controller.view, "Toggle Code"))
        let inspector = try XCTUnwrap(buttonByTooltip(controller.view, "Toggle Inspector"))
        XCTAssertTrue(search.isEnabled)
        for control in [search, code, inspector] { XCTAssertNotNil(control.image) }
        inspector.performClick(nil)
        window.layoutIfNeeded()
        XCTAssertTrue(controller.inspectorController.containerView.isHidden)
        inspector.performClick(nil)
        window.layoutIfNeeded()
        XCTAssertFalse(controller.inspectorController.containerView.isHidden)
        func capture(_ name: String) throws {
            let view = try XCTUnwrap(window.contentView)
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let attachment = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        try capture("classic-light")
        PreferenceConstants.preference.darkMode = true
        window.appearance = NSAppearance(named: .darkAqua)
        controller.textViewDelegate?.highlight()
        controller.scene.needsDisplay = true
        window.layoutIfNeeded()
        settleProperties()
        try capture("classic-dark")
    }

    func testCreationBarActionsFollowTheDocument() throws {
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        let initialFrame = window.frame
        defer {
            window.setFrame(initialFrame, display: false)
            window.orderOut(nil)
        }
        window.setContentSize(NSSize(width: 944, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        settleProperties()
        func bar(_ view: NSView, containing title: String = "New Item") -> NSStackView? {
            if let stack = view as? NSStackView,
                stack.arrangedSubviews.contains(where: { ($0 as? NSButton)?.title == title }) {
                return stack
            }
            return view.subviews.lazy.compactMap { bar($0, containing: title) }.first
        }
        func capture(_ name: String) throws {
            let view = try XCTUnwrap(window.contentView)
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let attachment = XCTAttachment(data: try XCTUnwrap(image.representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        var actions = try XCTUnwrap(bar(controller.view))
        XCTAssertEqual(actions.arrangedSubviews.compactMap { ($0 as? NSButton)?.title }, ["New Item", "New Screen", "Draw Rectangle"])
        for case let button as NSButton in actions.arrangedSubviews {
            if let popup = button as? NSPopUpButton {
                XCTAssertNotNil(popup.item(at: 0)?.image)
            } else {
                XCTAssertNotNil(button.image)
            }
            XCTAssertFalse(button.toolTip?.isEmpty ?? true)
        }
        try capture("empty")
        let rectangleButton = try XCTUnwrap(actions.arrangedSubviews.last as? NSButton)
        rectangleButton.performClick(nil)
        XCTAssertTrue(controller.scene.drawingRectangle)
        XCTAssertEqual(controller.scene.message, "Drag on canvas to draw a rectangle. Esc cancels.")
        try capture("drawing")
        rectangleButton.performClick(nil)
        XCTAssertFalse(controller.scene.drawingRectangle)
        let undo = try XCTUnwrap(document.undoManager)
        let groupsByEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        defer { undo.groupsByEvent = groupsByEvent }
        undo.beginUndoGrouping()
        try XCTUnwrap(actions.arrangedSubviews.first as? NSButton).performClick(nil)
        undo.endUndoGrouping()
        settleProperties()
        actions = try XCTUnwrap(bar(controller.view))
        XCTAssertEqual(actions.arrangedSubviews.compactMap { ($0 as? NSButton)?.title }, ["New Item", "New Linked Item", "Draw Rectangle"])
        XCTAssertTrue(try XCTUnwrap(actions.arrangedSubviews[1] as? NSButton).isEnabled)
        try capture("classic")
        let selected = try XCTUnwrap(controller.scene.activeItems.first)
        window.setContentSize(NSSize(width: 650, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        let classicMenu = try XCTUnwrap(try XCTUnwrap(bar(controller.view, containing: "Add")).arrangedSubviews.first as? NSPopUpButton)
        controller.scene.setActiveItems([])
        XCTAssertFalse(try XCTUnwrap(classicMenu.item(withTitle: "New Linked Item")).isEnabled)
        controller.scene.setActiveItem(selected)
        XCTAssertTrue(try XCTUnwrap(classicMenu.item(withTitle: "New Linked Item")).isEnabled)
        window.setContentSize(NSSize(width: 944, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        document.undoManager?.undo()
        settleProperties()
        undo.groupsByEvent = groupsByEvent
        actions = try XCTUnwrap(bar(controller.view))
        let screens = try XCTUnwrap(actions.arrangedSubviews[1] as? NSPopUpButton)
        screens.selectItem(at: 1)
        NSApp.sendAction(try XCTUnwrap(screens.action), to: screens.target, from: screens)
        settleProperties()
        let sceneBar = try XCTUnwrap(bar(controller.view, containing: "Frame"))
        XCTAssertEqual(sceneBar.arrangedSubviews.compactMap { ($0 as? NSButton)?.title }, ["Frame", "Row", "Text", "Box", "Draw Rectangle"])
        let title = try XCTUnwrap(controller.editorViewController?.titleField)
        XCTAssertGreaterThanOrEqual(title.frame.width + 1, title.intrinsicContentSize.width)
        try capture("scene")
        var card: NSView? = controller.propertiesPanelController.containerView
        while let parent = card?.superview, !(parent is NSSplitView) { card = parent }
        let codeCard = try XCTUnwrap(card)
        let canvas = try XCTUnwrap(controller.editorViewController?.sceneCanvas)
        let oldHeight = canvas.frame.height
        func button(_ view: NSView, tooltip: String) -> NSButton? {
            if let button = view as? NSButton, button.toolTip == tooltip { return button }
            return view.subviews.lazy.compactMap { button($0, tooltip: tooltip) }.first
        }
        let codeButton = try XCTUnwrap(button(controller.view, tooltip: "Toggle Code"))
        XCTAssertFalse(codeButton.isHidden)
        let zoomMenu = try XCTUnwrap(button(controller.view, tooltip: "Zoom") as? NSPopUpButton)
        XCTAssertTrue(try XCTUnwrap(zoomMenu.item(withTitle: "Zoom to Fit")).isEnabled)
        codeButton.performClick(nil)
        window.layoutIfNeeded()
        XCTAssertTrue(codeCard.isHidden)
        XCTAssertGreaterThan(canvas.frame.height, oldHeight)
        codeButton.performClick(nil)
        window.layoutIfNeeded()
        XCTAssertFalse(codeCard.isHidden)
        window.setContentSize(NSSize(width: 1180, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        let wideBar = try XCTUnwrap(bar(controller.view, containing: "Frame"))
        XCTAssertEqual(wideBar.arrangedSubviews.compactMap { ($0 as? NSButton)?.title }, ["Frame", "Row", "Text", "Box", "Draw Rectangle"])
        for case let control as NSButton in wideBar.arrangedSubviews { XCTAssertNotNil(control.image) }
        let fit = try XCTUnwrap(button(controller.view, tooltip: "Zoom to Fit"))
        XCTAssertFalse(fit.isHidden)
        XCTAssertNotNil(fit.image)
        let sidebarWidth = controller.outlineSidebarController.containerView.frame.width
        window.setContentSize(NSSize(width: 849, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        window.setContentSize(NSSize(width: 650, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        XCTAssertGreaterThanOrEqual(controller.outlineSidebarController.containerView.frame.width, 149)
        let mode = try XCTUnwrap(controller.outlineSidebarController.itemsModeControl)
        XCTAssertEqual(mode.label(forSegment: 0), "")
        XCTAssertEqual(mode.label(forSegment: 1), "")
        XCTAssertNotNil(mode.image(forSegment: 0))
        XCTAssertNotNil(mode.image(forSegment: 1))
        XCTAssertEqual(mode.toolTip(forSegment: 0), "Items")
        XCTAssertEqual(mode.toolTip(forSegment: 1), "Components")
        mode.selectedSegment = 1
        NSApp.sendAction(try XCTUnwrap(mode.action), to: mode.target, from: mode)
        XCTAssertTrue(try XCTUnwrap(controller.outlineSidebarController.itemsDelegate).components)
        mode.selectedSegment = 0
        NSApp.sendAction(try XCTUnwrap(mode.action), to: mode.target, from: mode)
        XCTAssertFalse(try XCTUnwrap(controller.outlineSidebarController.itemsDelegate).components)
        try capture("narrow")
        let compact = try XCTUnwrap(bar(controller.view, containing: "Add"))
        let menu = try XCTUnwrap(compact.arrangedSubviews.first as? NSPopUpButton)
        XCTAssertEqual(menu.itemTitles, ["Add", "Frame", "Row", "Text", "Box", "Draw Rectangle"])
        menu.selectItem(withTitle: "Draw Rectangle")
        NSApp.sendAction(try XCTUnwrap(menu.action), to: menu.target, from: menu)
        XCTAssertTrue(try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas).drawingRectangle)
        controller.editorViewController?.sceneCanvas?.canvas.cancelRectangle()
        let container = try XCTUnwrap(title.superview)
        var creationGroup: NSView = compact
        while let parent = creationGroup.superview, parent !== container { creationGroup = parent }
        let creationFrame = creationGroup.convert(creationGroup.bounds, to: container)
        for control in container.subviews where control !== creationGroup && !control.isHidden {
            let frame = control.convert(control.bounds, to: container)
            XCTAssertFalse(creationFrame.intersects(frame), "creation menu overlaps \(control)")
        }
        let visible = container.subviews.filter { !$0.isHidden }
        for (index, control) in visible.enumerated() {
            for other in visible.dropFirst(index + 1) {
                XCTAssertFalse(control.convert(control.bounds, to: container).intersects(other.convert(other.bounds, to: container)),
                    "toolbar controls overlap: \(control), \(other)")
            }
        }
        XCTAssertFalse(codeButton.isHidden)
        XCTAssertTrue(try XCTUnwrap(zoomMenu.item(withTitle: "Zoom to Fit")).isEnabled)
        let more = try XCTUnwrap(button(controller.view, tooltip: "More") as? NSPopUpButton)
        XCTAssertFalse(more.isHidden)
        XCTAssertEqual(more.itemTitles, ["More", "Help", "New Item", "Delete Item", "Export"])
        XCTAssertNotNil(more.item(withTitle: "Export")?.submenu)
        XCTAssertGreaterThan(try XCTUnwrap(controller.editorViewController?.titleField).frame.width, 25)
        menu.selectItem(at: 1)
        NSApp.sendAction(try XCTUnwrap(menu.action), to: menu.target, from: menu)
        XCTAssertTrue(document.sceneText?.contains("Frame") ?? false)
        window.setContentSize(NSSize(width: 1180, height: 764))
        window.layoutIfNeeded()
        settleProperties()
        XCTAssertEqual(controller.outlineSidebarController.containerView.frame.width, sidebarWidth, accuracy: 1)
        XCTAssertEqual(mode.label(forSegment: 0), "Items")
        XCTAssertEqual(mode.label(forSegment: 1), "Components")
    }

    func testRectangleToolbarDrawsInClassicAtZoom() throws {
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        let window = try XCTUnwrap(controller.view.window)
        let frame = window.frame
        defer { window.setFrame(frame, display: false); window.orderOut(nil) }
        window.setContentSize(NSSize(width: 944, height: 764))
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        settleProperties()
        func button(_ view: NSView, title: String) -> NSButton? {
            if let button = view as? NSButton, button.title == title { return button }
            return view.subviews.lazy.compactMap { button($0, title: title) }.first
        }
        let view = try XCTUnwrap(controller.scene)
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        try XCTUnwrap(button(controller.view, title: "Draw Rectangle")).performClick(nil)
        view.mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: 160, y: 160)))
        view.mouseDragged(with: try mouse(.leftMouseDragged, NSPoint(x: 240, y: 220)))
        view.mouseUp(with: try mouse(.leftMouseUp, NSPoint(x: 240, y: 220)))
        settleProperties()
        XCTAssertTrue(controller.selectedElement?.items.contains(where: { $0.name == "Rectangle" }) ?? false)
        try XCTUnwrap(button(controller.view, title: "New Item")).performClick(nil)
        settleProperties()
        let draw = try XCTUnwrap(button(controller.view, title: "Draw Rectangle"))
        draw.performClick(nil)
        XCTAssertTrue(view.drawingRectangle)
        view.zoomIn(nil)
        let down = NSPoint(x: 40, y: 40)
        let up = NSPoint(x: 120, y: 100)
        view.mouseDown(with: try mouse(.leftMouseDown, down))
        view.mouseDragged(with: try mouse(.leftMouseDragged, up))
        view.mouseUp(with: try mouse(.leftMouseUp, up))
        settleProperties()
        let rectangle = try XCTUnwrap(controller.selectedElement?.items.first(where: { $0.name == "Rectangle_2" }))
        let drawable = try XCTUnwrap(view.scene?.drawables[rectangle])
        let bounds = drawable.getBounds()
        let a = view.viewPoint(bounds.origin)
        let b = view.viewPoint(NSPoint(x: bounds.maxX, y: bounds.maxY))
        XCTAssertEqual(a.x, down.x, accuracy: 2)
        XCTAssertEqual(a.y, down.y, accuracy: 2)
        XCTAssertEqual(b.x, up.x, accuracy: 2)
        XCTAssertEqual(b.y, up.y, accuracy: 2)
    }

    func testFirstScreenConvertsEmptyClassicAndUndoRestoresIt() throws {
        let originalDirectory = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath("/"))
        defer { _ = FileManager.default.changeCurrentDirectoryPath(originalDirectory) }
        let document = Document()
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        XCTAssertTrue(controller.canCreateFirstScreen)
        controller.createFirstScreen(0)
        XCTAssertNil(document.loadMessage)
        XCTAssertNotNil(document.sceneTree)
        XCTAssertTrue(document.sceneText?.contains("width 1440") ?? false)
        XCTAssertEqual(controller.editorViewController?.sceneCanvas?.canvas.selectedNode?.name, "Screen")
        document.undoManager?.undo()
        settleProperties()
        XCTAssertNil(document.sceneTree)
        XCTAssertTrue(document.store?.model.elements.first?.items.isEmpty ?? false)
        XCTAssertTrue(controller.canCreateFirstScreen)
        document.undoManager?.redo()
        settleProperties()
        XCTAssertNotNil(document.sceneTree)
        XCTAssertTrue(document.sceneText?.contains("height 900") ?? false)
    }

    func testSavingConvertedScreenKeepsLaterSceneEdits() throws {
        let root = try workspace(["empty.tenn": "element Empty {\n}\n"])
        let url = root.appendingPathComponent("empty.tenn")
        let document = try openTestDocument(url)
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        controller.onElementSelected(try XCTUnwrap(document.store?.model.elements.first))
        controller.createFirstScreen(0)
        settleProperties()
        let screen = try XCTUnwrap(controller.editorViewController?.sceneCanvas?.canvas.selectedNode)
        _ = try document.insertSceneItem("Frame", body: "auto-layout column; width 200; height 120", into: screen)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.sceneText?.contains("Frame") ?? false)
        document.undoManager?.undo()
        XCTAssertFalse(document.sceneText?.contains("Frame") ?? true)
        document.undoManager?.redo()
        XCTAssertTrue(document.sceneText?.contains("Frame") ?? false)
        settleProperties()
        _ = try document.addSceneElement(under: nil)
        XCTAssertTrue(document.isDocumentEdited)
        document.synchronizeClassicScene()
        try document.write(to: url, ofType: "tenn")
        let reopened = try openTestDocument(url)
        XCTAssertEqual(reopened.sceneTree?.main?.elems.count, 2)
        let element = try XCTUnwrap(reopened.sceneNode(at: [0]))
        let savedScreen = try XCTUnwrap(element.content.first { $0.name == "Screen" })
        XCTAssertNotNil(savedScreen.content.first { $0.name == "Frame" })
        document.undoManager?.undo()
        settleProperties()
        document.undoManager?.undo()
        settleProperties()
        document.undoManager?.undo()
        settleProperties()
        XCTAssertNil(document.sceneTree)
        XCTAssertTrue(document.store?.model.elements.first?.items.isEmpty ?? false)
        document.undoManager?.redo()
        settleProperties()
        document.undoManager?.redo()
        settleProperties()
        document.undoManager?.redo()
        settleProperties()
        XCTAssertEqual(document.sceneTree?.main?.elems.count, 2)
        XCTAssertTrue(document.sceneText?.contains("Frame") ?? false)
    }

    private func classicPropertiesDraft() throws -> (
        root: URL, controller: ViewController, document: Document, element: Element, item: DiagramItem
    ) {
        let root = try workspace([
            "classic.tenn": """
            element Screen {
                item Box { pos 10 20; width 100; height 40 }
                item Other { pos 150 20 }
            }
            """
        ])
        let document = try openTestDocument(root.appendingPathComponent("classic.tenn"))
        document.makeWindowControllers()
        let controller = try XCTUnwrap(document.vc)
        _ = controller.view
        let element = try XCTUnwrap(document.store?.model.elements.first)
        let item = try XCTUnwrap(element.items.first { $0.name == "Box" })
        controller.onElementSelected(element)
        controller.scene.setActiveItem(item)
        controller.textViewDelegate?.setTextValue(element, item)
        return (root, controller, document, element, item)
    }

    private let childDocumentCommand = #"item "Child" { kind Component }"#

    private func typeDocumentDraft(_ controller: ViewController, _ item: DiagramItem, invalid: Bool = false) -> String {
        let draft = item.toTennAsProps().toStr() + (invalid ? "\nitem Broken {" : "\n" + childDocumentCommand)
        controller.textView.string = draft
        controller.textViewDelegate?.textDidChange(Notification(name: NSText.didChangeNotification))
        return draft
    }

    private func settleProperties(_ delay: TimeInterval = 0.1) {
        let done = expectation(description: "properties settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { done.fulfill() }
        wait(for: [done], timeout: 5)
    }

    private func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func testClassicDocumentDraftWaitsForFocusLossAndConvertsWithOneUndo() throws {
        let (_, controller, document, element, item) = try classicPropertiesDraft()
        let draft = typeDocumentDraft(controller, item)
        controller.view.window?.makeFirstResponder(controller.textView)

        settleProperties(0.6)
        XCTAssertNil(document.sceneTree, "the debounce must not apply a document command")
        XCTAssertNil(item.properties.get("item"))
        XCTAssertEqual(controller.textView.string, draft)

        controller.textViewDelegate?.textDidEndEditing(Notification(name: NSText.didEndEditingNotification))
        XCTAssertNotNil(document.sceneTree)
        XCTAssertEqual(item.properties.get("item")?.getIdent(1), "Child")
        XCTAssertTrue(singleLine(document.sceneText ?? "").contains(childDocumentCommand), document.sceneText ?? "")
        XCTAssertTrue(document.isDocumentEdited, "dirty is synchronous before the store's background notification")
        XCTAssertTrue(document.sceneElementPath(of: element) == [0])
        XCTAssertEqual(controller.editorViewController?.sceneCanvas?.canvas.screen?.classic, false, "scene defaults apply after conversion")

        document.undoManager?.undo()
        settleProperties()
        XCTAssertNil(document.sceneTree, "one undo restores the classic renderer")
        XCTAssertNil(item.properties.get("item"))
        XCTAssertEqual(kindOfModel(try XCTUnwrap(document.store).model), .diagram)

        XCTAssertTrue(document.undoManager?.canRedo ?? false, "the document edit leaves one redo")
        document.undoManager?.redo()
        XCTAssertEqual(item.properties.get("item")?.getIdent(1), "Child")
        settleProperties()
        XCTAssertNotNil(document.sceneTree)
        XCTAssertEqual(item.properties.get("item")?.getIdent(1), "Child")
        document.undoManager?.undo()
    }

    func testClassicDocumentDraftFlushesOnTargetChangeWithoutWritingTheNewTarget() throws {
        let (_, controller, document, element, item) = try classicPropertiesDraft()
        _ = typeDocumentDraft(controller, item)
        let other = try XCTUnwrap(element.items.first { $0.name == "Other" })

        controller.textViewDelegate?.setTextValue(element, other)

        XCTAssertNotNil(document.sceneTree)
        XCTAssertEqual(item.properties.get("item")?.getIdent(1), "Child")
        XCTAssertNil(other.properties.get("item"))
        document.undoManager?.undo()
    }

    func testSaveAndSaveAsFlushAValidClassicDocumentDraft() throws {
        for operation in [NSDocument.SaveOperationType.saveOperation, .saveAsOperation] {
            let (root, controller, document, _, item) = try classicPropertiesDraft()
            _ = typeDocumentDraft(controller, item)
            let url = root.appendingPathComponent(operation == .saveOperation ? "classic.tenn" : "saved.tenn")
            let saved = expectation(description: "saved \(operation.rawValue)")
            document.save(to: url, ofType: "tenn", for: operation) { error in
                XCTAssertNil(error)
                saved.fulfill()
            }
            wait(for: [saved], timeout: 5)

            let text = try String(contentsOf: url, encoding: .utf8)
            XCTAssertTrue(singleLine(text).contains(childDocumentCommand), text)
            XCTAssertNotNil(document.sceneTree)
        }
    }

    func testInvalidDocumentDraftSurvivesTargetChangeAndBlocksAutomaticClose() throws {
        let (_, controller, document, element, item) = try classicPropertiesDraft()
        let draft = typeDocumentDraft(controller, item, invalid: true)
        let other = try XCTUnwrap(element.items.first { $0.name == "Other" })
        let delegate = try XCTUnwrap(controller.textViewDelegate)

        delegate.setTextValue(element, other)

        XCTAssertTrue(delegate.element === element)
        XCTAssertTrue(delegate.diagramItem === item)
        XCTAssertEqual(controller.textView.string, draft)
        XCTAssertNil(other.properties.get("item"))
        XCTAssertNil(document.sceneTree)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.hasUnautosavedChanges)

        controller.textView.string = item.toTennAsProps().toStr()
        delegate.setTextValue(element, item)
        _ = delegate.flushDocumentDraft()
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testSavedConvertedSceneKeepsUndoAndRedoDirtyAgainstTheWrittenText() throws {
        let (root, controller, document, _, item) = try classicPropertiesDraft()
        _ = typeDocumentDraft(controller, item)
        let url = root.appendingPathComponent("classic.tenn")
        let saved = expectation(description: "converted scene saved")
        document.save(to: url, ofType: "tenn", for: .saveOperation) { error in
            XCTAssertNil(error)
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)
        settleProperties()
        let written = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(document.isDocumentEdited)

        document.undoManager?.undo()
        settleProperties()
        XCTAssertNil(document.sceneTree)
        XCTAssertTrue(document.isDocumentEdited, "classic A differs from scene B on disk")
        XCTAssertTrue(document.hasUnautosavedChanges)

        document.undoManager?.redo()
        settleProperties()
        XCTAssertNotNil(document.sceneTree)
        XCTAssertEqual(document.sceneText, written)
        XCTAssertFalse(document.isDocumentEdited, "redo returns the scene B on disk")
        XCTAssertFalse(document.hasUnautosavedChanges)
    }

    func testTargetChangeDuringConversionEditsTheNewItemAfterUndo() throws {
        let (_, controller, document, element, item) = try classicPropertiesDraft()
        _ = typeDocumentDraft(controller, item)
        let other = try XCTUnwrap(element.items.first { $0.name == "Other" })
        let delegate = try XCTUnwrap(controller.textViewDelegate)

        controller.scene.setActiveItem(other)
        settleProperties()
        XCTAssertTrue(delegate.diagramItem === other)
        document.undoManager?.undo()
        settleProperties()
        XCTAssertNil(document.sceneTree)
        XCTAssertTrue(delegate.diagramItem === other)

        controller.textView.string = other.toTennAsProps().toStr() + "\npos 200 30"
        delegate.textDidChange(Notification(name: NSText.didChangeNotification))
        settleProperties(0.6)

        XCTAssertEqual(other.x, 200)
        XCTAssertEqual(other.y, 30)
        XCTAssertNil(item.properties.get("item"))
        document.undoManager?.undo()
    }

    func testDelayedPropertiesDoNotCrossATargetChange() throws {
        let (_, controller, _, element, item) = try classicPropertiesDraft()
        let other = try XCTUnwrap(element.items.first { $0.name == "Other" })
        let delegate = try XCTUnwrap(controller.textViewDelegate)
        controller.textView.string = item.toTennAsProps().toStr() + "\nwidth 140"
        delegate.textDidChange(Notification(name: NSText.didChangeNotification))

        delegate.setTextValue(element, other)
        settleProperties(0.6)

        XCTAssertEqual(item.properties.get("width")?.getFloat(1), 100)
        XCTAssertNil(other.properties.get("width"))
    }

    func testCloseDirtyCheckFlushesValidDraftButKeepsInvalidDraft() throws {
        let (_, controller, document, _, item) = try classicPropertiesDraft()
        let draft = typeDocumentDraft(controller, item, invalid: true)
        controller.textViewDelegate?.textDidEndEditing(Notification(name: NSText.didEndEditingNotification))
        XCTAssertFalse(controller.textViewDelegate?.flushDocumentDraft() ?? true)
        XCTAssertEqual(controller.textView.string, draft)
        XCTAssertNil(document.sceneTree)

        controller.textView.string = item.toTennAsProps().toStr() + "\nitem \"Child\" { kind Component }"
        controller.textViewDelegate?.textDidChange(Notification(name: NSText.didChangeNotification))
        _ = document.hasUnautosavedChanges
        XCTAssertNotNil(document.sceneTree)
        XCTAssertTrue(document.sceneText?.contains(#"item "Child""#) ?? false)
        document.undoManager?.undo()
    }

}
