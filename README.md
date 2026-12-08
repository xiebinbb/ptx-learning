# ptx-learning

系统学习 NVIDIA **PTX**（Parallel Thread Execution，GPU 的虚拟指令集）的实验工程。

CUDA C 经过 nvcc 前端 → NVVM/LLVM IR → **PTX** → ptxas → **SASS**（真实机器码）。
PTX 是「人还能读懂」和「机器真正执行」之间的那一层，也是理解编译器做了什么的抓手：
register pressure、shared memory bank conflict、指令融合、SASS 长什么样，都要回到 PTX 看。

## 本机的现实（很重要）

这台机器是 Apple Silicon + macOS，**没有 NVIDIA GPU，也没有 CUDA 工具链**（`nvcc` / `ptxas` / `nvidia-smi` 都不存在）。
所以本工程分三种使用方式：

| 方式 | 能做什么 | 需要什么 |
|---|---|---|
| 阅读 + 手写 PTX | 读文档、改 `examples/*.ptx`、用 `make check` 做静态校验 | 本机即可 |
| 生成 PTX | 把 `examples/*.cu` 编成 PTX 看编译器产物 | `brew install llvm`（约 1.5 GB） |
| 真正执行 | 跑 kernel、`nvdisasm` 反汇编看 SASS | 有 NVIDIA GPU 的 Linux 机器 / Colab |

`make check` 是本机唯一能跑的自动化验证，它检查：
- 结构完整（`.version` / `.target` / `.address_size` / `.entry`）
- 大括号配平
- **寄存器声明与使用是否一致**（用了 `%r9` 但只声明 `%r<4>` 会报错）

## 版本契约（先读）

PTX 带版本号，**不钉死就会三处漂移**：讲义写一套、示例写一套、CI 的 ptxas 又是另一套。
本工程钉死一组，`make check` 强制检查：

| 项目 | 值 | 为什么 |
|---|---|---|
| PTX ISA | `.version 8.5` | 覆盖到 Hopper（`cp.async` / TMA / `wgmma`），且是 CUDA 12.6 的天花板 |
| 目标架构 | `.target sm_75` | Colab 免费 T4 正好是 sm_75；CUDA 13 起已不再支持 sm_70 |
| 工具链 | CUDA 12.6（`nvidia/cuda:12.6.3-devel-ubuntu22.04`） | 镜像好拉，驱动要求 ≥ 560 |

完整理由、CUDA ↔ PTX 对照表、以及「升级版本的 5 个步骤」见
[docs/00-versions.md](docs/00-versions.md)。

## 快速开始

```bash
make check          # 静态校验所有示例（本机可跑）
./tools/check-env.sh  # 看看本机 / 远端能拿到什么工具链
make ptx            # .cu -> build/*.ptx（需要 brew llvm）
```

## 目录

```
docs/       讲义：00 版本契约 / 01 ISA 基础 / 02 SIMT 模型 / 03 内存空间 / 04 练习计划
examples/   手写 PTX 与对应 CUDA C 的对照示例
tools/      环境探测、PTX 生成脚本
tests/      PTX 静态校验器（unittest）
build/      生成物（已 gitignore）
```

## 学习路线

0. [docs/00-versions.md](docs/00-versions.md) — 先定版本：`.version` / `.target` 是什么，为什么钉 8.5 / sm_75
1. [docs/01-isa-basics.md](docs/01-isa-basics.md) — PTX 是什么、指令长什么样、寄存器类
2. [docs/02-simt-model.md](docs/02-simt-model.md) — warp / CTA / grid，`%tid` `%ctaid` 从哪来
3. [docs/03-memory-spaces.md](docs/03-memory-spaces.md) — `.global` `.shared` `.local` `.const` 的差别
4. 对照阅读 `examples/01-add.ptx`（手写）与 `examples/02-vector-add.cu`（编译器视角）
5. [docs/04-practice-plan.md](docs/04-practice-plan.md) — 可交付练习：写 `examples/04-grid-stride.ptx`，以 `make check` 验收
6. 每章末尾的「练习」都写进 `examples/`，用 `make check` 兜底

## 练习约定

- 新示例命名 `examples/NN-<topic>.ptx`，编号递增
- 手写 PTX 必须能在 `ptxas` 下组装通过，提交前在 GPU 机器上验证一次
- 每加一个示例，`make check` 必须仍然通过
