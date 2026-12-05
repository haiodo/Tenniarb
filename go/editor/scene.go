package editor

import (
	"slices"

	"github.com/haiodo/tenniarb/go/scene"
)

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

// SceneDropPlace is the parent and index for MoveNodeToEdit of a dragged scene row. The index
// counts the kids without it, as MoveNodeToEdit does; ok is false for a drop that changes nothing.
func SceneDropPlace(dragged, target *scene.Node, zone DropZone) (parent *scene.Node, index int, ok bool) {
	if dragged == nil || target == nil || target == dragged {
		return nil, 0, false
	}
	kids := SceneKids(target)
	if zone == DropInto {
		if own := slices.Index(kids, dragged); own >= 0 {
			if own == len(kids)-1 {
				return nil, 0, false
			}
			return target, len(kids) - 1, true
		}
		return target, len(kids), true
	}
	parent = target.Parent
	if parent == nil {
		return nil, 0, false
	}
	kids = SceneKids(parent)
	at := slices.Index(kids, target)
	if at < 0 {
		return nil, 0, false
	}
	if zone == DropAfter {
		at++
	}
	if own := slices.Index(kids, dragged); own >= 0 {
		if at == own || at == own+1 {
			return nil, 0, false
		}
		if own < at {
			at--
		}
	}
	return parent, at, true
}
