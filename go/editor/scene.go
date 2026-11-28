package editor

import "github.com/haiodo/tenniarb/go/scene"

// SceneKids are the nodes a node path goes through under n: the items, uses and links of an element,
// the items, uses, slots and links of an item, everything a use passes in its block.
func SceneKids(n *scene.Node) []*scene.Node {
	var out []*scene.Node
	for _, c := range n.Content {
		switch c.Kind {
		case scene.KItem, scene.KUse, scene.KLink:
			out = append(out, c)
		case scene.KSlot:
			if n.Kind == scene.KItem {
				out = append(out, c)
			}
		}
	}
	return out
}
