# HarmonyOS Go runtime support

[简体中文](README.zh-CN.md) · **English** · [HarmonyOS guide](../README.en.md)

The included BSD-licensed patch comes from [openharmony-command-package/go-patch, revision 1e9165a](https://github.com/openharmony-command-package/go-patch/tree/1e9165af1a9b7cf5e701f5af99300bfbb36e7abf). The project port names the Go target `openharmony` and supports OHOS musl dynamic thread-local storage. The patch was authored for Go 1.27.3 and checked with `git apply --check` against a separate copy of Go 1.27.4. See [LICENSE.go-patch](LICENSE.go-patch) and [NOTICE.go-patch.md](NOTICE.go-patch.md).

The SHA-256 of the patch is `35eb154bfb544f121f1b7ee9af22c494fc1771986f96cd6b30177485da51f688`. Do not patch an existing installation. From the `harmony` directory, run `bash scripts/prepare-go.sh` to create a separate toolchain, or set `OHOS_GO_HOME` to an equivalent toolchain. Build outputs contain the Go runtime and the compiled application. The compiler stays on the build machine.
