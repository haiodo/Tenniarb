//
//  SceneDocumentSupport.swift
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

import XCTest

@testable import Tenniarb

/// The scene suites open documents on copies in a temp workspace. An edited document schedules an
/// autosave; left behind, it fires after the workspace is gone and AppKit asks the owner to duplicate a
/// file that no longer exists. Every document opened here is closed, unedited, before its workspace is
/// removed, and the test checks that at teardown.
class SceneDocumentTestCase: XCTestCase {

    /// The documents opened through openTestDocument, in the order they were opened.
    private var opened: [Document] = []

    /// Opens a document on url; teardown closes it, unedited, before the workspace is removed.
    @MainActor
    func openTestDocument(_ url: URL) throws -> Document {
        let document = Document()
        opened.append(document)
        addTeardownBlock {
            if document.isDocumentEdited, let url = document.fileURL {
                try document.write(to: url, ofType: "tenn")
            }
            document.store?.modified = false
            document.updateChangeCount(.changeCleared)
            document.close()
            // A closed document still naming a file was seen to hold up the next save of the suite for
            // seconds; the workspace it names is removed right after this block.
            document.fileURL = nil
        }
        try document.read(from: url, ofType: "tenn")
        return document
    }

    /// Registers documents in the controller as app windows are, so a routed edit finds its owner;
    /// teardown takes them out before the support closes them.
    @MainActor
    func manage(_ documents: [Document]) {
        for document in documents {
            NSDocumentController.shared.addDocument(document)
        }
        addTeardownBlock {
            for document in documents {
                NSDocumentController.shared.removeDocument(document)
            }
        }
    }

    /// Runs after the teardown blocks, so every document opened by the test is already closed.
    override func tearDown() {
        let documents = opened  // a copy: the closure must not carry the test case to the main actor
        MainActor.assumeIsolated {
            for document in documents {
                let name = document.fileURL?.lastPathComponent ?? "a document"
                XCTAssertFalse(document.isDocumentEdited, "\(name) is left edited: clear it before closing")
                XCTAssertTrue(document.windowControllers.isEmpty, "\(name) is left open after its workspace")
            }
        }
        super.tearDown()
    }
}
