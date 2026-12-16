# HarmonyOS Go runtime support

The included BSD-licensed patch comes from [openharmony-command-package/go-patch, revision 1e9165a](https://github.com/openharmony-command-package/go-patch/tree/1e9165af1a9b7cf5e701f5af99300bfbb36e7abf). The project port names the Go target openharmony and supports OHOS musl dynamic thread-local storage. The patch was authored for Go 1.27.3 and applied with git apply --check to a private copy of the Go 1.27.4 source shipped on the build machine. See LICENSE.go-patch and NOTICE.go-patch.md.

Patch SHA-256 is 35eb154bfb544f121f1b7ee9af22c494fc1771986f96cd6b30177485da51f688. Do not patch an existing installation. Run scripts/prepare-go.sh to create a private toolchain, or set OHOS_GO_HOME to an equivalent toolchain. Build outputs contain the Go runtime and compiled application, not the compiler.
