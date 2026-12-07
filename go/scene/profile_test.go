package scene

import (
	"testing"

	"github.com/haiodo/gowt/gfx"
)

// nodeOf is the node an item of the built element gets its base set from.
func nodeOf(t *testing.T, s *Screen, name string) *RNode {
	t.Helper()
	var find func(n *RNode) *RNode
	find = func(n *RNode) *RNode {
		if n.Name == name {
			return n
		}
		for _, k := range n.Kids {
			if r := find(k); r != nil {
				return r
			}
		}
		return nil
	}
	if r := find(s.tree); r != nil {
		return r
	}
	t.Fatalf("no item %q in the element", name)
	return nil
}

// profilePadding is the inset of the node as it is laid out: the padding property or the base set.
func profilePadding(t *testing.T, s *Screen, name string) [4]float64 {
	t.Helper()
	if n := s.p.frames[nodeOf(t, s, name)]; n != nil {
		return n.Pad
	}
	t.Fatalf("no frame for %q", name)
	return [4]float64{}
}

// TestProfilePerNode: the drawing is decided per item, not per element: an item without kids draws the
// classic profile, an item with kids the design one, in the same file (spec 5g).
func TestProfilePerNode(t *testing.T) {
	s := buildScreen(t, `element "E" {
  item Row {
    auto-layout row
    item Leaf { title "ab" }
    item Card { width 40; height 20; item Inner { width 5; height 5 } }
  }
}`, Options{})
	leaf, card := s.p.styles[nodeOf(t, s, "Leaf")], s.p.styles[nodeOf(t, s, "Card")]
	if leaf.radius != [4]float64{classicRadius, classicRadius, classicRadius, classicRadius} {
		t.Errorf("leaf radius %v, want the 8 of the leaf base set", leaf.radius)
	}
	if card.radius != [4]float64{} {
		t.Errorf("container radius %v, want the square corners of the container base set", card.radius)
	}
	if !leaf.radiusDefault {
		t.Error("the 8 of the leaf base set is not a default: a hairline leaf would take it")
	}
	if border := gfx.RGBA(66, 66, 66, 1); leaf.border != border {
		t.Errorf("leaf border %v, want %v", leaf.border, border)
	}
	if card.border.A != 0 {
		t.Errorf("container in a layout context draws a frame: %v", card.border)
	}
	if got := profilePadding(t, s, "Leaf"); got != [4]float64{classicTextPad, classicTextPad, classicTextPad, classicTextPad} {
		t.Errorf("leaf padding %v, want 4 on every side", got)
	}
	if got := profilePadding(t, s, "Card"); got != [4]float64{} {
		t.Errorf("container padding %v, want none in a layout context", got)
	}
}

// TestContainerOutsideLayout: outside a layout context a container takes the design defaults of its base
// set: a black frame, square corners and a 10x6 inset.
func TestContainerOutsideLayout(t *testing.T) {
	s := buildScreen(t, `element "E" {
  item Card { item Inner { width 5; height 5 } }
}`, Options{})
	card := s.p.styles[nodeOf(t, s, "Card")]
	if card.border != black {
		t.Errorf("container border %v, want the black of its base set", card.border)
	}
	if card.radius != [4]float64{} {
		t.Errorf("container radius %v, want 0", card.radius)
	}
	if got := profilePadding(t, s, "Card"); got != [4]float64{textPadY, textPadX, textPadY, textPadX} {
		t.Errorf("container padding %v, want 10x6", got)
	}
}

// TestLeafStyleChangesLeavesOnly: styles { leaf { … } } changes the named property of the leaves of the
// element, and a container keeps the value of its own properties.
func TestLeafStyleChangesLeavesOnly(t *testing.T) {
	s := buildScreen(t, `element "E" {
  styles { leaf { corner-radius 4; padding 6 } }
  item Row {
    auto-layout row
    item Leaf { title "ab" }
    item Card { corner-radius 2; item Inner { width 5; height 5 } }
  }
}`, Options{})
	leaf, card := s.p.styles[nodeOf(t, s, "Leaf")], s.p.styles[nodeOf(t, s, "Card")]
	if leaf.radius != [4]float64{4, 4, 4, 4} {
		t.Errorf("leaf radius %v, want the 4 of styles { leaf }", leaf.radius)
	}
	if card.radius != [4]float64{2, 2, 2, 2} {
		t.Errorf("container radius %v, want the 2 of its own property", card.radius)
	}
	if got := profilePadding(t, s, "Leaf"); got != [4]float64{6, 6, 6, 6} {
		t.Errorf("leaf padding %v, want the 6 of styles { leaf }", got)
	}
}

// TestLegacyItemStyleApplies: styles { item { … } } of an old file still reaches a leaf and a container
// alike, before styles { leaf } or styles { container }.
func TestLegacyItemStyleApplies(t *testing.T) {
	s := buildScreen(t, `element "E" {
  styles { item { corner-radius 3; line-width 2 } }
  item Row {
    auto-layout row
    item Leaf { title "ab" }
    item Card { item Inner { width 5; height 5 } }
  }
}`, Options{})
	leaf, card := s.p.styles[nodeOf(t, s, "Leaf")], s.p.styles[nodeOf(t, s, "Card")]
	if leaf.radius != [4]float64{3, 3, 3, 3} {
		t.Errorf("leaf radius %v, want the 3 of styles { item }", leaf.radius)
	}
	if card.radius != [4]float64{3, 3, 3, 3} {
		t.Errorf("container radius %v, want the 3 of styles { item }", card.radius)
	}
	if leaf.lineW != 2 || card.lineW != 2 {
		t.Errorf("line-width leaf %v, container %v, want the 2 of styles { item }", leaf.lineW, card.lineW)
	}
}

// TestFlatFileKeepsClassicNumbers: a file without nesting is a classic diagram of leaves, and the base set
// of a leaf holds the numbers the classic renderer drew with.
func TestFlatFileKeepsClassicNumbers(t *testing.T) {
	s := buildScreen(t, `element "E" {
  item A { pos 0 0; width 40; height 20 }
}`, Options{})
	if !s.Classic() {
		t.Fatal("a flat element is a classic diagram")
	}
	a := s.p.styles[nodeOf(t, s, "A")]
	if a.radius != [4]float64{classicRadius, classicRadius, classicRadius, classicRadius} {
		t.Errorf("radius %v, want 8", a.radius)
	}
	if border := gfx.RGBA(66, 66, 66, 1); a.border != border {
		t.Errorf("border %v, want %v", a.border, border)
	}
	if got := profilePadding(t, s, "A"); got != [4]float64{classicTextPad, classicTextPad, classicTextPad, classicTextPad} {
		t.Errorf("padding %v, want 4 on every side", got)
	}
	fs := s.p.prop(nodeOf(t, s, "A"), "font-size")
	if fs == nil {
		t.Fatal("a leaf takes no font-size from the base set")
	}
	if got, _ := fs.num(0); got != defaultFontSize {
		t.Errorf("font size %v, want 18", got)
	}
}

// TestLeafTitleIsTextOfTheBaseSet: a hugging leaf of a scene is one classic line box tall plus the 4 point
// inset of its base set.
func TestLeafTitleIsTextOfTheBaseSet(t *testing.T) {
	s := buildScreen(t, `element "E" {
  item Row { auto-layout row; item Leaf { title "ab" } }
}`, Options{})
	var got *Box
	for _, b := range s.Boxes() {
		if b.Name == "Leaf" {
			got = &b
		}
	}
	if got == nil {
		t.Fatal("no leaf box")
	}
	_, _, line := s.p.lineBox(true, gfx.Font{Size: defaultFontSize})
	if want := line + 2*classicTextPad; got.H != want {
		t.Errorf("leaf height %v, want %v", got.H, want)
	}
}

// placedOf is the drawn item of that name, the one the backend paints.
func placedOf(t *testing.T, s *Screen, name string) *Placed {
	t.Helper()
	var find func(p *Placed) *Placed
	find = func(p *Placed) *Placed {
		if p.r != nil && p.r.Name == name {
			return p
		}
		for _, k := range p.Kids {
			if r := find(k); r != nil {
				return r
			}
		}
		return nil
	}
	if p := find(s.Placed()); p != nil {
		return p
	}
	t.Fatalf("no placed item %q", name)
	return nil
}

// TestBoxRadiiAreTheDrawnOnes: the radii read back from a screen are the ones the outline rounds the box
// by, so a hairline and a circle have square corners in a golden as they do in the picture.
func TestBoxRadiiAreTheDrawnOnes(t *testing.T) {
	s := buildScreen(t, `element "E" {
  item Rule { height 1; width 60 }
  item Dot { width 20; height 20; display circle }
  item Box { width 60; height 20 }
  item Narrow { width 6; height 20 }
}`, Options{})
	for _, k := range []struct {
		name string
		want [4]float64
	}{
		{"Rule", [4]float64{}},
		{"Dot", [4]float64{}},
		{"Box", [4]float64{classicRadius, classicRadius, classicRadius, classicRadius}},
		{"Narrow", [4]float64{3, 3, 3, 3}},
	} {
		if got := s.BoxRadii(placedOf(t, s, k.name)); got != k.want {
			t.Errorf("%s radius %v, want %v", k.name, got, k.want)
		}
	}
}
