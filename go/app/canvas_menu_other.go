//go:build linux || windows

package app

import "github.com/haiodo/gowt/swt"

func preventCtrlClickMenu(*swt.Canvas) {}
