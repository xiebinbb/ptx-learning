# 00 · 版本契约（先读这一页）

PTX 是**带版本号的虚拟 ISA**：`.version` 决定你能用哪些指令，`.target` 决定那些指令在哪个硬件上成立。
两者不钉死，讲义、示例、CI、GPU 机器会各说各话——学的时候以为对，一上机就报
`Unsupported .version` 或 `ptxas fatal : Unsupported gpu architecture`。

所以本工程**钉死一组版本**，全仓库一致，并且用 `make check` 强制检查。

## 钉住的版本

| 项目 | 值 | 位置 |
|---|---|---|
| PTX ISA | `.version 8.5` | 每个 `examples/*.ptx` 首部 |
| 目标架构 | `.target sm_75` | 每个 `examples/*.ptx` 首部 |
| 地址宽度 | `.address_size 64` | 每个 `examples/*.ptx` 首部 |
| 工具链镜像 | `nvidia/cuda:12.6.3-devel-ubuntu22.04` | CI / 本地 Docker |
| 编译器上限 | ptxas 12.6，最高接受 `.version 8.5` | 同上 |

`make check` 会校验：每个示例的 `.version` 必须**恰好**是 `8.5`，`.target` 必须是
`sm_75`，除非它在 `tests/test_ptx_lint.py` 的 `ADVANCED` 白名单里（见下）。

## 为什么是这三个数

**为什么 `.target sm_75` 而不是 `sm_70`：**
CUDA 13.0 起，Maxwell / Pascal / Volta 的离线编译支持被移除（
[CUDA Features Archive](https://docs.nvidia.com/cuda/cuda-features-archive/index.html)）。
钉 `sm_70` 等于把整条工具链锁死在 CUDA 12.x，以后想用新 ptxas 就得推翻重来。
`sm_75`（Turing）在 CUDA 13.x 里仍然支持，且 **Colab 免费档的 T4 正好是 sm_75**，
写出来的 cubin 可以直接跑，不用 PTX JIT。

**为什么 `.version 8.5` 而不是最新：**
8.5 已经覆盖到 Hopper 的关键特性：`cp.async`（8.0 / sm_80）、
`cp.async.bulk` + TMA（8.0 / sm_90）、`wgmma`（8.3 / sm_90）。
再往上是 8.7+ 的 Blackwell（sm_100/120）内容，本工程不碰——没有硬件，学了也没法验证。
反过来，8.5 是 CUDA 12.5/12.6 的天花板，镜像好拉、驱动要求低（≥ 560）。

**为什么不用 PTX 7.0（文档旧值）：**
7.0 是 CUDA 11.0 时代的版本，连 `cp.async` 都没有。它的唯一好处是「够老」，
但代价是从第 4 章开始的所有现代内容都写不了。

## CUDA ↔ PTX 版本对照（常用区间）

| CUDA Toolkit | PTX ISA | 备注 |
|---|---|---|
| 11.0 – 11.4 | 7.0 – 7.4 | 老讲义常见 7.0 |
| 11.8 | 7.8 | |
| 12.0 | 8.0 | 引入 `cp.async`（sm_80） |
| 12.1 – 12.4 | 8.1 – 8.4 | |
| 12.5 – 12.6 | 8.5 | **本工程钉这档** |
| 12.7 | 8.6 | |
| 12.8 | 8.7 | |
| 12.9 | 8.8 | 最后支持 sm_70 的稳定线 |
| 13.0 | 9.0 | 移除 Maxwell/Pascal/Volta |
| 13.5 | 9.5 | 当前最新 |

完整表见官方 [PTX ISA release history](https://docs.nvidia.com/cuda/parallel-thread-execution/#release-notes-ptx-release-history)；
上表只列了常用的几档，新版本以官方为准。

## 高级特性怎么放行

需要 sm_80 / sm_90 的示例（例如 `cp.async` 流水线、TMA），走白名单：

```python
# tests/test_ptx_lint.py
ADVANCED = {
    "10-cp-async.ptx": ("sm_80", "cp.async 需要 Ampere 及以上"),
    "11-tma.ptx":      ("sm_90", "cp.async.bulk / TMA 需要 Hopper"),
}
```

白名单里的文件 `.version` 仍是 `8.5`，只放宽 `.target`。这样：
- 默认示例在任何 sm_75+ 的机器上都能跑；
- 高级示例在文件头注释里写明所需硬件，`make check` 允许但会记录；
- 在 T4 上跑高级示例会失败——这是**预期**，不是 bug。

## 升级版本的正确姿势

改版本是一次全仓库动作，按顺序做，别只改一个数字：

1. 改本页表格 + `tests/test_ptx_lint.py` 的 `PINNED_VERSION` / `PINNED_TARGET`；
2. 改所有 `examples/*.ptx` 首部；
3. 改 `docs/*.md` 里出现的版本片段（`grep -rn "\.version" docs/`）；
4. 跑 `make check`，必须全绿；
5. 在 `docs/CHANGELOG-versions.md` 记一行：为什么升、升到哪、哪些示例受影响。

## 练习

1. 故意把 `examples/01-add.ptx` 的 `.version` 改成 `9.0`，跑 `make check`，看它报什么错。
2. 把 `.target` 改成 `sm_60`，思考：为什么 `make check` 应该拒绝它（提示：本仓库的硬件下界是 sm_75）。
