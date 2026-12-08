# 04 · 练习计划：从 01-add 到 grid-stride kernel

这份文档是一份**可交付的学习任务**，不是讲义。它把 00–03 四页讲义的练习收敛成
一个明确的目标：亲手写出 `examples/04-grid-stride.ptx`，让 `make check` 兜底，并说明
每一行为什么这么写。

讲义回答「是什么」，这份文档回答「做到什么程度算学会」。

## 先决条件

动手前，下面几项应该已经能自己解释清楚（对应讲义页码）：

| 自查项 | 依据 | 不确定就回去读 |
|---|---|---|
| `.version` / `.target` / `.address_size` 三者各管什么 | [00-versions.md](00-versions.md) | 第 1 节 |
| `.reg .b32 %r<N>` 里的 `<N>` 是**数量**不是上界编号 | [01-isa-basics.md](01-isa-basics.md) | 「寄存器类」 |
| `%tid` `%ntid` `%ctaid` `%nctaid` 分别是什么、范围多大 | [02-simt-model.md](02-simt-model.md) | 「内建的特殊寄存器」 |
| 为什么索引计算要用 `mul.wide.u32` 而不是 `mul.lo.u32` | [02-simt-model.md](02-simt-model.md) | 「为什么索引常用 64 位」 |
| `ld.global` 下标的单位是字节，不是元素下标 | [03-memory-spaces.md](03-memory-spaces.md) | 「声明」末段 |

自检方式：能不看讲义口述出上表右列的内容。做不到就先读，直接写会卡在 `make check` 的报错上。

## 任务

新增一个文件 `examples/04-grid-stride.ptx`，实现 C 里的 grid-stride 循环：

```c
__global__ void add_strided(const int *a, const int *b, int *c, unsigned n) {
    for (unsigned i = blockIdx.x * blockDim.x + threadIdx.x; i < n; i += gridDim.x * blockDim.x)
        c[i] = a[i] + b[i];
}
```

与 `examples/01-add.ptx` 的区别只有三点，但这三点覆盖了本工程最常踩的坑：

1. **多一个标量参数 `n`**：kernel 参数不只有指针，`ld.param.u32` 和 `ld.param.u64` 要分开用；
2. **多了边界谓词**：`i < n` 必须用 `setp` + `@%p` / `bra` 表达，PTX 没有 `if`；
3. **多了循环**：`i += stride` 要重新计算偏移，寄存器复用，容易写漏声明。

### 必须用到的指令

| 指令 | 覆盖讲义 | 在这里的作用 |
|---|---|---|
| `mov.u32 %r, %tid.x` 等 | 02 | 拿内建寄存器 |
| `mad.lo.u32` | 02 | `blockIdx * blockDim + threadIdx` |
| `ld.param.u32` / `ld.param.u64` | 03 | 取 `n` 与三个指针 |
| `setp.lt.u32` + `@%p bra` | 02 | 循环条件与边界判断 |
| `mul.wide.u32` + `add.s64` | 02 | 元素下标 → 字节偏移 |
| `ld.global.u32` / `st.global.u32` | 03 | 访存 |

## 验收标准（硬性）

任务是否完成，只看下面五条，全过才算交付：

| # | 验收项 | 检查方式 |
|---|---|---|
| 1 | `.version 8.5`、`.target sm_75`、`.address_size 64` 三个首部齐全且精确 | `make check` |
| 2 | 寄存器声明数量覆盖实际使用（用 `%r9` 却只声明 `%r<8>` 会被抓） | `make check` |
| 3 | 大括号配平、每个 `.entry` 以 `ret;` 结束 | `make check` + 人工 |
| 4 | 有 GPU 机器时 `ptxas -arch=sm_75 examples/04-grid-stride.ptx -o /tmp/04.cubin` 组装通过 | 手动机器 |
| 5 | 注释按 `01-add.ptx` 的分段风格：每段说明「这一步在算什么」 | 人工 |

**不允许**为了让检查通过去改 `tests/test_ptx_lint.py` 的 `PINNED_VERSION` / `PINNED_TARGET`，
也不允许把自己的示例塞进 `ADVANCED` 白名单——那是给 `cp.async`、TMA 这类真需要 sm_80+ 的
示例准备的（见 [00-versions.md](00-versions.md)「高级特性怎么放行」）。

## 分步拆解

一次写完容易乱，按下面四步推进，每步都能独立验证：

### L1 · 骨架与版本头（10 分钟）

只写首部 + 空的 `.entry` + 一个 `.reg` 声明 + `ret;`。

```bash
make check          # 此刻应该已经绿，先确认版本头没写错
```

检查点：如果 `make check` 报「`.version` 是 X，本仓库钉的是 8.5」，回去改首部，
不要改检查器。

### L2 · 参数与线程号（20 分钟）

补上四个 `.param`、三个 `ld.param`、`%tid` / `%ctaid` / `%ntid` / `%nctaid` 的读取，
用 `mad.lo.u32` 算出起始下标 `i0`，用 `%nctaid * %ntid` 算出 stride。

检查点：`make check` 仍绿，且心里能说清 `%r` 每个编号存的是什么。

### L3 · 循环与谓词（30 分钟）

加标签 `L_loop:`、`setp.lt.u32 %p, %i, %n`、`@!%p bra L_done;`，循环体里做一次
`c[i] = a[i] + b[i]`，末尾 `i += stride` 后 `bra L_loop;`。

检查点：`make check` 绿；用纸笔把 `n = 10`、`blockDim = 4`、`gridDim = 1` 走一遍，
确认只写 10 个元素、不越界。

### L4 · 注释与提交（20 分钟）

按 `01-add.ptx` 的格式补注释：文件头说明「这是什么、对照哪个 C 版本」，正文按
「全局线程号 / 取参数 / 字节偏移 / 读写」分段。

检查点：`make check` 全绿，`git status` 只多了一个文件。

## 常见失败模式

`make check` 的四种报错与对应的真实错误，正好是本任务最容易踩的坑：

| 报错 | 真实原因 | 修法 |
|---|---|---|
| `缺少 .address_size` | 抄了只写两行的旧例子 | 首部补齐三行，顺序不重要但都要有 |
| `寄存器 %r9 超出声明范围（只声明了 8 个 %r<8>）` | 循环里多加了临时寄存器但忘了加声明数量 | 数一遍实际用到的最大编号，`<N>` 至少是最大编号 + 1 |
| `未声明的寄存器 %i` | 用 `%i` 这种语义名字却没声明 | 要么声明 `%r` 系列按编号用，要么声明成 `%i` 并保持命名一致 |
| `大括号不配平` | 加了 `L_done:` 标签后忘了关 `}` | 缩进对齐后重数一遍 |

还有一个检查器抓不到、但上机一定炸的错误：**`mul.lo.u32` 算字节偏移**。
`i * 4` 在 `i > 2^30` 时溢出，必须 `mul.wide.u32 %rd, %i, 4`。检查器只看结构，
这个要靠自己按 [02-simt-model.md](02-simt-model.md) 的规则判断。

## 提交规范

沿用仓库现有的提交风格（`git log` 可查），一个提交只做一件事：

```bash
git add examples/04-grid-stride.ptx
git commit -m "feat: 新增 04-grid-stride 示例（grid-stride 循环 + 边界谓词）"
git push
```

CI 会自动跑 `make check`（见 `.github/workflows/check.yml`）。**push 前先在本地跑一遍**，
别让 CI 替你发现低级错误。

## 提交清单

交付前逐条打勾：

- [ ] `examples/04-grid-stride.ptx` 已创建，命名符合 `NN-<topic>.ptx`
- [ ] 首部三行：`.version 8.5` / `.target sm_75` / `.address_size 64`
- [ ] 寄存器声明数量 ≥ 实际使用的最大编号 + 1
- [ ] 边界谓词用 `setp` + `@!%p bra`，没有越界写
- [ ] 字节偏移用 `mul.wide.u32`，不是 `mul.lo.u32`
- [ ] 注释分段风格与 `01-add.ptx` 一致
- [ ] 本地 `make check` 全绿
- [ ] 没有改 `tests/`、没有动 `ADVANCED` 白名单
- [ ] 有 GPU 机器的话，`ptxas -arch=sm_75` 组装通过（并在提交信息里注明验证环境）

## 可选进阶

完成主任务后，按难度递增挑一个，写进 `examples/` 并保持 `make check` 全绿：

| 编号建议 | 内容 | 预期踩到的坑 |
|---|---|---|
| `05-shared-reduce.ptx` | 用 `.shared` 做块内归约，配 `bar.sync 0` | 忘记同步 → 数据竞争；索引按字节算错 |
| `06-bank-conflict.ptx` | `sdata[32]` 与 `sdata[33]` 两版转置 | 只在 GPU 上能看出差异，本机只能核对指令形态 |
| `07-cp-async.ptx` | `cp.async` 流水线（需 sm_80） | 必须进 `ADVANCED` 白名单，`.version` 仍是 8.5 |

进阶示例的判定标准与主任务相同：`make check` 绿 + 有 GPU 时组装通过 + 注释说明为什么这么写。
