// 02-vector-add.cu — 上一节手写 PTX 的 CUDA C 版本。
//
// 用 clang 生成 PTX 对照阅读：
//   make ptx
//   diff build/02-vector-add.ptx examples/01-add.ptx
//
// 你会看到编译器多出来的东西：参数对齐检查、边界判断、
// 以及把 mad/mul/add 换成更省的组合。

#include <cuda_runtime.h>

__global__ void add(const int *a, const int *b, int *c, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) {
        c[i] = a[i] + b[i];
    }
}

// 边界判断是手写 PTX 里没有的：真实 kernel 必须防止越界。
