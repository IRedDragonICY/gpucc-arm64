#pragma once

#ifdef __CUDACC__
#  define GPUCC_HD     __host__ __device__ __forceinline__
#  define GPUCC_DEV    __device__ __forceinline__
#  define GPUCC_DEV_NI __device__ __noinline__
#else
#  define GPUCC_HD     inline
#  define GPUCC_DEV    inline
#  define GPUCC_DEV_NI inline
#endif
