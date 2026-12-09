//go:build darwin || linux || windows

package app

import (
	"testing"

	"github.com/haiodo/tenniarb/go/editor"
)

func TestLinkRouteChoice(t *testing.T) {
	set := func(args ...string) editor.Prop {
		var p editor.Prop
		p.Set = true
		for _, a := range args {
			p.Args = append(p.Args, editor.Arg{Text: a})
		}
		return p
	}
	mixed := editor.Prop{Mixed: true}
	cases := []struct {
		name          string
		route, layout editor.Prop
		want          string
	}{
		{"neither", editor.Prop{}, editor.Prop{}, "straight"},
		{"elbow", set("elbow"), editor.Prop{}, "elbow"},
		{"curve", editor.Prop{}, set("quad"), "curve"},
		{"elbow wins over a stale quad", set("elbow"), set("quad"), "elbow"},
		{"a route word is not an elbow", set("orthogonal"), editor.Prop{}, "straight"},
		{"mixed route", mixed, editor.Prop{}, ""},
		{"mixed layout", editor.Prop{}, mixed, ""},
	}
	for _, c := range cases {
		if got := linkRouteChoice(c.route, c.layout); got != c.want {
			t.Errorf("%s: linkRouteChoice = %q, want %q", c.name, got, c.want)
		}
	}
}
