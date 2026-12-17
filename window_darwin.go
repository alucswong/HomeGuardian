//go:build darwin

package main

import (
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

func runNativeWindow(addr string) bool {
	executable, err := os.Executable()
	if err != nil {
		notifyUser("HomeGuardian", "无法定位应用程序："+err.Error())
		return true
	}
	helper := filepath.Join(filepath.Dir(executable), "HomeGuardianWindow")
	if info, err := os.Stat(helper); err != nil || !info.Mode().IsRegular() {
		notifyUser("HomeGuardian", "原生界面组件缺失，请重新安装应用")
		return true
	}

	ownsServer := false
	if !panelAlive(addr) {
		cmd := exec.Command(executable, "--serve")
		applyHidden(cmd)
		if err := cmd.Start(); err != nil {
			notifyUser("HomeGuardian", "启动后台服务失败："+err.Error())
			return true
		}
		ownsServer = true
		for i := 0; i < 40 && !panelAlive(addr); i++ {
			time.Sleep(250 * time.Millisecond)
		}
		if !panelAlive(addr) {
			if err := cmd.Process.Kill(); err != nil {
				notifyUser("HomeGuardian", "停止未就绪的后台服务失败："+err.Error())
			}
			notifyUser("HomeGuardian", "后台服务启动超时")
			return true
		}
	}

	url := "http://" + addr + "/"
	if err := exec.Command(helper, url).Run(); err != nil {
		if ownsServer {
			stopNativeServer(addr)
		}
		notifyUser("HomeGuardian", "原生窗口启动失败："+err.Error())
		return true
	}
	if ownsServer {
		stopNativeServer(addr)
	}
	return true
}

func launchAction(mutexExists bool) string {
	if mutexExists {
		return "show-existing"
	}
	return "open-window"
}

func stopNativeServer(addr string) {
	client := &http.Client{Timeout: 3 * time.Second}
	resp, err := client.Post("http://"+addr+"/api/exit", "application/json", nil)
	if err != nil {
		if panelAlive(addr) {
			notifyUser("HomeGuardian", "关闭后台服务失败："+err.Error())
		}
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		notifyUser("HomeGuardian", fmt.Sprintf("关闭后台服务失败（HTTP %d）", resp.StatusCode))
	}
}
