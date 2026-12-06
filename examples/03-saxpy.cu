// 03-saxpy.cu — y = a*x + y，最经典的访存带宽测试。
//
// 练习：用 make ptx 看它生成的 PTX，数一数
//   1) 每个线程读/写了几次 global
//   2) 有没有被向量化成 v2/v4 访存（通常没有，需要手写 float4 版本）
// 然后写一个 float4 版本，对比 ncu 里的 achieved bandwidth。

#include <cuda_runtime.h>

__global__ void saxpy(float a, const float *x, float *y, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) {
        y[i] = a * x[i] + y[i];
    }
}

// float4 版本：一个线程处理 4 个元素，访存指令数降到 1/4。
__global__ void saxpy_vec4(float a, const float4 *x, float4 *y, int n4) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n4) {
        float4 xv = x[i];
        float4 yv = y[i];
        yv.x = a * xv.x + yv.x;
        yv.y = a * xv.y + yv.y;
        yv.z = a * xv.z + yv.z;
        yv.w = a * xv.w + yv.w;
        y[i] = yv;
    }
}
