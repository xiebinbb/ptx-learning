#!/usr/bin/env bash
# check-env.sh — 探测本机 / 远端能拿到哪些 PTX 相关工具。
#
# 用法：./tools/check-env.sh
set -u

ok()   { printf '  \033[32m✓\033[0m %s\n' "$1"; }
no()   { printf '  \033[31m✗\033[0m %s\n' "$1"; }
info() { printf '  \033[36m·\033[0m %s\n' "$1"; }

echo "PTX 工具链探测"
echo

echo "本机（$(uname -s) $(uname -m)）"

if command -v nvcc >/dev/null 2>&1; then
    ok "nvcc: $(nvcc --version | tail -1)"
else
    no "nvcc 不存在（没有 CUDA Toolkit）"
fi

if command -v ptxas >/dev/null 2>&1; then
    ok "ptxas: $(command -v ptxas)"
else
    no "ptxas 不存在，手写 PTX 无法在本地组装"
fi

if command -v nvdisasm >/dev/null 2>&1; then
    ok "nvdisasm 可用（能看 SASS）"
else
    no "nvdisasm 不存在（看不到 SASS）"
fi

if command -v nvidia-smi >/dev/null 2>&1; then
    ok "GPU: $(nvidia-smi --query-gpu=name --format=csv,noheader | head -1)"
else
    no "没有 NVIDIA GPU（kernel 无法执行）"
fi

echo
echo "PTX 生成（不需要 GPU）"

# Apple clang 没有 NVPTX 后端；Homebrew LLVM 才有。
for cc in /opt/homebrew/opt/llvm/bin/clang++ /usr/local/opt/llvm/bin/clang++ clang++; do
    if command -v "$cc" >/dev/null 2>&1; then
        if printf 'extern "C" __global__ void k(){}\n' |
           "$cc" -x cuda --cuda-device-only -S -target nvptx64-nvidia-cuda -o /dev/null - 2>/dev/null; then
            ok "可用：$cc 能生成 NVPTX"
            info "用它跑：make ptx LLVM_CLANG=$cc"
            found=1
        fi
    fi
done

if [ "${found:-0}" -ne 1 ]; then
    no "没有能生成 NVPTX 的 clang"
    info "安装：brew install llvm（约 1.5 GB）"
fi

echo
echo "建议"
if command -v nvidia-smi >/dev/null 2>&1; then
    echo "  这台机器有 GPU：可以执行 kernel、用 nvdisasm 看 SASS、用 ncu 做 profiler。"
else
    echo "  本机只能读/写 PTX 并做静态校验（make check）。"
    echo "  要真正执行，用有 NVIDIA GPU 的 Linux 机器或 Colab（T4 免费）。"
fi
