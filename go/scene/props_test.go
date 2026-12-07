package scene_test

import (
	"bytes"
	"strings"
	"testing"

	"github.com/haiodo/gowt/gfx"
	"github.com/haiodo/tenniarb/go/scene"
)

func svgOf(t *testing.T, element string) (string, *scene.Screen) {
	t.Helper()
	screen, sc := build(t, load(t, "props.tenn"), element)
	var out bytes.Buffer
	if err := gfx.WriteSubtreeSVG(&out, sc, screen.Root, gfx.Rect{}, 1); err != nil {
		t.Fatal(err)
	}
	return out.String(), screen
}

func warned(s *scene.Screen, part string) bool {
	for _, w := range s.Warnings {
		if strings.Contains(w.Error(), part) {
			return true
		}
	}
	return false
}

func TestNameIsTextOnlyOutsideLayout(t *testing.T) {
	m := boxes(t, "props.tenn", "NameText")
	// name "Brain": 5 runes of 10.8 at 18 points, and the line box and inset of a leaf
	wantBox(t, m, "Brain", 0, 0, 5*runeWidth(18)+2*4, classicLine(18)+2*4)
	if len(m["Ctx.NoTitle"].Lines) != 0 || len(m["Ctx.Empty"].Lines) != 0 {
		t.Errorf("name drawn as text in a layout context: %v", m)
	}
	wantBox(t, m, "Ctx.NoTitle", 0, 0, 50, 10)
	wantBox(t, m, "Ctx.Titled", 0, 10, 2*runeWidth(18)+2*4, classicLine(18)+2*4)
}

// TestNameOfContainerIsNotText: an item that holds items is a box for them, so its name is a path
// segment; the leaf beside it still shows its name, as a classic diagram does.
func TestNameOfContainerIsNotText(t *testing.T) {
	_, svg := buildSrc(t, `element "E" {
    item "Card" {
        width 200; height 100
        item "Inner" { pos 10 10; width 50; height 20 }
    }
}`)
	if strings.Contains(svg, ">Card<") {
		t.Errorf("a container draws its name:\n%s", svg)
	}
	if !strings.Contains(svg, ">Inner<") {
		t.Errorf("a leaf outside the layout does not draw its name:\n%s", svg)
	}
}

func TestFontSizeNoClamp(t *testing.T) {
	m := boxes(t, "props.tenn", "Font")
	if got := m["Big"].H; got != classicBox(56, 1) { // the line box and the 4 point inset of a classic leaf
		t.Errorf("Big.H = %v", got)
	}
	s, _ := build(t, load(t, "props.tenn"), "Font")
	if !warned(s, "font-size: 0 is not above 0") {
		t.Errorf("no warning for font-size 0: %v", s.Warnings)
	}
	if got := m["Bad"].H; got != classicBox(18, 1) {
		t.Errorf("Bad.H = %v, want the default size", got)
	}
}

func TestHyphenWrap(t *testing.T) {
	m := boxes(t, "props.tenn", "Hyphen")
	if got := strings.Join(m["Box.H"].Lines, "|"); got != "aaaa-|bbbb" {
		t.Errorf("lines = %q", got)
	}
	// a hyphen with a space around it or at the start of a word is not a break point
	if got := strings.Join(m["Box.Dash"].Lines, "|"); got != "a - b -5" {
		t.Errorf("lines = %q", got)
	}
}

func TestOpacity(t *testing.T) {
	s, screen := svgOf(t, "Opacity")
	if !strings.Contains(s, "opacity") {
		t.Errorf("no opacity in:\n%s", s)
	}
	if !warned(screen, "opacity takes 0..1") {
		t.Errorf("no warning for opacity 2: %v", screen.Warnings)
	}
	if n := strings.Count(s, "opacity"); n != 1 {
		t.Errorf("%d opacity attributes, want 1", n)
	}
}

func TestHidden(t *testing.T) {
	screen, _ := build(t, load(t, "props.tenn"), "Hidden")
	if got, want := strings.Join(paths(screen), " "), " Row Row.A Row.C Kept"; got != want {
		t.Errorf("boxes = %q, want %q", got, want)
	}
	m := map[string]scene.Box{}
	for _, b := range screen.Boxes() {
		m[b.Path] = b
	}
	wantBox(t, m, "Row.C", 30, 0, 20, 10) // B takes no place and no gap
}

func TestIcon(t *testing.T) {
	s, screen := svgOf(t, "Icon")
	m := map[string]scene.Box{}
	for _, b := range screen.Boxes() {
		m[b.Path] = b
	}
	wantBox(t, m, "Sized.I", 0, 0, 20, 20)
	wantBox(t, m, "Sized.Hug", 20, 0, 10, 10) // the view box is the natural size
	if len(m["Sized.I"].Lines) != 0 {
		t.Errorf("an icon draws no name")
	}
	for _, part := range []string{"rgb(255,0,0)", "rgb(0,0,255)", "stroke-width=\"2\""} {
		if !strings.Contains(s, part) {
			t.Errorf("missing %q in:\n%s", part, s)
		}
	}
	// scaled by 2: the point (10,0) is at x=20
	if !strings.Contains(s, "20") {
		t.Errorf("no scaled coordinates:\n%s", s)
	}
	if !warned(screen, "path: not an SVG path") {
		t.Errorf("no warning for a bad path: %v", screen.Warnings)
	}
}

func TestFillRule(t *testing.T) {
	s, _ := svgOf(t, "FillRule")
	if n := strings.Count(s, `fill-rule="evenodd"`); n != 1 {
		t.Errorf("%d evenodd paths, want 1:\n%s", n, s)
	}
	tree, err := scene.LoadSource(t.TempDir(), "m.tenn", `element "E" {
  item "I" { path "M0 0H1V1Z"; fill-rule diag }
  item "L" { auto-layout row; item "C" { } }
}`)
	if err != nil {
		t.Fatalf("a value the engine cannot use is a warning, not an error: %v", err)
	}
	for _, d := range tree.Diagnostics() {
		if strings.Contains(d.Msg, "fill-rule takes one of") {
			return
		}
	}
	t.Errorf("no warning for fill-rule diag: %v", tree.Diagnostics())
}

func TestLayoutContextDefaults(t *testing.T) {
	s, _ := svgOf(t, "Defaults")
	// outside a layout context: white fill and black border; inside: only what is asked for
	if n := strings.Count(s, `fill="rgb(255,255,255)"/>`); n != 1 {
		t.Errorf("%d white fills, want 1 (the brain item):\n%s", n, s)
	}
	for _, part := range []string{"rgb(17,34,51)", "rgb(68,85,102)"} {
		if !strings.Contains(s, part) {
			t.Errorf("missing %q in:\n%s", part, s)
		}
	}
	// a leaf takes the grey border of its profile in a layout context too, so line-width has a border
	if !strings.Contains(s, `stroke-width="4"`) {
		t.Errorf("line-width drew no border:\n%s", s)
	}
	// black text on no fill, white text on a black fill
	if !strings.Contains(s, `rgb(255,255,255)">x<`) || !strings.Contains(s, `rgb(0,0,0)">y<`) {
		t.Errorf("text colors:\n%s", s)
	}
}

// An expression is normal in a classic diagram (go/render evaluates it); a scene build without an
// evaluator warns, while Load stays quiet: validate lays out without one on purpose.
func TestExpressionWarningOnlyInScenes(t *testing.T) {
	count := func(s *scene.Screen) int {
		n := 0
		for _, d := range s.Warnings {
			if strings.Contains(d.Msg, "expressions are not evaluated") {
				n++
			}
		}
		return n
	}
	screen := "element E {\n\titem Page { auto-layout column; width ${10 * 2} }\n}\n"
	if s, _ := buildSrc(t, screen); count(s) != 1 {
		t.Errorf("scene element: %d warnings, want 1", count(s))
	}
	classic := "element E {\n\titem A { pos 0 0; width 10 }\n}\n"
	if s, _ := buildSrc(t, classic); count(s) != 0 {
		t.Errorf("classic diagram: %d warnings", count(s))
	}
	tr, err := scene.LoadSource(t.TempDir(), "a.tenn", screen)
	if err != nil {
		t.Fatal(err)
	}
	for _, d := range tr.Diagnostics() {
		if strings.Contains(d.Msg, "expressions are not evaluated") {
			t.Errorf("Load warns about an expression: %v", d)
		}
	}
}

func TestSpacesInTitleAreKept(t *testing.T) {
	m := boxes(t, "props.tenn", "Spaces")
	// 6 per rune at font-size 10: leading and trailing spaces are text and widen a hugging leaf
	wantBox(t, m, "Col.Lead", 0, 0, 4*6+2*4, classicLine(10)+2*4)
	wantBox(t, m, "Col.Trail", 0, classicLine(10)+2*4, 4*6+2*4, classicLine(10)+2*4)
	wantBox(t, m, "Col.Plain", 0, 2*(classicLine(10)+2*4), 2*6+2*4, classicLine(10)+2*4)
	if got := strings.Join(m["Col.Lead"].Lines, "|"); got != "  ab" {
		t.Errorf("lines = %q", got)
	}
}

func TestExplicitWidthIsTheTextBox(t *testing.T) {
	m := boxes(t, "props.tenn", "TextBox")
	// 6 a rune at font-size 10 in text boxes of 78 and 77 points inside the 4 point inset of a leaf
	if got := strings.Join(m["Col.Fits"].Lines, "|"); got != "Expand levels" {
		t.Errorf("width 86 = text width 78 wraps: %q", got)
	}
	if got := strings.Join(m["Col.Wraps"].Lines, "|"); got != "Expand|levels" {
		t.Errorf("text box 77 lines = %q", got)
	}
}

func TestPaddingInsetsLeafText(t *testing.T) {
	m := boxes(t, "props.tenn", "LeafPadding")
	// font 18: the fraction of 10.8 is kept, the line box is the classic one, plus 2 * 8 on each axis,
	// with or without auto-layout
	wantBox(t, m, "Col.Ignored", 0, 0, runeWidth(18)+2*8, classicLine(18)+2*8)
	wantBox(t, m, "Col.Own", 0, classicLine(18)+2*8, runeWidth(18)+2*8, classicLine(18)+2*8)
}

// A bare title with spaces is several arguments in a scene; a classic diagram drops them, as go/render did.
// The message shows the line to write, not an example: a file that writes `title Gap and padding` has to
// read `title "Gap and padding"` back, and a canned example made it look like the value in the file.
func TestTitleWithSpacesRejected(t *testing.T) {
	_, err := scene.LoadSource(t.TempDir(), "a.tenn", `element "E" { item A { auto-layout column; title Gap and padding } }`)
	if err == nil || !strings.Contains(err.Error(), `title takes one value: quote the words, title "Gap and padding"`) {
		t.Fatalf("error %v", err)
	}
	if !strings.Contains(err.Error(), "a.tenn:1:44") {
		t.Errorf("the error does not point at the title: %v", err)
	}
}
