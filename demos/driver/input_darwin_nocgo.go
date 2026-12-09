//go:build darwin && !cgo

package main

import (
	"errors"
	"time"
)

// Without cgo there is no CGEventPost: the darwin build compiles for a check of the scenario
// paths, but cannot drive the app. Build on a Mac with cgo for a recording.
type window struct{ title string }

func findWindow(string) (*window, error) { return nil, errNoCgo }
func (w *window) rect() (rect, error)    { return rect{}, errNoCgo }
func (w *window) place(int, int) error   { return errNoCgo }
func startEnvironment(string, int, int) (func(), error) {
	return func() {}, nil
}
func captureArgs(at rect) []string { return nil }

type cginput struct{}

func newInput() (input, error) { return nil, errNoCgo }

func (cginput) Move(int, int) error  { return errNoCgo }
func (cginput) Click(int, int) error { return errNoCgo }
func (cginput) ButtonPress() error   { return errNoCgo }
func (cginput) ButtonRelease() error { return errNoCgo }
func (cginput) Type(string) error    { return errNoCgo }
func (cginput) Key(string) error     { return errNoCgo }

var errNoCgo = errors.New("this darwin binary was built without cgo: CGEventPost needs CGO_ENABLED=1 on a Mac")

var _ = time.Second
