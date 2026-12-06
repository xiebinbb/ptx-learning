# 03 · 内存状态空间

PTX 里每条访存指令都带状态空间前缀，**空间不同，性能和语义完全不同**：

| 空间 | 作用域 | 延迟 | 典型用途 |
|---|---|---|---|
| `.global` | 整个 grid，显存 | 高（数百 cycle） | 输入输出数组 |
| `.shared` | 单个 CTA | 低（~20 cycle） | 块内数据复用、归约、转置缓冲 |
| `.local` | 单个线程 | 中（走 L1/L2） | 寄存器溢出、大数组、递归 |
| `.const` | 整个 grid，只读 | 低（常量缓存） | kernel 参数、编译期常量 |
| `.param` | 单个 kernel 调用 | 低 | kernel 参数（host 传入） |

## 声明

```ptx
.visible .entry k(.param .u64 p_in, .param .u64 p_out)
{
    .shared .align 4 .b32 sdata[256];   // 每个 CTA 一份，动态大小可用 extern
    .reg .b64 %rd<4>;
    ld.param.u64 %rd1, [p_in];
    ld.global.u32 %r1, [%rd1];
    st.shared.u32 [sdata + 4*%r2], %r1;
}
```

注意 `.shared` 数组的索引是**字节偏移**，`sdata + 4*%r2` 里的 4 是 `sizeof(int)`。

## 访存指令的形状

```ptx
ld.global.u32   %r1,  [%rd1];          // 标量
ld.global.v4.u32 {%r1,%r2,%r3,%r4}, [%rd1];  // 128 位向量化，一个 warp 一次取 512B
st.global.u32   [%rd1], %r1;
ld.global.nc.u32 %r1, [%rd1];          // 只读数据（__ldg），走纹理路径
atom.global.add.u32 %r1, [%rd1], 1;    // 原子加
```

**向量化访存**是带宽优化的第一招：`v4.u32` 要求 16 字节对齐，否则会拆成多条或报错。

## shared memory 的两个坑

1. **bank conflict**：shared 分成 32 个 bank，同一 warp 内两个线程访问同一 bank 的不同地址会串行。
   典型场景是按列访问二维数组；解法是 padding（`sdata[33]` 而不是 `sdata[32]`）。
2. **同步**：`.shared` 读写之间需要 `bar.sync 0;`，否则是数据竞争。
   PTX 只提供 barrier，不提供「自动同步」。

## 练习

1. 在 `examples/` 里加一个 shared memory 归约的 `.ptx`，对比「直接 global 累加」的指令数。
2. 生成一个 `sdata[33]` 的转置示例，思考 padding 为什么能消除 1 路 bank conflict。
3. 用 `ld.global.nc` 与 `ld.global` 各写一版，在 GPU 机器上用 `ncu` 对比 L1 命中率。
