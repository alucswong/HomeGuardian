package main

import (
	"reflect"
	"testing"
)

func TestParseMacProxySettings(t *testing.T) {
	got := parseMacProxySettings("Enabled: Yes\nServer: 127.0.0.1\nPort: 17890\nAuthenticated Proxy Enabled: 0\n")
	want := macProxySettings{Enabled: true, Server: "127.0.0.1", Port: "17890"}
	if got != want {
		t.Fatalf("parseMacProxySettings() = %#v, want %#v", got, want)
	}
}

func TestParseMacNetworkServices(t *testing.T) {
	got := parseMacNetworkServices("An asterisk (*) denotes that a network service is disabled.\nWi-Fi\n*USB Ethernet\nThunderbolt Bridge\n")
	want := []string{"Wi-Fi", "Thunderbolt Bridge"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("parseMacNetworkServices() = %#v, want %#v", got, want)
	}
}

func TestValidMacProxySettings(t *testing.T) {
	for _, tc := range []struct {
		settings macProxySettings
		want     bool
	}{
		{macProxySettings{Server: "proxy.example", Port: "8080"}, true},
		{macProxySettings{Server: "", Port: "8080"}, false},
		{macProxySettings{Server: "proxy.example", Port: "0"}, false},
		{macProxySettings{Server: "proxy.example", Port: "70000"}, false},
	} {
		if got := validMacProxySettings(tc.settings); got != tc.want {
			t.Errorf("validMacProxySettings(%#v) = %v, want %v", tc.settings, got, tc.want)
		}
	}
}
