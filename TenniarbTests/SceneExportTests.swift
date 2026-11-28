//
//  SceneExportTests.swift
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

import AppKit
import CoreGraphics
import Foundation
import XCTest

@testable import Tenniarb

@MainActor
final class SceneExportTests: SceneDocumentTestCase {

    private let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Fixtures

    /// A scratch workspace: the fixtures are copied, never opened in place.
    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-scene-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func copy(_ fixture: String, to root: URL) throws -> URL {
        let url = root.appendingPathComponent((fixture as NSString).lastPathComponent)
        try FileManager.default.copyItem(at: repo.appendingPathComponent(fixture), to: url)
        return url
    }

    /// A document and a canvas of the first screen it shows, at 100%.
    private func scene(_ url: URL) throws -> (Document, SceneCanvasView) {
        let document = try openTestDocument(url)
        let canvas = SceneCanvasView(frame: .zero)
        canvas.document = document
        canvas.show(document.sceneTree)
        let screen = try XCTUnwrap(canvas.screen, "the fixture must build")
        canvas.frame = NSRect(origin: .zero, size: SceneCanvasView.contentSize(screen))
        return (document, canvas)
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

    private func bitmap(_ url: URL) throws -> NSBitmapImageRep {
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(NSBitmapImageRep(data: data), "\(url.lastPathComponent) must be a PNG")
    }

    /// Whether anything was drawn at all: an empty PNG passes a size check just as well.
    private func hasVisiblePixels(_ rep: NSBitmapImageRep) -> Bool {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0 {
                    return true
                }
            }
        }
        return false
    }

    /// Writes an opaque red PNG of width by height pixels: its header is what an image item reads.
    private func writePNG(_ url: URL, width: Int, height: Int) throws {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        let red = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
        for y in 0..<height {
            for x in 0..<width {
                rep.setColor(red, atX: x, y: y)
            }
        }
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    // MARK: - Selection

    /// The library screen: its first element is the mount, the screen comes next.
    private func libraryScreen() throws -> (Document, SceneCanvasView, URL) {
        let root = try workspace()
        _ = try copy("web/fixtures/scene/design-kit.tenn", to: root)
        let url = try copy("web/fixtures/scene/library-screen.tenn", to: root)
        let (document, canvas) = try scene(url)
        let tree = try XCTUnwrap(document.sceneTree)
        let index = try XCTUnwrap(tree.main?.elems.firstIndex { $0.name == "Inbox" }, "the fixture shows Inbox")
        canvas.showElement([index])
        return (document, canvas, root)
    }

    func testSelectionPNGIsTheItemBoxAtEveryScale() throws {
        let (document, canvas, root) = try libraryScreen()

        // The box of a title-only item is the area; the canvas behind it is painted too, as Go draws
        // the whole screen and lets the selection name only the area.
        let itemPath = try XCTUnwrap(
            path(in: canvas) { $0.prop("title") != nil && $0.prop("color") == nil && $0.w >= 20 && $0.h >= 10 })
        canvas.select(itemPath)
        let pl = try XCTUnwrap(canvas.placed(at: itemPath))
        let exporter = SceneExport(document: document, canvas: canvas)
        XCTAssertEqual(exporter.selectionFileName, "Title.png")

        for scale in [1, 2] {
            let url = root.appendingPathComponent("selection-\(scale).png")
            XCTAssertTrue(exporter.exportSelectionPNG(to: url, scale: scale))
            let rep = try bitmap(url)
            XCTAssertEqual(rep.pixelsWide, Int(ceil(pl.w * Double(scale))), "\(scale)x width")
            XCTAssertEqual(rep.pixelsHigh, Int(ceil(pl.h * Double(scale))), "\(scale)x height")
            XCTAssertTrue(hasVisiblePixels(rep), "the item must be drawn, not an empty image")
            let corner = try XCTUnwrap(rep.colorAt(x: 0, y: 0))
            XCTAssertGreaterThan(corner.alphaComponent, 0.5, "the item sits on the canvas of its screen")
        }
    }

    /// A picture alone paints its fitted rectangle: contain in a wider box leaves no transparent bands in
    /// the PNG, as Go's SubtreeBounds of the drawn image.
    func testSelectionPNGOfAContainedImageIsTheFittedRect() throws {
        let root = try workspace()
        try writePNG(root.appendingPathComponent("pic.png"), width: 4, height: 2)
        let url = root.appendingPathComponent("contained.tenn")
        try """
        element "E" {
            width 200; height 160
            item Pic { pos 0 0; width 100; height 40; auto-layout abs; image "pic.png" fit contain }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Pic" })
        canvas.select(itemPath)
        let pic = try XCTUnwrap(canvas.placed(at: itemPath))

        // 4 x 2 inside 100 x 40: min(25, 20) = 20, so 80 x 40 at x 10.
        let area = screen.drawnBounds(of: pic)
        XCTAssertEqual(area.minX, 10, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(area.width, 80, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("contained.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 80)
        XCTAssertEqual(rep.pixelsHigh, 40)
        for x in [0, 79] {
            let edge = try XCTUnwrap(rep.colorAt(x: x, y: 20))
            XCTAssertEqual(edge.alphaComponent, 1, accuracy: 0.01, "no transparent band at x \(x)")
        }
        let centre = try XCTUnwrap(rep.colorAt(x: 40, y: 20)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(centre.redComponent, 0.5)
    }

    /// The root image of a screen follows the same rule: the PNG is its fitted rectangle, not the element box.
    func testSelectionPNGOfAContainedRootImageIsTheFittedRect() throws {
        let root = try workspace()
        try writePNG(root.appendingPathComponent("pic.png"), width: 4, height: 2)
        let url = root.appendingPathComponent("contained-root.tenn")
        try """
        element "E" {
            width 100; height 40; image "pic.png" fit contain
            item Ghost { width 0; height 0; auto-layout abs }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        XCTAssertEqual(screen.w, 100)
        XCTAssertEqual(screen.h, 40)

        let area = screen.drawnBounds(of: try XCTUnwrap(canvas.placed))
        XCTAssertEqual(area.minX, 10, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(area.width, 80, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("contained-root.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 80)
        XCTAssertEqual(rep.pixelsHigh, 40)
        for x in [0, 79] {
            let edge = try XCTUnwrap(rep.colorAt(x: x, y: 20))
            XCTAssertEqual(edge.alphaComponent, 1, accuracy: 0.01, "no transparent band at x \(x)")
        }
    }

    /// A picture alone with cover paints past its box, cut by the clip: the bounds stay the box, as Go's
    /// SubtreeBounds, so the PNG is the item box and not the larger drawn rectangle.
    func testSelectionPNGOfACoveredImageIsTheBox() throws {
        let root = try workspace()
        try writePNG(root.appendingPathComponent("pic.png"), width: 4, height: 2)
        let url = root.appendingPathComponent("covered.tenn")
        try """
        element "E" {
            width 200; height 160
            item Pic { pos 0 0; width 100; height 40; auto-layout abs; image "pic.png" fit cover }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Pic" })
        canvas.select(itemPath)
        let pic = try XCTUnwrap(canvas.placed(at: itemPath))

        // 4 x 2 in 100 x 40: max(25, 20) = 25, so the drawing is 100 x 50 at y -5, the bounds 100 x 40.
        let area = screen.drawnBounds(of: pic)
        XCTAssertEqual(area.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(area.width, 100, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("covered.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 100)
        XCTAssertEqual(rep.pixelsHigh, 40)
        for y in [0, 39] {
            let edge = try XCTUnwrap(rep.colorAt(x: 50, y: y))
            XCTAssertEqual(edge.alphaComponent, 1, accuracy: 0.01, "no transparent band at y \(y)")
        }
    }

    /// The root image of a screen follows the same rule: cover is the element box, not the drawn rectangle.
    func testSelectionPNGOfACoveredRootImageIsTheBox() throws {
        let root = try workspace()
        try writePNG(root.appendingPathComponent("pic.png"), width: 4, height: 2)
        let url = root.appendingPathComponent("covered-root.tenn")
        try """
        element "E" {
            width 100; height 40; image "pic.png" fit cover
            item Ghost { width 0; height 0; auto-layout abs }
        }
        """.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        XCTAssertEqual(screen.w, 100)
        XCTAssertEqual(screen.h, 40)

        let area = screen.drawnBounds(of: try XCTUnwrap(canvas.placed))
        XCTAssertEqual(area.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 0, accuracy: 1e-9)
        XCTAssertEqual(area.width, 100, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("covered-root.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 100)
        XCTAssertEqual(rep.pixelsHigh, 40)
        for y in [0, 39] {
            let edge = try XCTUnwrap(rep.colorAt(x: 50, y: y))
            XCTAssertEqual(edge.alphaComponent, 1, accuracy: 0.01, "no transparent band at y \(y)")
        }
    }

    /// A turned box with a shadow, a link written inside the item that leaves its box, and a neighbour
    /// inside the area, for the selection export.
    private let selectionScene = """
        element "E" {
            item Card {
                pos 100 -100; width 120; height 60; auto-layout abs; color #ffcc00
                shadow 4 4 6
                rotate 30
                item A { pos 20 -20; width 30; height 20; color #ff0000 }
                item B { pos 90 -30; width 30; height 20; color #00ff00 }
                link A B { pos 0 200; layout quad; line-width 2 }
            }
            item Neighbor { pos 230 -100; width 40; height 40; color #0000ff }
        }
        """

    /// The same card without a shadow, so the link alone leaves the box.
    private let selectionLinkScene = """
        element "E" {
            item Card {
                pos 100 -100; width 120; height 60; auto-layout abs; color #ffcc00
                rotate 30
                item A { pos 20 -20; width 30; height 20; color #ff0000 }
                item B { pos 90 -30; width 30; height 20; color #00ff00 }
                link A B { pos 0 200; layout quad; line-width 2 }
            }
        }
        """

    /// A parent turned a quarter, with the selected item inside.
    private let selectionTurnedParentScene = """
        element "E" {
            item P {
                pos 100 -100; width 100; height 40; rotate 90; auto-layout abs
                item A { pos 0 0; width 40; height 20; color #ff0000 }
            }
        }
        """

    /// A clipped parent with a child larger than it.
    private let selectionClipScene = """
        element "E" {
            item P {
                pos 100 -100; width 60; height 40; auto-layout abs; color #ffffff; clip yes
                item A { pos 0 0; width 200; height 100; color #ff0000 }
            }
        }
        """

    /// A clipped item with its own shadow.
    private let selectionOwnClipScene = """
        element "E" {
            item P {
                pos 100 -100; width 60; height 40; auto-layout abs; color #ffffff; clip yes
                shadow 4 4 6
                item A { pos 0 0; width 10; height 10; color #ff0000 }
            }
        }
        """

    /// A link inside an item under a turned parent.
    private let selectionLinkWorldScene = """
        element "E" {
            item P {
                pos 100 -100; width 100; height 40; rotate 90; auto-layout abs
                item A {
                    pos 10 -10; width 60; height 30; auto-layout abs; color #ffcc00
                    item X { pos 0 0; width 20; height 10; color #ff0000 }
                    item Y { pos 40 -20; width 20; height 10; color #00ff00 }
                    link X Y { pos 0 60; layout quad; line-width 2 }
                }
            }
        }
        """

    /// A horizontal link of length 80 with square caps.
    private let selectionCapScene = """
        element "E" {
            item Frame {
                width 200; height 100; auto-layout abs
                item A { pos 20 -50; width 0; height 0 }
                item B { pos 100 -50; width 0; height 0 }
                link A B { line-width 4; line-cap square }
            }
        }
        """

    /// A link with a control point and a round join.
    private let selectionJoinScene = """
        element "E" {
            item Frame {
                width 200; height 100; auto-layout abs
                item A { pos 20 -50; width 20; height 10 }
                item B { pos 100 -50; width 20; height 10 }
                link A B { pos 0 40; line-width 4; line-join round }
            }
        }
        """

    /// An elbow with sharp corners and a miter join.
    private let selectionElbowScene = """
        element "E" {
            item Frame {
                width 200; height 200; auto-layout abs
                item A { pos 20 -20; width 10; height 10 }
                item B { pos 100 -100; width 10; height 10 }
                link A B { route elbow; corner-radius 0; line-width 4; line-join miter }
            }
        }
        """

    /// A link with a filled arrow head.
    private let selectionArrowScene = """
        element "E" {
            item Frame {
                width 200; height 100; auto-layout abs
                item A { pos 20 -50; width 0; height 0 }
                item B { pos 100 -50; width 0; height 0 }
                link A B { line-width 4; display arrow }
            }
        }
        """

    /// A dashed link before a solid one in the same item.
    private let selectionDashScene = """
        element "E" {
            item Frame {
                width 200; height 100; auto-layout abs
                item A { pos 20 -30; width 0; height 0 }
                item B { pos 100 -30; width 0; height 0 }
                item C { pos 20 -60; width 0; height 0 }
                item D { pos 100 -60; width 0; height 0 }
                link A B { line-width 4; line-style dashed }
                link C D { line-width 4 }
            }
        }
        """

    /// Links of a child and of its parent that coincide: the later one in screen.links is on top.
    private let selectionZOrderScene = """
        element "E" {
            item P {
                width 200; height 100; auto-layout abs
                item Child {
                    pos 0 0; width 100; height 40; auto-layout abs
                    item A { pos 20 -10; width 0; height 0 }
                    item B { pos 100 -10; width 0; height 0 }
                    link A B { line-width 8; color #ff0000 }
                }
                item C { pos 20 -10; width 0; height 0 }
                item D { pos 100 -10; width 0; height 0 }
                link C D { line-width 8; color #0000ff }
            }
        }
        """

    /// A link in a clipped and half transparent parent; the child on the right is outside the clip.
    private let selectionLinkClipScene = """
        element "E" {
            item P {
                pos 100 -100; width 60; height 40; auto-layout abs; clip yes; opacity 0.5
                item A { pos 0 0; width 10; height 10; color #ff0000 }
                item B { pos 100 0; width 10; height 10; color #00ff00 }
                link A B { line-width 2; color #000000 }
            }
        }
        """

    /// The area is gfx's SubtreeBounds over the drawn nodes of the scene: the turned box grown by its
    /// screen shadow, not the layout box; the neighbour is painted inside it, as Go draws the screen.
    func testSelectionPNGAreaIsTheDrawnSubtree() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-area.tenn")
        try selectionScene.write(to: url, atomically: true, encoding: .utf8)
        let source = try Data(contentsOf: url)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Card" })
        canvas.select(itemPath)
        let card = try XCTUnwrap(canvas.placed(at: itemPath))

        // Go builds the same scene with ScreenShadows and reports Card's SubtreeBounds as this rectangle:
        // the screen shadow reaches 52 past the box (4 x (1.5 x 6 + 4)), the turn puts it at 30 degrees.
        let area = screen.drawnBounds(of: card)
        XCTAssertEqual(area.minX, 22.005154776142874, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 2.985916889676034, accuracy: 1e-9)
        XCTAssertEqual(area.width, 275.989690447714281, accuracy: 1e-9)
        XCTAssertEqual(area.height, 254.028166220647961, accuracy: 1e-9)

        let exporter = SceneExport(document: document, canvas: canvas)
        for (scale, width, height) in [(1, 276, 255), (2, 552, 509)] {
            let png = root.appendingPathComponent("selection-area-\(scale).png")
            XCTAssertTrue(exporter.exportSelectionPNG(to: png, scale: scale))
            let rep = try bitmap(png)
            XCTAssertEqual(rep.pixelsWide, width, "\(scale)x width")
            XCTAssertEqual(rep.pixelsHigh, height, "\(scale)x height")
            XCTAssertTrue(hasVisiblePixels(rep), "the item must be drawn, not an empty image")
            // The top right corner is past the turned card and the neighbour: empty.
            let corner = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide - 1, y: 0))
            XCTAssertEqual(corner.alphaComponent, 0, accuracy: 0.01, "the background is transparent")
            // The neighbour is drawn too now that the picture comes from the screen root, as in Go; its
            // corner is away from the card's texts, so the pixel does not depend on a font.
            let x = Int(((232 - area.minX) * Double(scale)).rounded(.down))
            let y = Int(((136 - area.minY) * Double(scale)).rounded(.down))
            let neighbour = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            XCTAssertGreaterThan(neighbour.blueComponent, 0.5, "the neighbour is painted inside the area")
            XCTAssertLessThan(neighbour.redComponent, 0.5, "the neighbour is not the card")
        }
        XCTAssertEqual(try Data(contentsOf: url), source, "the export must not change the source")
    }

    /// A link written inside the selected item names the area even when it leaves the box.
    func testSelectionPNGAreaIncludesTheLinksOfTheSubtree() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-link.tenn")
        try selectionLinkScene.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "Card" })
        canvas.select(itemPath)
        let card = try XCTUnwrap(canvas.placed(at: itemPath))

        // Go, same scene without a shadow: the card's own bounds are (93.04, 74.02)-(226.96, 185.98),
        // the quad of the link leaves them on two sides.
        let area = screen.drawnBounds(of: card)
        XCTAssertEqual(area.minX, 93.03847577293368, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 30.371894759695458, accuracy: 1e-9)
        XCTAssertEqual(area.width, 155.85300758031184, accuracy: 1e-9)
        XCTAssertEqual(area.height, 155.6088673538377, accuracy: 1e-9)
        XCTAssertLessThan(area.minY, 74.01923788646684, "the link reaches above the turned box")
        XCTAssertGreaterThan(area.maxX, 226.96152422706632, "the link reaches past the turned box")

        let exporter = SceneExport(document: document, canvas: canvas)
        for (scale, width, height) in [(1, 156, 156), (2, 312, 312)] {
            let png = root.appendingPathComponent("selection-link-\(scale).png")
            XCTAssertTrue(exporter.exportSelectionPNG(to: png, scale: scale))
            let rep = try bitmap(png)
            XCTAssertEqual(rep.pixelsWide, width, "\(scale)x width")
            XCTAssertEqual(rep.pixelsHigh, height, "\(scale)x height")
            XCTAssertTrue(hasVisiblePixels(rep), "the item must be drawn")
        }
    }

    /// The picture comes from the screen root, so the turn of a parent stays on the selected node: the
    /// selected item is in the frame where its drawn area is, not where its layout box alone would be.
    func testSelectionPNGPaintsASelectionUnderATurnedParent() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-turn.tenn")
        try selectionTurnedParentScene.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(itemPath)
        let a = try XCTUnwrap(canvas.placed(at: itemPath))
        let area = screen.drawnBounds(of: a)
        XCTAssertEqual(area.minX, 150, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 70, accuracy: 1e-9)
        XCTAssertEqual(area.width, 20, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("selection-turn.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 20)
        XCTAssertEqual(rep.pixelsHigh, 40)
        let centre = try XCTUnwrap(rep.colorAt(x: 10, y: 20)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(centre.redComponent, 0.5, "the turned item is painted inside its area")
        XCTAssertEqual(centre.alphaComponent, 1, accuracy: 0.01)
    }

    /// The clip of a parent cuts the area of the selection, as gfx clips every node's bounds.
    func testSelectionPNGAreaTakesTheClipOfAParent() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-clip.tenn")
        try selectionClipScene.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(itemPath)
        let a = try XCTUnwrap(canvas.placed(at: itemPath))
        let area = screen.drawnBounds(of: a)
        XCTAssertEqual(area.minX, 100, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 100, accuracy: 1e-9)
        XCTAssertEqual(area.width, 60, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("selection-clip.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 60)
        XCTAssertEqual(rep.pixelsHigh, 40)
        XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: 30, y: 20)).alphaComponent, 1, accuracy: 0.01)
    }

    /// An item cuts its own shadow with its own clip, as gfx takes the node's clip into its bounds.
    func testSelectionPNGAreaTakesTheOwnClipOfTheItem() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-own-clip.tenn")
        try selectionOwnClipScene.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "P" })
        canvas.select(itemPath)
        let p = try XCTUnwrap(canvas.placed(at: itemPath))
        let area = screen.drawnBounds(of: p)
        XCTAssertEqual(area.minX, 100, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 100, accuracy: 1e-9)
        XCTAssertEqual(area.width, 60, accuracy: 1e-9)
        XCTAssertEqual(area.height, 40, accuracy: 1e-9)

        let png = root.appendingPathComponent("selection-own-clip.png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: 1))
        let rep = try bitmap(png)
        XCTAssertEqual(rep.pixelsWide, 60)
        XCTAssertEqual(rep.pixelsHigh, 40)
    }

    /// A link hangs under its item in the whole chain: the turn of the parent keeps it in its area.
    func testSelectionPNGPaintsALinkUnderTheTurnedAncestors() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-link-world.tenn")
        try selectionLinkWorldScene.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)

        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == "A" })
        canvas.select(itemPath)
        let a = try XCTUnwrap(canvas.placed(at: itemPath))
        let area = screen.drawnBounds(of: a)
        XCTAssertEqual(area.minX, 130, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 80, accuracy: 1e-9)
        XCTAssertEqual(area.width, 49.4090909090909, accuracy: 1e-9)
        XCTAssertEqual(area.height, 60, accuracy: 1e-9)

        let exporter = SceneExport(document: document, canvas: canvas)
        for (scale, width, height) in [(1, 50, 60), (2, 99, 120)] {
            let png = root.appendingPathComponent("selection-link-world-\(scale).png")
            XCTAssertTrue(exporter.exportSelectionPNG(to: png, scale: scale))
            let rep = try bitmap(png)
            XCTAssertEqual(rep.pixelsWide, width, "\(scale)x width")
            XCTAssertEqual(rep.pixelsHigh, height, "\(scale)x height")
            // The apex of the quad is at (178.5, 107), past the turned A (x 130..160): only the link.
            let x = Int(((178.5 - area.minX) * Double(scale)).rounded(.down))
            let y = Int(((107 - area.minY) * Double(scale)).rounded(.down))
            let ink = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            XCTAssertGreaterThan(ink.alphaComponent, 0.5, "the link is painted under the turned parent")
            XCTAssertLessThan(ink.redComponent, 0.5, "the link is not the item")
            XCTAssertLessThan(ink.blueComponent, 0.5, "the link is not the item")
        }
    }

    /// A square cap reaches sqrt2 half-widths past the end of the line, as gfx.
    func testSelectionPNGAreaTakesTheCapOfTheLink() throws {
        let data = try linkArea(selectionCapScene, "Frame")
        let area = data.1
        XCTAssertEqual(area.minX, 17.171572875253808, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 47.171572875253808, accuracy: 1e-9)
        XCTAssertEqual(area.width, 85.656854249492369, accuracy: 1e-9)
        XCTAssertEqual(area.height, 5.656854249492383, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        XCTAssertEqual(rep.pixelsWide, 86)
        XCTAssertEqual(rep.pixelsHigh, 6)
    }

    /// A round join stays one half-width from the corner; a miter would reach sqrt2.
    func testSelectionPNGAreaTakesTheJoinOfTheLink() throws {
        let data = try linkArea(selectionJoinScene, "Frame")
        let area = data.1
        XCTAssertEqual(area.minX, 33, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 13, accuracy: 1e-9)
        XCTAssertEqual(area.width, 74, accuracy: 1e-9)
        XCTAssertEqual(area.height, 39, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        XCTAssertEqual(rep.pixelsWide, 74)
        XCTAssertEqual(rep.pixelsHigh, 39)
    }

    /// The sharp corners of an elbow with a miter join take sqrt2 half-widths.
    func testSelectionPNGAreaTakesTheMiterOfAnElbow() throws {
        let data = try linkArea(selectionElbowScene, "Frame")
        let area = data.1
        XCTAssertEqual(area.minX, 27.171572875253808, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 22.171572875253808, accuracy: 1e-9)
        XCTAssertEqual(area.width, 75.656854249492369, accuracy: 1e-9)
        XCTAssertEqual(area.height, 85.656854249492369, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        XCTAssertEqual(rep.pixelsWide, 76)
        XCTAssertEqual(rep.pixelsHigh, 86)
    }

    /// The head of an arrow is part of the link bounds and of the picture.
    func testSelectionPNGAreaTakesTheArrowHead() throws {
        let data = try linkArea(selectionArrowScene, "Frame")
        let area = data.1
        XCTAssertEqual(area.minX, 18, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 45, accuracy: 1e-9)
        XCTAssertEqual(area.width, 84, accuracy: 1e-9)
        XCTAssertEqual(area.height, 10, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        XCTAssertEqual(rep.pixelsWide, 84)
        XCTAssertEqual(rep.pixelsHigh, 10)
        let head = try XCTUnwrap(rep.colorAt(x: 77, y: 5)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(head.alphaComponent, 0.5, "the arrow head is painted")
    }

    /// A solid link after a dashed one stays solid: the dash is not inherited.
    func testSelectionPNGPaintsASolidLinkAfterADashedOne() throws {
        let data = try linkPNG(selectionDashScene, "Frame", scale: 1)
        let area = data.1
        XCTAssertEqual(area.minX, 18, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 28, accuracy: 1e-9)
        XCTAssertEqual(area.width, 84, accuracy: 1e-9)
        XCTAssertEqual(area.height, 34, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        XCTAssertEqual(rep.pixelsWide, 84)
        XCTAssertEqual(rep.pixelsHigh, 34)
        // The solid link is at y 60; with the inherited dash its gaps would show along this row.
        let y = Int((60 - area.minY).rounded(.down))
        for x in 2...8 {
            let ink = try XCTUnwrap(rep.colorAt(x: x, y: y))
            XCTAssertGreaterThan(ink.alphaComponent, 0.5, "the solid link has a gap at x \(x)")
        }
    }

    /// Links of different parents keep the screen.links order: the later link is painted on top.
    func testSelectionPNGLinkZOrderFollowsTheScreen() throws {
        let data = try linkPNG(selectionZOrderScene, "P", scale: 1)
        let area = data.1
        XCTAssertEqual(area.minX, 16, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 6, accuracy: 1e-9)
        XCTAssertEqual(area.width, 88, accuracy: 1e-9)
        XCTAssertEqual(area.height, 8, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        let top = try XCTUnwrap(rep.colorAt(x: 44, y: 4)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(top.blueComponent, 0.5, "the later link is on top")
        XCTAssertLessThan(top.redComponent, 0.5, "the earlier link is under it")
    }

    /// A link takes the clip and the opacity of its parent chain.
    func testSelectionPNGLinkTakesTheClipAndOpacityOfItsParent() throws {
        let data = try linkPNG(selectionLinkClipScene, "P", scale: 1)
        let area = data.1
        XCTAssertEqual(area.minX, 100, accuracy: 1e-9)
        XCTAssertEqual(area.minY, 100, accuracy: 1e-9)
        XCTAssertEqual(area.width, 60, accuracy: 1e-9, "the link is cut by the clip of the parent")
        XCTAssertEqual(area.height, 10, accuracy: 1e-9)
        let rep = try bitmap(data.0)
        let ink = try XCTUnwrap(rep.colorAt(x: 30, y: 5))
        XCTAssertEqual(ink.alphaComponent, 0.5, accuracy: 0.05, "the link takes the parent opacity")
    }

    /// The area and the PNG of one link fixture; the selection is the named item.
    private func linkArea(_ source: String, _ name: String) throws -> (URL, CGRect) {
        try linkPNG(source, name, scale: 1)
    }

    private func linkPNG(_ source: String, _ name: String, scale: Int) throws -> (URL, CGRect) {
        let root = try workspace()
        let url = root.appendingPathComponent("selection-link-\(name)-\(scale).tenn")
        try source.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        let itemPath = try XCTUnwrap(path(in: canvas) { $0.src?.name == name })
        canvas.select(itemPath)
        let item = try XCTUnwrap(canvas.placed(at: itemPath))
        let area = screen.drawnBounds(of: item)
        let png = root.appendingPathComponent("selection-link-\(name)-\(scale).png")
        XCTAssertTrue(SceneExport(document: document, canvas: canvas).exportSelectionPNG(to: png, scale: scale))
        return (png, area)
    }

    func testWholeScreenIsExportedWhenNothingIsSelected() throws {
        let (document, canvas, root) = try libraryScreen()
        let screen = try XCTUnwrap(canvas.screen)
        XCTAssertNil(canvas.selection)

        let exporter = SceneExport(document: document, canvas: canvas)
        XCTAssertEqual(exporter.selectionFileName, "Inbox.png")

        let url = root.appendingPathComponent("screen.png")
        XCTAssertTrue(exporter.exportSelectionPNG(to: url, scale: 1))
        let rep = try bitmap(url)
        XCTAssertEqual(rep.pixelsWide, Int(ceil(screen.w)))
        XCTAssertEqual(rep.pixelsHigh, Int(ceil(screen.h)))
        XCTAssertGreaterThan(rep.pixelsWide * rep.pixelsHigh, 0)
        XCTAssertTrue(hasVisiblePixels(rep))
    }

    // MARK: - Pages

    /// Two elements, one nested in the other: the scene engine draws them, so the document needs a scene.
    private let nestedScene = """
        element "A" {
            item frame {
                auto-layout column
                width 40
                height 30
                item red {
                    width 40
                    height 30
                    color #ff0000
                }
            }
            element "B" {
                item frame {
                    auto-layout column
                    width 20
                    height 20
                    item green {
                        width 20
                        height 20
                        color #00ff00
                    }
                }
                element "C" {
                    item frame { auto-layout column; width 10; height 10; color #0000ff }
                }
            }
        }
        element "Other" {
            item frame { auto-layout column; width 15; height 15; color #ff0000 }
        }
        """

    private let classicTwoElements = """
        element "A" {
            item alpha {
                pos 10 20
                color red
            }
            element "Child" {
                item nested { pos 20 30 }
            }
        }
        element "B" {
            item beta {
                pos 10 20
            }
        }
        """

    private func document(_ text: String, in root: URL) throws -> Document {
        let url = root.appendingPathComponent("pages.tenn")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return try openTestDocument(url)
    }

    func testPagesPNGWritesOneFilePerSceneElement() throws {
        let root = try workspace()
        let document = try document(nestedScene, in: root)
        XCTAssertNotNil(document.sceneTree, "the fixture is a scene")

        let out = root.appendingPathComponent("png", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let current = try XCTUnwrap(document.store?.model.elements.first?.elements.first)
        let result = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPNG(to: out)

        XCTAssertEqual(result.total, 2)
        XCTAssertEqual(result.written, 2)
        XCTAssertTrue(result.skipped.isEmpty, "skipped: \(result.skipped)")
        for name in ["01-B.png", "02-C.png"] {
            let rep = try bitmap(out.appendingPathComponent(name))
            XCTAssertGreaterThan(rep.pixelsWide, 0, name)
            XCTAssertGreaterThan(rep.pixelsHigh, 0, name)
            XCTAssertTrue(hasVisiblePixels(rep), name)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), ["01-B.png", "02-C.png"])
    }

    func testPagesPDFHasOnePagePerSceneElement() throws {
        let root = try workspace()
        let document = try document(nestedScene, in: root)
        let url = root.appendingPathComponent("pages.pdf")

        let current = try XCTUnwrap(document.store?.model.elements.first?.elements.first)
        let result = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPDF(to: url)
        XCTAssertEqual(result.written, 2)
        XCTAssertTrue(result.skipped.isEmpty, "skipped: \(result.skipped)")

        let pdf = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 2)
        // Each page is the content of its element with the canvas padding: B is 20x20, C is 10x10.
        let first = try XCTUnwrap(pdf.page(at: 1)).getBoxRect(.mediaBox)
        XCTAssertEqual(first.width, 50)
        XCTAssertEqual(first.height, 50)
        let second = try XCTUnwrap(pdf.page(at: 2)).getBoxRect(.mediaBox)
        XCTAssertEqual(second.width, 40)
        XCTAssertEqual(second.height, 40)
    }

    func testClassicPagesAreWrittenOnePerElement() throws {
        let root = try workspace()
        let document = try document(classicTwoElements, in: root)
        XCTAssertNil(document.sceneTree, "a diagram with plain items is classic")

        let out = root.appendingPathComponent("png", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let current = try XCTUnwrap(document.store?.model.elements.first)
        let result = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPNG(to: out)

        XCTAssertEqual(result.total, 2)
        XCTAssertEqual(result.written, 2)
        XCTAssertTrue(result.skipped.isEmpty, "skipped: \(result.skipped)")
        for name in ["01-A.png", "02-Child.png"] {
            let rep = try bitmap(out.appendingPathComponent(name))
            XCTAssertGreaterThan(rep.pixelsWide, 0, name)
            XCTAssertGreaterThan(rep.pixelsHigh, 0, name)
            XCTAssertTrue(hasVisiblePixels(rep), name)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), ["01-A.png", "02-Child.png"])
        let pdfURL = root.appendingPathComponent("classic.pdf")
        let pdfResult = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPDF(to: pdfURL)
        XCTAssertEqual(pdfResult.total, result.total)
        XCTAssertEqual(pdfResult.written, result.written)
        XCTAssertEqual(try XCTUnwrap(CGPDFDocument(pdfURL as CFURL)).numberOfPages, 2)
    }

    func testPagesRootAndClassicPDFUseTheSameSelection() throws {
        for fixture in [nestedScene, classicTwoElements] {
            let root = try workspace()
            let document = try document(fixture, in: root)
            let model = try XCTUnwrap(document.store?.model)
            let source = try Data(contentsOf: XCTUnwrap(document.fileURL))
            let undo = document.undoManager?.canUndo
            let out = root.appendingPathComponent("png", isDirectory: true)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let exporter = SceneExport(document: document, canvas: nil, currentElement: model)
            let png = exporter.exportPagesPNG(to: out)
            let pdf = exporter.exportPagesPDF(to: root.appendingPathComponent("pages.pdf"))
            XCTAssertEqual(png.total, fixture == nestedScene ? 5 : 4)
            XCTAssertEqual(png.total, pdf.total)
            XCTAssertEqual(png.skipped, pdf.skipped)
            XCTAssertEqual(png.written, pdf.written)
            XCTAssertEqual(png.skipped.first, "Root")
            XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("02-A.png").path))
            XCTAssertEqual(try Data(contentsOf: XCTUnwrap(document.fileURL)), source)
            XCTAssertEqual(document.undoManager?.canUndo, undo)
            XCTAssertFalse(document.isDocumentEdited)
        }
    }

    // MARK: - Report

    /// The four rules of go/app's reportPages: no page, a skip, every page, a failed write.
    func testPagesReportFollowsTheGoRules() {
        var pages = SceneExport.Pages()
        pages.total = 3
        XCTAssertEqual(
            pages.report(title: "Export pages as PNG", dest: "/tmp/pages"),
            .failure(title: "Export pages as PNG", text: "No pages written to /tmp/pages"))

        pages.written = 2
        pages.skipped = ["B", "C"]
        XCTAssertEqual(
            pages.report(title: "Export pages as PNG", dest: "/tmp/pages"),
            .note("2 of 3 pages written to /tmp/pages, skipped: B, C"))

        pages.written = 3
        pages.skipped = []
        XCTAssertNil(pages.report(title: "Export pages as PNG", dest: "/tmp/pages"))

        // The write error comes before the empty count: this case is the one a swap would break.
        pages.written = 0
        pages.skipped = []
        pages.error = "cannot write pages.pdf: no such file"
        XCTAssertEqual(
            pages.report(title: "Export pages as PNG", dest: "/tmp/pages"),
            .failure(title: "Export failed", text: "cannot write pages.pdf: no such file"))
    }

    func testPagesWithNothingWrittenWriteNoPDF() throws {
        let root = try workspace()
        let document = try document(nestedScene, in: root)
        let url = root.appendingPathComponent("pages.pdf")
        let result = SceneExport(document: document, canvas: nil, currentElement: nil).exportPagesPDF(to: url)

        XCTAssertEqual(result.written, 0)
        XCTAssertNil(result.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "an empty PDF is not an export")
        XCTAssertEqual(
            result.report(title: "Export pages as PDF", dest: url.path),
            .failure(title: "Export pages as PDF", text: "No pages written to \(url.path)"))
    }

    func testPagesPDFWriteErrorIsAFailureAndWritesNoFile() throws {
        let root = try workspace()
        let document = try document(nestedScene, in: root)
        let current = try XCTUnwrap(document.store?.model.elements.first?.elements.first)
        let url = root.appendingPathComponent("missing/pages.pdf")
        let result = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPDF(to: url)

        let error = try XCTUnwrap(result.error, "a missing folder must fail the write")
        XCTAssertEqual(result.written, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(
            result.report(title: "Export pages as PDF", dest: url.path),
            .failure(title: "Export failed", text: error))
    }

    func testPagesPNGWriteErrorIsSkippedNotAnError() throws {
        let root = try workspace()
        let document = try document(nestedScene, in: root)
        let out = root.appendingPathComponent("png", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        // A folder where the second page's file goes: that write fails, the page is skipped.
        try FileManager.default.createDirectory(
            at: out.appendingPathComponent("02-C.png"), withIntermediateDirectories: true)
        let current = try XCTUnwrap(document.store?.model.elements.first?.elements.first)
        let result = SceneExport(document: document, canvas: nil, currentElement: current).exportPagesPNG(to: out)

        XCTAssertEqual(result.written, 1)
        XCTAssertEqual(result.skipped, ["C"])
        XCTAssertNil(result.error)
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("01-B.png").path))
    }

    // MARK: - Names

    func testPageNamesFollowTheGoRules() {
        XCTAssertEqual(SceneExport.pageName("Design team: A/B"), "Design_team__A_B")
        XCTAssertEqual(SceneExport.pageName(" .hidden. "), "hidden")
        XCTAssertEqual(SceneExport.pageName("   "), "Untitled")
        XCTAssertEqual(SceneExport.pageFileName(1, 12, "x", ".png"), "01-x.png")
        XCTAssertEqual(SceneExport.pageFileName(1, 100, "x", ".png"), "001-x.png")
        XCTAssertEqual(SceneExport.selectionFileName("Selection"), "Selection.png")
        XCTAssertEqual(SceneExport.selectionFileName("a/b:c"), "a_b_c.png")
        XCTAssertEqual(SceneExport.selectionFileName(" . "), "Untitled.png")
        XCTAssertEqual(SceneExport.svgFileName("Inbox"), "Inbox.svg")
        XCTAssertEqual(SceneExport.clampScale(0), SceneExport.defaultScale)
        XCTAssertEqual(SceneExport.clampScale(-1), SceneExport.minScale)
        XCTAssertEqual(SceneExport.clampScale(9), SceneExport.maxScale)
    }

    // MARK: - SVG

    /// The width and height of the document root, the first attributes of the svg tag.
    private func dimensions(_ svg: String) throws -> (width: Double, height: Double) {
        func value(_ name: String) throws -> Double {
            let range = try XCTUnwrap(svg.range(of: "\(name)=\""), "no \(name) in \(svg.prefix(160))")
            let rest = svg[range.upperBound...]
            let end = try XCTUnwrap(rest.firstIndex(of: "\""), "unterminated \(name)")
            return try XCTUnwrap(Double(rest[..<end]), "\(name) is not a number")
        }
        return (try value("width"), try value("height"))
    }

    func testSceneSVGIsWellFormedAndDrawsTheScreen() throws {
        let (_, canvas, _) = try libraryScreen()
        let screen = try XCTUnwrap(canvas.screen)

        let svg = SceneSVG.document(screen)
        let parser = XMLParser(data: Data(svg.utf8))
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "the SVG must parse")
        let size = try dimensions(svg)
        XCTAssertEqual(size.width, ceil(screen.w))
        XCTAssertEqual(size.height, ceil(screen.h))
        XCTAssertTrue(svg.contains("<rect") || svg.contains("<path"), "the screen has boxes")
        XCTAssertTrue(svg.contains("<text"), "the screen has titles")
        XCTAssertTrue(svg.contains("Invites"), "a title of the Inbox screen is in the document")
    }

    func testButtonIconIsDrawnAsAPath() throws {
        let root = try workspace()
        let url = try copy("web/fixtures/scene/button-styles.tenn", to: root)
        let (_, canvas) = try scene(url)
        let screen = try XCTUnwrap(canvas.screen)
        XCTAssertEqual(screen.name, "Button")

        let svg = SceneSVG.document(screen)
        XCTAssertTrue(svg.contains("<path"), "the button and its icon are paths")
        XCTAssertTrue(svg.contains("M8 3v10M3 8h10"), "the icon path of the fixture is written")
        XCTAssertTrue(svg.contains("fill=\"rgb("), "the button is filled")
        XCTAssertTrue(svg.contains("<text"), "the label of the button is drawn")
    }

    func testRelativeArcPathIsWrittenAsItIs() throws {
        let root = try workspace()
        let document = try document(
            """
            element "Arc" {
                item frame {
                    auto-layout column
                    item curve {
                        width 24
                        height 24
                        path "M2 2a8 8 0 1 0 16 0"
                        border-color #000000
                    }
                }
            }
            """, in: root)
        let tree = try XCTUnwrap(document.sceneTree)
        let node = try XCTUnwrap(tree.main?.elems.first)
        let screen = try XCTUnwrap(tree.buildElement(node, measurer: Scene.TextMeasurer(), eval: sceneEvalVars))

        let svg = SceneSVG.document(screen)
        XCTAssertTrue(svg.contains("a8 8 0 1 0"), "the relative arc is kept in the path")
        let parser = XMLParser(data: Data(svg.utf8))
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "the SVG must parse")
    }

    func testSVGEscapesTheTitle() throws {
        let root = try workspace()
        let document = try document(
            """
            element "Esc" {
                item frame {
                    auto-layout column
                    item t { width 220; height 40; title "A <&\\" B"; font-size 16 }
                }
            }
            """, in: root)
        let tree = try XCTUnwrap(document.sceneTree)
        let node = try XCTUnwrap(tree.main?.elems.first)
        let screen = try XCTUnwrap(tree.buildElement(node, measurer: Scene.TextMeasurer(), eval: sceneEvalVars))

        let svg = SceneSVG.document(screen)
        XCTAssertTrue(svg.contains("A &lt;&amp;&quot; B"), "the title is escaped")
        XCTAssertFalse(svg.contains("A <&\" B"), "the raw title is not in the document")
        let parser = XMLParser(data: Data(svg.utf8))
        XCTAssertTrue(parser.parse(), parser.parserError?.localizedDescription ?? "the SVG must parse")
    }

    func testExportSVGWritesTheElementFile() throws {
        let (document, canvas, root) = try libraryScreen()
        let exporter = SceneExport(document: document, canvas: canvas)
        XCTAssertEqual(exporter.svgFileName, "Inbox.svg")

        let name = try XCTUnwrap(exporter.svgFileName)
        let url = root.appendingPathComponent(name)
        try exporter.exportSVG(to: url)
        let svg = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(svg.hasPrefix("<svg"), "the written file is an SVG document")
        XCTAssertTrue(svg.contains("xmlns=\"http://www.w3.org/2000/svg\""))
        XCTAssertGreaterThan(svg.utf8.count, 0)
    }

    /// A classic element of a mixed file exports through the same classic values the canvas draws.
    func testSVGOfAMixedClassicElementReadsTheModelValue() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("mixed.tenn")
        try """
        element "Classic" {
            item "A" { pos 0 0; value 41; title "value ${value}" }
        }

        element "Screen" { item "Root" { item "Child" { title "c" } } }
        """.write(to: url, atomically: true, encoding: .utf8)
        let (document, canvas) = try scene(url)
        XCTAssertEqual(canvas.screen?.classic, true)

        let out = root.appendingPathComponent("classic.svg")
        try SceneExport(document: document, canvas: canvas).exportSVG(to: out)
        let svg = try String(contentsOf: out, encoding: .utf8)
        XCTAssertTrue(svg.contains("value 41"), "the SVG carries the classic value")
    }

    func testExportSVGRefusesAClassicDocument() throws {
        let root = try workspace()
        let document = try document(classicTwoElements, in: root)
        let exporter = SceneExport(document: document, canvas: nil)
        XCTAssertNil(exporter.svgFileName)
        XCTAssertThrowsError(try exporter.exportSVG(to: root.appendingPathComponent("classic.svg")))
    }

    /// The root size of the SVG go/cmd/tenn-render writes for the fixture: gfx and this writer lay out the
    /// markup differently, so only the document size is comparable.
    private func goDimensions(fixture: String, element: String) throws -> (width: Double, height: Double) {
        let bin = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenn-render-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: bin) }

        let candidates = ["/opt/homebrew/bin/go", "/usr/local/go/bin/go", "/usr/local/bin/go", "/usr/bin/go"]
        guard let go = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw XCTSkip("the Go toolchain is not installed")
        }
        let build = Process()
        build.executableURL = URL(fileURLWithPath: go)
        build.arguments = ["build", "-o", bin.path, "./cmd/tenn-render"]
        build.currentDirectoryURL = repo.appendingPathComponent("go")
        do {
            try build.run()
        } catch {
            throw XCTSkip("the Go toolchain is not available: \(error.localizedDescription)")
        }
        build.waitUntilExit()
        guard build.terminationStatus == 0 else {
            XCTFail("go build ./cmd/tenn-render failed with \(build.terminationStatus)")
            throw XCTSkip("the renderer is not built")
        }

        let render = Process()
        render.executableURL = bin
        render.arguments = [
            "-root", repo.appendingPathComponent("web/fixtures/scene").path, fixture, element,
        ]
        let pipe = Pipe()
        render.standardOutput = pipe
        render.standardError = Pipe()
        do {
            try render.run()
        } catch {
            throw XCTSkip("the renderer cannot start: \(error.localizedDescription)")
        }
        render.waitUntilExit()
        guard render.terminationStatus == 0 else {
            XCTFail("tenn-render \(fixture) \(element) failed with \(render.terminationStatus)")
            throw XCTSkip("the fixture is not rendered")
        }
        let svg = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return try dimensions(svg)
    }

    func testSVGDimensionsMatchTheGoRenderer() throws {
        let (_, canvas, _) = try libraryScreen()
        let screen = try XCTUnwrap(canvas.screen)
        let ours = try dimensions(SceneSVG.document(screen))
        let go = try goDimensions(fixture: "library-screen.tenn", element: "Inbox")

        XCTAssertEqual(
            ours.width, go.width, "width: Go writes \(go.width), Swift writes \(ours.width)")
        XCTAssertEqual(
            ours.height, go.height, "height: Go writes \(go.height), Swift writes \(ours.height)")
    }

}
