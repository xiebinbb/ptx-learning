#!/usr/bin/env bash
# gen-ptx.sh — 把 examples/*.cu 编成 PTX，输出到 build/。
#
# 用法：./tools/gen-ptx.sh            # 自动找可用的 clang
#       LLVM_CLANG=/path/to/clang++ ./tools/gen-ptx.sh
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build

find_clang() {
    for c in "${LLVM_CLANG:-}" /opt/homebrew/opt/llvm/bin/clang++ /usr/local/opt/llvm/bin/clang++; do
        [ -n "$c" ] || continue
        command -v "$c" >/dev/null 2>&1 || continue
        if printf 'extern "C" __global__ void k(){}\n' |
           "$c" -x cuda --cuda-device-only -S -target nvptx64-nvidia-cuda -o /dev/null - 2>/dev/null; then
            echo "$c"; return 0
        fi
    done
    return 1
}

CC="$(find_clang)" || {
    echo "错误：找不到支持 NVPTX 的 clang。" >&2
    echo "  brew install llvm" >&2
    echo "  然后：make ptx LLVM_CLANG=/opt/homebrew/opt/llvm/bin/clang++" >&2
    exit 1
}
echo "使用编译器：$CC"

shopt -s nullglob
files=(examples/*.cu)
[ ${#files[@]} -gt 0 ] || { echo "examples/ 下没有 .cu 文件"; exit 0; }

for f in "${files[@]}"; do
    name="$(basename "${f%.cu}")"
    out="build/${name}.ptx"
    "$CC" -x cuda --cuda-device-only -S -target nvptx64-nvidia-cuda -O3 \
          -o "$out" "$f"
    echo "  $f -> $out ($(grep -c '^\s*\.' "$out" 2>/dev/null || echo 0) 行指令)"
done
echo "完成"
