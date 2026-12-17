//go:build darwin

package main

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
)

type darwinProxyServiceBackup struct {
	Service string           `json:"service"`
	Web     macProxySettings `json:"web"`
	Secure  macProxySettings `json:"secure"`
}

type darwinProxyBackup struct {
	Address  string                     `json:"address"`
	Services []darwinProxyServiceBackup `json:"services"`
}

var darwinProxyMu sync.Mutex

func networkSetup(args ...string) (string, error) {
	cmd := exec.Command("/usr/sbin/networksetup", args...)
	output, err := cmd.CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("networksetup %s: %w: %s", strings.Join(args, " "), err, strings.TrimSpace(string(output)))
	}
	return string(output), nil
}

func darwinProxyBackupPath() string {
	return filepath.Join(guardianDir(), "system-proxy-backup.json")
}

func loadDarwinProxyBackup() (*darwinProxyBackup, error) {
	data, err := os.ReadFile(darwinProxyBackupPath())
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var backup darwinProxyBackup
	if err := json.Unmarshal(data, &backup); err != nil {
		return nil, fmt.Errorf("读取 macOS 代理备份失败：%w", err)
	}
	if backup.Address == "" || len(backup.Services) == 0 {
		return nil, fmt.Errorf("macOS 代理备份内容不完整")
	}
	return &backup, nil
}

func saveDarwinProxyBackup(backup *darwinProxyBackup) error {
	path := darwinProxyBackupPath()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	data, err := json.Marshal(backup)
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	f, err := os.OpenFile(tmp, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	if _, err := f.Write(data); err != nil {
		f.Close()
		os.Remove(tmp)
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		os.Remove(tmp)
		return err
	}
	if err := f.Close(); err != nil {
		os.Remove(tmp)
		return err
	}
	if err := os.Rename(tmp, path); err != nil {
		os.Remove(tmp)
		return err
	}
	return nil
}

func getDarwinProxy(service, kind string) (macProxySettings, error) {
	output, err := networkSetup("-get"+kind+"proxy", service)
	if err != nil {
		return macProxySettings{}, err
	}
	return parseMacProxySettings(output), nil
}

func setDarwinProxy(service, kind, host, port string) error {
	if _, err := networkSetup("-set"+kind+"proxy", service, host, port); err != nil {
		return err
	}
	_, err := networkSetup("-set"+kind+"proxystate", service, "on")
	return err
}

func setDarwinProxyState(service, kind string, enabled bool) error {
	state := "off"
	if enabled {
		state = "on"
	}
	_, err := networkSetup("-set"+kind+"proxystate", service, state)
	return err
}

func sameDarwinProxy(settings macProxySettings, address string) bool {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return false
	}
	gotPort, gotErr := strconv.Atoi(settings.Port)
	wantPort, wantErr := strconv.Atoi(port)
	return strings.EqualFold(settings.Server, host) && gotErr == nil && wantErr == nil && gotPort == wantPort
}

func restoreDarwinProxySetting(service, kind string, previous macProxySettings, address string) error {
	current, err := getDarwinProxy(service, kind)
	if err != nil {
		return err
	}
	if !sameDarwinProxy(current, address) {
		return nil
	}
	if previous.Server != "" && previous.Port != "" {
		if !validMacProxySettings(previous) {
			return fmt.Errorf("代理备份端口无效：%q", previous.Port)
		}
		if _, err := networkSetup("-set"+kind+"proxy", service, previous.Server, previous.Port); err != nil {
			return err
		}
	}
	return setDarwinProxyState(service, kind, previous.Enabled && current.Enabled)
}

func restoreDarwinProxyBackup(backup *darwinProxyBackup) error {
	var failures []string
	for _, service := range backup.Services {
		if err := restoreDarwinProxySetting(service.Service, "web", service.Web, backup.Address); err != nil {
			failures = append(failures, service.Service+" HTTP: "+err.Error())
		}
		if err := restoreDarwinProxySetting(service.Service, "secureweb", service.Secure, backup.Address); err != nil {
			failures = append(failures, service.Service+" HTTPS: "+err.Error())
		}
	}
	if len(failures) > 0 {
		return fmt.Errorf("恢复 macOS 系统代理失败：%s", strings.Join(failures, "；"))
	}
	if err := os.Remove(darwinProxyBackupPath()); err != nil && !os.IsNotExist(err) {
		return fmt.Errorf("删除 macOS 代理备份失败：%w", err)
	}
	return nil
}

func sysProxyTakeover(addr string) error {
	if _, _, err := net.SplitHostPort(addr); err != nil {
		return fmt.Errorf("本地代理地址无效：%w", err)
	}
	darwinProxyMu.Lock()
	defer darwinProxyMu.Unlock()

	if existing, err := loadDarwinProxyBackup(); err != nil {
		return err
	} else if existing != nil {
		if existing.Address == addr {
			return nil
		}
		if err := restoreDarwinProxyBackup(existing); err != nil {
			return err
		}
	}

	output, err := networkSetup("-listallnetworkservices")
	if err != nil {
		return err
	}
	services := parseMacNetworkServices(output)
	if len(services) == 0 {
		return fmt.Errorf("找不到可配置的 macOS 网络服务")
	}
	backup := &darwinProxyBackup{Address: addr}
	for _, service := range services {
		web, err := getDarwinProxy(service, "web")
		if err != nil {
			return err
		}
		secure, err := getDarwinProxy(service, "secureweb")
		if err != nil {
			return err
		}
		backup.Services = append(backup.Services, darwinProxyServiceBackup{Service: service, Web: web, Secure: secure})
	}
	if err := saveDarwinProxyBackup(backup); err != nil {
		return fmt.Errorf("保存 macOS 代理备份失败：%w", err)
	}
	host, port, _ := net.SplitHostPort(addr)
	for _, service := range services {
		if err := setDarwinProxy(service, "web", host, port); err != nil {
			restoreErr := restoreDarwinProxyBackup(backup)
			return fmt.Errorf("设置 %s 的 HTTP 系统代理失败：%v (回滚: %v)", service, err, restoreErr)
		}
		if err := setDarwinProxy(service, "secureweb", host, port); err != nil {
			restoreErr := restoreDarwinProxyBackup(backup)
			return fmt.Errorf("设置 %s 的 HTTPS 系统代理失败：%v (回滚: %v)", service, err, restoreErr)
		}
	}
	return nil
}

func restoreDarwinSystemProxy() error {
	darwinProxyMu.Lock()
	defer darwinProxyMu.Unlock()
	backup, err := loadDarwinProxyBackup()
	if err != nil || backup == nil {
		return err
	}
	return restoreDarwinProxyBackup(backup)
}

func sysProxyRestore() {
	if err := restoreDarwinSystemProxy(); err != nil {
		notifyUser("系统代理恢复失败", err.Error())
	}
}

func sysProxyCleanupStale() {
	if err := restoreDarwinSystemProxy(); err != nil {
		notifyUser("异常退出后的系统代理恢复失败", err.Error())
	}
}
