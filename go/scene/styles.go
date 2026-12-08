package scene

import (
	"slices"
	"strings"

	"github.com/haiodo/tenn/go"
)

// inheritFont are the text properties an item takes from its parent when it sets none of its own, as
// font properties inherit in CSS: a component sets the font once on its root (spec 5b).
var inheritFont = []string{"font-family", "font-size", "font-weight", "font-style", "letter-spacing"}

// applyStyles gives every node the properties of the styles it names with use-style: a style comes where
// its use-style is written, so properties above it are defaults and properties below it win; kid blocks
// reach the kids as their defaults.
func applyStyles(r *RNode) {
	if r.Src != nil {
		def := r.Src
		if r.Def != nil { // the root of an instance takes the styles of what it uses
			def = r.Def
		}
		if scope := styleOwner(def); scope != nil {
			names := styleRefs(r)
			var props []*Prop
			for _, name := range names { // the last style named wins per property
				if st := scope.Styles[name]; st != nil {
					props = append(props, st.Props...)
				}
			}
			r.Props = afterUseStyle(r.Props, props)
			// Kid blocks prepend, so the styles go in reverse: the one named last stays nearest the end.
			for i := len(names) - 1; i >= 0; i-- {
				if st := scope.Styles[names[i]]; st != nil {
					applyKidStyles(r, st)
				}
			}
		}
	}
	for _, k := range r.Kids {
		inheritProps(k, r)
		applyStyles(k)
	}
}

// afterUseStyle puts the properties of the styles right after the last use-style of the node: what is
// written before is a default the style overrides, what is written after overrides the style.
func afterUseStyle(props, add []*Prop) []*Prop {
	if len(add) == 0 {
		return props
	}
	at := 0
	for i, p := range props {
		if p.Name == "use-style" {
			at = i + 1
		}
	}
	out := make([]*Prop, 0, len(props)+len(add))
	out = append(out, props[:at]...)
	out = append(out, add...)
	return append(out, props[at:]...)
}

// applyKidStyles gives the kids a style names by name the properties of that block, as a CSS descendant
// selector does; they go first, so a kid's own and style properties win.
func applyKidStyles(r *RNode, st *Style) {
	for _, sk := range st.Kids {
		for _, k := range r.Kids {
			if k.Key == sk.Key {
				k.Props = append(append([]*Prop{}, sk.Style.Props...), k.Props...)
				applyKidStyles(k, sk.Style)
			}
		}
	}
}

// inheritProps gives an item the text properties of its parent where it sets none itself. A profile
// default is not a value of its own, so the inherited one replaces it; own and style props still win.
func inheritProps(k, parent *RNode) {
	if k.Kind != RItem {
		return
	}
	for _, name := range inheritFont {
		if pr := k.prop(name); pr != nil && !isBase(pr) {
			continue
		}
		pr := parent.prop(name)
		if pr == nil {
			continue
		}
		if at := slices.IndexFunc(k.Props, func(x *Prop) bool { return isBase(x) && x.Name == name }); at >= 0 {
			k.Props = slices.Insert(k.Props, at+1, pr)
			continue
		}
		k.Props = append([]*Prop{pr}, k.Props...)
	}
}

// styleOwner is the node whose styles a node may name: the node itself when it holds a styles block (an
// item that is a component), else the nearest element above it.
func styleOwner(n *Node) *Node {
	if len(n.Styles) > 0 || len(n.StyleGroups) > 0 {
		return n
	}
	return styleScope(n)
}

// styleScope is the element whose styles a node may name: the nearest one above it in its own file.
func styleScope(n *Node) *Node {
	for p := n.Parent; p != nil; p = p.Parent {
		if len(p.Styles) > 0 || len(p.StyleGroups) > 0 {
			return p
		}
	}
	return nil
}

// StyleScope is the element whose styles n may name: the inspector offers its groups.
func StyleScope(n *Node) *Node { return styleScope(n) }

// StyleRefs are the styles props name with use-style, in order; "-name" drops the one named before.
// An expression names its styles only once evaluated: before that its words are not style names.
func StyleRefs(props []*Prop) []string {
	var names []string
	for _, p := range props {
		if p.Name != "use-style" || (p.Val == nil && hasExpr(p)) {
			continue
		}
		for i := range p.Args {
			name, _ := p.text(i)
			// a parameter may hold several styles: "extras outlined rounded" names both
			for _, word := range strings.Fields(name) {
				if rest, ok := strings.CutPrefix(word, "-"); ok {
					names = dropName(names, rest)
					continue
				}
				names = append(names, NormalizeName(word))
			}
		}
	}
	return names
}

func styleRefs(r *RNode) []string { return StyleRefs(r.Props) }

func dropName(names []string, name string) []string {
	key := NormalizeName(name)
	out := names[:0]
	for _, n := range names {
		if n != key {
			out = append(out, n)
		}
	}
	return out
}

// The base sets of the two profiles (spec 5g): the numbers a box of go/render and the design defaults
// always had, now the first properties of a node, which a style overrides by name. The border of both
// sets is the generic grey 0.2 of go/render, #424242.
var (
	baseLeaf = []*Prop{
		{Name: "corner-radius", Args: []*tenn.Node{tenn.NewIntNode(int(classicRadius))}},
		{Name: "border-color", Args: []*tenn.Node{tenn.NewIdent("#424242")}},
		{Name: "padding", Args: []*tenn.Node{tenn.NewIntNode(int(classicTextPad))}},
		{Name: "font-size", Args: []*tenn.Node{tenn.NewIntNode(int(defaultFontSize))}},
	}
	baseContainer = []*Prop{
		// vertical, horizontal: the 10x6 inset of a design text
		{Name: "padding", Args: []*tenn.Node{tenn.NewIntNode(int(textPadY)), tenn.NewIntNode(int(textPadX))}},
		{Name: "font-size", Args: []*tenn.Node{tenn.NewIntNode(int(defaultFontSize))}},
		{Name: "corner-radius", Args: []*tenn.Node{tenn.NewIntNode(0)}},
		{Name: "border-color", Args: []*tenn.Node{tenn.NewIdent("#424242")}},
	}
	// baseContainerFlow is what a container takes inside a layout context: the flow already gives its
	// items no fill, no border and no inset, and those two are not a look.
	baseContainerFlow = []*Prop{baseContainer[1], baseContainer[2]} // font-size, corner-radius
	// baseOrigin marks the values above: a base value is a default, not something the file said, so a
	// hairline keeps its square corners and a child still inherits the font size of its parent.
	baseOrigin = map[*Prop]bool{}
)

func init() {
	for _, pr := range baseLeaf {
		baseOrigin[pr] = true
	}
	for _, pr := range baseContainer {
		baseOrigin[pr] = true
	}
}

// isBase reports whether pr is a value the engine wrote itself.
func isBase(pr *Prop) bool { return baseOrigin[pr] }

// baseOf is the base set of the profile of a top-level item: a leaf takes it wherever it stands, a
// container only where it stands outside a layout context.
func baseOf(n *RNode, inCtx bool) []*Prop {
	switch {
	case !holdsItems(n):
		return baseLeaf
	case inCtx:
		return baseContainerFlow
	}
	return baseContainer
}

// profileDefaults gives a top-level item the base set of its profile and every node the styles its
// element declares, so a style overrides a base value by name and nothing removes it (spec 5g).
func profileDefaults(r *RNode) {
	var def *Node
	if r.Src != nil {
		def = r.Src
		if r.Def != nil { // the root of an instance takes the styles of what it uses
			def = r.Def
		}
	}
	var item, line, leaf, container *Style
	if def != nil {
		item, line = def.Styles["item"], def.Styles["line"]
		leaf, container = def.Styles["leaf"], def.Styles["container"]
	}
	var walk func(n *RNode, parentAuto, top bool)
	walk = func(n *RNode, parentAuto, top bool) {
		switch n.Kind {
		case RItem:
			auto := n.prop("auto-layout") != nil
			var props []*Prop
			// Only an item whose parent is the element takes a base set: an item inside an item takes
			// its text by inheritance and the rest from styles and its own properties (spec 5g).
			if top {
				props = append(props, baseOf(n, auto || parentAuto)...)
			}
			props = append(props, defaultProps("item", item, n)...)
			if holdsItems(n) {
				props = append(props, defaultProps("container", container, n)...)
			} else {
				props = append(props, defaultProps("leaf", leaf, n)...)
			}
			n.Props = append(props, n.Props...)
			parentAuto = auto
		case RLink:
			n.Props = append(defaultProps("line", line, n), n.Props...)
		}
		for _, k := range n.Kids {
			walk(k, parentAuto, false)
		}
	}
	for _, k := range r.Kids {
		walk(k, false, r.Src == nil || r.Src.Kind == KElement || r.Src.Kind == KFile)
	}
}

// defaultProps are the properties the default style name gives n. A node that names the same style takes
// it through use-style alone, and a shadow of its own replaces the default one: go/render parsed the
// default first and the node's properties over it.
func defaultProps(name string, st *Style, n *RNode) []*Prop {
	if st == nil || slices.Contains(styleRefs(n), NormalizeName(name)) {
		return nil
	}
	ownShadow := slices.ContainsFunc(n.Props, func(pr *Prop) bool { return pr.Name == "shadow" })
	out := make([]*Prop, 0, len(st.Props))
	for _, pr := range st.Props {
		if ownShadow && pr.Name == "shadow" {
			continue
		}
		out = append(out, pr)
	}
	return out
}
