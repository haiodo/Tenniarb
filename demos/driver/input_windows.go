//go:build windows

package main

import (
	"fmt"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var (
	user32                  = syscall.NewLazyDLL("user32.dll")
	procEnumWindows         = user32.NewProc("EnumWindows")
	procGetWindowTextW      = user32.NewProc("GetWindowTextW")
	procGetClientRect       = user32.NewProc("GetClientRect")
	procGetWindowRect       = user32.NewProc("GetWindowRect")
	procClientToScreen      = user32.NewProc("ClientToScreen")
	procSetWindowPos        = user32.NewProc("SetWindowPos")
	procSendInput           = user32.NewProc("SendInput")
	procGetSystemMetrics    = user32.NewProc("GetSystemMetrics")
	procSetForegroundWindow = user32.NewProc("SetForegroundWindow")
)

const (
	mouseEventMove     = 0x0001
	mouseEventDown     = 0x0002
	mouseEventUp       = 0x0004
	mouseEventAbsolute = 0x8000

	keyEventUp      = 0x0002
	keyEventUnicode = 0x0004

	swpNoZOrder   = 0x0004
	swpShowWindow = 0x0040
	smCxScreen    = 0
	smCyScreen    = 1
)

type window struct{ hwnd uintptr }

type point struct{ x, y int32 }

type rectangle struct{ left, top, right, bottom int32 }

// enumState feeds the package-level EnumWindows callback: NewCallback cannot be called per poll.
var enumState struct {
	title string
	found uintptr
}

var enumProc = syscall.NewCallback(func(hwnd, _ uintptr) uintptr {
	var buf [512]uint16
	n, _, _ := procGetWindowTextW.Call(hwnd, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
	if n == 0 {
		return 1
	}
	if strings.HasPrefix(syscall.UTF16ToString(buf[:n]), enumState.title) {
		enumState.found = hwnd
		return 0
	}
	return 1
})

func findWindow(title string) (*window, error) {
	enumState.title, enumState.found = title, 0
	procEnumWindows.Call(enumProc, 0)
	if enumState.found == 0 {
		return nil, fmt.Errorf("no window named %q", title)
	}
	return &window{hwnd: enumState.found}, nil
}

func (w *window) rect() (rect, error) {
	var client rectangle
	if ok, _, err := procGetClientRect.Call(w.hwnd, uintptr(unsafe.Pointer(&client))); ok == 0 {
		return rect{}, fmt.Errorf("GetClientRect: %v", err)
	}
	origin := point{}
	if ok, _, err := procClientToScreen.Call(w.hwnd, uintptr(unsafe.Pointer(&origin))); ok == 0 {
		return rect{}, fmt.Errorf("ClientToScreen: %v", err)
	}
	return rect{
		X: int(origin.x), Y: int(origin.y),
		W: int(client.right - client.left), H: int(client.bottom - client.top),
	}, nil
}

// place sizes the outer window to the frame plus the client size the scenario asks for.
func (w *window) place(width, height int) error {
	var outer, client rectangle
	procGetWindowRect.Call(w.hwnd, uintptr(unsafe.Pointer(&outer)))
	procGetClientRect.Call(w.hwnd, uintptr(unsafe.Pointer(&client)))
	frameW := int(outer.right-outer.left) - int(client.right-client.left)
	frameH := int(outer.bottom-outer.top) - int(client.bottom-client.top)
	procSetWindowPos.Call(w.hwnd, 0, 0, 0, uintptr(width+frameW), uintptr(height+frameH),
		swpNoZOrder|swpShowWindow)
	procSetForegroundWindow.Call(w.hwnd)
	time.Sleep(600 * time.Millisecond)
	return nil
}

func startEnvironment(string, int, int) (func(), error) { return func() {}, nil }

// captureArgs films the desktop rectangle of the window: gdigrab has no per-window input.
func captureArgs(at rect) []string {
	return []string{
		"-f", "gdigrab", "-draw_mouse", "1", "-framerate", "25",
		"-offset_x", strconv.Itoa(at.X), "-offset_y", strconv.Itoa(at.Y),
		"-video_size", fmt.Sprintf("%dx%d", at.W, at.H),
		"-i", "desktop",
	}
}

type wininput struct{}

func newInput() (input, error) { return wininput{}, nil }

type mouseInput struct {
	dx, dy    int32
	mouseData uint32
	flags     uint32
	time      uint32
	extra     uintptr
}

type keyInput struct {
	vk, scan uint16
	flags    uint32
	time     uint32
	extra    uintptr
}

// inputEvent is INPUT: the type, padding, then the 32-byte union.
type inputEvent struct {
	typ uint32
	_   uint32
	mouseInput
}

func send(ev *inputEvent) error {
	n, _, err := procSendInput.Call(1, uintptr(unsafe.Pointer(ev)), unsafe.Sizeof(*ev))
	if n == 0 {
		return fmt.Errorf("SendInput: %v", err)
	}
	return nil
}

func mouseEvent(x, y int, flags uint32) inputEvent {
	ev := inputEvent{mouseInput: mouseInput{flags: flags | mouseEventAbsolute}}
	if width, _, _ := procGetSystemMetrics.Call(smCxScreen); width > 1 {
		ev.dx = int32(x) * 65535 / int32(width-1)
	}
	if height, _, _ := procGetSystemMetrics.Call(smCyScreen); height > 1 {
		ev.dy = int32(y) * 65535 / int32(height-1)
	}
	return ev
}

func keyEvent(vk, scan uint16, flags uint32) inputEvent {
	ev := inputEvent{}
	*(*keyInput)(unsafe.Pointer(&ev.mouseInput)) = keyInput{vk: vk, scan: scan, flags: flags}
	return ev
}

func (wininput) Move(x, y int) error {
	ev := mouseEvent(x, y, mouseEventMove)
	return send(&ev)
}

func (wininput) Click(x, y int) error {
	move := mouseEvent(x, y, mouseEventMove)
	if err := send(&move); err != nil {
		return err
	}
	time.Sleep(120 * time.Millisecond)
	down := mouseEvent(x, y, mouseEventDown)
	if err := send(&down); err != nil {
		return err
	}
	time.Sleep(40 * time.Millisecond)
	up := mouseEvent(x, y, mouseEventUp)
	return send(&up)
}

var pressed *inputEvent

func (wininput) ButtonPress() error {
	ev := mouseEvent(0, 0, mouseEventDown)
	// Absolute flags would move the pointer back to the corner: press where it is.
	ev.flags = mouseEventDown
	pressed = &ev
	return send(&ev)
}

func (wininput) ButtonRelease() error {
	ev := mouseEvent(0, 0, mouseEventUp)
	ev.flags = mouseEventUp
	if pressed != nil {
		ev = *pressed
		ev.flags = mouseEventUp
		pressed = nil
	}
	return send(&ev)
}

func (wininput) Type(text string) error {
	for _, unit := range utf16Encode(text) {
		down := keyEvent(0, unit, keyEventUnicode)
		if err := send(&down); err != nil {
			return err
		}
		time.Sleep(20 * time.Millisecond)
		up := keyEvent(0, unit, keyEventUnicode|keyEventUp)
		if err := send(&up); err != nil {
			return err
		}
	}
	return nil
}

var windowsKeys = map[string]uint16{
	"Return": 0x0D, "Enter": 0x0D, "Escape": 0x1B, "Tab": 0x09, "Space": 0x20,
	"Backspace": 0x08, "Delete": 0x2E, "Left": 0x25, "Up": 0x26, "Right": 0x27, "Down": 0x28,
	"Home": 0x24, "End": 0x23, "PageUp": 0x21, "PageDown": 0x22,
}

var windowsModifiers = map[string]uint16{
	"ctrl": 0x11, "control": 0x11, "shift": 0x10, "alt": 0x12, "option": 0x12,
	"super": 0x5B, "win": 0x5B, "cmd": 0x5B,
}

func (wininput) Key(name string) error {
	parts := strings.Split(name, "+")
	var mods []uint16
	for _, p := range parts[:len(parts)-1] {
		vk, ok := windowsModifiers[strings.ToLower(p)]
		if !ok {
			return fmt.Errorf("unknown modifier %q in key %q", p, name)
		}
		mods = append(mods, vk)
	}
	vk, ok := windowsVirtualKey(parts[len(parts)-1])
	if !ok {
		return fmt.Errorf("unknown key %q", name)
	}
	for _, mod := range mods {
		ev := keyEvent(mod, 0, 0)
		if err := send(&ev); err != nil {
			return err
		}
	}
	if ev := keyEvent(vk, 0, 0); send(&ev) != nil {
		return fmt.Errorf("SendInput key %q", name)
	}
	up := keyEvent(vk, 0, keyEventUp)
	if err := send(&up); err != nil {
		return err
	}
	for i := len(mods) - 1; i >= 0; i-- {
		ev := keyEvent(mods[i], 0, keyEventUp)
		send(&ev)
	}
	return nil
}

func windowsVirtualKey(key string) (uint16, bool) {
	if vk, ok := windowsKeys[key]; ok {
		return vk, true
	}
	if len(key) == 1 {
		c := key[0]
		if c >= 'a' && c <= 'z' {
			c -= 'a' - 'A'
		}
		if (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
			return uint16(c), true
		}
	}
	return 0, false
}

func utf16Encode(text string) []uint16 {
	var units []uint16
	for _, r := range text {
		if r >= 0x10000 {
			r -= 0x10000
			units = append(units, uint16(0xD800+(r>>10)), uint16(0xDC00+(r&0x3FF)))
			continue
		}
		units = append(units, uint16(r))
	}
	return units
}
