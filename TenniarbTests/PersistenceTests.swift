//
//  TenniarbTests.swift
//  TenniarbTests
//
//  Created by Andrey Sobolev on 25/06/2017.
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

import Tenn
import XCTest

@testable import Tenniarb

class PersistenceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
        super.tearDown()
    }

    func saveModelTest() {
        let ef = TestElementFactory.createModel()

        let storedValue = ef.toTennStr()
        Swift.print(storedValue)

        let parser = TennParser()
        let node = parser.parse(storedValue)

        XCTAssertTrue(!parser.errors.hasErrors())

        _ = ElementModel.parseTenn(node: node)
    }

    func testSaveEmptyModel() {
        let model = ElementModel()

        let storedValue = model.toTennStr()
        Swift.print(storedValue)
        XCTAssertEqual("", storedValue)

        let parser = TennParser()
        let node = parser.parse(storedValue)

        XCTAssertTrue(!parser.errors.hasErrors())

        let model2 = ElementModel.parseTenn(node: node)
        XCTAssertNotNil(model2)
        XCTAssertEqual(model.name, model2.name)
    }
    func testSaveOneElement() {
        let model = ElementModel()

        model.add(Element(name: "Item1"))

        let storedValue = model.toTennStr()
        XCTAssertEqual("element \"Item1\" {\n}", storedValue)
        Swift.print(storedValue)

        let parser = TennParser()
        let node = parser.parse(storedValue)

        XCTAssertTrue(!parser.errors.hasErrors())

        let model2 = ElementModel.parseTenn(node: node)
        XCTAssertNotNil(model2)
        XCTAssertEqual(model.name, model2.name)
    }
    func testSaveTwoElementWithPos() {
        let model = ElementModel()

        let diagram = Element(name: "Diagram 1")
        _ = model.add(makeItem: diagram)

        let originalItem1 = diagram.add(get: DiagramItem(kind: .Item, name: "Demo element 1"))

        originalItem1.x = 10.5
        originalItem1.y = 30

        diagram.add(DiagramItem(kind: .Item, name: "Demo element 2"))

        let storedValue = model.toTennStr()
        XCTAssertEqual(
            "element \"Diagram 1\" {\n    item \"Demo element 1\" {\n        pos 10.5 30.0\n    }\n    item \"Demo element 2\"\n}",
            storedValue)
        Swift.print(storedValue)

        let parser = TennParser()
        let node = parser.parse(storedValue)

        XCTAssertTrue(!parser.errors.hasErrors())

        let model2 = ElementModel.parseTenn(node: node)
        XCTAssertNotNil(model2)
        XCTAssertEqual(model.name, model2.name)

        XCTAssertEqual(model2.count, 1)

        let diagramL = model2.elements[0]
        XCTAssertEqual(diagramL.itemCount, 2)
        let item0 = diagramL.items[0]
        let item1 = diagramL.items[1]
        XCTAssertEqual("Demo element 1", item0.name)

        XCTAssertEqual(10.5, item0.x)
        XCTAssertEqual(30, item0.y)
        XCTAssertEqual("Demo element 2", item1.name)

        XCTAssertEqual(0, item1.x)
        XCTAssertEqual(0, item1.y)
    }

    func testSaveLinks() {
        let model = ElementModel()

        let diagram = Element(name: "Diagram 1")
        _ = model.add(makeItem: diagram)

        let originalItem1 = diagram.add(get: DiagramItem(kind: .Item, name: "Demo element 1"))
        let originalItem2 = diagram.add(get: DiagramItem(kind: .Item, name: "Demo element 2"))

        diagram.add(source: originalItem1, target: originalItem2)

        let storedValue = model.toTennStr()
        XCTAssertEqual(
            "element \"Diagram 1\" {\n    item \"Demo element 1\"\n    item \"Demo element 2\"\n    link \"Demo element 1\" \"Demo element 2\"\n}",
            storedValue)
        Swift.print(storedValue)

        let parser = TennParser()
        let node = parser.parse(storedValue)

        XCTAssertTrue(!parser.errors.hasErrors())

        let model2 = ElementModel.parseTenn(node: node)
        XCTAssertNotNil(model2)
        XCTAssertEqual(model.name, model2.name)

        XCTAssertEqual(model2.count, 1)

        let diagramL = model2.elements[0]
        XCTAssertEqual(diagramL.itemCount, 3)
        let item0 = diagramL.items[0]
        let item1 = diagramL.items[1]
        //        let linkItem = diagramL.items[2]

        XCTAssertEqual("Demo element 1", item0.name)
        XCTAssertEqual("Demo element 2", item1.name)
    }

    private func load(_ text: String) -> ElementModel {
        let parser = TennParser()
        let node = parser.parse(text)
        XCTAssertFalse(parser.errors.hasErrors())
        return ElementModel.parseTenn(node: node)
    }

    func testItemDescriptionSurvivesSave() {
        let model = load("element \"D\" {\n    item \"A\" {\n        description \"hello\"\n        pos 1 2\n    }\n}")
        XCTAssertEqual("hello", model.elements[0].items[0].description)

        let saved = model.toTennStr()
        XCTAssertEqual("element \"D\" {\n    item \"A\" {\n        description \"hello\"\n        pos 1.0 2.0\n    }\n}", saved)
        XCTAssertEqual("hello", load(saved).elements[0].items[0].description)
    }

    func testRootPropertiesSurviveSave() {
        let model = load("zoom 2\nelement \"D\" {\n}\nstray")
        XCTAssertEqual(2, model.properties.count)

        let saved = model.toTennStr()
        XCTAssertEqual("zoom 2\nstray\nelement \"D\" {\n}", saved)
        let again = load(saved)
        XCTAssertEqual(2, again.properties.count)
        XCTAssertEqual(1, again.elements.count)
        XCTAssertEqual(saved, again.toTennStr())
    }

    func testUnresolvedLinkSurvivesSave() {
        let text = [
            "element \"D\" {",
            "    item \"A\"",
            "    item \"A\"",
            "    link \"A\" \"Missing\"",
            "    link \"A\" \"A\" {",
            "        target-index 7",
            "    }",
            "    link \"A\" \"A\" {",
            "        target-index 1",
            "    }",
            "}",
        ].joined(separator: "\n")
        let diagram = load(text).elements[0]
        XCTAssertEqual(3, diagram.items.count)  // two items + the resolved link
        XCTAssertEqual(2, diagram.properties.count)

        let saved = load(text).toTennStr()
        XCTAssertTrue(saved.contains("link \"A\" \"Missing\""))
        XCTAssertTrue(saved.contains("target-index 7"))
        XCTAssertTrue(saved.contains("target-index 1"))
        XCTAssertEqual(saved, load(saved).toTennStr())
    }

}

/// An open document follows its file when another program changes it, as go/app's 500 ms poll.
@MainActor
final class ExternalChangeTests: SceneDocumentTestCase {

    private let scene = "element A { item B { auto-layout row } }\n"

    private func workspace(_ files: [String: String] = [:]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tenniarb-external-change-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, text) in files {
            try Data(text.utf8).write(to: root.appendingPathComponent(path))
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    /// Writes data as another program would, a minute ahead: the stamp differs even when the size does not.
    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
    }

    func testAnUneditedDocumentFollowsTheFile() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        XCTAssertEqual(document.sceneText, scene)

        let next = "element A { item B { auto-layout column } }\n"
        try write(Data(next.utf8), to: url)
        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, next)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// Replaces the first needle in the text of the document, as an edit of the window does.
    private func edit(
        _ document: Document, _ needle: String, _ replacement: String, in file: String = "a.tenn"
    ) throws {
        let text = try XCTUnwrap(document.sceneText)
        let range = try XCTUnwrap(text.range(of: needle))
        let start = text.utf8.distance(from: text.startIndex, to: range.lowerBound)
        try document.applySceneEdit(
            Scene.TextEdit(start: start, end: start + needle.utf8.count, new: replacement), in: file)
    }

    /// An edited document is asked before its text is dropped, as go/app's poll; Keeping leaves the file
    /// alone and asks about the version once.
    func testAnEditedDocumentIsAskedAboutAChangeOnDisk() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        let external = "element Z { item Y { auto-layout row } }\n"
        try write(Data(external.utf8), to: url)
        document.pollExternalChanges()
        document.pollExternalChanges()

        XCTAssertEqual(
            asked,
            [
                DiskQuestion(
                    title: "File changed on disk",
                    text: "\"a.tenn\" was changed by another program. Discard your unsaved changes and reload it?")
            ])
        XCTAssertEqual(document.sceneText, edited)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.conflictOnDisk)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external, "the file on disk is left alone")

        try edit(document, "column", "stack")
        XCTAssertTrue(document.conflictOnDisk, "an edit of the user does not clear the conflict")
        XCTAssertTrue(document.diskChanged())

        asked.removeAll()
        let next = "element Q { item R { auto-layout row } }\n"
        try write(Data(next.utf8), to: url)
        document.pollExternalChanges()

        XCTAssertEqual(asked.count, 1, "the next version is asked about again")
    }

    /// Discard reads the file, as go/app's reload: the conflict is over and the document is clean.
    func testDiscardingTheEditsReadsTheFile() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        document.confirmDiskQuestion = { _ in true }

        let next = "element Z { item Y { auto-layout column } }\n"
        try write(Data(next.utf8), to: url)
        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, next)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertFalse(document.conflictOnDisk)
    }

    /// The decision of go/app's DecideReload and the wording of its questions.
    func testThePollAndReloadDecisions() {
        XCTAssertEqual(DiskQuestion.poll(edited: false, name: "a.tenn"), .read)
        XCTAssertEqual(
            DiskQuestion.poll(edited: true, name: "a.tenn"),
            .ask(
                DiskQuestion(
                    title: "File changed on disk",
                    text: "\"a.tenn\" was changed by another program. Discard your unsaved changes and reload it?")))
        XCTAssertEqual(DiskQuestion.command(edited: false), .read)
        XCTAssertEqual(
            DiskQuestion.command(edited: true),
            .ask(DiskQuestion(title: "Reload", text: "Discard your unsaved changes and reload the file?")))
        XCTAssertEqual(
            DiskQuestion.overwrite(name: "a.tenn"),
            DiskQuestion(
                title: "File changed on disk",
                text: "\"a.tenn\" was changed by another program. Overwrite it with your version?"))
    }

    /// go/app's diskChanged: the stamp of the last read, and the conflict, decide whether Save asks.
    func testSaveAsksOnlyWhenTheFileOnDiskDiffers() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)

        XCTAssertFalse(document.diskChanged(), "the file the document read is its own")

        try write(Data("element Z { }\n".utf8), to: url)
        XCTAssertTrue(document.diskChanged())
    }

    /// go/app's autosaveNow leaves a file another program changed alone: no autosave writes over it, and
    /// the skipped write does not read as a finished one, so a close still asks.
    func testAnAutosaveWritesNothingOverAConflictOnDisk() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        document.confirmDiskQuestion = { _ in false }

        let external = "element Z { item Y { auto-layout row } }\n"
        try write(Data(external.utf8), to: url)
        document.pollExternalChanges()
        XCTAssertTrue(document.conflictOnDisk)
        XCTAssertTrue(document.hasUnautosavedChanges)

        var error: Error?
        document.save(to: url, ofType: "tenn", for: .autosaveInPlaceOperation) { error = $0 }

        XCTAssertNotNil(error, "a skipped autosave is a cancellation, not a save")
        XCTAssertEqual((error as NSError?)?.domain, NSCocoaErrorDomain)
        XCTAssertEqual((error as NSError?)?.code, NSUserCancelledError)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.conflictOnDisk)
        XCTAssertTrue(document.hasUnautosavedChanges, "a close has to ask again")

        var implicitError: Error?
        document.autosave(withImplicitCancellability: true) { implicitError = $0 }

        XCTAssertNotNil(implicitError, "a periodic autosave is cancelled too, and silently")
        XCTAssertTrue(document.hasUnautosavedChanges)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external)

        var closeError: Error?
        document.autosave(withImplicitCancellability: false) { closeError = $0 }

        XCTAssertNotNil(closeError, "a close that refuses to overwrite stays open")
        XCTAssertTrue(document.hasUnautosavedChanges)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external)
    }

    /// go/app's save: an agreed overwrite writes the text, clears the conflict and leaves nothing unsaved.
    func testASaveOverAConflictWritesWhenTheUserAgrees() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)
        document.confirmDiskQuestion = { _ in false }

        try write(Data("element Z { item Y { auto-layout row } }\n".utf8), to: url)
        document.pollExternalChanges()
        XCTAssertTrue(document.conflictOnDisk)

        document.confirmDiskQuestion = { _ in true }
        let saved = expectation(description: "the save writes")
        var error: Error?
        document.save(to: url, ofType: "tenn", for: .saveOperation) { saveError in
            error = saveError
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)

        XCTAssertNil(error)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), edited)
        XCTAssertFalse(document.conflictOnDisk)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertFalse(document.hasUnautosavedChanges)
    }

    /// A close's own save carries the user's yes into the write that follows: one question, the file
    /// written, the conflict over, and a Save after it asks nothing.
    func testACloseSaveOverAConflictAsksOnceAndWrites() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)
        document.confirmDiskQuestion = { _ in false }

        try write(Data("element Z { item Y { auto-layout row } }\n".utf8), to: url)
        document.pollExternalChanges()
        XCTAssertTrue(document.conflictOnDisk)

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return true
        }
        let saved = expectation(description: "the close save writes")
        var error: Error?
        document.autosave(withImplicitCancellability: false) { saveError in
            error = saveError
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)

        XCTAssertNil(error)
        XCTAssertEqual(asked.count, 1, "the yes covers the save that follows")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), edited)
        XCTAssertFalse(document.conflictOnDisk)

        asked.removeAll()
        let again = expectation(description: "the save after it writes")
        document.save(to: url, ofType: "tenn", for: .saveOperation) { _ in again.fulfill() }
        wait(for: [again], timeout: 5)

        XCTAssertTrue(asked.isEmpty, "the accepted file is not asked about again")
    }

    /// Save As writes another file, as go/app's saveAs: another program's version of the old one is not
    /// this save's business.
    func testSaveAsDoesNotAskAboutAChangeOnDisk() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)
        document.confirmDiskQuestion = { _ in false }

        try write(Data("element Z { item Y { auto-layout row } }\n".utf8), to: url)
        document.pollExternalChanges()

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        let other = root.appendingPathComponent("b.tenn")
        let saved = expectation(description: "the save-as writes")
        var error: Error?
        document.save(to: other, ofType: "tenn", for: .saveAsOperation) { saveError in
            error = saveError
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)

        XCTAssertNil(error)
        XCTAssertTrue(asked.isEmpty, "Save As asks nothing about the old file")
        XCTAssertEqual(try String(contentsOf: other, encoding: .utf8), edited)
    }

    /// An undo back to the text of the last read or save leaves nothing unsaved, as go/app's tracker.
    func testUndoBackToTheSavedTextIsClean() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        XCTAssertFalse(document.hasUnautosavedChanges)

        try edit(document, "row", "column")
        XCTAssertTrue(document.hasUnautosavedChanges)

        document.undoManager?.undo()

        XCTAssertEqual(document.sceneText, scene)
        XCTAssertFalse(document.hasUnautosavedChanges)
    }

    /// A version that does not load stays on disk: the text, the undo and the conflict keep, the error is
    /// shown, and the same version is not asked about again.
    func testAReloadOfABrokenVersionChangesNothing() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return true
        }

        let broken = "element A {\n"
        try write(Data(broken.utf8), to: url)
        document.reloadDocument(nil)

        XCTAssertTrue(asked.isEmpty, "a clean document is not asked")
        XCTAssertEqual(document.sceneText, scene)
        XCTAssertFalse(document.loadMessage?.isEmpty ?? true, "the window says why it did not read")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)
        XCTAssertTrue(document.diskChanged(), "the broken version is asked about, not accepted")
        document.pollExternalChanges()
        XCTAssertTrue(asked.isEmpty, "the broken version is handled, not asked about again")

        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        try write(Data("element Z { item Y { auto-layout row } }\n".utf8), to: url)
        document.pollExternalChanges()
        XCTAssertTrue(document.conflictOnDisk)

        asked.removeAll()
        document.confirmDiskQuestion = {
            asked.append($0)
            return true
        }
        try write(Data(broken.utf8), to: url)
        document.reloadDocument(nil)

        XCTAssertEqual(asked.map(\.title), ["Reload"], "a broken version is asked about once")
        XCTAssertEqual(document.sceneText, edited)
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.conflictOnDisk, "a broken version does not clear the conflict")
        XCTAssertTrue(document.undoManager?.canUndo ?? false, "the undo of the edits stays")
        XCTAssertFalse(document.loadMessage?.isEmpty ?? true)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)
        XCTAssertTrue(document.diskChanged(), "a rejected version is not accepted")
        XCTAssertTrue(document.conflictOnDisk)

        asked.removeAll()
        document.pollExternalChanges()
        XCTAssertTrue(asked.isEmpty, "the version already refused is not asked about again")
    }

    /// A broken version is asked about but not accepted: an autosave writes nothing, and a save asks
    /// before it overwrites the file, as go/app's save.
    func testASaveAfterABrokenReloadAsksAndWrites() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        let broken = "element A {\n"
        try write(Data(broken.utf8), to: url)
        document.reloadDocument(nil)
        XCTAssertTrue(document.diskChanged(), "the broken version is not accepted")

        try edit(document, "row", "column")
        let edited = try XCTUnwrap(document.sceneText)

        var autosaveError: Error?
        document.autosave(withImplicitCancellability: true) { autosaveError = $0 }

        XCTAssertNotNil(autosaveError, "an autosave leaves the broken file alone")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        var error: Error?
        document.save(to: url, ofType: "tenn", for: .saveOperation) { error = $0 }

        XCTAssertNotNil(error, "a refused save writes nothing")
        XCTAssertEqual(
            asked,
            [
                DiskQuestion(
                    title: "File changed on disk",
                    text: "\"a.tenn\" was changed by another program. Overwrite it with your version?")
            ])
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)
        XCTAssertTrue(document.diskChanged())

        document.confirmDiskQuestion = { _ in true }
        let saved = expectation(description: "the agreed save writes")
        document.save(to: url, ofType: "tenn", for: .saveOperation) { saveError in
            error = saveError
            saved.fulfill()
        }
        wait(for: [saved], timeout: 5)

        XCTAssertNil(error)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), edited)
        XCTAssertFalse(document.diskChanged())
        XCTAssertFalse(document.conflictOnDisk)
        XCTAssertFalse(document.hasUnautosavedChanges)
        XCTAssertNil(document.loadMessage, "the written file clears the reason the last read failed")
    }

    /// File > Reload is for a document that has a file, as go/app's reloadCommand.
    func testReloadIsDisabledWithoutAFile() {
        let document = Document()
        let reload = NSMenuItem(
            title: "Reload", action: #selector(Document.reloadDocument(_:)), keyEquivalent: "r")

        XCTAssertFalse(document.validateUserInterfaceItem(reload))
    }

    /// go/app's save: the version on disk is overwritten only after the user agrees.
    func testASaveOverAConflictAsksAndARefusalWritesNothing() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        try edit(document, "row", "column")
        document.confirmDiskQuestion = { _ in false }

        let external = "element Z { item Y { auto-layout row } }\n"
        try write(Data(external.utf8), to: url)
        document.pollExternalChanges()

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        var error: Error?
        document.save(to: url, ofType: "tenn", for: .saveOperation) { error = $0 }

        XCTAssertNotNil(error, "a refused save is a failure, so a close does not go on")
        XCTAssertEqual(
            asked,
            [
                DiskQuestion(
                    title: "File changed on disk",
                    text: "\"a.tenn\" was changed by another program. Overwrite it with your version?")
            ])
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), external, "nothing is written")
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertTrue(document.conflictOnDisk)
    }

    /// File > Reload follows the file of a clean document without a question and asks an edited one.
    func testReloadAsksAnEditedDocumentAndFollowsACleanOne() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        let reload = NSMenuItem(
            title: "Reload", action: #selector(Document.reloadDocument(_:)), keyEquivalent: "r")
        XCTAssertTrue(document.validateUserInterfaceItem(reload), "File > Reload is enabled for a file")
        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }

        let next = "element A { item B { auto-layout column } }\n"
        try write(Data(next.utf8), to: url)
        document.reloadDocument(nil)

        XCTAssertTrue(asked.isEmpty, "a clean document is read without a question")
        XCTAssertEqual(document.sceneText, next)

        try edit(document, "column", "row")
        let edited = try XCTUnwrap(document.sceneText)
        document.reloadDocument(nil)

        XCTAssertEqual(
            asked, [DiskQuestion(title: "Reload", text: "Discard your unsaved changes and reload the file?")])
        XCTAssertEqual(document.sceneText, edited, "a refused reload keeps the text")
        XCTAssertTrue(document.isDocumentEdited)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), next)

        document.confirmDiskQuestion = { _ in true }
        document.reloadDocument(nil)

        XCTAssertEqual(document.sceneText, next)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertFalse(document.conflictOnDisk)
    }

    func testTheSameChangeIsReadOnce() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)

        let next = "element A { item B { auto-layout column } }\n"
        try write(Data(next.utf8), to: url)
        document.pollExternalChanges()
        let tree = try XCTUnwrap(document.sceneTree)

        document.pollExternalChanges()

        XCTAssertTrue(document.sceneTree === tree, "the same change is not read a second time")
        XCTAssertEqual(document.sceneText, next)
    }

    func testACanvasChangeIsConvertedAgain() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("board.canvas")
        try Data(canvas("First").utf8).write(to: url)
        let document = try openTestDocument(url)
        XCTAssertTrue(try XCTUnwrap(document.sceneText).contains("First"))

        let next = canvas("Second")
        try write(Data(next.utf8), to: url)
        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, try JSONCanvas.canvasText(path: url.path, data: Data(next.utf8)).text)
        XCTAssertFalse(document.isDocumentEdited)
    }

    func testAnOwnSaveIsNotAChange() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)
        let tree = try XCTUnwrap(document.sceneTree)

        try document.write(to: url, ofType: "tenn")
        document.pollExternalChanges()

        XCTAssertTrue(document.sceneTree === tree, "the stamp of the save matches the file it wrote")
        XCTAssertEqual(document.sceneText, scene)
    }

    func testAMissingFileKeepsTheText() throws {
        let root = try workspace(["a.tenn": scene])
        let url = root.appendingPathComponent("a.tenn")
        let document = try openTestDocument(url)

        try FileManager.default.removeItem(at: url)
        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, scene)
        XCTAssertFalse(document.isDocumentEdited)
    }

    // MARK: - Mounted libraries

    private let screen = """
        element Screen {
            item Frame { auto-layout row }
        }

        element Kit --from-file "kit.tenn"

        """

    /// A scene that mounts kit.tenn, which mounts inner.tenn in turn.
    private func mountingWorkspace() throws -> URL {
        try workspace([
            "screen.tenn": screen,
            "kit.tenn": "element Inner --from-file \"inner.tenn\"\n",
            "inner.tenn": "item Card { title \"Old\" }\n",
        ])
    }

    /// The title of the card inner.tenn writes, as the tree read it.
    private func cardTitle(_ tree: Scene.Tree, _ file: String) -> String? {
        tree.file(file)?.content.first?.prop("title")?.text(0)
    }

    func testMountedFilesListsNestedMounts() throws {
        let root = try mountingWorkspace()
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))

        XCTAssertEqual(Set(document.mountedFiles()), ["kit.tenn", "inner.tenn"])
        XCTAssertFalse(document.mountedFiles().contains("screen.tenn"), "the main file is not a mount")
        XCTAssertEqual(Set(document.mountedLibraries().map { $0.file }), ["kit.tenn", "inner.tenn"])
    }

    func testAMountedFileChangeReloadsTheScene() throws {
        let root = try mountingWorkspace()
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(cardTitle(tree, "inner.tenn"), "Old")

        let next = "item Card { title \"New\" }\n"
        try write(Data(next.utf8), to: root.appendingPathComponent("inner.tenn"))
        document.pollExternalChanges()

        let reloaded = try XCTUnwrap(document.sceneTree)
        XCTAssertFalse(reloaded === tree, "the tree is read again")
        XCTAssertEqual(reloaded.source("inner.tenn"), next)
        XCTAssertEqual(cardTitle(reloaded, "inner.tenn"), "New")
        XCTAssertEqual(document.sceneText, screen)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// The library window reads the external text after the master already reloaded with its old draft:
    /// that read tells the master's document, so both hold the file's new text and a routed edit passes.
    func testAReadOfALibraryReachesTheMasterWindow() throws {
        let root = try workspace([
            "screen.tenn": "element Kit --from-file \"kit.tenn\"\n",
            "kit.tenn": "item Card { auto-layout abs; width 100; title \"Old\" }\n",
        ])
        let master = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        let library = try openTestDocument(root.appendingPathComponent("kit.tenn"))
        manage([master, library])
        let old = try XCTUnwrap(master.sceneTree?.source("kit.tenn"))

        let next = "item Card { auto-layout abs; width 100; title \"New\" }\n"
        try write(Data(next.utf8), to: root.appendingPathComponent("kit.tenn"))

        master.pollExternalChanges()
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), old, "the master reads the window's old draft first")

        library.pollExternalChanges()
        XCTAssertEqual(library.sceneText, next)
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), next, "the library's read tells the master")

        let item = try XCTUnwrap(master.sceneTree?.file("kit.tenn")?.content.first { $0.kind == .item })
        try master.applySceneEdit(try XCTUnwrap(setPropEdit(next, item, "title", "Edited")), in: "kit.tenn")
        XCTAssertTrue(try XCTUnwrap(library.sceneText).contains(#"title "Edited""#), library.sceneText ?? "")
        XCTAssertEqual(master.sceneTree?.source("kit.tenn"), library.sceneText)
    }

    func testAnEditedDocumentKeepsItsTextWhenALibraryChanges() throws {
        let root = try mountingWorkspace()
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        let text = try XCTUnwrap(document.sceneText)
        let row = try XCTUnwrap(text.range(of: "row"))
        let start = text.utf8.distance(from: text.startIndex, to: row.lowerBound)
        try document.applySceneEdit(Scene.TextEdit(start: start, end: start + 3, new: "column"), in: "screen.tenn")
        let edited = try XCTUnwrap(document.sceneText)
        XCTAssertTrue(document.isDocumentEdited)

        try write(Data("item Card { title \"New\" }\n".utf8), to: root.appendingPathComponent("inner.tenn"))
        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, edited)
        XCTAssertTrue(document.isDocumentEdited)
    }

    func testTheSameLibraryChangeIsReadOnce() throws {
        let root = try mountingWorkspace()
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))

        try write(Data("item Card { title \"New\" }\n".utf8), to: root.appendingPathComponent("inner.tenn"))
        document.pollExternalChanges()
        let tree = try XCTUnwrap(document.sceneTree)

        document.pollExternalChanges()

        XCTAssertTrue(document.sceneTree === tree, "the same change is not read a second time")
    }

    func testAMissingMountedFileKeepsTheScene() throws {
        let root = try mountingWorkspace()
        let document = try openTestDocument(root.appendingPathComponent("screen.tenn"))
        let tree = try XCTUnwrap(document.sceneTree)

        try FileManager.default.removeItem(at: root.appendingPathComponent("inner.tenn"))
        document.pollExternalChanges()

        XCTAssertTrue(document.sceneTree === tree, "a stat error is not a change, as for the main file")
        XCTAssertEqual(document.sceneText, screen)
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// A save writes the main file only: a library that changed before it is still read by the poll, as
    /// the save did not lay the mounts out again (go/app keeps clean library stamps from the load).
    func testASaveLeavesTheStampsOfChangedMountsAlone() throws {
        let root = try mountingWorkspace()
        let url = root.appendingPathComponent("screen.tenn")
        let document = try openTestDocument(url)
        let before = try XCTUnwrap(document.sceneTree)

        try write(Data("item Card { title \"New\" }\n".utf8), to: root.appendingPathComponent("inner.tenn"))
        try document.write(to: url, ofType: "tenn")
        document.pollExternalChanges()

        XCTAssertFalse(document.sceneTree === before, "the poll reads the library the save did not lay out")
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertTrue(document.sceneTree?.source("inner.tenn")?.contains("\"New\"") ?? false)
    }

    func testASaveWithNoMountChangeDoesNotReload() throws {
        let root = try mountingWorkspace()
        let url = root.appendingPathComponent("screen.tenn")
        let document = try openTestDocument(url)
        let tree = try XCTUnwrap(document.sceneTree)

        try document.write(to: url, ofType: "tenn")
        document.pollExternalChanges()

        XCTAssertTrue(document.sceneTree === tree, "an unchanged mount is not read again")
    }

    /// A changed library reloads the tree from the text the document holds, as go/app's loadScene: a
    /// broken main file on disk is not read by that reload, and the next poll rejects it with a reason.
    func testALibraryChangeKeepsTheTextOfABrokenMainFile() throws {
        let root = try mountingWorkspace()
        let url = root.appendingPathComponent("screen.tenn")
        let document = try openTestDocument(url)
        let tree = try XCTUnwrap(document.sceneTree)

        let broken = "element Broker {\n"
        try write(Data(broken.utf8), to: url)
        try write(Data("item Card { title \"New\" }\n".utf8), to: root.appendingPathComponent("inner.tenn"))
        document.pollExternalChanges()

        let reloaded = try XCTUnwrap(document.sceneTree)
        XCTAssertEqual(document.sceneText, screen, "the main file on disk is not read")
        XCTAssertEqual(reloaded.source("screen.tenn"), screen, "the tree keeps the open text")
        XCTAssertFalse(reloaded === tree, "the library is read again")
        XCTAssertEqual(cardTitle(reloaded, "inner.tenn"), "New")
        XCTAssertFalse(document.hasUnautosavedChanges)
        XCTAssertNil(document.loadMessage)
        XCTAssertTrue(document.diskChanged(), "the main file's version is still unseen")

        document.pollExternalChanges()

        XCTAssertEqual(document.sceneText, screen)
        XCTAssertFalse(document.loadMessage?.isEmpty ?? true, "the broken main file is shown as an error")
        XCTAssertEqual(document.sceneTree?.source("screen.tenn"), screen, "the broken version is not applied")
        XCTAssertTrue(document.diskChanged(), "a rejected version is not accepted")

        try edit(document, "row", "column", in: "screen.tenn")
        let edited = try XCTUnwrap(document.sceneText)
        var autosaveError: Error?
        document.autosave(withImplicitCancellability: true) { autosaveError = $0 }

        XCTAssertNotNil(autosaveError, "an autosave leaves the broken file alone")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)

        var asked: [DiskQuestion] = []
        document.confirmDiskQuestion = {
            asked.append($0)
            return false
        }
        var error: Error?
        document.save(to: url, ofType: "tenn", for: .saveOperation) { error = $0 }

        XCTAssertEqual(asked.map(\.title), ["File changed on disk"], "a save asks before it overwrites")
        XCTAssertNotNil(error)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), broken)
        XCTAssertEqual(document.sceneText, edited)
    }

    // MARK: - Classic diagrams and canvases

    private let classic = """
        element "Card" {
            width 240
            item "Title" {
                title "Card"
            }
        }
        """

    /// A broken classic file is not read either, and an undo back to the saved classic text is clean.
    func testABrokenClassicVersionIsNotRead() throws {
        let root = try workspace(["card.tenn": classic])
        let url = root.appendingPathComponent("card.tenn")
        let document = try openTestDocument(url)
        XCTAssertTrue(document.isClassicDiagram)
        let before = try XCTUnwrap(document.snapshotText())
        XCTAssertFalse(document.hasUnautosavedChanges)

        try write(Data("element \"Card\" {\n".utf8), to: url)
        document.reloadDocument(nil)

        XCTAssertEqual(document.snapshotText(), before, "the broken version does not replace the model")
        XCTAssertFalse(document.loadMessage?.isEmpty ?? true, "the window says why it did not read")
        XCTAssertTrue(document.diskChanged(), "the broken version is asked about, not accepted")

        let range = try XCTUnwrap(before.range(of: "title \"Card\""))
        let start = before.utf8.distance(from: before.startIndex, to: range.lowerBound)
        try document.applyClassicTextEdit(Scene.TextEdit(start: start, end: start + 12, new: "title \"Deck\""))
        XCTAssertTrue(document.hasUnautosavedChanges)

        document.undoManager?.undo()

        XCTAssertEqual(document.snapshotText(), before)
        XCTAssertFalse(document.hasUnautosavedChanges, "an undo to the saved classic text is clean")
    }

    /// A canvas that does not convert is not read: its document keeps the text it shows.
    func testABrokenCanvasVersionIsNotRead() throws {
        let root = try workspace()
        let url = root.appendingPathComponent("board.canvas")
        try Data(canvas("First").utf8).write(to: url)
        let document = try openTestDocument(url)
        let before = try XCTUnwrap(document.sceneText)

        try write(Data("{broken".utf8), to: url)
        document.reloadDocument(nil)

        XCTAssertEqual(document.sceneText, before)
        XCTAssertFalse(document.loadMessage?.isEmpty ?? true, "the window says why it did not read")
        XCTAssertTrue(document.diskChanged(), "the broken version is asked about, not accepted")
    }

    /// A group over a text node: the conversion nests items, which makes the file a scene.
    private func canvas(_ text: String) -> String {
        """
        {"nodes":[
         {"id":"g","type":"group","x":0,"y":0,"width":400,"height":300,"label":"Group"},
         {"id":"t","type":"text","x":20,"y":20,"width":120,"height":40,"text":"\(text)"}
        ]}
        """
    }
}
