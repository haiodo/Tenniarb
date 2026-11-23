package app

import (
	"github.com/ebitengine/purego/objc"
	"github.com/haiodo/gowt/swt"
)

func preventCtrlClickMenu(canvas *swt.Canvas) {
	canvas.AddMenuDetectListener(menuDetectFunc(func(e *swt.MenuDetectEvent) {
		if e.Detail != swt.MENU_MOUSE {
			return
		}
		app := objc.ID(objc.GetClass("NSApplication")).Send(objc.RegisterName("sharedApplication"))
		event := app.Send(objc.RegisterName("currentEvent"))
		if event == 0 {
			return
		}
		typ := objc.Send[uint64](event, objc.RegisterName("type"))
		button := objc.Send[int64](event, objc.RegisterName("buttonNumber"))
		flags := objc.Send[uint64](event, objc.RegisterName("modifierFlags"))
		if ctrlLeftMenu(typ, button, flags) {
			e.Doit = false
		}
	}))
}

func ctrlLeftMenu(typ uint64, button int64, flags uint64) bool {
	const nsLeftMouseDown = 1
	const nsControlFlag = 1 << 18
	return typ == nsLeftMouseDown && button == 0 && flags&nsControlFlag != 0
}
