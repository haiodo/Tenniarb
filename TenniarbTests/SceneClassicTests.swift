//
//  SceneClassicTests.swift
//  TenniarbTests
//
//  Licensed under the Eclipse Public License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License. You may
//  obtain a copy of the License at https://www.eclipse.org/legal/epl-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import Tenn
import XCTest

@testable import Tenniarb

/// The classic hook of go/scene/classic.go: the element model names of the drawn nodes of a classic diagram.
final class SceneClassicTests: XCTestCase {

    /// A workspace on disk: classic diagrams are loaded from a file, as in the app.
    private func workspace(_ files: [String: String]) throws -> Scene.Tree {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-scene-classic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return try SceneLoader(root: root).load("board.tenn")
    }

    private func tree(_ src: String) throws -> Scene.Tree {
        try workspace(["board.tenn": src])
    }

    /// The element of the model the same text parses into, as go/classic tests read it.
    private func element(_ src: String, named name: String) throws -> Element {
        let model = ElementModel.parseTenn(node: TennParser().parse(src))
        return try XCTUnwrap(model.elements.first { $0.name == name })
    }

    /// The drawn node of an item, the way Screen.placed names them.
    private func placed(_ name: String, _ p: Scene.Placed) -> Scene.Placed? {
        if p.r.name == name {
            return p
        }
        for k in p.kids {
            if let found = placed(name, k) {
                return found
            }
        }
        return nil
    }

    /// classicRefs numbers items per NFC name in file order with the element flagged as the root, and links
    /// per end pair; the hook sees those names once per node and property.
    func testClassicRefsNumberItemsAndLinks() throws {
        let tree = try tree(
            """
            element "E" {
                width ${w}
                item A { pos 0 0; title ${t} }
                item A { pos 0 40; title ${t} }
                item B { pos 120 0; title "B" }
                link A B { color ${c} }
                link A B { color ${c} }
            }
            """)
        XCTAssertTrue(tree.diagnostics.isEmpty, "\(tree.diagnostics)")
        var calls: [(at: Scene.ClassicRef, prop: String)] = []
        let hook: Scene.ClassicFunc = { at, prop in
            calls.append((at, prop))
            switch prop {
            case "width": return ["120"]
            case "title": return ["t"]
            case "color": return ["#000000"]
            default: return nil
            }
        }
        let screen = try XCTUnwrap(tree.build("E", classic: hook))
        XCTAssertEqual(screen.w, 120, "the width of the element comes from the hook")

        let root = try XCTUnwrap(calls.first { $0.prop == "width" })
        XCTAssertEqual(root.at, Scene.ClassicRef(kind: .item, name: "E", root: true))

        let titles = calls.filter { $0.prop == "title" }.map(\.at)
        XCTAssertEqual(
            titles,
            [
                Scene.ClassicRef(kind: .item, name: "A", nth: 0),
                Scene.ClassicRef(kind: .item, name: "A", nth: 1),
            ], "two items of one name are numbered in file order")
        XCTAssertEqual(
            calls.filter { $0.prop == "color" }.map(\.at),
            [
                Scene.ClassicRef(kind: .link, from: "A", to: "B", nth: 0),
                Scene.ClassicRef(kind: .link, from: "A", to: "B", nth: 1),
            ], "a link is numbered among the links with its end pair")
    }

    /// The sizes of go/classic/sizes_test.go: the evaluator reads `width` and `height` through the box the
    /// scene draws, so a bigger font and a longer body make the item bigger.
    func testItemSizesFollowTheText() throws {
        let src = """
            element "E" {
                item "plain" { pos 0 0; title "plain" }
                item "tall" { pos 0 100; title "tall"; font-size 30 }
                item "wide" { pos 0 200; body %{a body\\nwith two lines} }
            }
            """
        let tree = try tree(src)
        let el = try element(src, named: "E")
        let sizes = Scene.itemSizes(tree, "E", el, measurer: Scene.TextMeasurer(estimated: true))
        let ctx = ExecutionContext()
        ctx.setElement(el)

        var got: [String: CGSize] = [:]
        for it in el.items where it.kind == .Item {
            let size = try XCTUnwrap(sizes(it, ctx), "\(it.name): no size")
            XCTAssertGreaterThan(size.width, 0, it.name)
            XCTAssertGreaterThan(size.height, 0, it.name)
            got[it.name] = size
        }
        XCTAssertEqual(got.count, 3)
        let plain = try XCTUnwrap(got["plain"])
        let tall = try XCTUnwrap(got["tall"])
        XCTAssertGreaterThan(tall.height, plain.height, "a bigger font makes a taller item")
        let wide = try XCTUnwrap(got["wide"])
        XCTAssertGreaterThan(wide.width, plain.width, "a body of two lines makes a wider item")
        XCTAssertGreaterThan(wide.height, plain.height, "a body of two lines makes a taller item")
    }

    /// A classic expression reads the box the scene draws, not the old renderer's item: `width` and
    /// `height` are the rounded box of the same build.
    func testClassicWidthAndHeightAreTheSceneBox() throws {
        let src = """
            element "E" {
                item "reads" { pos 0 0; title "WWWWWWWWWWWWWWWWWWWW"; meta ${width}; meta2 ${height} }
            }
            """
        let tree = try tree(src)
        let measurer = Scene.TextMeasurer(estimated: true)
        let hook = try XCTUnwrap(
            Scene.classicHook(
                tree, file: "board.tenn", path: "E",
                context: Scene.classicContext(tree, "E", measurer: measurer)))
        let screen = try XCTUnwrap(tree.build("E", measurer: measurer, classic: hook))
        let box = try XCTUnwrap(placed("reads", screen.placed()))
        let at = Scene.ClassicRef(kind: .item, name: "reads", nth: 0)

        let width = try XCTUnwrap(hook(at, "meta")?.first.flatMap(Double.init))
        let height = try XCTUnwrap(hook(at, "meta2")?.first.flatMap(Double.init))
        XCTAssertEqual(width, round(box.w), accuracy: 0.001, "width is the drawn box")
        XCTAssertEqual(height, round(box.h), accuracy: 0.001, "height is the drawn box")
    }

    /// `utils.textSize` is the scene measurement of the caller's measurer plus the padding, as Go's
    /// classic context wires `exec.Options.MeasureText`.
    func testClassicTextSizeUsesTheSceneMeasurer() throws {
        let src = """
            element "E" {
                item "reads" {
                    pos 0 0; title "reads"
                    meta ${utils.textSize("abc", 18)[0]}; meta2 ${utils.textSize("abc", 18)[1]}
                }
            }
            """
        let tree = try tree(src)
        let measurer = Scene.TextMeasurer(estimated: true)
        let hook = try XCTUnwrap(
            Scene.classicHook(
                tree, file: "board.tenn", path: "E",
                context: Scene.classicContext(tree, "E", measurer: measurer)))
        _ = try XCTUnwrap(tree.build("E", measurer: measurer, classic: hook))
        let at = Scene.ClassicRef(kind: .item, name: "reads", nth: 0)

        let (w, h) = measureText(measurer, "abc", 18)
        let width = try XCTUnwrap(hook(at, "meta")?.first.flatMap(Double.init))
        let height = try XCTUnwrap(hook(at, "meta2")?.first.flatMap(Double.init))
        XCTAssertEqual(width, w + 6, accuracy: 0.001, "the frame plus the width padding")
        XCTAssertEqual(height, h + 4, accuracy: 0.001, "the frame plus the height padding")
    }

    /// ItemAt of go/classic/sizes_test.go: an item node answers by its place among the items of its parent.
    func testItemAtByPlace() throws {
        let src = """
            element "E" {
                item "A" { pos 0 0 }
                link A B
                item "B" { pos 10 0 }
            }
            """
        let tree = try tree(src)
        let el = try element(src, named: "E")
        let screen = try XCTUnwrap(tree.build("E"))
        let kids = screen.placed().kids
        XCTAssertEqual(kids.count, 2, "links take no place")
        XCTAssertEqual(try XCTUnwrap(Scene.itemAt(el, kids[0].src)).name, "A")
        XCTAssertEqual(try XCTUnwrap(Scene.itemAt(el, kids[1].src)).name, "B")
    }

    /// ItemAt counts the written items of the parent in file order, not the paint order: a
    /// `layer background` item is drawn first but is still the third item of the file.
    func testItemSizesFollowFileOrderNotPaintOrder() throws {
        let src = """
            element "E" {
                item "H" { pos 0 0; width 10; height 10 }
                item "A" { pos 20 0; width 100; height 60 }
                item "Behind" { pos 0 0; width 40; height 40; layer background }
            }
            """
        let tree = try tree(src)
        let el = try element(src, named: "E")
        let screen = try XCTUnwrap(tree.build("E"))
        XCTAssertEqual(
            screen.placed().kids.map(\.r.name), ["Behind", "H", "A"],
            "the background layer is drawn first")
        let sizes = Scene.itemSizes(tree, "E", el, measurer: Scene.TextMeasurer(estimated: true))
        let ctx = ExecutionContext()
        ctx.setElement(el)
        let items = el.items.filter { $0.kind == .Item }
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(try XCTUnwrap(sizes(items[0], ctx)), CGSize(width: 10, height: 10), "H is the first item")
        XCTAssertEqual(try XCTUnwrap(sizes(items[1], ctx)), CGSize(width: 100, height: 60), "A is the second")
        XCTAssertEqual(
            try XCTUnwrap(sizes(items[2], ctx)), CGSize(width: 40, height: 40),
            "Behind is drawn first but written third")
    }

    /// Go's ItemAt counts the written place even for a part of a component: the library's first item
    /// names the element's first item, and collectSizes overwrites that item's box.
    func testItemAtOfAComponentPartNamesAModelItem() throws {
        let library = """
            element "Panel" {
                item "Frame" {
                    width 200; height 100
                    item "Badge" { width 100; height 40 }
                }
            }
            """
        let board = """
            element "kit" --from-file "kit.tenn"
            element "Screen" {
                item "A" { pos 0 200; width 10; height 10 }
                use kit.Panel as panel
            }
            """
        let tree = try workspace(["kit.tenn": library, "board.tenn": board])
        let el = try element(board, named: "Screen")
        let screen = try XCTUnwrap(tree.build("Screen"))
        let badge = try XCTUnwrap(placed("Badge", screen.placed()))
        let a = try XCTUnwrap(el.items.first { $0.kind == .Item })
        XCTAssertIdentical(Scene.itemAt(el, badge.src), a, "the library item names A by its place")

        let sizes = Scene.itemSizes(tree, "Screen", el, measurer: Scene.TextMeasurer(estimated: true))
        let ctx = ExecutionContext()
        ctx.setElement(el)
        XCTAssertEqual(
            try XCTUnwrap(sizes(a, ctx)), CGSize(width: 100, height: 40),
            "the component part's box overwrites A")
    }

    /// LinkAt counts the links with the same ends within the parent of the drawn node, however deep it
    /// is: the second of two links nested in an item is the second model link.
    func testLinkAtCountsNestedLinksWithinTheirParent() {
        let el = Element(name: "E")
        let a = DiagramItem(kind: .Item, name: "A")
        let b = DiagramItem(kind: .Item, name: "B")
        let first = LinkItem(kind: .Link, name: "L1", source: a, target: b)
        let second = LinkItem(kind: .Link, name: "L2", source: a, target: b)
        for it in [a, b, first, second] {
            el.add(it)
        }

        let root = Scene.RNode(kind: .item)
        let box = Scene.RNode(kind: .item)
        let one = Scene.RNode(kind: .link)
        one.from = "A"
        one.to = "B"
        let two = Scene.RNode(kind: .link)
        two.from = "A"
        two.to = "B"
        box.kids = [one, two]
        root.kids = [box]

        XCTAssertIdentical(Scene.linkAt(el, root, one), first)
        XCTAssertIdentical(Scene.linkAt(el, root, two), second, "the place counts within the item's block")
    }

    /// LinkAt of go/classic/sizes_test.go: links are matched by ends and by their place among the links
    /// with the same ends; the ends compare after NFC normalization.
    func testLinkAtMatchesEndsByPlaceAndNFC() throws {
        let src = """
            element "E" {
                item "A" { pos 0 0 }
                item "B" { pos 100 0 }
                link A B
                link A B
            }
            """
        let tree = try tree(src)
        let el = try element(src, named: "E")
        let screen = try XCTUnwrap(tree.build("E"))
        let links = screen.tree.kids.filter { $0.kind == .link }
        XCTAssertEqual(links.count, 2)
        let first = try XCTUnwrap(Scene.linkAt(el, screen.tree, links[0]))
        let second = try XCTUnwrap(Scene.linkAt(el, screen.tree, links[1]))
        XCTAssertFalse(first === second, "both links map to one item")
        XCTAssertEqual(first.kind, .Link)
        XCTAssertEqual(second.kind, .Link)

        let composed = Element(name: "E")
        let a = DiagramItem(kind: .Item, name: "Café")
        let b = DiagramItem(kind: .Item, name: "B")
        let link = LinkItem(kind: .Link, name: "L", source: a, target: b)
        for it in [a, b, link] {
            composed.add(it)
        }
        let root = Scene.RNode(kind: .item)
        let node = Scene.RNode(kind: .link)
        node.from = "Cafe\u{301}"
        node.to = "B"
        root.kids = [node]
        XCTAssertIdentical(Scene.linkAt(composed, root, node), link, "a decomposed end names the same link")
    }
}
