package scene

import (
	"testing"

	"github.com/haiodo/gowt/gfx"
)

func buildScreen(t *testing.T, src string, o Options) *Screen {
	t.Helper()
	root := t.TempDir()
	writeTestFile(t, root, "a.tenn", []byte(src))
	tree, err := Load(root, "a.tenn")
	if err != nil {
		t.Fatal(err)
	}
	sc := gfx.NewScene()
	var screen *Screen
	sc.Update(func(tx *gfx.Tx) { screen, err = tree.Build(tx, nil, "E", o) })
	if err != nil {
		t.Fatal(err)
	}
	sc.Commit()
	return screen
}

// firstFillX is the x of the first point of the first filled path: the corner radius of a box.
func firstFillX(t *testing.T, p *gfx.Picture) float64 {
	t.Helper()
	var it gfx.Iter
	it.Reset(p)
	for it.Next() {
		if op := it.Op(); op.Kind == gfx.OpFill {
			if op.Path == nil || len(op.Path.Pts) == 0 {
				t.Fatalf("fill without a path")
			}
			return op.Path.Pts[0].X
		}
	}
	t.Fatalf("no fill in the picture")
	return 0
}

func TestClassicDefaultRadius(t *testing.T) {
	sc := buildScreen(t, `element "E" {
  item A { pos 0 0; width 40; height 20 }
  item B { pos 0 40; width 60; height 1 }
}`, Options{})
	if !sc.Classic() {
		t.Fatal("a flat element is a classic diagram")
	}
	if got := firstFillX(t, placed(t, sc, "A").Gfx.Picture()); got != 8 {
		t.Errorf("radius of A = %v, want 8", got)
	}
	// A hairline is a divider: the classic renderer keeps it square.
	if got := firstFillX(t, placed(t, sc, "B").Gfx.Picture()); got != 0 {
		t.Errorf("radius of B = %v, want 0 for a hairline", got)
	}
}

func TestNestedItemUsesSceneDefaults(t *testing.T) {
	sc := buildScreen(t, `element "E" {
  item A { title A; item B { width 1; height 1 } }
}`, Options{})
	if sc.Classic() {
		t.Fatal("a nested item turns the element into a scene")
	}
	a := sc.tree.Kids[0]
	st := sc.p.styles[a]
	if st.radius != [4]float64{} {
		t.Errorf("scene radius = %v, want square corners", st.radius)
	}
	if border := gfx.RGBA(66, 66, 66, 1); st.border != border {
		t.Errorf("scene border = %+v, want the scene default %v", st.border, border)
	}
	text := sc.p.texts[a]
	if text == nil || text.padX != textPadX || text.padY != textPadY {
		t.Errorf("scene text padding = %+v, want %v x %v", text, textPadX, textPadY)
	}
}

// TestClassicLinkLabel draws the label of a link as text at the midpoint of its ends, in the border
// colour, when the link writes one; the arrow is still drawn.
func TestClassicLinkLabel(t *testing.T) {
	sc := buildScreen(t, `element "E" {
  item A { pos 0 0; width 40; height 20 }
  item B { pos 100 0; width 40; height 20 }
  link A B { label "yes"; display arrow }
}`, Options{})
	var lk *RNode
	for _, k := range sc.tree.Kids {
		if k.Kind == RLink {
			lk = k
		}
	}
	if lk == nil {
		t.Fatal("no link")
	}
	pic := sc.gfx[lk].Picture()
	if pic == nil {
		t.Fatal("link draws nothing")
	}
	var text string
	var tx, ty float64
	col := gfx.Color{}
	var it gfx.Iter
	it.Reset(pic)
	for it.Next() {
		op := it.Op()
		switch op.Kind {
		case gfx.OpTranslate:
			tx, ty = op.A, op.B
		case gfx.OpText:
			text, col = op.Text, op.Color
		}
	}
	if text != "yes" {
		t.Fatalf("label %q, want yes", text)
	}
	// The label box sits at the midpoint of the ends (y=10 between x=40 and x=100), 5 points along x.
	if tx < 40 || tx > 100 {
		t.Errorf("label x %v, want between the two boxes", tx)
	}
	if ty < 5 || ty > 30 {
		t.Errorf("label y %v, want near the line", ty)
	}
	if col.A == 0 {
		t.Errorf("label colour %+v, want an opaque border colour", col)
	}
}

func TestClassicLinkDrawsUnderItems(t *testing.T) {
	sc := buildScreen(t, `element "E" {
  item A { pos 0 0; width 40; height 20 }
  item B { pos 100 0; width 40; height 20 }
  link A B
}`, Options{})
	var kinds []string
	for _, n := range sc.Root.Children() {
		pic := n.Picture()
		if pic == nil {
			continue
		}
		kind := "item"
		var it gfx.Iter
		it.Reset(pic)
		for it.Next() {
			if op := it.Op(); op.Kind == gfx.OpStroke {
				kind = "link"
			}
		}
		kinds = append(kinds, kind)
	}
	if len(kinds) != 3 {
		t.Fatalf("children = %v, want the link and two items", kinds)
	}
	if kinds[0] != "link" {
		t.Errorf("order = %v, want the link first", kinds)
	}
}

func TestScreenShadows(t *testing.T) {
	const src = `element "E" {
  item A { pos 0 0; width 40; height 20; shadow -5 -5 5 }
}`
	for _, want := range []bool{false, true} {
		sc := buildScreen(t, src, Options{ScreenShadows: want})
		pic := placed(t, sc, "A").Gfx.Picture()
		var it gfx.Iter
		it.Reset(pic)
		seen := false
		for it.Next() {
			if op := it.Op(); op.Kind == gfx.OpFillShadow {
				seen = true
				if op.Shadow.Screen != want {
					t.Errorf("ScreenShadows %v: shadow.Screen = %v", want, op.Shadow.Screen)
				}
			}
		}
		if !seen {
			t.Fatal("no shadow in the picture")
		}
	}
}
