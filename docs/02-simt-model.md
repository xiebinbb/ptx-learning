# 02 · SIMT 模型：warp、CTA、grid 与内建寄存器

## 三层组织

```
grid                     ← <<<gridDim, blockDim>>> 的第一个参数
└── CTA / block          ← blockDim 个线程，共享 shared memory
    └── warp             ← 32 个连续线程，硬件以 warp 为单位取指发射
        └── thread
```

一个 warp = 32 个 lane，**同一时刻执行同一条指令**（SIMT）。分支发散时，
硬件把两条路径各走一遍，用 active mask 屏蔽不参与的 lane —— 这就是「发散」的代价来源。

## 内建的特殊寄存器

这些不是普通寄存器，是只读的硬件状态，PTX 里直接按名字读：

| 特殊寄存器 | 含义 |
|---|---|
| `%tid.x/y/z` | 线程在 block 内的编号（0 .. blockDim-1） |
| `%ntid.x/y/z` | block 大小（= blockDim） |
| `%ctaid.x/y/z` | block 在 grid 内的编号 |
| `%nctaid.x/y/z` | grid 大小（= gridDim） |
| `%laneid` | 线程在 warp 内的编号（0..31） |
| `%warpid` | warp 在 SM 内的编号（不稳定，别用来做跨 warp 协调） |

`%tid` 等是 `.u32`（实际是 `.b32` 语义），用法固定：

```ptx
mov.u32 %r1, %tid.x;
mov.u32 %r2, %ctaid.x;
mov.u32 %r3, %ntid.x;
mad.lo.u32 %r1, %r2, %r3, %r1;   // 全局线程号
```

## 为什么索引常用 64 位

`gridDim * blockDim` 很容易超过 2^32（数组元素数也容易）。一旦可能溢出：

```ptx
// 错：32 位乘法静默溢出
mul.lo.u32 %r4, %r1, 4;

// 对：先零扩展到 64 位再乘，%r1 是 u32，结果进 64 位寄存器
mul.wide.u32 %rd4, %r1, 4;
add.s64      %rd5, %rd_base, %rd4;
```

`mul.wide.u32` 两个 32 位输入、64 位输出，是处理「索引 × 元素大小」的标准写法。

## 发散与谓词

PTX 里没有「if 块」，只有谓词：

```ptx
setp.lt.s32 %p1, %r1, 100;
@%p1 bra  L_done;      // 或直接 @%p1 执行单条指令
...
L_done:
ret;
```

`setp` 产生谓词，`@%p` / `@!%p` 做条件执行。分支与谓词化的选择会直接影响 SASS：
短分支常被 ptxas 谓词化成 predicated 指令，长分支才是真正的跳转。

## 练习

1. 写一个 kernel，用 `%laneid` 判断「是不是 warp 里第一个线程」，做 warp 内归约的雏形。
2. 故意把 `mul.wide.u32` 换成 `mul.lo.u32`，在 GPU 机器上跑 2^30 个元素，观察越界/错误结果。
3. 用 `setp` + 谓词写「偶数线程加、奇数线程减」，思考它和 `if (tid % 2)` 生成的 SASS 是否一样。
