#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

# 本机只安装了 CommandLineTools（没有完整 Xcode）时，SwiftPM 不会自动把
# CommandLineTools 里的 Testing.framework 路径传给编译器和链接器。
# 其他环境（包括 CI 上的完整 Xcode）直接运行 swift test。
#
# 另：测试文件 import AppKit 而不是 Foundation，是为了绕开仅安装 CLT 时
# Swift Testing 的 _Testing_Foundation cross-import overlay 问题。
if [ "$(xcode-select -p 2>/dev/null || true)" = "/Library/Developer/CommandLineTools" ]; then
  FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
  swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" "$@"
else
  swift test "$@"
fi
