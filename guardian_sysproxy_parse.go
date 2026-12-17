package main

import (
	"strconv"
	"strings"
)

type macProxySettings struct {
	Enabled bool   `json:"enabled"`
	Server  string `json:"server"`
	Port    string `json:"port"`
}

func parseMacProxySettings(output string) macProxySettings {
	var settings macProxySettings
	for _, line := range strings.Split(output, "\n") {
		key, value, ok := strings.Cut(strings.TrimSpace(line), ":")
		if !ok {
			continue
		}
		switch strings.ToLower(strings.TrimSpace(key)) {
		case "enabled":
			settings.Enabled = strings.EqualFold(strings.TrimSpace(value), "yes")
		case "server":
			settings.Server = strings.TrimSpace(value)
		case "port":
			settings.Port = strings.TrimSpace(value)
		}
	}
	return settings
}

func parseMacNetworkServices(output string) []string {
	var services []string
	for _, line := range strings.Split(output, "\n") {
		service := strings.TrimSpace(line)
		if service == "" || strings.HasPrefix(service, "*") || strings.HasPrefix(strings.ToLower(service), "an asterisk") {
			continue
		}
		services = append(services, service)
	}
	return services
}

func validMacProxySettings(settings macProxySettings) bool {
	port, err := strconv.Atoi(settings.Port)
	return settings.Server != "" && err == nil && port > 0 && port <= 65535
}
