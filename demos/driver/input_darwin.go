//go:build darwin && cgo

package main

/*
#cgo LDFLAGS: -framework ApplicationServices
#include <ApplicationServices/ApplicationServices.h>
#include <string.h>
#include <unistd.h>

static void demoMove(double x, double y) {
	CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(x, y), kCGMouseButtonLeft);
	if (e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
}

static void demoButton(int down, double x, double y) {
	CGEventType t = down ? kCGEventLeftMouseDown : kCGEventLeftMouseUp;
	CGEventRef e = CGEventCreateMouseEvent(NULL, t, CGPointMake(x, y), kCGMouseButtonLeft);
	if (e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
}

static void demoText(const UniChar *s, int n) {
	CGEventRef down = CGEventCreateKeyboardEvent(NULL, 0, true);
	CGEventRef up = CGEventCreateKeyboardEvent(NULL, 0, false);
	CGEventKeyboardSetUnicodeString(down, (UniCharCount)n, s);
	CGEventKeyboardSetUnicodeString(up, (UniCharCount)n, s);
	CGEventPost(kCGHIDEventTap, down);
	CGEventPost(kCGHIDEventTap, up);
	CFRelease(down); CFRelease(up);
}

static void demoKey(int code, int down, CGEventFlags flags) {
	CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, down != 0);
	CGEventSetFlags(e, flags);
	CGEventPost(kCGHIDEventTap, e);
	CFRelease(e);
}

static int demoFindWindow(const char *title, double *x, double *y, double *w, double *h) {
	CFStringRef prefix = CFStringCreateWithCString(NULL, title, kCFStringEncodingUTF8);
	CFArrayRef list = CGWindowListCopyWindowInfo(
		kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
	int found = 0;
	if (list) {
		for (CFIndex i = 0; i < CFArrayGetCount(list) && !found; i++) {
			CFDictionaryRef d = (CFDictionaryRef)CFArrayGetValueAtIndex(list, i);
			CFStringRef name = (CFStringRef)CFDictionaryGetValue(d, kCGWindowName);
			if (!name || CFGetTypeID(name) != CFStringGetTypeID() || !CFStringHasPrefix(name, prefix)) continue;
			CFDictionaryRef b = (CFDictionaryRef)CFDictionaryGetValue(d, kCGWindowBounds);
			CGRect r;
			if (b && CGRectMakeWithDictionaryRepresentation(b, &r)) {
				*x = r.origin.x; *y = r.origin.y; *w = r.size.width; *h = r.size.height;
				found = 1;
			}
		}
		CFRelease(list);
	}
	CFRelease(prefix);
	return found;
}

static int demoAxFrame(AXUIElementRef e, double *x, double *y, double *w, double *h) {
	CFTypeRef position = NULL, size = NULL;
	int ok = 0;
	if (AXUIElementCopyAttributeValue(e, kAXPositionAttribute, &position) == kAXErrorSuccess &&
		AXUIElementCopyAttributeValue(e, kAXSizeAttribute, &size) == kAXErrorSuccess) {
		CGPoint p;
		CGSize s;
		if (AXValueGetValue((AXValueRef)position, kAXValueCGPointType, &p) &&
			AXValueGetValue((AXValueRef)size, kAXValueCGSizeType, &s)) {
			*x = p.x; *y = p.y; *w = s.width; *h = s.height;
			ok = 1;
		}
	}
	if (position) CFRelease(position);
	if (size) CFRelease(size);
	return ok;
}

// demoContentRect returns the content area of the window in screen coordinates: the window's largest
// AXGroup child is the content view, the title bar stays outside it.
static int demoContentRect(const char *title, double *x, double *y, double *w, double *h) {
	CFStringRef prefix = CFStringCreateWithCString(NULL, title, kCFStringEncodingUTF8);
	CFArrayRef list = CGWindowListCopyWindowInfo(
		kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
	int pid = 0;
	if (list) {
		for (CFIndex i = 0; i < CFArrayGetCount(list) && pid == 0; i++) {
			CFDictionaryRef d = (CFDictionaryRef)CFArrayGetValueAtIndex(list, i);
			CFStringRef name = (CFStringRef)CFDictionaryGetValue(d, kCGWindowName);
			if (!name || CFGetTypeID(name) != CFStringGetTypeID() || !CFStringHasPrefix(name, prefix)) continue;
			CFNumberRef owner = (CFNumberRef)CFDictionaryGetValue(d, kCGWindowOwnerPID);
			if (owner) CFNumberGetValue(owner, kCFNumberIntType, &pid);
		}
		CFRelease(list);
	}
	CFRelease(prefix);
	if (pid == 0) return 0;

	int found = 0;
	AXUIElementRef app = AXUIElementCreateApplication((pid_t)pid);
	CFTypeRef windows = NULL;
	if (AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &windows) == kAXErrorSuccess) {
		for (CFIndex i = 0; i < CFArrayGetCount((CFArrayRef)windows) && !found; i++) {
			AXUIElementRef win = (AXUIElementRef)CFArrayGetValueAtIndex((CFArrayRef)windows, i);
			CFTypeRef winTitle = NULL;
			if (AXUIElementCopyAttributeValue(win, kAXTitleAttribute, &winTitle) != kAXErrorSuccess) continue;
			int same = CFGetTypeID(winTitle) == CFStringGetTypeID() &&
				CFStringHasPrefix((CFStringRef)winTitle, prefix);
			CFRelease(winTitle);
			if (!same) continue;
			CFTypeRef kids = NULL;
			if (AXUIElementCopyAttributeValue(win, kAXChildrenAttribute, &kids) != kAXErrorSuccess) continue;
			double best = 0;
			for (CFIndex k = 0; k < CFArrayGetCount((CFArrayRef)kids); k++) {
				AXUIElementRef kid = (AXUIElementRef)CFArrayGetValueAtIndex((CFArrayRef)kids, k);
				CFTypeRef role = NULL;
				if (AXUIElementCopyAttributeValue(kid, kAXRoleAttribute, &role) != kAXErrorSuccess) continue;
				int group = CFGetTypeID(role) == CFStringGetTypeID() &&
					CFStringCompare((CFStringRef)role, kAXGroupRole, 0) == kCFCompareEqualTo;
				CFRelease(role);
				if (!group) continue;
				double kx, ky, kw, kh;
				if (!demoAxFrame(kid, &kx, &ky, &kw, &kh)) continue;
				if (kw * kh > best) {
					best = kw * kh;
					*x = kx; *y = ky; *w = kw; *h = kh;
					found = 1;
				}
			}
			CFRelease(kids);
		}
		CFRelease(windows);
	}
	CFRelease(app);
	return found;
}
*/
import "C"

import (
	"fmt"
	"math"
	"os/exec"
	"strings"
	"time"
	"unicode/utf16"
	"unsafe"
)

type window struct{ title string }

func findWindow(title string) (*window, error) {
	cTitle := C.CString(title)
	defer C.free(unsafe.Pointer(cTitle))
	var x, y, w, h C.double
	if C.demoFindWindow(cTitle, &x, &y, &w, &h) == 0 {
		// A window without Screen Recording permission has no name at all.
		return nil, fmt.Errorf("no window named %q: grant Screen Recording to the terminal", title)
	}
	return &window{title: title}, nil
}

// frame is the window rectangle the window server reports: the title bar is inside it.
func (w *window) frame() (rect, error) {
	cTitle := C.CString(w.title)
	defer C.free(unsafe.Pointer(cTitle))
	var x, y, width, height C.double
	if C.demoFindWindow(cTitle, &x, &y, &width, &height) == 0 {
		return rect{}, fmt.Errorf("no window named %q", w.title)
	}
	return rect{X: int(math.Round(float64(x))), Y: int(math.Round(float64(y))),
		W: int(math.Round(float64(width))), H: int(math.Round(float64(height)))}, nil
}

// rect is the content area the steps are measured in: the content view, without the title bar.
func (w *window) rect() (rect, error) {
	cTitle := C.CString(w.title)
	defer C.free(unsafe.Pointer(cTitle))
	var x, y, width, height C.double
	if C.demoContentRect(cTitle, &x, &y, &width, &height) == 0 {
		return rect{}, fmt.Errorf("no content view in window %q: grant Accessibility to the terminal", w.title)
	}
	return rect{X: int(math.Round(float64(x))), Y: int(math.Round(float64(y))),
		W: int(math.Round(float64(width))), H: int(math.Round(float64(height)))}, nil
}

// place sizes the window so its content area is exactly width by height. System Events sizes
// the frame with its title bar, so the second set adds the measured frame-to-content delta.
func (w *window) place(width, height int) error {
	size := rect{W: width, H: height}
	var frame, client rect
	for attempt := 0; attempt < 2; attempt++ {
		if err := w.setBounds(size.W, size.H); err != nil {
			return err
		}
		var err error
		if frame, err = w.frame(); err != nil {
			return err
		}
		if client, err = w.rect(); err != nil {
			return err
		}
		if abs(client.W-width) <= 1 && abs(client.H-height) <= 1 {
			return nil
		}
		size = rect{W: width + frame.W - client.W, H: height + frame.H - client.H}
	}
	return fmt.Errorf("window %q: the content area is %dx%d after setting the frame %dx%d, want %dx%d",
		w.title, client.W, client.H, frame.W, frame.H, width, height)
}

// setBounds asks System Events for a window position and size, which needs Accessibility.
func (w *window) setBounds(width, height int) error {
	script := fmt.Sprintf(
		`tell application "System Events" to tell process %q to set {position, size} of window 1 to {{0, 0}, {%d, %d}}`,
		appProcess, width, height)
	if out, err := exec.Command("osascript", "-e", script).CombinedOutput(); err != nil {
		return fmt.Errorf("osascript place %s: %v: %s", appProcess, err, out)
	}
	time.Sleep(600 * time.Millisecond)
	return nil
}

func startEnvironment(string, int, int) (func(), error) { return func() {}, nil }

// captureArgs crops the display to the window: avfoundation films the whole screen.
func captureArgs(at rect) []string {
	return []string{
		"-f", "avfoundation", "-framerate", "25", "-capture_cursor", "1", "-i", "1:none",
		"-vf", fmt.Sprintf("crop=%d:%d:%d:%d", at.W, at.H, at.X, at.Y),
	}
}

type cginput struct{}

func newInput() (input, error) {
	if C.AXIsProcessTrusted() == 0 {
		return nil, fmt.Errorf("the terminal needs the Accessibility permission: System Settings > Privacy & Security > Accessibility")
	}
	return cginput{}, nil
}

func (cginput) Move(x, y int) error { C.demoMove(C.double(x), C.double(y)); return nil }
func (cginput) Click(x, y int) error {
	C.demoMove(C.double(x), C.double(y))
	time.Sleep(120 * time.Millisecond)
	C.demoButton(1, C.double(x), C.double(y))
	time.Sleep(40 * time.Millisecond)
	C.demoButton(0, C.double(x), C.double(y))
	return nil
}
func (cginput) ButtonPress() error   { return nil }
func (cginput) ButtonRelease() error { return nil }

func (cginput) Type(text string) error {
	units := utf16.Encode([]rune(text))
	if len(units) == 0 {
		return nil
	}
	C.demoText((*C.UniChar)(unsafe.Pointer(&units[0])), C.int(len(units)))
	time.Sleep(40 * time.Millisecond)
	return nil
}

var darwinKeys = map[string]int{
	"Return": 36, "Enter": 76, "Escape": 53, "Tab": 48, "Space": 49, "Delete": 51,
	"Backspace": 51, "Left": 123, "Right": 124, "Down": 125, "Up": 126,
	"Home": 115, "End": 119, "PageUp": 116, "PageDown": 121,
}

var darwinModifiers = map[string]C.CGEventFlags{
	"ctrl": C.kCGEventFlagMaskControl, "control": C.kCGEventFlagMaskControl,
	"alt": C.kCGEventFlagMaskAlternate, "option": C.kCGEventFlagMaskAlternate,
	"shift": C.kCGEventFlagMaskShift,
	"super": C.kCGEventFlagMaskCommand, "cmd": C.kCGEventFlagMaskCommand,
}

func (cginput) Key(name string) error {
	parts := strings.Split(name, "+")
	var flags C.CGEventFlags
	for _, p := range parts[:len(parts)-1] {
		f, ok := darwinModifiers[strings.ToLower(p)]
		if !ok {
			return fmt.Errorf("unknown modifier %q in key %q", p, name)
		}
		flags |= f
	}
	key := parts[len(parts)-1]
	code, ok := darwinCode(key)
	if !ok {
		return fmt.Errorf("unknown key %q", name)
	}
	C.demoKey(C.int(code), 1, flags)
	C.demoKey(C.int(code), 0, flags)
	return nil
}

func darwinCode(key string) (int, bool) {
	if code, ok := darwinKeys[key]; ok {
		return code, true
	}
	if len(key) == 1 {
		c := strings.ToUpper(key)[0]
		if c >= 'A' && c <= 'Z' {
			return int(c - 'A'), true
		}
		if c >= '0' && c <= '9' {
			digits := []int{29, 18, 19, 20, 21, 23, 22, 26, 28, 25}
			return digits[c-'0'], true
		}
	}
	return 0, false
}
