//
//  SceneValues.swift
//  Tenniarb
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

import Foundation
import JavaScriptCore
import Tenn

/// The element model as a classic diagram reads it: go/classic, the part of go/render the scene kept so an
/// old file draws as go/render drew it.
extension Scene {
    /// classic.Context: the evaluator of el; the caller decides where the expressions run.
    typealias ClassicContext = (_ el: Element) -> ExecutionContext

    /// classic.Values: the values of classic diagram el for Options.Classic, the text of every argument of
    /// prop on the node at, evaluated by ctx. An argument without a value is its literal text; a node or a
    /// property the model does not hold gives nothing.
    static func classicValues(_ el: Element, _ ctx: ExecutionContextEvaluator?) -> ClassicFunc {
        var targets: [ClassicRef: ClassicTarget] = [ClassicRef(kind: .item, name: el.name, root: true): .element(el)]
        var items: [String: Int] = [:]
        for it in el.items where it.kind == .Item {
            let key = it.name.precomposedStringWithCanonicalMapping
            targets[ClassicRef(kind: .item, name: it.name, nth: items[key] ?? 0)] = .item(it)
            items[key] = (items[key] ?? 0) + 1
        }
        var links: [[String]: Int] = [:]
        for it in el.items where it.kind == .Link {
            let (from, to) = endNames(it)
            let key = [from.precomposedStringWithCanonicalMapping, to.precomposedStringWithCanonicalMapping]
            targets[ClassicRef(kind: .link, from: from, to: to, nth: links[key] ?? 0)] = .item(it)
            links[key] = (links[key] ?? 0) + 1
        }
        return { at, prop in
            guard let target = targets[at], let cmd = target.properties.get(prop) else { return nil }
            var ev: [TennToken: JSValue] = [:]
            if let ctx {
                switch target {
                case let .element(el): ev = ctx.getEvaluated(el)
                case let .item(it): ev = ctx.getEvaluated(it)
                }
            }
            var out: [String] = []
            for a in argsOf(cmd) {
                if let token = a.token, let v = ev[token] {
                    out.append(jsValue(v))
                    continue
                }
                out.append(a.getIdentText() ?? "")
            }
            return out
        }
    }

    /// classic.Hook: Options.Classic for path when it names an element of the element model, so a classic
    /// diagram reads the values the model computes. nil for a file root, an element the file does not
    /// declare, or one whose content is in another file: those keep their own evaluator.
    static func classicHook(_ tree: Tree, file: String, path: String, context: ClassicContext?) -> ClassicFunc? {
        guard !path.isEmpty, let context, let src = fileSource(tree, file) else { return nil }
        // The file is parsed again, as classic.Hook does: the values come from the tokens of this parse.
        let parser = TennParser()
        let ast = parser.parse(src.hasPrefix("\u{FEFF}") ? String(src.dropFirst()) : src)
        guard !parser.errors.hasErrors() else { return nil }
        // shortcut: element --from-file (model.FromFile) is not read by the Swift model, so an element whose
        // content is mounted answers no values instead of no hook; both fall back to the scene evaluator.
        guard let el = findElement(ElementModel.parseTenn(node: ast), path) else { return nil }
        var vals: ClassicFunc?
        return { at, prop in
            if vals == nil {
                vals = classicValues(el, context(el))
            }
            return vals?(at, prop)
        }
    }

    /// classic.SceneContext: the evaluator of el with the sizes of the scene: `width` and `height` come
    /// from the box the scene draws, `utils.textSize` from the measurer the caller builds it with.
    static func classicContext(_ tree: Tree, _ path: String, measurer: TextMeasurer) -> ClassicContext {
        classicContext(measurer: measurer) { el, prev in
            tree.build(path, measurer: measurer, classic: classicValues(el, prev))
        }
    }

    /// classicContext of the element at node: the sizes come from the screen the scene builds for the node
    /// itself, so a name with a dot, a repeat or a mounted file needs no path text.
    static func classicContext(_ tree: Tree, _ node: Node, measurer: TextMeasurer) -> ClassicContext {
        classicContext(measurer: measurer) { el, prev in
            tree.buildElement(node, measurer: measurer, classic: classicValues(el, prev))
        }
    }

    private static func classicContext(
        measurer: TextMeasurer, build: @escaping (Element, ExecutionContextEvaluator?) -> Screen?
    ) -> ClassicContext {
        { el in
            let ctx = ExecutionContext(
                itemSize: itemSizes(el, measurer: measurer, build: build),
                measureText: { text, fontSize in
                    let (w, h) = measureText(measurer, text, fontSize)
                    return CGSize(width: w, height: h)
                })
            ctx.setElement(el)
            return ctx
        }
    }

    /// classic.Sizes: how big an item is, read from the box the scene draws it in. The evaluator asks at
    /// every round with the view of the round before, so one build answers every item of that view.
    static func itemSizes(
        _ tree: Tree, _ path: String, _ el: Element, measurer: TextMeasurer
    ) -> (DiagramItem, ExecutionContextEvaluator) -> CGSize? {
        itemSizes(el, measurer: measurer) { el, prev in
            tree.build(path, measurer: measurer, classic: classicValues(el, prev))
        }
    }

    /// itemSizes with the screen built by build: the sizes of one round answer every item of that view.
    private static func itemSizes(
        _ el: Element, measurer: TextMeasurer, build: @escaping (Element, ExecutionContextEvaluator?) -> Screen?
    ) -> (DiagramItem, ExecutionContextEvaluator) -> CGSize? {
        var built: ExecutionContextEvaluator?
        var sizes: [DiagramItem: CGSize] = [:]
        var failed = false
        return { item, prev in
            if built == nil || (built as AnyObject?) !== (prev as AnyObject) {
                sizes = [:]
                failed = false
                built = prev
                if let screen = build(el, prev) {
                    collectSizes(el, screen, &sizes)
                } else {
                    failed = true
                }
            }
            return failed ? nil : sizes[item]
        }
    }

    /// classic.ItemAt: the item of el a written node stands for, by its place among the items of its
    /// parent in file order. A part of a component is written in its library, so its place can name an
    /// item of el; collectSizes then overwrites that item's box, as Go does.
    static func itemAt(_ el: Element, _ src: Node?) -> DiagramItem? {
        guard let src, let parent = src.parent else { return nil }
        var k = 0
        for c in parent.content {
            if c === src {
                break
            }
            if c.kind == .item {
                k += 1
            }
        }
        for it in el.items where it.kind == .Item {
            if k == 0 {
                return it
            }
            k -= 1
        }
        return nil
    }

    /// classic.LinkAt: the link of el a drawn node is written for. A link is matched by its ends and by
    /// its place among the links with the same ends.
    static func linkAt(_ el: Element, _ root: RNode, _ node: RNode) -> DiagramItem? {
        guard node.kind == .link else { return nil }
        var nth = 0
        if let parent = parent(of: node, in: root) {
            for c in parent.kids {
                if c === node {
                    break
                }
                if c.kind == .link && c.from == node.from && c.to == node.to {
                    nth += 1
                }
            }
        }
        var seen = 0
        for it in el.items where it.kind == .Link {
            let (from, to) = endNames(it)
            if from.precomposedStringWithCanonicalMapping != node.from.precomposedStringWithCanonicalMapping
                || to.precomposedStringWithCanonicalMapping != node.to.precomposedStringWithCanonicalMapping
            {
                continue
            }
            if seen == nth {
                return it
            }
            seen += 1
        }
        return nil
    }

    /// The parent of a drawn node; the nodes keep no parent of their own.
    private static func parent(of node: RNode, in root: RNode) -> RNode? {
        for k in root.kids {
            if k === node {
                return root
            }
            if let found = parent(of: node, in: k) {
                return found
            }
        }
        return nil
    }

    /// collectSizes walks what the scene placed and writes the box of every item of el.
    private static func collectSizes(_ el: Element, _ screen: Screen, _ out: inout [DiagramItem: CGSize]) {
        func walk(_ p: Placed) {
            for k in p.kids {
                if k.src?.kind == .item, let it = itemAt(el, k.src) {
                    out[it] = CGSize(width: k.w, height: k.h)
                }
                walk(k)
            }
        }
        walk(screen.placed())
    }
}

/// The element or item a ClassicRef names: only these two carry properties.
private enum ClassicTarget {
    case element(Element)
    case item(DiagramItem)

    var properties: ModelProperties {
        switch self {
        case let .element(el): return el.properties
        case let .item(it): return it.properties
        }
    }
}

/// fileSource: the text of file as the tree keyed it, relative to the workspace root with slashes.
private func fileSource(_ tree: Scene.Tree, _ file: String) -> String? {
    let abs = file.hasPrefix("/") ? URL(fileURLWithPath: file) : tree.root.appendingPathComponent(file)
    let root = tree.root.path
    let path = abs.standardizedFileURL.path
    guard path.hasPrefix(root + "/") else { return nil }
    return tree.source(String(path.dropFirst(root.count + 1)))
}

/// findElement follows a dotted scene path (spec 4.2) through the elements of the model: a quoted segment
/// is a name as written, a bare one its key.
private func findElement(_ top: Element, _ path: String) -> Element? {
    guard let segs = splitPath(path) else { return nil }
    var el = top
    for seg in segs {
        guard let next = el.elements.first(where: { seg.isName($0.name) }) else { return nil }
        el = next
    }
    return el
}

/// The names of the items a link joins, as the format writes them.
private func endNames(_ link: DiagramItem) -> (from: String, to: String) {
    let l = link as? LinkItem
    return (l?.source?.name ?? "", l?.target?.name ?? "")
}

/// The arguments of a command: its children after the name, a block excluded.
private func argsOf(_ cmd: TennNode) -> [TennNode] {
    guard let children = cmd.children, children.count > 1 else { return [] }
    var out = Array(children[1...])
    if out.last?.kind == .BlockExpr {
        out.removeLast()
    }
    return out
}

/// JSValue.toString() of an expression value, as go/classic writes it: an array joins with commas and an
/// undefined element leaves an empty place.
private func jsValue(_ v: JSValue) -> String { v.toString() ?? "" }
