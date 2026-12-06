# 01 · PTX 是什么，指令长什么样

## 编译流水线里的位置

```
CUDA C/C++
   │  nvcc 前端（clang-based）
   ▼
NVVM IR（LLVM IR 的一个方言，加了 address space、内建变量等）
   │  libnvvm
   ▼
PTX（虚拟 ISA，文本，向前兼容）
   │  ptxas（每个 sm_XX 各自一份）
   ▼
SASS（真实机器码，二进制，不保证向前兼容）
```

关键区别：

- **PTX 是虚拟的**：寄存器数量无上限（物理上每线程 255 个），指令是「逻辑」的，
  ptxas 负责分配物理寄存器、调度、插桩。
- **PTX 有版本号**：`.version 8.5` 表示 ISA 版本，`.target sm_75` 表示目标架构。
  新指令要求更高的 `.version` 或 `.target`，写错 ptxas 会直接拒绝。
  本工程钉住的版本见 [00-versions.md](00-versions.md)，改之前先读那一页。
- **SASS 是真实的**：反汇编才能看到 ptxas 把你的代码变成了什么（`nvdisasm a.cubin`）。

## 一个 kernel 的骨架

```ptx
.version 8.5              // ISA 版本
.target sm_75             // 目标 GPU 架构
.address_size 64          // 64 位地址空间

.visible .entry add(      // .visible 表示可被外部（host）调用
    .param .u64 p_a,      // 参数在 param 状态空间，host 按顺序传
    .param .u64 p_b,
    .param .u64 p_c
)
{
    .reg .b32 %r<4>;      // 声明 4 个 32 位寄存器 %r0..%r3
    .reg .b64 %rd<8>;     // 8 个 64 位寄存器
    ...
    ret;                  // 每个 entry 必须以 ret 结束
}
```

## 寄存器类

PTX 的寄存器有「类型尺寸」和「语义类型」两层，声明时写尺寸：

| 声明 | 含义 |
|---|---|
| `.reg .b32 %r<N>` | 32 位无类型位寄存器 |
| `.reg .u32 %r<N>` / `.s32` / `.f32` | 带语义的 32 位（决定运算/饱和行为） |
| `.reg .b64 %rd<N>` | 64 位，常用来装指针 |
| `.reg .pred %p<N>` | 谓词寄存器（`setp` 的结果，`@p` 条件执行） |
| `.reg .f64 %fd<N>` | 双精度 |

`.b32` 是「位容器」，做整数运算时要配合指令后缀（`add.u32` / `add.s32`）说明怎么解释。

## 指令长什么样

PTX 是类汇编的三地址码，基本形状：

```
<opcode>.<修饰>.<类型>  %dest, %src0, %src1;
```

例子：

```ptx
add.s32   %r1, %r2, %r3;      // 有符号 32 位加法
add.u32   %r1, %r2, 4;        // 立即数也可以
mad.lo.u32 %r4, %r2, %r3, %r1;// d = a*b + c
setp.lt.s32 %p1, %r1, %r2;    // 比较，结果进谓词
@%p1      st.global.u32 [%rd1], %r1;  // 谓词条件执行
```

修饰顺序不自由，规则在 PTX ISA 文档里按指令族定义（`ld.{space}.{type}`、`atom.{space}.{op}.{type}`）。

## 与 C 的心智映射

| CUDA C | PTX |
|---|---|
| `int i = threadIdx.x;` | `mov.u32 %r1, %tid.x;` |
| `blockIdx.x * blockDim.x + threadIdx.x` | `mul.lo.u32` + `add.s32`（或用 `mad`） |
| `a[i]`（`int*`） | `mul.wide.u32 %rd, %r, 4; add.s64 %rd2, %rd_base, %rd; ld.global.u32` |
| `if (x)` | `setp` + `@%p` 或 `@!%p` |

## 练习

1. 打开 `examples/01-add.ptx`，把 `mad.lo.u32` 拆成 `mul.lo.u32` + `add.u32`，效果等价吗？
2. 把索引计算从 `mad.lo.u32` 改成 `mul.wide.u32`（64 位），什么情况下必须用宽乘法？
3. 有 GPU 机器时用 `ptxas -arch=sm_75 examples/01-add.ptx -o /tmp/a.cubin` 组装，再用
   `nvdisasm /tmp/a.cubin` 看它变成了几条 SASS 指令。
