//go:build darwin

package main

import (
	"fmt"
	"os/exec"
	"strings"
	"syscall"
)

func applyHidden(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
}

func openBrowser(url string) {
	if err := exec.Command("open", url).Start(); err != nil {
		notifyUser("HomeGuardian", "无法打开浏览器："+err.Error())
	}
}

func notifyUser(title, text string) {
	escape := func(value string) string {
		return strings.NewReplacer(`\`, `\\`, `"`, `\"`, "\n", `\n`, "\r", `\r`).Replace(value)
	}
	script := fmt.Sprintf(`display notification "%s" with title "%s"`, escape(text), escape(title))
	if err := exec.Command("osascript", "-e", script).Start(); err != nil {
		fmt.Printf("[%s] %s\n", title, text)
	}
}
