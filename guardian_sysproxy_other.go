//go:build !windows && !darwin

package main

func sysProxyTakeover(addr string) error { return nil }
func sysProxyRestore()                   {}
func sysProxyCleanupStale()              {}
