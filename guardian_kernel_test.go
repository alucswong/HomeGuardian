package main

import (
	"archive/zip"
	"bytes"
	"compress/gzip"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func makeKernelZip(t *testing.T, content []byte) []byte {
	t.Helper()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	w, err := zw.Create("mihomo-windows-amd64.exe")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := w.Write(content); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func TestExtractKernelZipAtomic(t *testing.T) {
	dir := t.TempDir()
	kp := filepath.Join(dir, "mihomo-vtest.exe")
	content := bytes.Repeat([]byte("MZ"), 1024)
	if err := extractKernelZip(makeKernelZip(t, content), kp); err != nil {
		t.Fatalf("释放失败: %v", err)
	}
	got, err := os.ReadFile(kp)
	if err != nil || !bytes.Equal(got, content) {
		t.Fatalf("释放内容不一致 err=%v len=%d", err, len(got))
	}
	// 临时文件不应残留
	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if strings.Contains(e.Name(), ".tmp-") {
			t.Fatalf("临时文件残留: %s", e.Name())
		}
	}
}

func TestExtractKernelGz(t *testing.T) {
	dir := t.TempDir()
	kp := filepath.Join(dir, "mihomo-darwin-arm64")
	content := bytes.Repeat([]byte("kernel"), 1024)
	var compressed bytes.Buffer
	zw := gzip.NewWriter(&compressed)
	if _, err := zw.Write(content); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := extractKernelGz(compressed.Bytes(), kp); err != nil {
		t.Fatalf("release gzip kernel: %v", err)
	}
	got, err := os.ReadFile(kp)
	if err != nil || !bytes.Equal(got, content) {
		t.Fatalf("extracted kernel mismatch: err=%v size=%d", err, len(got))
	}
	info, err := os.Stat(kp)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm()&0o111 == 0 {
		t.Fatalf("extracted kernel is not executable: mode=%v", info.Mode().Perm())
	}
}

func TestIsKernelCrash(t *testing.T) {
	if !isKernelCrash(errors.New("exit status 0xc0000005")) {
		t.Fatal("0xc0000005 应判为内核崩溃")
	}
	if !isKernelCrash(errors.New("exit status 0xC0000135")) {
		t.Fatal("0xc0000135 应判为内核崩溃")
	}
	if isKernelCrash(errors.New("exit status 1")) {
		t.Fatal("配置错误 exit 1 不应判为崩溃")
	}
	if isKernelCrash(nil) {
		t.Fatal("nil 不应判为崩溃")
	}
}

func TestKernelPathVersioned(t *testing.T) {
	if !strings.Contains(kernelPath(), mihomoVersion) {
		t.Fatalf("内核路径应带版本号绕开旧缓存: %s", kernelPath())
	}
	if runtime.GOOS == "darwin" {
		if !strings.Contains(kernelPath(), runtime.GOARCH) {
			t.Fatalf("macOS 内核缓存路径应包含架构名: %s", kernelPath())
		}
	} else if !strings.Contains(kernelPath(), "compatible") {
		t.Fatalf("内核路径应带 compatible 后缀绕开 v14 的 v3 缓存: %s", kernelPath())
	}
}

func TestKernelIntactRejectsCorrupt(t *testing.T) {
	dir := t.TempDir()
	kp := filepath.Join(dir, "mihomo.exe")
	// >1MB 但内容不对：旧逻辑会放行，新逻辑在有内嵌包时必须拒绝；
	// 无内嵌包（Linux 测试）只查大小，跳过哈希断言。
	os.WriteFile(kp, bytes.Repeat([]byte("X"), 2<<20), 0o755)
	if len(embeddedKernelZip) > 0 && kernelIntact(kp) {
		t.Fatal("损坏缓存不应判为完好")
	}
	if kernelIntact(filepath.Join(dir, "不存在.exe")) {
		t.Fatal("不存在的文件不应判为完好")
	}
}
