#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
export DEVECO_STUDIO_HOME="${DEVECO_STUDIO_HOME:-/Applications/DevEco-Studio.app/Contents}"
export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$DEVECO_STUDIO_HOME/sdk}"
export OHOS_SDK_HOME="${OHOS_SDK_HOME:-$DEVECO_SDK_HOME/default/openharmony}"
export OHOS_NDK_HOME="${OHOS_NDK_HOME:-$OHOS_SDK_HOME/native}"
if [[ -d "$DEVECO_STUDIO_HOME/jbr/Contents/Home" ]]; then
    export JAVA_HOME="$DEVECO_STUDIO_HOME/jbr/Contents/Home"
else
    export JAVA_HOME="${JAVA_HOME:-$DEVECO_STUDIO_HOME/jbr}"
fi
export PATH="$DEVECO_STUDIO_HOME/tools/ohpm/bin:$DEVECO_STUDIO_HOME/tools/hvigor/bin:$DEVECO_STUDIO_HOME/tools/node/bin:$JAVA_HOME/bin:$OHOS_SDK_HOME/toolchains:$OHOS_NDK_HOME/llvm/bin:$PATH"
export VF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")"/../.. && pwd)"
export VF_HARMONY="$VF_ROOT/harmony"
export VF_BUILD="$VF_ROOT/build/harmony"
mkdir -p "$VF_BUILD"
