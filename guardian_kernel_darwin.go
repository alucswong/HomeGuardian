//go:build darwin

package main

import (
	_ "embed"
	"runtime"
)

// The universal app carries both official Mihomo builds so first launch does
// not depend on reaching GitHub from the user's network.
//
//go:embed assets/mihomo-darwin-amd64-compatible-v1.19.34.gz
var embeddedKernelDarwinAMD64 []byte

//go:embed assets/mihomo-darwin-arm64-v1.19.34.gz
var embeddedKernelDarwinARM64 []byte

var embeddedKernelZip []byte
var embeddedKernelGz []byte

func init() {
	switch runtime.GOARCH {
	case "amd64":
		embeddedKernelGz = embeddedKernelDarwinAMD64
	case "arm64":
		embeddedKernelGz = embeddedKernelDarwinARM64
	}
}
