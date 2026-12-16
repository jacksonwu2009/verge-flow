# HarmonyOS 的 Go 运行时支持

**简体中文** · [English](README.md) · [鸿蒙构建指南](../README.md)

这里的补丁采用 BSD 许可，来自 [openharmony-command-package/go-patch 的 1e9165a 版本](https://github.com/openharmony-command-package/go-patch/tree/1e9165af1a9b7cf5e701f5af99300bfbb36e7abf)。它将 Go 目标系统命名为 `openharmony`，并支持 OHOS musl 的动态线程本地存储。补丁最初为 Go 1.27.3 编写，已在构建机的 Go 1.27.4 独立源码副本上用 `git apply --check` 核对。许可及来源见 [LICENSE.go-patch](LICENSE.go-patch) 和 [NOTICE.go-patch.md](NOTICE.go-patch.md)。

补丁的 SHA-256 为 `35eb154bfb544f121f1b7ee9af22c494fc1771986f96cd6b30177485da51f688`。请保留原有 Go 安装，在 `harmony` 目录执行 `bash scripts/prepare-go.sh` 创建独立工具链，或通过 `OHOS_GO_HOME` 指向已有的兼容工具链。构建产物包含 Go 运行时和编译后的应用，编译器保留在构建机上。
