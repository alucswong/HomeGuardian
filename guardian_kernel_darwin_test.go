//go:build darwin

package main

import (
	"runtime"
	"testing"
)

func TestDarwinKernelEmbedded(t *testing.T) {
	if len(embeddedKernelGz) < 1<<20 {
		t.Fatalf("embedded Mihomo kernel for %s is missing", runtime.GOARCH)
	}
}
