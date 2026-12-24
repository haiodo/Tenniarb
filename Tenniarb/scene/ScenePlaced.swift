//
//  ScenePlaced.swift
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

extension Scene {
    /// An item of a built screen: where it is drawn and the command written for it.
    final class Placed {
        /// The item or the slot content written in a file, the use for the root of an instance, the element
        /// or file for the screen itself.
        let src: Node?
        /// The root of an instance: the items below it come from the component, except those the use passes in.
        let inst: Bool
        /// The position comes from pos (the parent has no flow layout, or the item is absolute).
        let free: Bool
        let parent: Placed?
        var kids: [Placed] = []  // in z order
        var x, y: Double  // in the coordinates of the screen; moved while a drag is in flight
        let w, h: Double

        let r: RNode

        init(src: Node?, inst: Bool, free: Bool, parent: Placed?, x: Double, y: Double, w: Double, h: Double, r: RNode) {
            self.src = src
            self.inst = inst
            self.free = free
            self.parent = parent
            self.x = x
            self.y = y
            self.w = w
            self.h = h
            self.r = r
        }

        /// The property in effect, the overrides of the uses around applied; nil when unset.
        func prop(_ name: String) -> Prop? { r.prop(name) }

        /// The properties in effect, the overrides of the uses around applied, in file order.
        func props() -> [Prop] { r.props }
    }

    /// The laid out rectangle of one item, relative to its parent.
    struct Box {
        var path = ""  // normalized names from the element, joined by "."
        var name = ""
        var x = 0.0
        var y = 0.0
        var w = 0.0
        var h = 0.0
        var depth = 0
        var lines: [String] = []  // wrapped text lines of an item with a title
    }

    /// One element built into the scene: its size, its laid out tree and what the drawing keeps.
    final class Screen {
        let name: String
        /// The extent of the content from the origin of the element, as the layout sees it.
        let w, h: Double
        let root: LayoutNode
        let tree: RNode
        let p: Prep

        init(name: String, w: Double, h: Double, root: LayoutNode, tree: RNode, p: Prep) {
            self.name = name
            self.w = w
            self.h = h
            self.root = root
            self.tree = tree
            self.p = p
        }

        /// Whether the screen is a classic diagram rather than a scene.
        var classic: Bool { p.classic }

        /// The items of the screen in paint order, the element itself first.
        func boxes() -> [Box] {
            var out: [Box] = []
            func walk(_ rn: RNode, _ path: String, _ depth: Int) {
                guard let ln = p.frames[ObjectIdentifier(rn)] else { return }
                var b = Box()
                b.path = path
                b.name = rn.name
                b.x = ln.rx
                b.y = ln.ry
                b.w = ln.rw
                b.h = ln.rh
                b.depth = depth
                if let ti = p.texts[ObjectIdentifier(rn)] {
                    b.lines = ti.wrap(ln.rw - 2 * ti.padX)
                }
                out.append(b)
                if p.styles[ObjectIdentifier(rn)]?.display == "none" {  // not drawn, its children with it
                    return
                }
                for k in p.paintOrder(rn) where k.kind == .item {
                    guard p.frames[ObjectIdentifier(k)] != nil else { continue }
                    let kp = path.isEmpty ? k.key : path + "." + k.key
                    walk(k, kp, depth + 1)
                }
            }
            walk(tree, "", 0)
            return out
        }

        /// The lines drawn for the links of the screen, in paint order, each with the path of the item whose
        /// coordinates it is drawn in.
        func links() -> [Link] {
            var out: [Link] = []
            func walk(_ rn: RNode, _ path: String) {
                if rn !== tree, p.styles[ObjectIdentifier(rn)]?.display == "none" {
                    return  // not drawn, its children with it
                }
                for k in p.paintOrder(rn) {
                    switch k.kind {
                    case .item:
                        guard p.frames[ObjectIdentifier(k)] != nil else { continue }
                        walk(k, path.isEmpty ? k.key : path + "." + k.key)
                    case .link:
                        p.checkRoute(k)
                        guard var link = p.linkPicture(rn, k) else { continue }
                        link.parent = path
                        out.append(link)
                    case .slot:
                        break  // gone after finalize
                    }
                }
            }
            walk(tree, "")
            return out
        }

        /// The area the drawn tree under target covers in the coordinates of the screen: every box grown by
        /// its screen shadow, turned with its ancestors and cut by their clips, and the links written inside
        /// it, as gfx's SubtreeBounds over the scene nodes of Go. The box stands in for the ink of text and a
        /// body, and for the icons and title of icons; either can be wider or narrower than Go's bounds.
        func drawnBounds(of target: Placed) -> CGRect {
            var chain: [Placed] = []
            var node: Placed? = target
            while let n = node {
                chain.append(n)
                node = n.parent
            }
            chain.reverse()
            var world = CGAffineTransform.identity
            var parent: Placed?
            var path = ""
            var clip: CGRect?
            for pl in chain {
                let up = parent
                world = turned(world, dx: pl.x - (up?.x ?? 0), dy: pl.y - (up?.y ?? 0), pl: pl)
                if up != nil {
                    path = path.isEmpty ? pl.r.key : path + "." + pl.r.key
                }
                if let box = clipBox(pl, world) {
                    clip = clip.map { $0.intersection(box) } ?? box
                }
                parent = pl
            }
            let drawn = links()
            func subtree(_ pl: Placed, _ world: CGAffineTransform, _ path: String, _ clip: CGRect?) -> CGRect {
                var r = CGRect.null
                var childClip = clip
                if let box = clipBox(pl, world) {
                    childClip = childClip.map { $0.intersection(box) } ?? box
                }
                if let own = clipped(ownBounds(pl).applying(world), childClip) {
                    r = own
                }
                for link in drawn where link.parent == path {
                    if let box = clipped(linkBounds(link).applying(world), childClip) {
                        r = r.union(box)
                    }
                }
                for k in pl.kids {
                    let kidWorld = turned(world, dx: k.x - pl.x, dy: k.y - pl.y, pl: k)
                    let kidPath = path.isEmpty ? k.r.key : path + "." + k.r.key
                    r = r.union(subtree(k, kidWorld, kidPath, childClip))
                }
                return r
            }
            return subtree(target, world, path, clip)
        }

        /// The box a node with `clip` cuts its children with, in the coordinates of the screen; gfx takes
        /// the bounds of the clip shape, not the shape itself. The screen root cuts nothing.
        private func clipBox(_ pl: Placed, _ world: CGAffineTransform) -> CGRect? {
            guard pl.parent != nil, p.styles[ObjectIdentifier(pl.r)]?.clip == true else { return nil }
            return CGRect(x: 0, y: 0, width: pl.w, height: pl.h).applying(world)
        }

        /// The part of a box inside a clip, or nil when nothing of it is left.
        private func clipped(_ box: CGRect, _ clip: CGRect?) -> CGRect? {
            guard !box.isNull else { return nil }
            guard let clip else { return box.isEmpty ? nil : box }
            let inside = box.intersection(clip)
            return inside.isNull || inside.isEmpty ? nil : inside
        }

        /// The world of one more item, turned about the middle of its box as `rotate` means.
        private func turned(_ world: CGAffineTransform, dx: Double, dy: Double, pl: Placed) -> CGAffineTransform {
            var t = world.translatedBy(x: dx, y: dy)
            let deg = p.rotation(pl.r)
            guard deg != 0 else { return t }
            t = t.translatedBy(x: pl.w / 2, y: pl.h / 2)
            t = t.rotated(by: deg * .pi / 180)
            return t.translatedBy(x: -pl.w / 2, y: -pl.h / 2)
        }

        /// The picture of one item in its own coordinates: the box grown by the shadows it paints. The screen
        /// root draws only its image, never a box of its style. A node that paints nothing has no bounds, as
        /// an item of no fill, border, image or text has none in gfx. The box stands in for ink: the glyphs
        /// of a title-only item, a body and icons can draw less (or a body more) than the box, so the area
        /// is a stand-in there, not gfx's exact bounds.
        private func ownBounds(_ pl: Placed) -> CGRect {
            let id = ObjectIdentifier(pl.r)
            guard pl.parent != nil else {
                // The screen root draws only its own picture, an image; its style is the layout's.
                guard let im = p.images[id], pl.w > 0, pl.h > 0 else { return .null }
                return Scene.imageBounds(im.fit, Double(im.w), Double(im.h), pl.w, pl.h)
            }
            let st = p.styles[id] ?? Scene.Look()
            guard st.display != "none", pl.w > 0, pl.h > 0 else { return .null }
            let icons = p.icons[id] ?? []
            if !icons.isEmpty {
                // Icons take the place of the box: the painter draws them and the title, no fill, border
                // or shadow, so the box is the stand-in and no shadow margin is added.
                return CGRect(x: 0, y: 0, width: pl.w, height: pl.h)
            }
            let fill = st.display != "text" && st.display != "no-fill" && st.fill.a > 0
            let stack = st.display == "stack"
            let border = st.display != "text" && st.lineW > 0 && st.border.a > 0
            let image = p.images[id] != nil && (st.display.isEmpty || st.display == "rect")
            let text = p.texts[id] != nil
            let body = p.bodies[id] != nil
            guard text || body || image || fill || stack || border else { return .null }
            var r = CGRect(x: 0, y: 0, width: pl.w, height: pl.h)
            if image, !text, !body, !fill, !stack, !border, let im = p.images[id] {
                // The picture alone: contain paints its fitted rectangle, fill and cover the box.
                return Scene.imageBounds(im.fit, Double(im.w), Double(im.h), pl.w, pl.h)
            }
            if stack {  // the sheets of display stack step out by 2 up and right, the last at 4
                r = r.union(CGRect(x: 4, y: -4, width: pl.w, height: pl.h))
            }
            var reach = 0.0
            if st.display == "text" {
                reach = st.shadows.first.map(shadowReach) ?? 0  // the glyphs cast the first one only
            } else if fill || border {
                for sh in st.shadows { reach = max(reach, shadowReach(sh)) }
            }
            if stack { reach = max(reach, shadowReach(Scene.Shadow(dx: 1, dy: -1))) }
            return r.insetBy(dx: -reach, dy: -reach)
        }

        /// How far a shadow can go past its shape, as gfx's Shadow.reach with Screen set: the Go canvas
        /// builds every scene with ScreenShadows, and selectionPNG draws that scene, so the margin is
        /// four times the picture-space one. Swift paints the shadow in picture units, so the area keeps
        /// the wider margin Go reports rather than the ink.
        private func shadowReach(_ sh: Scene.Shadow) -> Double {
            (1.5 * sh.blur + max(abs(sh.dx), abs(sh.dy))) * 4
        }

        /// The stroke and the head of one link in the coordinates of the item that draws it, as gfx's
        /// strokeBounds: the path bounds grown by half the width times its miter reach.
        private func linkBounds(_ link: Scene.Link) -> CGRect {
            var r = CGRect.null
            var cur = CGPoint.zero
            func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
            for step in link.path {
                switch step {
                case let .move(x, y):
                    cur = point(x, y)
                    r = r.union(CGRect(origin: cur, size: .zero))
                case let .line(x, y):
                    let p = point(x, y)
                    r = r.union(segmentBounds(cur, p))
                    cur = p
                case let .quad(cx, cy, x, y):
                    r = r.union(quadBounds(cur, point(cx, cy), point(x, y)))
                    cur = point(x, y)
                }
            }
            guard !r.isNull else { return .null }
            let half = link.width / 2 * strokeReach(link.path, cap: link.cap, join: link.join)
            r = r.insetBy(dx: -half, dy: -half)
            if link.arrow, let head = arrowHead(link) {
                r = r.union(head)
            }
            return r
        }

        /// gfx's strokeReach for a link: a square cap reaches sqrt2 half-widths past the end, a round or
        /// bevel join one, and a miter join up to the limit of ten; the zero value is butt and miter.
        private func strokeReach(_ path: [Scene.PathStep], cap: String, join: String) -> Double {
            var reach = cap == "square" ? 2.0.squareRoot() : 1.0
            guard join != "round", join != "bevel" else { return reach }
            var cur = CGPoint.zero
            var hasPrev = false
            var prevT1 = CGPoint.zero
            func unit(_ x: Double, _ y: Double) -> CGPoint {
                let len = hypot(x, y)
                return len == 0 ? .zero : CGPoint(x: x / len, y: y / len)
            }
            func miterJoin(_ t1: CGPoint, _ t0: CGPoint) {
                let cos = -(t1.x * t0.x + t1.y * t0.y)
                if cos >= 1 {
                    reach = max(reach, 10)
                    return
                }
                let s = ((1 - cos) / 2).squareRoot()
                if s > 0 {
                    reach = max(reach, min(1 / s, 10))
                }
            }
            for step in path {
                switch step {
                case let .move(x, y):
                    cur = CGPoint(x: x, y: y)
                    hasPrev = false
                case let .line(x, y):
                    let p = CGPoint(x: x, y: y)
                    let t = unit(p.x - cur.x, p.y - cur.y)
                    if hasPrev { miterJoin(prevT1, t) }
                    prevT1 = t
                    hasPrev = true
                    cur = p
                case let .quad(cx, cy, x, y):
                    let c = CGPoint(x: cx, y: cy)
                    let p = CGPoint(x: x, y: y)
                    let t0 = unit(c.x - cur.x, c.y - cur.y)
                    if hasPrev { miterJoin(prevT1, t0) }
                    prevT1 = unit(p.x - c.x, p.y - c.y)
                    hasPrev = true
                    cur = p
                }
            }
            return reach
        }

        private func segmentBounds(_ a: CGPoint, _ c: CGPoint) -> CGRect {
            CGRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(c.x - a.x), height: abs(c.y - a.y))
        }

        /// The tight box of one quadratic: the ends and the extremum of each axis, as gfx's Path.Bounds.
        private func quadBounds(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint) -> CGRect {
            var r = segmentBounds(start, end)
            for (p0, p1, p2) in [(start.x, control.x, end.x), (start.y, control.y, end.y)] {
                let d = p0 - 2 * p1 + p2
                guard abs(d) > 1e-12 else { continue }
                let t = (p0 - p1) / d
                guard t > 0, t < 1 else { continue }
                let u = 1 - t
                let p = CGPoint(
                    x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                    y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
                r = r.union(CGRect(origin: p, size: .zero))
            }
            return r
        }

        /// The closed head of an arrow link, as ScenePainter draws it: the direction of the last stretch.
        private func arrowHead(_ link: Scene.Link) -> CGRect? {
            guard let last = link.path.last else { return nil }
            var from = CGPoint.zero
            var to = CGPoint.zero
            func end(_ step: Scene.PathStep) -> CGPoint {
                switch step {
                case let .move(x, y): return CGPoint(x: x, y: y)
                case let .line(x, y): return CGPoint(x: x, y: y)
                case let .quad(_, _, x, y): return CGPoint(x: x, y: y)
                }
            }
            switch last {
            case let .quad(cx, cy, x, y):
                from = CGPoint(x: cx, y: cy)
                to = CGPoint(x: x, y: y)
            case .line:
                guard link.path.count >= 2 else { return nil }
                to = end(last)
                from = end(link.path[link.path.count - 2])
            default:
                return nil
            }
            let dx = to.x - from.x
            let dy = to.y - from.y
            let len = hypot(dx, dy)
            guard len > 0 else { return nil }
            let d = CGPoint(x: dx / len, y: dy / len)
            let n = CGPoint(x: -d.y, y: d.x)
            let size = 6 + link.width
            let base = CGPoint(x: to.x - d.x * size, y: to.y - d.y * size)
            let box = CGRect(origin: to, size: .zero).union(
                CGRect(origin: CGPoint(x: base.x + n.x * size / 2, y: base.y + n.y * size / 2), size: .zero)
            ).union(
                CGRect(origin: CGPoint(x: base.x - n.x * size / 2, y: base.y - n.y * size / 2), size: .zero))
            return box
        }

        /// The tree of the drawn items, the screen itself at the root. Hidden items are not in it.
        func placed() -> Placed {
            func walk(_ rn: RNode, _ parent: Placed?, _ ox: Double, _ oy: Double, _ parentDir: Dir) -> Placed {
                let ln = p.frames[ObjectIdentifier(rn)]!
                let pl = Placed(
                    src: rn.src, inst: rn.inst, free: parentDir == .abs || ln.absolute, parent: parent,
                    x: ox + ln.rx, y: oy + ln.ry, w: ln.rw, h: ln.rh, r: rn)
                if p.styles[ObjectIdentifier(rn)]?.display == "none" {  // not drawn, its children with it
                    return pl
                }
                for k in p.paintOrder(rn) where k.kind == .item && p.frames[ObjectIdentifier(k)] != nil {
                    pl.kids.append(walk(k, pl, pl.x, pl.y, ln.dir))
                }
                return pl
            }
            return walk(tree, nil, 0, 0, .abs)
        }
    }
}

extension Scene.Prep {
    /// Lists the kids in draw order: background items under the rest, hover items over them, the file order
    /// within each pass. links keep the place of an item of no layer.
    func paintOrder(_ rn: Scene.RNode) -> [Scene.RNode] {
        guard rn.kids.count >= 2 else { return rn.kids }
        return rn.kids.enumerated()
            .sorted { (layerKey($0.element), $0.offset) < (layerKey($1.element), $1.offset) }
            .map(\.element)
    }

    /// The position of a node among its siblings; the zero layer is the middle pass. A classic diagram
    /// draws its links first, so a line passes under the boxes it crosses.
    func layerKey(_ rn: Scene.RNode) -> Int {
        guard rn.kind == .item else { return classic ? 0 : 1 }
        guard let layer = styles[ObjectIdentifier(rn)]?.layer else { return 1 }
        switch layer {
        case layerBackground: return 0
        case layerHover: return 2
        default: return 1
        }
    }
}

extension Scene.Tree {
    /// Builds the element at path ("" is the content of the file itself): expanded, styled and laid out.
    /// The error holds what is wrong with the element; the screen is nil then.
    func build(
        _ path: String = "", measurer: Scene.TextMeasurer = Scene.TextMeasurer(), eval: Scene.EvalFunc? = nil,
        classic: Scene.ClassicFunc? = nil, kindSelectsScene: Bool = true
    ) -> Scene.Screen? {
        build(measurer, eval, classic, kindSelectsScene) { self.element(path, eval: eval) }
    }

    /// buildElement is build of an element or file root of the tree, for a caller that holds the node:
    /// a path of names cannot tell elements with one name apart.
    func buildElement(
        _ el: Scene.Node, measurer: Scene.TextMeasurer = Scene.TextMeasurer(), eval: Scene.EvalFunc? = nil,
        classic: Scene.ClassicFunc? = nil, kindSelectsScene: Bool = true,
        preview: ((Scene.RNode) -> Void)? = nil
    ) -> Scene.Screen? {
        build(measurer, eval, classic, kindSelectsScene, preview) {
            guard el.isContainer() else {
                self.fail(el.pos, "a \(el.kind.description) is not an element")
                return nil
            }
            return self.expandElement(el, self.ctxOf(el), eval: eval)
        }
    }

    private func build(
        _ measurer: Scene.TextMeasurer, _ eval: Scene.EvalFunc?, _ classic: Scene.ClassicFunc?,
        _ kindSelectsScene: Bool, _ preview: ((Scene.RNode) -> Void)? = nil, _ expand: () -> Scene.RNode?
    ) -> Scene.Screen? {
        var local: [Scene.Diagnostic] = []
        let previousSink = diagnosticSink
        diagnosticSink = { local.append($0) }
        defer {
            diagnosticSink = previousSink
            lastBuildDiagnostics = local
        }
        guard let rn = expand() else { return nil }
        let p = Scene.Prep(self, measurer: measurer, eval: eval, classic: classic)
        p.classic = !sceneRoot(rn, kindSelectsScene: kindSelectsScene)
        // The default look of a classic diagram is settled before the styles: a node may still name its own.
        if p.classic {
            classicDefaults(rn)
            // The element model names every node of a classic diagram, for Options.Classic.
            if classic != nil {
                p.classicRefs(rn)
            }
        }
        // The expressions of the screen come before the styles: use-style ${kind} picks a style by its value.
        if p.canEval() {
            p.evalTree(rn)
        }
        applyStyles(rn)
        preview?(rn)
        let root = p.root(rn)
        if local.contains(where: { !$0.warn }) {
            return nil
        }
        root.layout()
        p.warnOutside(rn)
        p.warnBodyFit(rn)
        return Scene.Screen(name: rn.name, w: root.rw, h: root.rh, root: root, tree: rn, p: p)
    }
}
